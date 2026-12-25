"""Request and response models (SRS Appendix E and F)."""
from __future__ import annotations

from datetime import date, datetime, time as TimeOfDay
from enum import Enum
from typing import Optional
from uuid import UUID

from pydantic import BaseModel, Field, field_validator, model_validator


class Role(str, Enum):
    patient = "patient"
    physician = "physician"


class Unit(str, Enum):
    mgdl = "mg/dL"
    mmol = "mmol/L"


class Context(str, Enum):
    fasting = "fasting"
    pre_meal = "pre_meal"
    post_meal = "post_meal"
    bedtime = "bedtime"
    night = "night"
    other = "other"


class Source(str, Enum):
    text = "text"
    voice = "voice"
    photo = "photo"


class MeterFlag(str, Enum):
    """What the meter screen showed instead of a number."""
    HI = "HI"
    LO = "LO"


class RangeFlag(str, Enum):
    none = "none"
    above_range = "above_range"
    below_range = "below_range"


class Severity(str, Enum):
    critical = "critical"
    warning = "warning"
    watch = "watch"
    info = "info"


class DeliveryMode(str, Enum):
    realtime = "realtime"
    daily = "daily"
    weekdays = "weekdays"
    weekly = "weekly"


class PricePeriod(str, Enum):
    per_month = "per_month"
    per_week = "per_week"
    per_care_period = "per_care_period"


class RuleCondition(str, Enum):
    above = "above"
    below = "below"


# ---------------------------------------------------------------------------
# Entry of a reading with its linked information (FR-05 – FR-09)
# ---------------------------------------------------------------------------
class MealIn(BaseModel):
    description: str = Field(min_length=1, max_length=200)
    portion: Optional[str] = Field(default=None, max_length=100)
    carbs_g: Optional[float] = Field(default=None, ge=0, le=400)
    food_item_id: Optional[UUID] = None
    eaten_at: Optional[datetime] = None
    source: Optional[Source] = None  # how this part was entered; empty = same as the reading (FR-10 e)


class ExerciseIn(BaseModel):
    type: str = Field(min_length=1, max_length=100)
    duration_min: int = Field(ge=1, le=600)
    intensity: Optional[str] = Field(default=None, pattern="^(low|moderate|high)$")
    started_at: Optional[datetime] = None
    source: Optional[Source] = None  # how this part was entered; empty = same as the reading (FR-10 e)


class InsulinIn(BaseModel):
    kind: str = Field(pattern="^(rapid|basal)$")
    units: float = Field(ge=0.5, le=100)
    taken_at: Optional[datetime] = None
    source: Optional[Source] = None  # how this part was entered; empty = same as the reading (FR-10 e)


class NoteIn(BaseModel):
    text: str = Field(min_length=1, max_length=2000)
    is_medical: bool = False
    source: Optional[Source] = None  # how this part was entered; empty = same as the reading (FR-10 e)


class ReadingIn(BaseModel):
    """A glucose reading – the main entry of each log (FR-05)."""
    value: Optional[float] = None
    meter_flag: Optional[MeterFlag] = None
    unit: Unit = Unit.mgdl
    context: Optional[Context] = None
    measured_at: datetime
    source: Source = Source.text
    confirmed_extreme: bool = False
    confirmed: bool = False  # the patient pressed Confirm; required for voice and photo (BR-03)
    meals: list[MealIn] = Field(default_factory=list)
    exercise: Optional[ExerciseIn] = None
    insulin: list[InsulinIn] = Field(default_factory=list)
    notes: Optional[NoteIn] = None

    @model_validator(mode="after")
    def value_or_flag(self) -> "ReadingIn":
        if (self.value is None) == (self.meter_flag is None):
            raise ValueError("give either a glucose value or a meter flag (HI/LO), not both")
        return self

    def uses_ai(self) -> bool:
        """True when any part of the entry was filled in from a voice note or a photo."""
        parts = [self, *self.meals, *self.insulin, self.exercise, self.notes]
        return any(p is not None and p.source in (Source.voice, Source.photo) for p in parts)


# ---------------------------------------------------------------------------
# Drafts filled in by the AI services (FR-06, FR-09). A draft is only shown to the patient:
# nothing is saved until the patient confirms and the app sends POST /entries/readings.
# ---------------------------------------------------------------------------
class DraftIssue(BaseModel):
    """Something the patient should check before confirming."""
    field: str
    code: str
    message: str


class ReadingDraft(BaseModel):
    value: Optional[float] = None
    unit: Unit = Unit.mgdl
    meter_flag: Optional[MeterFlag] = None
    range_flag: RangeFlag = RangeFlag.none
    context: Optional[Context] = None
    measured_at: datetime
    time_found: bool  # False = nothing was said about the time, so the current time is proposed


class MealDraft(BaseModel):
    description: str
    portion: Optional[str] = None
    carbs_g: Optional[float] = None
    carbs_basis: Optional[str] = None  # "table" = local food table, "patient" = said by the patient
    food_item_id: Optional[UUID] = None
    eaten_at: Optional[datetime] = None


class ExerciseDraft(BaseModel):
    type: str
    duration_min: Optional[int] = None
    intensity: Optional[str] = None
    started_at: Optional[datetime] = None


class InsulinDraft(BaseModel):
    kind: Optional[str] = None
    units: Optional[float] = None
    taken_at: Optional[datetime] = None


class EntryDraft(BaseModel):
    reading: ReadingDraft
    meals: list[MealDraft] = Field(default_factory=list)
    exercise: Optional[ExerciseDraft] = None
    insulin: list[InsulinDraft] = Field(default_factory=list)
    notes: Optional[NoteIn] = None


class VoiceOut(BaseModel):
    transcript: str
    language: str
    draft: EntryDraft
    issues: list[DraftIssue] = Field(default_factory=list)


class MeterPhotoOut(BaseModel):
    value: Optional[float] = None
    unit: Unit
    meter_flag: Optional[MeterFlag] = None
    range_flag: RangeFlag
    measured_at: datetime
    time_source: str  # "meter" = shown on the screen, "photo" = when the photo was taken
    context: Context  # suggestion; the patient can change it
    issues: list[DraftIssue] = Field(default_factory=list)


class AlertOut(BaseModel):
    type: str
    severity: Severity
    message: str
    reviewed: bool = False  # the physician has looked at it (FR-ANA-003)


class InstructionOut(BaseModel):
    """A physician's instruction shown to the patient as a pop-up (FR-13)."""
    rule_id: UUID
    message: str
    physician_name: str
    set_at: datetime


class ReadingOut(BaseModel):
    id: UUID
    value_mgdl: Optional[float]
    range_flag: RangeFlag
    original_unit: Unit
    context: Context
    source: Source
    measured_at: datetime
    created_at: datetime
    alerts: list[AlertOut] = Field(default_factory=list)
    instructions: list[InstructionOut] = Field(default_factory=list)
    # what the patient recorded together with the reading (FR-07, FR-08)
    meals: list[MealIn] = Field(default_factory=list)
    exercise: Optional[ExerciseIn] = None
    insulin: list[InsulinIn] = Field(default_factory=list)
    notes: Optional[NoteIn] = None


# ---------------------------------------------------------------------------
# Limits and instruction rules (FR-12, FR-13)
# ---------------------------------------------------------------------------
class ThresholdsIn(BaseModel):
    critical_low: float = Field(gt=0, le=1500)
    low: float = Field(gt=0, le=1500)
    high: float = Field(gt=0, le=1500)
    critical_high: float = Field(gt=0, le=1500)
    post_meal_high: Optional[float] = Field(default=None, gt=0, le=1500)
    cv_limit: Optional[float] = Field(default=None, gt=0, le=100)

    @model_validator(mode="after")
    def ordered(self) -> "ThresholdsIn":
        if not (self.critical_low < self.low < self.high < self.critical_high):
            raise ValueError("limits must satisfy critical_low < low < high < critical_high")
        return self


class Thresholds(ThresholdsIn):
    version: int = 1


class RuleIn(BaseModel):
    condition: RuleCondition
    value_mgdl: float = Field(ge=1, le=1500)
    context: Optional[Context] = None
    message: str = Field(min_length=1, max_length=300)
    active: bool = True


class RulePatch(BaseModel):
    condition: Optional[RuleCondition] = None
    value_mgdl: Optional[float] = Field(default=None, ge=1, le=1500)
    context: Optional[Context] = None
    message: Optional[str] = Field(default=None, min_length=1, max_length=300)
    active: Optional[bool] = None


class Rule(RuleIn):
    id: UUID
    patient_id: UUID
    physician_id: UUID
    version: int = 1
    set_at: datetime


# ---------------------------------------------------------------------------
# Care plan (FR-02 – FR-04)
# ---------------------------------------------------------------------------
class DeliveryIn(BaseModel):
    mode: DeliveryMode = DeliveryMode.realtime
    time: Optional[TimeOfDay] = None
    weekdays: Optional[list[int]] = None  # 0 = Monday … 6 = Sunday

    @model_validator(mode="after")
    def complete(self) -> "DeliveryIn":
        if self.mode != DeliveryMode.realtime and self.time is None:
            raise ValueError("a delivery time is required unless delivery is real-time")
        if self.mode in (DeliveryMode.weekdays, DeliveryMode.weekly):
            if not self.weekdays or any(d < 0 or d > 6 for d in self.weekdays):
                raise ValueError("choose at least one weekday (0 = Monday … 6 = Sunday)")
            if self.mode == DeliveryMode.weekly and len(self.weekdays) != 1:
                raise ValueError("weekly delivery needs exactly one weekday")
        return self


class PriceIn(BaseModel):
    amount: float = Field(ge=0)
    currency: str = Field(pattern="^(ILS|JOD|USD)$")
    period: PricePeriod


class CarePlanIn(BaseModel):
    patient_name: str = Field(min_length=1, max_length=120)
    care_end: Optional[date] = None
    delivery: DeliveryIn = Field(default_factory=DeliveryIn)
    critical_bypass: bool = True
    price: Optional[PriceIn] = None


class CarePlanPatch(BaseModel):
    care_end: Optional[date] = None
    delivery: Optional[DeliveryIn] = None
    critical_bypass: Optional[bool] = None
    price: Optional[PriceIn] = None
    end_now: bool = False


class CarePlanOut(BaseModel):
    link_id: UUID
    status: str
    patient_id: Optional[UUID]
    patient_name: str
    physician_id: UUID
    care_start: date
    care_end: Optional[date]
    delivery: DeliveryIn
    critical_bypass: bool
    price: Optional[PriceIn]
    price_accepted: bool
    code: Optional[str] = None
    code_expires_at: Optional[datetime] = None


class CodeIn(BaseModel):
    code: str = Field(min_length=8, max_length=8)

    @field_validator("code")
    @classmethod
    def upper(cls, v: str) -> str:
        return v.strip().upper()


class JoinIn(CodeIn):
    accept_plan_and_price: bool
    consent_text_version: str = Field(min_length=1, max_length=20)


class PlanPreviewOut(BaseModel):
    """What the patient sees before accepting a care plan (FR-03)."""
    physician_name: str
    care_end: Optional[date]
    delivery: DeliveryIn
    critical_bypass: bool
    price: Optional[PriceIn]


class ProfileIn(BaseModel):
    """Created once, right after sign-up (FR-01, FR-24)."""
    role: Role
    full_name: str = Field(min_length=1, max_length=120)
    language: str = Field(default="ar", pattern="^(ar|en)$")
    accept_processing: bool
    consent_text_version: str = Field(min_length=1, max_length=20)
    specialty: Optional[str] = Field(default=None, min_length=1, max_length=120)  # physicians only (FR-AUTH-004)
    workplace: Optional[str] = Field(default=None, min_length=1, max_length=200)

    @model_validator(mode="after")
    def physician_details(self) -> "ProfileIn":
        if self.role == Role.physician and not (self.specialty and self.workplace):
            raise ValueError("physicians must give their specialty and workplace")
        return self


class ConsentIn(BaseModel):
    """Consent to the AI services abroad (SRS 8.3). The other consents are given at sign-up and when joining."""
    type: str = Field(pattern="^cross_border$")
    text_version: str = Field(min_length=1, max_length=20)


# ---------------------------------------------------------------------------
# Physician dashboard: patient list (FR-16) and report of abnormal readings (FR-17, FR-18)
# ---------------------------------------------------------------------------
class PatientRow(CarePlanOut):
    attention: Optional[str] = None  # critical | needs_review | stable | limits_not_set; empty = not active
    open_alerts: int = 0
    last_entry_at: Optional[datetime] = None


class ReportIn(BaseModel):
    from_: date = Field(alias="from")
    to: date
    language: str = Field(default="ar", pattern="^(ar|en)$")

    @model_validator(mode="after")
    def period(self) -> "ReportIn":
        if not 0 <= (self.to - self.from_).days < 90:
            raise ValueError("choose a period of 1 to 90 days")
        return self


class ReportEvent(BaseModel):
    """Something the patient recorded before an abnormal reading."""
    kind: str  # meal | insulin | exercise | note
    at: datetime
    source: Source
    text: str  # dish, insulin kind, type of exercise or the note
    portion: Optional[str] = None
    amount: Optional[float] = None  # grams of carbohydrates, units or minutes
    is_medical: bool = False


class ReportRow(BaseModel):
    reading_id: UUID
    measured_at: datetime
    value_mgdl: Optional[float]
    range_flag: RangeFlag
    context: Context
    source: Source
    direction: str  # low | high
    severity: Severity
    reviewed: bool = False
    events: list[ReportEvent] = Field(default_factory=list)
    reasons: list[str] = Field(default_factory=list)  # possible reasons: exercise | meal_without_rapid | illness_or_stress


class ReportStats(BaseModel):
    readings: int
    abnormal: int
    low: int
    high: int


class ReportOut(BaseModel):
    from_: date = Field(serialization_alias="from")
    to: date
    stats: ReportStats
    rows: list[ReportRow]
    summary: Optional[str] = None
    summary_status: str  # ready | unavailable | no_consent | nothing_to_report
