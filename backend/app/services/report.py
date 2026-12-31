"""Report of abnormal readings with what happened before them (FR-17) and an AI-worded summary (FR-18).

Rows and possible reasons come from fixed rules (SRS Appendix C). The AI only puts them into sentences, and a
summary containing any number that is not in the report is thrown away.
"""
from __future__ import annotations

import asyncio
import json
import logging
import re
from datetime import datetime, timedelta
from typing import Optional
from zoneinfo import ZoneInfo

from pydantic import BaseModel, ValidationError

from ..models import RangeFlag, ReadingOut, ReportEvent, ReportRow, ReportStats, Severity
from .ai_client import AIServices, AIUnavailable
from .prompts import SUMMARY_PROMPT, SUMMARY_SCHEMA
from .validation import EXTREME_LOW

log = logging.getLogger("insulink.ai")

WINDOWS = {"meal": timedelta(hours=4), "insulin": timedelta(hours=4), "exercise": timedelta(hours=12), "note": timedelta(hours=24)}
LOOK_BACK = max(WINDOWS.values())
MAX_WORDS = 200
MAX_AI_ROWS = 60  # keeps the request small; the table always shows every row
SEVERITIES = [Severity.critical, Severity.warning, Severity.watch, Severity.info]
ILL_OR_STRESSED = re.compile(r"\b(sick|ill|illness|fever|flu|cold|infection|vomit\w*|stress\w*|anxi\w*|exam)\b"
                             r"|مريض|مرض|حرارة|حمى|انفلونزا|إنفلونزا|رشح|التهاب|استفراغ|ترجيع|توتر|ضغط نفسي|قلق|امتحان", re.IGNORECASE)


def is_low(r: ReadingOut) -> bool:
    if r.range_flag != RangeFlag.none:
        return r.range_flag == RangeFlag.below_range
    return r.value_mgdl < EXTREME_LOW or any(" below " in a.message for a in r.alerts)


def events_of(readings: list[ReadingOut]) -> list[ReportEvent]:
    out = []
    for r in readings:
        for m in r.meals:
            out.append(ReportEvent(kind="meal", at=m.eaten_at or r.measured_at, source=m.source or r.source, text=m.description,
                                   portion=m.portion, amount=m.carbs_g))
        for i in r.insulin:
            out.append(ReportEvent(kind="insulin", at=i.taken_at or r.measured_at, source=i.source or r.source, text=i.kind, amount=i.units))
        if x := r.exercise:
            out.append(ReportEvent(kind="exercise", at=x.started_at or r.measured_at, source=x.source or r.source, text=x.type,
                                   amount=x.duration_min))
        if n := r.notes:
            out.append(ReportEvent(kind="note", at=r.measured_at, source=n.source or r.source, text=n.text, is_medical=n.is_medical))
    return sorted(out, key=lambda e: e.at)


def _reasons(low: bool, events: list[ReportEvent]) -> list[str]:
    kinds = {e.kind for e in events}
    ate_carbs = any(e.kind == "meal" and e.amount for e in events)
    rapid = any(e.kind == "insulin" and e.text == "rapid" for e in events)
    out = []
    if low and "exercise" in kinds:
        out.append("exercise")
    if not low and ate_carbs and not rapid:
        out.append("meal_without_rapid")
    if any(e.kind == "note" and ILL_OR_STRESSED.search(e.text) for e in events):
        out.append("illness_or_stress")
    return out


def build(readings: list[ReadingOut], start: datetime) -> tuple[list[ReportRow], ReportStats]:
    """`readings` also holds the day before `start`, only to find events."""
    events = events_of(readings)
    period = [r for r in readings if r.measured_at >= start]
    rows = []
    for r in sorted(period, key=lambda x: x.measured_at, reverse=True):
        if not r.alerts:
            continue
        low = is_low(r)
        before = [e for e in events if r.measured_at - WINDOWS[e.kind] <= e.at <= r.measured_at]
        rows.append(ReportRow(reading_id=r.id, measured_at=r.measured_at, value_mgdl=r.value_mgdl, range_flag=r.range_flag,
                              context=r.context, meal_name=r.meal_name, source=r.source, direction="low" if low else "high",
                              severity=min((a.severity for a in r.alerts), key=SEVERITIES.index),
                              reviewed=all(a.reviewed for a in r.alerts), events=before, reasons=_reasons(low, before)))
    lows = sum(r.direction == "low" for r in rows)
    return rows, ReportStats(readings=len(period), abnormal=len(rows), low=lows, high=len(rows) - lows)


# ---------------------------------------------------------------------------
# Summary (FR-18)
# ---------------------------------------------------------------------------
def ai_data(rows: list[ReportRow], stats: ReportStats, tz: ZoneInfo) -> str:
    """No name, email or id (FR-AIX-004). Free-text notes stay here too: patients may write names in them."""
    def when(t: datetime) -> str:
        return t.astimezone(tz).strftime("%Y-%m-%d %H:%M")

    unit = {"meal": "g carbohydrates", "insulin": "units", "exercise": "minutes"}
    return json.dumps({
        "readings_in_period": stats.readings, "abnormal_readings": stats.abnormal, "low_readings": stats.low, "high_readings": stats.high,
        "abnormal": [{
            "time": when(r.measured_at), "glucose_mgdl": r.value_mgdl if r.value_mgdl is not None else "meter showed " + ("LO" if r.direction == "low" else "HI"),
            "type": r.direction, "severity": r.severity.value, "context": r.context.value,
            **({"meal": r.meal_name.value} if r.meal_name else {}), "possible_reasons": r.reasons,
            "recorded_before": [{"what": e.kind, "time": when(e.at), "name": e.text,
                                 **({"amount": e.amount, "unit": unit[e.kind]} if e.amount is not None else {})}
                                for e in r.events if e.kind != "note"],
        } for r in rows[:MAX_AI_ROWS]]}, ensure_ascii=False)


_DIGITS = str.maketrans("٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹٫", "01234567890123456789.")


def numbers(text: str) -> set[float]:
    return {float(n) for n in re.findall(r"\d+(?:\.\d+)?", text.translate(_DIGITS))}


def acceptable(summary: str, data: str) -> bool:
    return bool(summary) and len(summary.split()) <= MAX_WORDS and numbers(summary) <= numbers(data)


class _Answer(BaseModel):
    summary: str


async def summarize(ai: AIServices, rows: list[ReportRow], stats: ReportStats, language: str, tz: ZoneInfo, timeout_s: float,
                    prompt: str = "") -> Optional[str]:
    """None = show the report without a summary. One more try if the first answer breaks a rule."""
    data = ai_data(rows, stats, tz)
    full = (prompt or SUMMARY_PROMPT).replace("{language}", "Arabic" if language == "ar" else "English")
    try:
        async with asyncio.timeout(timeout_s):
            for _ in range(2):
                try:
                    text = _Answer.model_validate_json(await ai.summarize(full, data, SUMMARY_SCHEMA)).summary.strip()
                except ValidationError:
                    continue
                if acceptable(text, data):
                    return text
            log.warning("summary rejected: too long or a number that is not in the report")
    except (AIUnavailable, TimeoutError) as e:
        log.warning("summary unavailable: %s", e or type(e).__name__)
    return None
