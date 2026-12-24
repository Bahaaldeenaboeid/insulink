"""When the physician receives a patient's entries (FR-03, BR-09).

Entries are always saved immediately. The delivery schedule chosen by the physician only
controls when routine entries become visible on the physician dashboard. Critical alerts
are visible immediately unless the physician switched `critical_bypass` off.
"""
from __future__ import annotations

from datetime import datetime, timedelta
from typing import Optional
from zoneinfo import ZoneInfo

from ..models import DeliveryIn, DeliveryMode

CLINIC_TZ = ZoneInfo("Asia/Hebron")


def last_delivery_time(plan: DeliveryIn, now: datetime, tz: ZoneInfo = CLINIC_TZ) -> Optional[datetime]:
    """The most recent scheduled delivery at or before `now` (None = deliver everything, real-time)."""
    if plan.mode == DeliveryMode.realtime:
        return None
    local_now = now.astimezone(tz)
    allowed_days = set(range(7)) if plan.mode == DeliveryMode.daily else set(plan.weekdays or [])
    for days_back in range(0, 8):
        day = (local_now - timedelta(days=days_back)).date()
        if day.weekday() not in allowed_days:
            continue
        slot = datetime.combine(day, plan.time, tzinfo=tz)
        if slot <= local_now:
            return slot
    return None


def visible_to_physician(created_at: datetime, is_critical: bool, plan: DeliveryIn,
                         critical_bypass: bool, now: datetime, care_start: Optional[datetime] = None) -> bool:
    """Should the physician see this entry now?"""
    if is_critical and critical_bypass:
        return True
    cutoff = last_delivery_time(plan, now)
    if cutoff is None:
        if plan.mode == DeliveryMode.realtime:
            return True
        # no delivery has happened yet since the plan started
        return False
    return created_at <= cutoff


def next_delivery_time(plan: DeliveryIn, now: datetime, tz: ZoneInfo = CLINIC_TZ) -> Optional[datetime]:
    """Shown in the patient app ("Your doctor receives your data at …")."""
    if plan.mode == DeliveryMode.realtime:
        return None
    local_now = now.astimezone(tz)
    allowed_days = set(range(7)) if plan.mode == DeliveryMode.daily else set(plan.weekdays or [])
    for days_ahead in range(0, 8):
        day = (local_now + timedelta(days=days_ahead)).date()
        if day.weekday() not in allowed_days:
            continue
        slot = datetime.combine(day, plan.time, tzinfo=tz)
        if slot > local_now:
            return slot
    return None
