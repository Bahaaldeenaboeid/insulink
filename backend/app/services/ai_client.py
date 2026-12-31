"""The only place that talks to the AI services (Groq and Gemini).

The rest of the code uses the small `AIServices` interface, so the tests use a fake one
and need no API keys or internet. Keys come from environment variables and are sent in
headers, never in the URL. Nothing about the patient's identity is sent (FR-AIX-004).
"""
from __future__ import annotations

import base64
from typing import Optional, Protocol

import httpx

GROQ_URL = "https://api.groq.com/openai/v1/audio/transcriptions"
GEMINI_URL = "https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent"


class AIUnavailable(Exception):
    """The service is not configured, failed, or its free quota is used up (NFR-10)."""


class AIServices(Protocol):
    async def transcribe(self, audio: bytes, extension: str) -> str:
        """Speech to text. The language is detected automatically."""
        ...

    async def extract_json(self, prompt: str, text: str, schema: dict, jpeg: Optional[bytes] = None) -> str:
        """Return JSON text that should follow `schema`. The caller must still check it."""
        ...

    async def summarize(self, prompt: str, text: str, schema: dict) -> str:
        """Like extract_json, with the model that writes report summaries (FR-18)."""
        ...


class GroqGeminiServices:
    def __init__(self, groq_key: str, gemini_key: str, stt_model: str, extract_model: str,
                 transport: Optional[httpx.AsyncBaseTransport] = None, summary_model: str = "") -> None:
        self.groq_key, self.gemini_key = groq_key, gemini_key
        self.stt_model, self.extract_model = stt_model, extract_model
        self.summary_model = summary_model or extract_model
        self._transport = transport  # tests pass a fake transport here

    async def _post(self, service: str, url: str, **kw) -> dict:
        try:
            async with httpx.AsyncClient(timeout=30, transport=self._transport) as http:
                r = await http.post(url, **kw)
            r.raise_for_status()
            body = r.json()
        except httpx.HTTPStatusError as e:
            raise AIUnavailable(f"{service} returned HTTP {e.response.status_code}") from None
        except (httpx.HTTPError, ValueError) as e:
            raise AIUnavailable(f"{service} failed: {type(e).__name__}") from None
        if not isinstance(body, dict):
            raise AIUnavailable(f"{service} sent an unexpected answer")
        return body

    async def transcribe(self, audio: bytes, extension: str) -> str:
        if not self.groq_key:
            raise AIUnavailable("GROQ_API_KEY is not set")
        body = await self._post("Groq", GROQ_URL, headers={"Authorization": f"Bearer {self.groq_key}"},
                                files={"file": (f"audio.{extension}", audio)},  # never the original file name
                                data={"model": self.stt_model, "response_format": "json", "temperature": "0"})
        return str(body.get("text") or "").strip()

    async def summarize(self, prompt: str, text: str, schema: dict) -> str:
        return await self._gemini(self.summary_model, prompt, text, schema)

    async def extract_json(self, prompt: str, text: str, schema: dict, jpeg: Optional[bytes] = None) -> str:
        return await self._gemini(self.extract_model, prompt, text, schema, jpeg)

    async def _gemini(self, model: str, prompt: str, text: str, schema: dict, jpeg: Optional[bytes] = None) -> str:
        if not self.gemini_key:
            raise AIUnavailable("GEMINI_API_KEY is not set")
        parts: list[dict] = [{"text": text}]
        if jpeg is not None:
            parts.insert(0, {"inlineData": {"mimeType": "image/jpeg", "data": base64.b64encode(jpeg).decode()}})
        body = await self._post("Gemini", GEMINI_URL.format(model=model),
                                headers={"x-goog-api-key": self.gemini_key},
                                json={"systemInstruction": {"parts": [{"text": prompt}]},
                                      "contents": [{"role": "user", "parts": parts}],
                                      "generationConfig": {"responseMimeType": "application/json", "responseSchema": schema}})
        try:
            answer = body["candidates"][0]["content"]["parts"]
            return "".join(p.get("text", "") for p in answer if not p.get("thought"))
        except (KeyError, IndexError, TypeError, AttributeError):
            return ""  # e.g. a blocked answer: fails the schema check and is retried once
