"""AI-assisted entry: voice note (FR-09) and meter photo (FR-06). They return a draft and never save an entry (BR-03)."""
from __future__ import annotations

import asyncio
import logging
from datetime import datetime
from io import BytesIO
from typing import Optional

from fastapi import APIRouter, Depends, File, Form, HTTPException, UploadFile, status
from fastapi.concurrency import run_in_threadpool
from tinytag import TinyTag

from ..config import Settings
from ..deps import get_ai, get_repo, get_settings, patient_user
from ..models import MeterPhotoOut, VoiceOut
from ..repo import Repo, User, utcnow
from ..services import extraction, photo
from ..services.ai_client import AIServices, AIUnavailable

log = logging.getLogger("insulink.ai")
router = APIRouter(prefix="/api/v1/ai", tags=["AI-assisted entry"])

MAX_BYTES = 5 * 1024 * 1024  # FR-AIX-001
MAX_SECONDS = 60
AUDIO_TYPES = {"m4a": "m4a", "mp4": "m4a", "mp3": "mp3", "ogg": "ogg", "opus": "ogg", "wav": "wav", "flac": "flac"}


async def _read(file: UploadFile) -> bytes:
    """Read the upload into memory and delete its temporary copy at once (SRS 4.4)."""
    try:
        data = await file.read(MAX_BYTES + 1)
    finally:
        await file.close()
    if len(data) > MAX_BYTES:
        raise HTTPException(status.HTTP_413_REQUEST_ENTITY_TOO_LARGE, {"code": "file_too_large", "message": "The file is larger than 5 MB."})
    return data


def _seconds(data: bytes, extension: str) -> Optional[float]:
    try:
        return TinyTag.get(filename=f"audio.{extension}", file_obj=BytesIO(data)).duration
    except Exception:  # damaged or not an audio file
        return None


def _unavailable(what: str, reason: str, **extra) -> HTTPException:
    log.warning("%s entry unavailable: %s", what, reason)  # never log what the patient said
    return HTTPException(status.HTTP_503_SERVICE_UNAVAILABLE, {"code": f"{what}_unavailable", **extra})


@router.post("/voice", response_model=VoiceOut)
async def voice(audio: UploadFile = File(...), _: User = Depends(patient_user), repo: Repo = Depends(get_repo),
                ai: AIServices = Depends(get_ai), s: Settings = Depends(get_settings)) -> VoiceOut:
    """Voice note (Arabic or English, up to 60 s) → transcript and filled-in fields for the patient to check."""
    ext = AUDIO_TYPES.get((audio.filename or "").rsplit(".", 1)[-1].lower())
    data = await _read(audio)
    if ext is None:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, {"code": "audio_type", "message": "Send the recording as m4a, mp3, ogg, wav or flac."})
    seconds = await run_in_threadpool(_seconds, data, ext)
    if not seconds:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, {"code": "audio_unreadable", "message": "The recording could not be read. Please record again."})
    if seconds > MAX_SECONDS + 0.5:  # recorders often add a fraction of a second
        raise HTTPException(status.HTTP_400_BAD_REQUEST, {"code": "audio_too_long", "message": "The recording is longer than 60 seconds."})

    foods = await run_in_threadpool(repo.list_foods)
    transcript = ""
    try:
        async with asyncio.timeout(s.ai_timeout_s):  # NFR-10: the patient gets an answer within 15 s
            transcript = await ai.transcribe(data, ext)
            if not transcript:
                raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, {"code": "no_speech", "message": "No speech was heard. Please record again or type."})
            draft, issues = await extraction.extract_voice(ai, transcript, foods, utcnow(), s.timezone, s.voice_prompt)
    except (AIUnavailable, extraction.ExtractionFailed, TimeoutError) as e:
        # FR-09: the patient continues by typing and keeps the text already captured
        raise _unavailable("voice", str(e) or type(e).__name__, message="Voice is not available now. Please type the entry.",
                           transcript=transcript or None)
    return VoiceOut(transcript=transcript, language=extraction.spoken_language(transcript), draft=draft, issues=issues)


@router.post("/meter-photo", response_model=MeterPhotoOut)
async def meter_photo(image: UploadFile = File(...),
                      taken_at: Optional[datetime] = Form(None, description="When the photo was taken; used if the meter shows no time"),
                      _: User = Depends(patient_user), ai: AIServices = Depends(get_ai), s: Settings = Depends(get_settings)) -> MeterPhotoOut:
    """Photo of the meter screen → value, unit, date and time for the patient to check."""
    data = await _read(image)
    try:
        jpeg, photo_time = await run_in_threadpool(photo.prepare, data)
    except photo.BadPhoto:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, {"code": "image_unreadable", "message": "Send a clear JPEG or PNG photo."})
    now = utcnow()
    taken = taken_at or photo_time or now
    if taken.tzinfo is None:
        taken = taken.replace(tzinfo=s.timezone)
    try:
        async with asyncio.timeout(s.ai_timeout_s):  # NFR-10
            return await extraction.extract_meter(ai, jpeg, taken, now, s.timezone, s.meter_prompt)
    except extraction.NoValueFound:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, {"code": "no_value", "message":
                            "The value could not be read. Please take the photo again, or enter the reading by typing or voice."})
    except (AIUnavailable, extraction.ExtractionFailed, TimeoutError) as e:
        raise _unavailable("photo", str(e) or type(e).__name__, message="Photo reading is not available now. Please type the reading or use voice.")
