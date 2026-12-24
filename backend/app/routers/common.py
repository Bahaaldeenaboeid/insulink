from __future__ import annotations

from datetime import datetime
from typing import Optional
from uuid import UUID

from fastapi import HTTPException, status

from ..models import CarePlanOut
from ..repo import Code, Link, Repo, User


def plan_out(link: Link, code: Optional[Code] = None) -> CarePlanOut:
    return CarePlanOut(link_id=link.id, status=link.status, patient_id=link.patient_id, patient_name=link.patient_name,
                       physician_id=link.physician_id, care_start=link.care_start, care_end=link.care_end,
                       delivery=link.delivery, critical_bypass=link.critical_bypass, price=link.price,
                       price_accepted=link.price_accepted_at is not None,
                       code=code.code if code else None, code_expires_at=code.expires_at if code else None)


def supervised_link(repo: Repo, physician: User, patient_id: UUID, today) -> Link:
    """FR-04: the physician must supervise this patient in an active care period."""
    link = repo.active_link_of_patient(patient_id, today)
    if link is None or link.physician_id != physician.id:
        raise HTTPException(status.HTTP_403_FORBIDDEN, {"code": "not_your_patient", "message": "This patient is not under your active care."})
    return link
