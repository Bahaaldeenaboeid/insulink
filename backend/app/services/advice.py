"""Lifestyle advice for the physician to approve: food, exercise and daily routine. Never insulin, doses or medicines.

The AI only writes drafts. The prompt sets the limits, and `acceptable` checks them again in code: a draft with any
number, any word about insulin or medicines, or fewer than two low or two high readings behind it is thrown away.
"""
from __future__ import annotations

import asyncio
import json
import logging
import re
import unicodedata
from typing import Literal, Optional
from zoneinfo import ZoneInfo

from pydantic import BaseModel, ValidationError

from ..models import AdviceDraft, AdviceEvidence, ReportRow
from .ai_client import AIServices, AIUnavailable
from .prompts import ADVICE_PROMPT, ADVICE_SCHEMA

log = logging.getLogger("insulink.ai")

MAX_ROWS = 60
MAX_ITEMS = 3
MIN_EVIDENCE = 2  # one abnormal reading is not a pattern
# These readings may have a reason that food and exercise advice cannot change.
NOT_LIFESTYLE = {"meal_without_rapid", "illness_or_stress"}

_FORBIDDEN = re.compile(
    r"insulin|\bdos(e|es|age|ing)\b|\bunits?\b|bolus|basal|inject|\bshots?\b|\bpumps?\b|\bpens?\b|medic|\bdrugs?\b|\bpills?\b|\btablets?\b"
    r"|metformin|\bicr\b|\bisf\b|glucagon|correction"
    # Arabic, after _plain(): every alef form is ا
    r"|انسولين|جرع|وحد(ة|ات|تين)|حقن|ابر(ة|ه)|\bابر\b|دواء|ادوي|علاج|مضخ|\bحبوب\b|ميتفورمين|جلوكاجون|غلوكاغون", re.IGNORECASE)


def _plain(text: str) -> str:
    """Without Arabic vowel marks, stretching or invisible characters, so that they cannot hide a word."""
    text = unicodedata.normalize("NFKC", text)
    text = "".join(c for c in text if unicodedata.category(c) not in ("Mn", "Cf") and c != "ـ")
    return re.sub("[أإآٱ]", "ا", text)


def acceptable(text: str) -> bool:
    plain = _plain(text)
    return 10 <= len(text) <= 300 and not re.search(r"\d", plain) and not _FORBIDDEN.search(plain)


def _pattern(rows: list[ReportRow]) -> bool:
    """Enough readings, and all low or all high."""
    return len(rows) >= MIN_EVIDENCE and len({r.direction for r in rows}) == 1


def usable(rows: list[ReportRow]) -> list[ReportRow]:
    """What the AI may look at. Empty if neither the low nor the high readings can form a pattern."""
    rows = [r for r in rows if not NOT_LIFESTYLE & set(r.reasons)][:MAX_ROWS]
    return rows if any(_pattern([r for r in rows if r.direction == d]) for d in ("low", "high")) else []


def ai_data(rows: list[ReportRow], tz: ZoneInfo) -> str:
    """No name, email, id or free-text note, and no insulin: advice must not depend on it."""
    def event(e) -> dict:
        out = {"what": e.kind, "time": e.at.astimezone(tz).strftime("%Y-%m-%d %H:%M"), "name": e.text}
        if e.amount is not None:
            out["carbs_g" if e.kind == "meal" else "minutes"] = e.amount
        return out

    return json.dumps({"abnormal_readings": [{
        "no": i, "time": r.measured_at.astimezone(tz).strftime("%Y-%m-%d %H:%M"), "type": r.direction, "context": r.context.value,
        **({"meal": r.meal_name.value} if r.meal_name else {}),
        "glucose_mgdl": r.value_mgdl if r.value_mgdl is not None else "meter showed " + ("LO" if r.direction == "low" else "HI"),
        "recorded_before": [event(e) for e in r.events if e.kind in ("meal", "exercise")],
    } for i, r in enumerate(rows, 1)]}, ensure_ascii=False)


class _Item(BaseModel):
    category: Literal["food", "exercise", "routine"]
    text: str
    readings: list[int]


class _Answer(BaseModel):
    advice: list[_Item]


def _check(answer: str, rows: list[ReportRow]) -> tuple[list[AdviceDraft], int]:
    """The drafts that follow the rules, and how many were thrown away."""
    items = _Answer.model_validate_json(answer).advice
    good = []
    for i in items:
        text, numbers = i.text.strip(), sorted(set(i.readings))
        if not acceptable(text) or not numbers or numbers[0] < 1 or numbers[-1] > len(rows):
            continue
        behind = [rows[n - 1] for n in numbers]
        if not _pattern(behind):
            continue
        good.append(AdviceDraft(category=i.category, draft=text, evidence=[
            AdviceEvidence(reading_id=r.reading_id, measured_at=r.measured_at, value_mgdl=r.value_mgdl, range_flag=r.range_flag,
                           direction=r.direction) for r in behind]))
    return good[:MAX_ITEMS], len(items) - len(good)


async def draft(ai: AIServices, rows: list[ReportRow], language: str, tz: ZoneInfo, timeout_s: float,
                prompt: str = "") -> Optional[list[AdviceDraft]]:
    """`rows` come from usable(). [] = the AI found no pattern. None = no usable answer after two tries."""
    data = ai_data(rows, tz)
    full = (prompt or ADVICE_PROMPT).replace("{language}", "Arabic" if language == "ar" else "English")
    try:
        async with asyncio.timeout(timeout_s):
            for _ in range(2):
                try:
                    good, dropped = _check(await ai.summarize(full, data, ADVICE_SCHEMA), rows)
                except ValidationError:
                    continue
                if dropped:
                    log.warning("advice: %d drafts broke a rule and were dropped", dropped)
                if good or not dropped:
                    return good
    except (AIUnavailable, TimeoutError) as e:
        log.warning("advice unavailable: %s", e or type(e).__name__)
    return None
