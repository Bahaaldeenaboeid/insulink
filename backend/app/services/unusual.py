"""Readings that are unusual for this patient (FR-15), with an Isolation Forest trained on their own history.

It runs here on the server; nothing is sent to an AI service. Unusual does not mean dangerous: the physician limits
and the FR-10 checks create the alerts, this is only a hint to look at a reading.
"""
from __future__ import annotations

import math
from datetime import timedelta
from typing import Optional
from uuid import UUID
from zoneinfo import ZoneInfo

from ..models import Context, ReadingOut
from .report import WINDOWS, events_of

MIN_READINGS = 30
MIN_SPAN = timedelta(days=14)
SCORE = 0.62  # Isolation Forest score: about 0.5 is ordinary, towards 1 is unusual


def _features(readings: list[ReadingOut], tz: ZoneInfo) -> list[list[float]]:
    """SRS Appendix C: value, hour, context, carbohydrates and rapid insulin in 4 h, activity in 12 h."""
    events = events_of(readings)
    rows = []
    for r in readings:
        def total(kind: str, text: Optional[str] = None) -> float:
            return sum(e.amount or 0 for e in events if e.kind == kind and (text is None or e.text == text)
                       and r.measured_at - WINDOWS[kind] <= e.at <= r.measured_at)
        local = r.measured_at.astimezone(tz)
        angle = 2 * math.pi * (local.hour + local.minute / 60) / 24  # so that 23:00 is close to 01:00
        rows.append([r.value_mgdl, math.sin(angle), math.cos(angle), *(float(r.context == c) for c in Context),
                     total("meal"), total("insulin", "rapid"), total("exercise")])
    return rows


def find(readings: list[ReadingOut], tz: ZoneInfo) -> Optional[list[UUID]]:
    """Ids of unusual readings; None = not enough data yet. HI/LO have no value and are always critical alerts anyway."""
    usable = sorted((r for r in readings if r.value_mgdl is not None), key=lambda r: r.measured_at)
    if len(usable) < MIN_READINGS or usable[-1].measured_at - usable[0].measured_at < MIN_SPAN:
        return None
    from sklearn.ensemble import IsolationForest  # loaded only when needed: it is large, and the free server is small

    x = _features(usable, tz)
    scores = -IsolationForest(n_estimators=100, random_state=0).fit(x).score_samples(x)
    return [r.id for r, score in zip(usable, scores) if score >= SCORE]
