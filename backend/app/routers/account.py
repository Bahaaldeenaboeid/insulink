"""Account endpoints: create the profile after sign-up, and who am I (FR-01, FR-24)."""
from __future__ import annotations

from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, status

from ..deps import current_user, get_repo, token_claims
from ..models import ProfileIn
from ..repo import Repo, User

router = APIRouter(prefix="/api/v1", tags=["account"])


@router.post("/me/profile", status_code=status.HTTP_201_CREATED)
def create_profile(body: ProfileIn, claims: dict = Depends(token_claims), repo: Repo = Depends(get_repo)) -> dict:
    user_id = UUID(claims["sub"])
    if repo.get_user(user_id):
        raise HTTPException(status.HTTP_409_CONFLICT, {"code": "profile_exists", "message": "Your profile already exists."})
    if not body.accept_processing:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, {"code": "consent_required",
                            "message": "You must agree to the processing of your health data to use Insulink."})
    user = repo.create_profile(user_id, claims.get("email", f"{user_id}@unknown"), body.role, body.full_name, body.language)
    consent_id = repo.add_consent(user_id, "processing", body.consent_text_version)
    repo.audit(user_id, "profile.create", "users", str(user_id), {"role": body.role.value, "consent_id": str(consent_id)})
    return {"id": str(user.id), "role": user.role.value, "name": user.name}


@router.get("/me")
def me(user: User = Depends(current_user)) -> dict:
    return {"id": str(user.id), "role": user.role.value, "name": user.name}
