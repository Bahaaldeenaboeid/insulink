"""Turns AI answers into a draft the patient can check (FR-06, FR-09).

The AI only copies what was said or shown. Everything else is done here by plain code: checking the
answer, times, HI/LO, and looking up carbohydrates in the food table. Nothing here saves an entry.
"""
from __future__ import annotations

from datetime import datetime, timedelta
from typing import Optional, TypeVar
from zoneinfo import ZoneInfo

from pydantic import BaseModel, ConfigDict, Field, ValidationError, field_validator

from ..models import (Context, DraftIssue, EntryDraft, ExerciseDraft, InsulinDraft, MealDraft, MealName, MeterFlag, MeterPhotoOut,
                      NoteIn, RangeFlag, ReadingDraft, ReadingIn, Unit)
from ..repo import Food
from .ai_client import AIServices
from .prompts import METER_PROMPT, METER_SCHEMA, VOICE_PROMPT, VOICE_SCHEMA
from .validation import EXTREME_LOW, MAX_FUTURE, MAX_PAST, EntryError, check_reading, infer_context


class ExtractionFailed(Exception):
    """The AI answer did not match the schema, twice (FR-AIX-002)."""


class _AI(BaseModel):
    model_config = ConfigDict(allow_inf_nan=False)


def _local_time(v: Optional[str]) -> Optional[str]:
    if v is not None:
        datetime.fromisoformat(v)  # ValueError → schema failure → one retry
    return v


class VReading(_AI):
    value: Optional[float]
    unit: Optional[Unit]
    meter_flag: Optional[MeterFlag]
    context: Optional[Context]
    meal_name: Optional[MealName] = None
    measured_at: Optional[str]
    _t = field_validator("measured_at")(_local_time)


class VMeal(_AI):
    description: str = Field(min_length=1)
    portion: Optional[str]
    portions: Optional[float]
    food_ref: Optional[int]
    carbs_g_said: Optional[float]
    eaten_at: Optional[str]
    _t = field_validator("eaten_at")(_local_time)


class VExercise(_AI):
    type: str = Field(min_length=1)
    duration_min: Optional[int]
    intensity: Optional[str] = Field(pattern="^(low|moderate|high)$")
    started_at: Optional[str]
    _t = field_validator("started_at")(_local_time)


class VInsulin(_AI):
    kind: Optional[str] = Field(pattern="^(rapid|basal)$")
    units: Optional[float]
    taken_at: Optional[str]
    _t = field_validator("taken_at")(_local_time)


class VNote(_AI):
    text: str = Field(min_length=1)
    is_medical: bool


class VoiceAnswer(_AI):
    reading: VReading
    meals: list[VMeal]
    exercise: Optional[VExercise] = None
    insulin: list[VInsulin] = Field(default_factory=list)
    notes: Optional[VNote] = None


T = TypeVar("T", bound=BaseModel)


async def ask(ai: AIServices, answer: type[T], prompt: str, text: str, schema: dict, jpeg: Optional[bytes] = None) -> T:
    """Ask for JSON and check it. A wrong answer is retried once, then reported (FR-AIX-002)."""
    for _ in range(2):
        raw = await ai.extract_json(prompt, text, schema, jpeg)
        try:
            return answer.model_validate_json(raw)
        except ValidationError:
            continue
    raise ExtractionFailed


def spoken_language(transcript: str) -> str:
    return "ar" if any("\u0600" <= c <= "\u06ff" for c in transcript) else "en"


def reading_issues(r: ReadingDraft, unit_known: bool, has_meal: bool, now: datetime, tz: ZoneInfo) -> list[DraftIssue]:
    """Run the FR-10 checks on a draft and list what the patient must look at."""
    if r.value is None and r.meter_flag is None:
        return [DraftIssue(field="reading.value", code="missing_value", message="Please enter the glucose value.")]
    issues = []
    if not unit_known and r.value is not None and r.value < EXTREME_LOW:
        issues.append(DraftIssue(field="reading.unit", code="check_unit", message="Is this value in mg/dL or mmol/L?"))
    try:
        check_reading(ReadingIn(value=r.value, meter_flag=r.meter_flag, unit=r.unit, context=r.context, measured_at=r.measured_at),
                      now=now, local_tz=tz)
    except EntryError as e:
        field = "reading.measured_at" if e.code.startswith("time_") else "reading.value"
        issues.append(DraftIssue(field=field, code=e.code, message=e.message))
    return issues


def range_flag(flag: Optional[MeterFlag]) -> RangeFlag:
    return {None: RangeFlag.none, MeterFlag.HI: RangeFlag.above_range, MeterFlag.LO: RangeFlag.below_range}[flag]


def voice_draft(a: VoiceAnswer, foods: list[Food], now: datetime, tz: ZoneInfo) -> tuple[EntryDraft, list[DraftIssue]]:
    issues: list[DraftIssue] = []

    def when(v: Optional[str]) -> Optional[datetime]:
        if v is None:
            return None
        d = datetime.fromisoformat(v)
        return d if d.tzinfo else d.replace(tzinfo=tz)

    def within(v, low, high, field: str, what: str):
        """Keep a number only if it can be saved; otherwise leave the field empty for the patient."""
        if v is None:
            return None
        if low <= v <= high:
            return v
        issues.append(DraftIssue(field=field, code="out_of_range", message=f"{what} {v:g} is not possible. Please enter it again."))
        return None

    meals = []
    for i, m in enumerate(a.meals):
        food = foods[m.food_ref - 1] if m.food_ref is not None and 1 <= m.food_ref <= len(foods) else None
        carbs, basis = m.carbs_g_said, "patient"
        # The table gives the carbohydrates; the AI never estimates them (FR-07)
        if carbs is None and food:
            carbs, basis = round(food.carbs_g * (1 if m.portions is None else m.portions), 1), "table"
        carbs = within(carbs, 0, 400, f"meals.{i}.carbs_g", "Carbohydrates")
        if carbs is None:
            basis = None
            issues.append(DraftIssue(field=f"meals.{i}.carbs_g", code="missing_carbs",
                                     message="Please enter the carbohydrates if you know them."))
        meals.append(MealDraft(description=m.description[:200], portion=m.portion[:100] if m.portion else (food.portion if food else None),
                               carbs_g=carbs, carbs_basis=basis, food_item_id=food.id if basis == "table" else None,
                               eaten_at=when(m.eaten_at)))

    exercise = None
    if a.exercise:
        x = a.exercise
        minutes = within(x.duration_min, 1, 600, "exercise.duration_min", "Duration")
        if minutes is None:
            issues.append(DraftIssue(field="exercise.duration_min", code="missing_duration", message="How many minutes did you exercise?"))
        exercise = ExerciseDraft(type=x.type[:100], duration_min=minutes, intensity=x.intensity, started_at=when(x.started_at))

    insulin = []
    for i, d in enumerate(a.insulin):
        units = within(d.units, 0.5, 100, f"insulin.{i}.units", "Insulin")
        if units is None:
            issues.append(DraftIssue(field=f"insulin.{i}.units", code="missing_units", message="Please enter the insulin units you took."))
        if d.kind is None:
            issues.append(DraftIssue(field=f"insulin.{i}.kind", code="missing_kind", message="Was it rapid or long-acting insulin?"))
        insulin.append(InsulinDraft(kind=d.kind, units=units, taken_at=when(d.taken_at)))

    r = a.reading
    said = when(r.measured_at)
    measured = said or now.astimezone(tz)
    reading = ReadingDraft(value=None if r.meter_flag else r.value, unit=r.unit or Unit.mgdl, meter_flag=r.meter_flag,
                           range_flag=range_flag(r.meter_flag), measured_at=measured, time_found=said is not None,
                           context=r.context or infer_context(measured.astimezone(tz), bool(meals)), meal_name=r.meal_name)
    issues = reading_issues(reading, r.unit is not None, bool(meals), now, tz) + issues
    notes = NoteIn(text=a.notes.text[:2000], is_medical=a.notes.is_medical) if a.notes else None
    return EntryDraft(reading=reading, meals=meals, exercise=exercise, insulin=insulin, notes=notes), issues


async def extract_voice(ai: AIServices, transcript: str, foods: list[Food], now: datetime, tz: ZoneInfo,
                        prompt: str = "") -> tuple[EntryDraft, list[DraftIssue]]:
    rows = "\n".join(f"{i} | {f.name_ar} | {f.name_en} | {f.portion}" for i, f in enumerate(foods, 1)) or "(empty)"
    full = (prompt or VOICE_PROMPT).replace("{now}", now.astimezone(tz).strftime("%A %Y-%m-%dT%H:%M")).replace("{foods}", rows)
    return voice_draft(await ask(ai, VoiceAnswer, full, transcript, VOICE_SCHEMA), foods, now, tz)


# ---------------------------------------------------------------------------
# Meter photo (FR-06)
# ---------------------------------------------------------------------------
class MValue(_AI):
    found: bool
    value: Optional[float] = None


class MUnit(_AI):
    found: bool
    value: Optional[Unit] = None


class MFlag(_AI):
    found: bool
    value: Optional[MeterFlag] = None


class MDate(_AI):
    found: bool
    year: Optional[int] = None
    month: Optional[int] = None
    day: Optional[int] = None


class MTime(_AI):
    found: bool
    hour: Optional[int] = None
    minute: Optional[int] = None


class MeterAnswer(_AI):
    value: MValue
    unit: MUnit
    date: MDate
    time: MTime
    range_flag: MFlag


class NoValueFound(Exception):
    """The photo is unclear (UC-04 3c)."""


def meter_time(a: MeterAnswer, taken_at: datetime, tz: ZoneInfo) -> Optional[datetime]:
    """The date and time shown on the meter; None if the meter shows no time or an impossible one.

    Many meters show no year, and some show only the time. The newest date that is not after the photo is used.
    """
    if not a.time.found or a.time.hour is None or a.time.minute is None:
        return None
    photo = taken_at.astimezone(tz)
    d = a.date if a.date.found and a.date.month is not None and a.date.day is not None else None
    try:
        if d is None:
            t = photo.replace(hour=a.time.hour, minute=a.time.minute, second=0, microsecond=0)
            return t if t <= photo + MAX_FUTURE else t - timedelta(days=1)
        t = datetime(d.year or photo.year, d.month, d.day, a.time.hour, a.time.minute, tzinfo=tz)
        if d.year is None and t > photo + MAX_FUTURE:
            t = t.replace(year=t.year - 1)
        return t
    except ValueError:  # e.g. month 13
        return None


def meter_result(a: MeterAnswer, taken_at: datetime, now: datetime, tz: ZoneInfo) -> MeterPhotoOut:
    flag = a.range_flag.value if a.range_flag.found else None
    value = a.value.value if a.value.found else None
    if (flag is None) == (value is None):  # nothing readable, or two answers that contradict each other
        raise NoValueFound
    unit = a.unit.value if a.unit.found else None

    issues = []
    shown = meter_time(a, taken_at, tz)
    if shown and not (now - MAX_PAST <= shown <= now + MAX_FUTURE):  # the meter's own clock is often wrong
        issues.append(DraftIssue(field="reading.measured_at", code="meter_clock",
                                 message="The date on the meter does not look right, so the time of the photo is used. Please check it."))
        shown = None
    measured = shown or taken_at.astimezone(tz)
    context = infer_context(measured, has_meal=False)
    draft = ReadingDraft(value=value, unit=unit or Unit.mgdl, meter_flag=flag, range_flag=range_flag(flag), context=context,
                         measured_at=measured, time_found=shown is not None)
    issues += reading_issues(draft, unit is not None, False, now, tz)
    return MeterPhotoOut(value=value, unit=draft.unit, meter_flag=flag, range_flag=draft.range_flag, measured_at=measured,
                         time_source="meter" if shown else "photo", context=context, issues=issues)


async def extract_meter(ai: AIServices, jpeg: bytes, taken_at: datetime, now: datetime, tz: ZoneInfo, prompt: str = "") -> MeterPhotoOut:
    answer = await ask(ai, MeterAnswer, prompt or METER_PROMPT, "Read this glucose meter.", METER_SCHEMA, jpeg)
    return meter_result(answer, taken_at, now, tz)
