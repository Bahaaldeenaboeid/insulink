"""Shared dependencies: settings, data access and the signed-in user (NFR-05)."""
from __future__ import annotations

from functools import lru_cache
from typing import Optional
from uuid import UUID

import jwt
from fastapi import Depends, Header, HTTPException, status

from .config import Settings, load_settings
from .models import Role
from .repo import MemoryRepo, Repo, User
from .services.ai_client import AIServices, GroqGeminiServices
from .services.therapy import Rules, load_rules


@lru_cache
def get_settings() -> Settings:
    return load_settings()


_repo: Optional[Repo] = None


def get_repo() -> Repo:
    global _repo
    if _repo is None:
        s = get_settings()
        if s.use_memory_repo:
            _repo = MemoryRepo()
        else:
            from .pg_repo import PostgresRepo
            _repo = PostgresRepo(s.database_url)
    return _repo


@lru_cache
def get_rules() -> Optional[Rules]:
    """The partner physicians' rules for ICR / ISF suggestions. None = suggestions are off."""
    return load_rules()


def get_ai(s: Settings = Depends(get_settings)) -> AIServices:
    """Groq + Gemini. The tests replace this with a fake service."""
    return GroqGeminiServices(s.groq_api_key, s.gemini_api_key, s.groq_stt_model, s.gemini_extract_model, summary_model=s.gemini_summary_model)


_jwks_client: Optional[jwt.PyJWKClient] = None


def _decode(token: str, s: Settings) -> dict:
    """Verify a Supabase access token (HS256 secret, or asymmetric keys via JWKS)."""
    global _jwks_client
    header = jwt.get_unverified_header(token)
    if header.get("alg") == "HS256":
        if not s.supabase_jwt_secret:
            raise jwt.InvalidTokenError("HS256 token but SUPABASE_JWT_SECRET is not set")
        return jwt.decode(token, s.supabase_jwt_secret, algorithms=["HS256"], audience="authenticated")
    if _jwks_client is None:
        _jwks_client = jwt.PyJWKClient(s.supabase_jwks_url)
    key = _jwks_client.get_signing_key_from_jwt(token).key
    return jwt.decode(token, key, algorithms=["RS256", "ES256"], audience="authenticated")


def token_claims(authorization: str = Header(default=""), s: Settings = Depends(get_settings)) -> dict:
    if not authorization.lower().startswith("bearer "):
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, {"code": "no_token", "message": "Sign in first."})
    try:
        claims = _decode(authorization.split(" ", 1)[1], s)
        UUID(claims["sub"])
        return claims
    except Exception:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, {"code": "invalid_token", "message": "Your session has expired. Please sign in again."})


def current_user(claims: dict = Depends(token_claims), repo: Repo = Depends(get_repo)) -> User:
    user = repo.get_user(UUID(claims["sub"]))
    if user is None:
        raise HTTPException(status.HTTP_403_FORBIDDEN, {"code": "no_profile", "message": "Finish creating your profile first."})
    return user


def patient_user(user: User = Depends(current_user)) -> User:
    if user.role != Role.patient:
        raise HTTPException(status.HTTP_403_FORBIDDEN, {"code": "patients_only", "message": "This action is for patients."})
    return user


def ai_patient(user: User = Depends(patient_user), repo: Repo = Depends(get_repo)) -> User:
    """Voice notes and photos leave the country (Groq, Google): only with the patient's documented consent (SRS 8.3)."""
    if not repo.has_consent(user.id, "cross_border"):
        raise HTTPException(status.HTTP_403_FORBIDDEN, {"code": "ai_consent_required",
                            "message": "Please agree to the use of AI services abroad first, or type the entry."})
    return user


def physician_user(user: User = Depends(current_user)) -> User:
    if user.role != Role.physician:
        raise HTTPException(status.HTTP_403_FORBIDDEN, {"code": "physicians_only", "message": "This action is for physicians."})
    return user
