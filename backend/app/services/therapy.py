"""Suggestions for a new ICR or ISF (FR-19). Fixed rules only, no AI, and never an insulin dose (BR-04).

Every number comes from app/therapy_rules.json, filled in and signed by the partner physicians. While anything there is
missing or wrong, there are no suggestions at all. docs/icr-isf-rules.md explains the method in plain words.

A suggestion changes nothing: the physician approves, edits or rejects it (FR-20), and the patient never sees it (NFR-08).
"""
from __future__ import annotations

import json
import logging
from datetime import date, datetime, timedelta
from pathlib import Path
from typing import Optional

from pydantic import BaseModel, ConfigDict, Field, ValidationError, model_validator

from ..models import Case, Context, Evidence, RangeFlag, ReadingOut, ReportEvent, SuggestionDraft, Therapy, Thresholds
from .report import ILL_OR_STRESSED, WINDOWS, events_of

log = logging.getLogger("insulink.therapy")

RULES_FILE = Path(__file__).parent.parent / "therapy_rules.json"
LOOK_BACK = timedelta(hours=24)  # to find what happened before the first case
BEFORE_DOSE = timedelta(minutes=30)  # a correction counts only if a reading was taken at most this long before it


class ParamRules(BaseModel):
    model_config = ConfigDict(extra="forbid")
    min_value: float = Field(ge=0.1, le=999)
    max_value: float = Field(ge=0.1, le=999)
    days: int = Field(ge=1, le=60)
    min_cases: int = Field(ge=2)
    check_from_hours: float = Field(gt=0, le=12)
    check_to_hours: float = Field(gt=0, le=12)
    margin_percent: float = Field(ge=0, lt=100)
    share_percent: float = Field(gt=50, le=100)
    max_lows: int = Field(ge=0)
    step_percent: float = Field(gt=0, lt=100)

    @model_validator(mode="after")
    def ordered(self) -> "ParamRules":
        if self.min_value >= self.max_value or self.check_from_hours >= self.check_to_hours:
            raise ValueError("the lower value must be smaller than the upper value")
        return self


class Rules(BaseModel):
    model_config = ConfigDict(extra="forbid")
    approved_by: str = Field(min_length=3)
    approved_on: date
    icr: ParamRules
    isf: ParamRules


def load_rules(path: Path = RULES_FILE) -> Optional[Rules]:
    """None = suggestions are switched off, which is also what happens when the file is incomplete or wrong."""
    try:
        raw = json.loads(path.read_text(encoding="utf-8"))
        if raw.get("approved_by") is None:
            return None
        return Rules.model_validate(raw)
    except (OSError, ValueError, AttributeError) as e:  # ValidationError is a ValueError
        log.error("therapy rules ignored, suggestions are off: %s", e.errors() if isinstance(e, ValidationError) else e)
        return None


def _unique(events: list[ReportEvent]) -> list[ReportEvent]:
    """The same meal or dose may be recorded with two readings."""
    return list({(e.kind, e.at, e.text, e.amount): e for e in events}.values())


def _between(events: list[ReportEvent], kind: str, start: datetime, end: datetime) -> list[ReportEvent]:
    return [e for e in events if e.kind == kind and start <= e.at <= end]


def _other_reason(events: list[ReportEvent], at: datetime) -> bool:
    """Exercise, illness or stress before the reading: it says little about ICR or ISF."""
    return bool(_between(events, "exercise", at - WINDOWS["exercise"], at)
                or any(ILL_OR_STRESSED.search(e.text) for e in _between(events, "note", at - WINDOWS["note"], at)))


def _low(r: ReadingOut, limits: Thresholds) -> bool:
    return r.range_flag == RangeFlag.below_range or (r.value_mgdl is not None and r.value_mgdl < limits.low)


def _case(r: ReadingOut, result: str, carbs: Optional[float], units: float, before: Optional[float] = None) -> Case:
    return Case(reading_id=r.id, measured_at=r.measured_at, value_mgdl=r.value_mgdl, range_flag=r.range_flag, result=result,
                carbs_g=carbs, units=units, before_mgdl=before)


def icr_cases(readings: list[ReadingOut], events: list[ReportEvent], start: datetime, icr: float, limits: Thresholds, p: ParamRules) -> list[Case]:
    """Readings after a meal whose rapid insulin matched the carbohydrates and the current ICR."""
    out, meals_used = [], set()
    window = max(timedelta(hours=p.check_to_hours), WINDOWS["meal"])
    for r in readings:
        meals = _between(events, "meal", r.measured_at - window, r.measured_at)
        doses = [e for e in _between(events, "insulin", r.measured_at - window, r.measured_at)
                 if e.text == "rapid" and e.at < r.measured_at]  # an extra dose taken at this check did not act yet
        if r.measured_at < start or r.context != Context.post_meal or not meals or not doses or any(m.amount is None for m in meals):
            continue
        first, last = min(m.at for m in meals), max(m.at for m in meals)
        carbs, units = sum(m.amount for m in meals), sum(d.amount for d in doses)
        if (first < start or last in meals_used or carbs <= 0 or _other_reason(events, r.measured_at)
                or not timedelta(hours=p.check_from_hours) <= r.measured_at - last or r.measured_at - first > timedelta(hours=p.check_to_hours)
                or abs(units - carbs / icr) > carbs / icr * p.margin_percent / 100):
            continue
        meals_used.add(last)
        high = r.range_flag == RangeFlag.above_range or (r.value_mgdl is not None and r.value_mgdl > (limits.post_meal_high or limits.high))
        out.append(_case(r, "low" if _low(r, limits) else "high" if high else "ok", carbs, units))
    return out


def isf_cases(readings: list[ReadingOut], events: list[ReportEvent], start: datetime, isf: float, limits: Thresholds, p: ParamRules) -> list[Case]:
    """A high reading, one rapid dose without food, and the next reading: did 1 unit lower the glucose as much as the ISF says?"""
    out = []
    doses = [e for e in events if e.kind == "insulin" and e.text == "rapid"]
    for d in sorted(doses, key=lambda e: e.at):
        before = [r for r in readings if d.at - BEFORE_DOSE <= r.measured_at <= d.at and r.measured_at >= start]
        after = [r for r in readings if d.at + timedelta(hours=p.check_from_hours) <= r.measured_at <= d.at + timedelta(hours=p.check_to_hours)]
        if not before or not after or before[-1].value_mgdl is None or before[-1].value_mgdl <= limits.high:
            continue
        b, a = before[-1], after[0]
        if (_between(events, "meal", d.at - WINDOWS["meal"], a.measured_at) or _other_reason(events, a.measured_at)
                or any(x is not d for x in doses if d.at - WINDOWS["insulin"] <= x.at <= a.measured_at)):
            continue
        if a.value_mgdl is None:
            result = "low" if a.range_flag == RangeFlag.below_range else "high"
        else:
            ratio, margin = (b.value_mgdl - a.value_mgdl) / d.amount / isf, p.margin_percent / 100
            result = "high" if ratio < 1 - margin else "low" if ratio > 1 + margin else "ok"
        out.append(_case(a, result, None, d.amount, b.value_mgdl))
    return out


def _propose(parameter: str, current: float, cases: list[Case], lows: int, p: ParamRules, rules: Rules) -> Optional[SuggestionDraft]:
    """high = the insulin did too little, low = too much. Mixed results give no suggestion: that is for the physician."""
    count = {k: sum(c.result == k for c in cases) for k in ("high", "low")}
    if len(cases) < p.min_cases:
        return None
    if count["high"] / len(cases) * 100 >= p.share_percent and not count["low"] and lows <= p.max_lows:
        factor = 1 - p.step_percent / 100  # a smaller ICR or ISF means more insulin
    elif count["low"] / len(cases) * 100 >= p.share_percent and not count["high"]:
        factor = 1 + p.step_percent / 100
    else:
        return None
    value = round(min(max(current * factor, p.min_value), p.max_value), 1)
    if value == current or (value > current) != (factor > 1):  # the range allows no step in this direction
        return None
    return SuggestionDraft(parameter=parameter, current_value=current, proposed_value=value, evidence=Evidence(
        days=p.days, high=count["high"], low=count["low"], cases=cases, lows_in_period=lows,
        rules_by=rules.approved_by, rules_on=rules.approved_on))


def value_since(history: list[Therapy], parameter: str) -> datetime:
    """When the current value started: older readings belong to another value. `history` is newest first."""
    since = history[0].approved_at
    for t in history:
        if getattr(t, parameter) != getattr(history[0], parameter):
            break
        since = t.approved_at
    return since


def suggest(readings: list[ReadingOut], history: list[Therapy], limits: Thresholds, rules: Rules, now: datetime,
            skip: set[str], not_before: dict[str, datetime]) -> list[SuggestionDraft]:
    """`skip` = parameters with a pending suggestion. `not_before` = when the physician last rejected one."""
    readings = sorted(readings, key=lambda r: r.measured_at)
    events, out = _unique(events_of(readings)), []
    for name, cases_of in (("icr", icr_cases), ("isf", isf_cases)):
        p, current = getattr(rules, name), getattr(history[0], name)
        if current is None or name in skip:
            continue
        start = max(now - timedelta(days=p.days), value_since(history, name), *([not_before[name]] if name in not_before else []))
        lows = sum(_low(r, limits) for r in readings if r.measured_at >= now - timedelta(days=p.days))
        if s := _propose(name, current, cases_of(readings, events, start, current, limits, p), lows, p, rules):
            out.append(s)
    return out
