"""A fake AI service: the tests need no API keys and no internet."""
import asyncio
import io
import json
import wave


def voice_answer(**changes) -> dict:
    base = {"reading": {"value": 180, "unit": None, "meter_flag": None, "context": "post_meal", "measured_at": None},
            "meals": [], "exercise": None, "insulin": [], "notes": None}
    reading = {**base["reading"], **changes.pop("reading", {})}
    return {**base, **changes, "reading": reading}


class FakeAI:
    def __init__(self, transcript="test", answers=(), error=None, extract_error=None, delay=0):
        self.transcript, self.answers = transcript, list(answers)
        self.error, self.extract_error, self.delay = error, extract_error, delay
        self.calls = []

    async def transcribe(self, audio, extension):
        self.calls.append(("transcribe", extension))
        if self.error:
            raise self.error
        return self.transcript

    async def extract_json(self, prompt, text, schema, jpeg=None):
        self.calls.append(("extract", prompt, text, jpeg))
        await asyncio.sleep(self.delay)
        if self.error or self.extract_error:
            raise self.error or self.extract_error
        a = self.answers.pop(0)
        return a if isinstance(a, str) else json.dumps(a)

    async def summarize(self, prompt, text, schema):
        self.calls.append(("summary", prompt, text))
        if self.error:
            raise self.error
        a = self.answers.pop(0)
        return a if isinstance(a, str) else json.dumps(a)

    @property
    def extracts(self):
        return [c for c in self.calls if c[0] == "extract"]


def wav(seconds: float) -> bytes:
    buf = io.BytesIO()
    with wave.open(buf, "wb") as w:
        w.setnchannels(1), w.setsampwidth(1), w.setframerate(8000)
        w.writeframes(b"\x80" * int(8000 * seconds))
    return buf.getvalue()
