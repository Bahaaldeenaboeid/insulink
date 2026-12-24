"""Patient timeline by day and by hour (FR-11)."""
from __future__ import annotations

from datetime import date, datetime
from typing import Iterable
from zoneinfo import ZoneInfo

from ..models import ReadingOut


def day_by_hour(readings: Iterable[ReadingOut], day: date, tz: ZoneInfo) -> list[dict]:
    """24 hourly slots for `day`; each entry sits in the hour it was measured."""
    hours: list[dict] = [{"hour": h, "entries": []} for h in range(24)]
    for r in readings:
        local = r.measured_at.astimezone(tz)
        if local.date() != day:
            continue
        hours[local.hour]["entries"].append(r)
    for slot in hours:
        slot["entries"].sort(key=lambda r: r.measured_at)
    return hours
