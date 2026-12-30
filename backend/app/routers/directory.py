"""Patients search for a physician and send a request. The physician accepts it with a care plan, or declines it.

Accepting shares no readings yet: the patient first sees the plan and price and joins, as with a code (FR-03).
"""
from __future__ import annotations

from datetime import datetime
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Response, status

from ..config import Settings
from ..deps import get_repo, get_settings, patient_user, physician_user
from ..models import CarePlanIn, CareRequestIn, CareRequestOut, Listing, ListingIn, WaitingRequest
from ..repo import CareRequest, Repo, User, utcnow

router = APIRouter(prefix="/api/v1", tags=["doctor search"])

OPEN = ("waiting", "accepted")


def conflict(code: str, message: str) -> HTTPException:
    return HTTPException(status.HTTP_409_CONFLICT, {"code": code, "message": message})


def withdraw(repo: Repo, request: CareRequest, new: str = "cancelled") -> None:
    """Closes an open request, and the care plan that was offered for it."""
    if repo.change_request(request.id, request.status, new) is None or request.code is None:
        return
    code = repo.get_code(request.code)
    link = repo.get_link(code.link_id) if code else None
    if link and link.status == "pending":
        link.status, link.ended_at = "ended", utcnow()
        link.ended_by = "patient" if new == "cancelled" else "expiry"
        repo.update_link(link)


# ---------------- patients
@router.get("/doctors", response_model=list[Listing])
def doctors(_: User = Depends(patient_user), repo: Repo = Depends(get_repo)) -> list[Listing]:
    """Only physicians the team has approved and who want to be shown. The app searches and filters."""
    return sorted((l for l in repo.listings() if l.approved and l.listed), key=lambda l: l.name)


@router.get("/me/care-request")
def my_request(user: User = Depends(patient_user), repo: Repo = Depends(get_repo)) -> dict:
    """The newest request, until the patient joins or takes it back."""
    r = repo.last_request(user.id)
    if r and r.status == "accepted":
        code = repo.get_code(r.code) if r.code else None
        link = repo.get_link(code.link_id) if code else None
        if link is None or link.status != "pending" or code.expires_at < utcnow():
            withdraw(repo, r, "expired")
            r.status = "expired"
    if r is None or r.status in ("joined", "cancelled"):
        return {"request": None}
    physician = repo.get_user(r.physician_id)
    return {"request": CareRequestOut(status=r.status, physician_name=physician.name if physician else "", created_at=r.created_at,
                                      code=r.code if r.status == "accepted" else None).model_dump(mode="json")}


@router.post("/me/care-request", status_code=status.HTTP_201_CREATED)
def send_request(body: CareRequestIn, user: User = Depends(patient_user), repo: Repo = Depends(get_repo),
                 s: Settings = Depends(get_settings)) -> dict:
    if repo.active_link_of_patient(user.id, datetime.now(s.timezone).date()):
        raise conflict("already_linked", "You already have an active care plan with a physician.")
    listing = repo.get_listing(body.physician_id)
    if listing is None or not (listing.approved and listing.listed):
        raise HTTPException(status.HTTP_404_NOT_FOUND, {"code": "doctor_not_found", "message": "This physician does not take requests now."})
    request = repo.add_request(user.id, body.physician_id, body.message)
    if request is None:
        raise conflict("request_open", "You already have an open request. Take it back first.")
    repo.audit(user.id, "care_request.send", "care_requests", str(request.id), {"physician_id": str(body.physician_id)})
    repo.notify(body.physician_id, "request_new", {"request_id": str(request.id)})
    return my_request(user, repo)


@router.delete("/me/care-request", status_code=status.HTTP_204_NO_CONTENT, response_class=Response)
def take_back(user: User = Depends(patient_user), repo: Repo = Depends(get_repo)) -> Response:
    r = repo.last_request(user.id)
    if r and r.status in OPEN:
        withdraw(repo, r)
        repo.audit(user.id, "care_request.cancel", "care_requests", str(r.id), {})
    return Response(status_code=status.HTTP_204_NO_CONTENT)


# ---------------- physicians
@router.get("/physician/listing")
def my_listing(user: User = Depends(physician_user), repo: Repo = Depends(get_repo)) -> dict:
    listing = repo.get_listing(user.id)
    return {"listing": listing.model_dump(mode="json") if listing else None, "workplace": user.workplace}


@router.put("/physician/listing", response_model=Listing)
def save_listing(body: ListingIn, user: User = Depends(physician_user), repo: Repo = Depends(get_repo)) -> Listing:
    """The physician never approves themselves: the team does, with approve_physician.py."""
    saved = repo.save_listing(user.id, body)
    repo.audit(user.id, "listing.save", "physician_listings", str(user.id), body.model_dump(mode="json"))
    return saved


@router.get("/physician/requests", response_model=list[WaitingRequest])
def waiting_requests(user: User = Depends(physician_user), repo: Repo = Depends(get_repo)) -> list[WaitingRequest]:
    out = []
    for r in repo.waiting_requests(user.id):
        patient = repo.get_user(r.patient_id)
        out.append(WaitingRequest(id=r.id, patient_name=patient.name if patient else "", message=r.message, created_at=r.created_at))
    return out


def _waiting(repo: Repo, user: User, request_id: UUID) -> CareRequest:
    for r in repo.waiting_requests(user.id):
        if r.id == request_id:
            return r
    raise conflict("request_closed", "This request is no longer waiting.")


@router.post("/physician/requests/{request_id}/accept", status_code=status.HTTP_204_NO_CONTENT, response_class=Response)
def accept(request_id: UUID, plan: CarePlanIn, user: User = Depends(physician_user), repo: Repo = Depends(get_repo),
           s: Settings = Depends(get_settings)) -> Response:
    """Offers a care plan. It starts only when the patient accepts it within 7 days."""
    r = _waiting(repo, user, request_id)
    if plan.care_end and plan.care_end < datetime.now(s.timezone).date():
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, {"code": "end_in_past", "message": "The care period cannot end in the past."})
    patient = repo.get_user(r.patient_id)
    link, code = repo.create_care_plan(user.id, plan.model_copy(update={"patient_name": patient.name if patient else plan.patient_name}))
    if repo.change_request(r.id, "waiting", "accepted", code.code) is None:  # taken back meanwhile
        link.status, link.ended_by, link.ended_at = "ended", "patient", utcnow()
        repo.update_link(link)
        raise conflict("request_closed", "This request is no longer waiting.")
    repo.audit(user.id, "care_request.accept", "care_requests", str(r.id), {"link_id": str(link.id)})
    repo.notify(r.patient_id, "request_accepted", {"request_id": str(r.id)})
    return Response(status_code=status.HTTP_204_NO_CONTENT)


@router.post("/physician/requests/{request_id}/decline", status_code=status.HTTP_204_NO_CONTENT, response_class=Response)
def decline(request_id: UUID, user: User = Depends(physician_user), repo: Repo = Depends(get_repo)) -> Response:
    r = _waiting(repo, user, request_id)
    if repo.change_request(r.id, "waiting", "declined") is None:
        raise conflict("request_closed", "This request is no longer waiting.")
    repo.audit(user.id, "care_request.decline", "care_requests", str(r.id), {})
    repo.notify(r.patient_id, "request_declined", {"request_id": str(r.id)})
    return Response(status_code=status.HTTP_204_NO_CONTENT)
