"""Settings read from environment variables (set them in Render, never in code)."""
from __future__ import annotations

import os
from dataclasses import dataclass
from zoneinfo import ZoneInfo


@dataclass(frozen=True)
class Settings:
    supabase_url: str
    database_url: str
    supabase_jwt_secret: str
    supabase_jwks_url: str
    groq_api_key: str
    gemini_api_key: str
    groq_stt_model: str
    gemini_extract_model: str
    gemini_summary_model: str
    voice_prompt: str      # empty = the prompt in app/services/prompts.py
    meter_prompt: str
    summary_prompt: str
    advice_prompt: str
    ai_timeout_s: float
    job_secret: str
    timezone: ZoneInfo
    use_memory_repo: bool
    cors_origins: list[str]


def load_settings() -> Settings:
    url = os.getenv("SUPABASE_URL", "")
    return Settings(
        supabase_url=url,
        database_url=os.getenv("DATABASE_URL", ""),
        supabase_jwt_secret=os.getenv("SUPABASE_JWT_SECRET", ""),
        supabase_jwks_url=os.getenv("SUPABASE_JWKS_URL", f"{url}/auth/v1/.well-known/jwks.json" if url else ""),
        groq_api_key=os.getenv("GROQ_API_KEY", ""),
        gemini_api_key=os.getenv("GEMINI_API_KEY", ""),
        groq_stt_model=os.getenv("GROQ_STT_MODEL") or "whisper-large-v3",
        gemini_extract_model=os.getenv("GEMINI_EXTRACT_MODEL") or "gemini-3.5-flash-lite",
        gemini_summary_model=os.getenv("GEMINI_SUMMARY_MODEL") or "gemini-3.8-flash",
        voice_prompt=os.getenv("VOICE_PROMPT", ""),
        meter_prompt=os.getenv("METER_PROMPT", ""),
        summary_prompt=os.getenv("SUMMARY_PROMPT", ""),
        advice_prompt=os.getenv("ADVICE_PROMPT", ""),
        ai_timeout_s=float(os.getenv("AI_TIMEOUT_S") or 13),
        job_secret=os.getenv("JOB_SECRET", ""),
        timezone=ZoneInfo(os.getenv("APP_TIMEZONE", "Asia/Hebron")),
        use_memory_repo=os.getenv("USE_MEMORY_REPO", "false").lower() == "true" or not os.getenv("DATABASE_URL"),
        cors_origins=[o.strip() for o in os.getenv("CORS_ORIGINS", "*").split(",") if o.strip()],
    )
