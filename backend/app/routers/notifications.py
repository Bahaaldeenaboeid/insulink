"""Notification centre for patients and physicians (FR-22). A notification never contains glucose or therapy values."""
from __future__ import annotations

from datetime import datetime, timedelta
from uuid import UUID, uuid5

from fastapi import APIRouter, Depends, Response, status

from ..config import Settings
from ..deps import current_user, get_repo, get_settings
from ..models import NotificationIds, NotificationOut, Role
from ..repo import Repo, User, utcnow
from ..services import delivery

router = APIRouter(prefix="/api/v1", tags=["notifications"])

DELIVERIES = timedelta(days=7)  # an older delivery is no news
ENTRIES = timedelta(days=40)  # entries can be up to 30 days old when they are saved


def _add_deliveries(repo: Repo, physician: User, s: Settings) -> None:
    """FR-03: a notification for the newest scheduled delivery of each patient that brought something.

    Made when the physician looks, because the free server sleeps and may miss the hour. The id comes from
    the plan and the hour, so each delivery is announced once."""
    now, today = utcnow(), datetime.now(s.timezone).date()
    links = [l for l in repo.links_of_physician(physician.id)
             if l.patient_id and l.is_active(today) and delivery.last_delivery_time(l.delivery, now)]
    entries = repo.overview([l.patient_id for l in links], now - ENTRIES) if links else {}
    for link in links:
        # critical entries with bypass were announced at once
        routine = [e.created_at for e in entries[link.patient_id].entries if not (e.is_critical and link.critical_bypass)]
        slot = delivery.last_delivery_time(link.delivery, now)
        while slot and slot > now - DELIVERIES and (link.linked_at is None or slot > link.linked_at):
            before = delivery.last_delivery_time(link.delivery, slot - timedelta(seconds=1))
            if any(at <= slot and (before is None or at > before) for at in routine):
                repo.notify(physician.id, "data_delivered", {"patient_id": str(link.patient_id)},
                            uuid5(link.id, slot.isoformat()), slot)
                break
            slot = before


@router.get("/notifications", response_model=list[NotificationOut])
def my_notifications(user: User = Depends(current_user), repo: Repo = Depends(get_repo),
                     s: Settings = Depends(get_settings)) -> list[NotificationOut]:
    """The newest 100. Physicians get the patient's name; other details stay on the pages that check access."""
    names: dict[str, str] = {}
    if user.role == Role.physician:
        _add_deliveries(repo, user, s)
        names = {str(l.patient_id): l.patient_name for l in repo.links_of_physician(user.id) if l.patient_id}
    out = []
    for n in repo.list_notifications(user.id, 100):
        patient = n["payload"].get("patient_id") if n["payload"].get("patient_id") in names else None
        out.append(NotificationOut(id=n["id"], type=n["type"], created_at=n["created_at"], read=n["read_at"] is not None,
                                   patient_id=patient, patient_name=names.get(patient)))
    return out


@router.post("/notifications/read", status_code=status.HTTP_204_NO_CONTENT, response_class=Response)
def mark_read(body: NotificationIds, user: User = Depends(current_user), repo: Repo = Depends(get_repo)) -> Response:
    """Marks the user's own notifications. Ids are sent, so that one that arrived meanwhile stays unread."""
    repo.read_notifications(user.id, body.ids)
    return Response(status_code=status.HTTP_204_NO_CONTENT)
