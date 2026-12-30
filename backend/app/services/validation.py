"""Checks run on every entry before it is saved (FR-09, FR-10).

Rules (SRS FR-10):
  (a) 1–1500 mg/dL accepted; anything outside is treated as a typing error.
  (b) above 600 or below 40 mg/dL: the patient must confirm; then it is saved and sent
      to the physician immediately as a critical alert.
  (c) "HI" / "LO" from the meter is saved as above / below the meter range, also critical.
  (d) mmol/L is converted to mg/dL (mg/dL = mmol/L × 18).
  (e) every value keeps how it was entered (text, voice or photo).
"""
from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
from typing import Optional

from ..models import Context, MealName, MeterFlag, RangeFlag, ReadingIn, Unit

MIN_MGDL = 1
MAX_MGDL = 1500
EXTREME_LOW = 40
EXTREME_HIGH = 600
MMOL_TO_MGDL = 18
MAX_FUTURE = timedelta(minutes=5)
MAX_PAST = timedelta(days=30)


class EntryError(ValueError):
    """The entry cannot be saved. `code` tells the app what to show."""

    def __init__(self, code: str, message: str):
        super().__init__(message)
        self.code = code
        self.message = message


@dataclass
class CheckedReading:
    value_mgdl: Optional[float]
    range_flag: RangeFlag
    original_unit: Unit
    context: Context
    is_extreme: bool  # → critical alert (FR-10 b, c)
    meal_name: Optional[MealName] = None


def to_mgdl(value: float, unit: Unit) -> float:
    if unit == Unit.mmol:
        return round(value * MMOL_TO_MGDL)
    return round(value, 1)


def infer_context(measured_at: datetime, has_meal: bool) -> Context:
    """Suggest a context when the patient did not choose one (FR-05). The patient can change it."""
    if has_meal:
        return Context.post_meal
    hour = measured_at.hour
    if 0 <= hour < 5:
        return Context.night
    if 5 <= hour < 9:
        return Context.fasting
    if hour >= 22:
        return Context.bedtime
    return Context.other


def check_reading(entry: ReadingIn, now: Optional[datetime] = None, local_tz=timezone.utc) -> CheckedReading:
    now = now or datetime.now(timezone.utc)
    measured = entry.measured_at if entry.measured_at.tzinfo else entry.measured_at.replace(tzinfo=timezone.utc)

    if measured > now + MAX_FUTURE:
        raise EntryError("time_in_future", "The reading time is in the future. Please check the date and time.")
    if measured < now - MAX_PAST:
        raise EntryError("time_too_old", "Readings older than 30 days cannot be added.")

    context = entry.context or infer_context(measured.astimezone(local_tz), bool(entry.meals))
    meal = entry.meal_name if context in (Context.pre_meal, Context.post_meal) else None

    # (c) HI / LO shown by the meter
    if entry.meter_flag is not None:
        flag = RangeFlag.above_range if entry.meter_flag == MeterFlag.HI else RangeFlag.below_range
        return CheckedReading(None, flag, entry.unit, context, is_extreme=True, meal_name=meal)

    # (d) unit conversion, then (a) plausibility
    value = to_mgdl(entry.value, entry.unit)
    if not (MIN_MGDL <= value <= MAX_MGDL):
        raise EntryError("typing_error", f"{entry.value:g} {entry.unit.value} is not possible. Please re-enter the value.")

    # (b) very high or very low values need the patient's confirmation
    extreme = value > EXTREME_HIGH or value < EXTREME_LOW
    if extreme and not entry.confirmed_extreme:
        raise EntryError("confirm_extreme", f"Are you sure? {value:g} mg/dL")

    return CheckedReading(value, RangeFlag.none, entry.unit, context, is_extreme=extreme, meal_name=meal)
