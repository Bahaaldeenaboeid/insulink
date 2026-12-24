"""Unit tests for the clinical rules in code (SRS Section 7: TC-03, TC-04, TC-09, TC-10, TC-11)."""
from datetime import date, datetime, time, timedelta, timezone
from uuid import uuid4
from zoneinfo import ZoneInfo

import pytest

from app.models import (Context, DeliveryIn, MeterFlag, RangeFlag, ReadingIn, ReadingOut, Rule, RuleCondition,
                        Severity, Source, Thresholds, Unit)
from app.services import delivery, rules, timeline
from app.services.validation import EntryError, check_reading

NOW = datetime(2026, 12, 24, 12, 0, tzinfo=timezone.utc)
TZ = ZoneInfo("Asia/Hebron")


def entry(**kw):
    base = dict(value=120, measured_at=NOW - timedelta(minutes=1), context=Context.fasting)
    base.update(kw)
    return ReadingIn(**base)


# ---------- FR-10 checks (TC-03)
def test_mmol_converted():
    assert check_reading(entry(value=7.0, unit=Unit.mmol), now=NOW).value_mgdl == 126


def test_650_needs_confirmation_then_is_extreme():
    with pytest.raises(EntryError) as e:
        check_reading(entry(value=650), now=NOW)
    assert e.value.code == "confirm_extreme"
    r = check_reading(entry(value=650, confirmed_extreme=True), now=NOW)
    assert r.value_mgdl == 650 and r.is_extreme


def test_low_35_needs_confirmation():
    with pytest.raises(EntryError):
        check_reading(entry(value=35), now=NOW)


def test_2000_is_typing_error():
    with pytest.raises(EntryError) as e:
        check_reading(entry(value=2000, confirmed_extreme=True), now=NOW)
    assert e.value.code == "typing_error"


def test_hi_from_meter():
    r = check_reading(entry(value=None, meter_flag=MeterFlag.HI, source=Source.photo), now=NOW)
    assert r.range_flag == RangeFlag.above_range and r.value_mgdl is None and r.is_extreme


def test_future_time_rejected():
    with pytest.raises(EntryError):
        check_reading(entry(measured_at=NOW + timedelta(hours=1)), now=NOW)


def test_context_inferred():
    night = datetime(2026, 12, 24, 1, 0, tzinfo=TZ)
    r = check_reading(entry(context=None, measured_at=night), now=NOW, local_tz=TZ)
    assert r.context == Context.night


# ---------- FR-12 limits (TC-04)
LIMITS = Thresholds(critical_low=54, low=70, high=180, critical_high=250, post_meal_high=200)


def checked(v, ctx=Context.other, confirmed=False):
    return check_reading(entry(value=v, context=ctx, confirmed_extreme=confirmed), now=NOW)


def test_limits():
    assert rules.limit_alert(checked(50), LIMITS).severity == Severity.critical
    assert rules.limit_alert(checked(65), LIMITS).severity == Severity.warning
    assert rules.limit_alert(checked(190), LIMITS).severity == Severity.warning
    assert rules.limit_alert(checked(260), LIMITS).severity == Severity.critical
    assert rules.limit_alert(checked(120), LIMITS) is None
    assert rules.limit_alert(checked(170, Context.post_meal), Thresholds(critical_low=54, low=70, high=180, critical_high=250, post_meal_high=160)).severity == Severity.watch


def test_no_limits_no_limit_alert_but_extreme_still_critical():
    assert rules.reading_alerts(checked(120), None) == []
    alerts = rules.reading_alerts(checked(650, confirmed=True), None)
    assert [a.type for a in alerts] == ["extreme"] and alerts[0].severity == Severity.critical


# ---------- FR-13 instruction rules (TC-11)
def rule(cond, value, ctx=None, active=True, minutes_ago=0):
    return Rule(id=uuid4(), patient_id=uuid4(), physician_id=uuid4(), condition=cond, value_mgdl=value, context=ctx,
                message=f"msg {cond} {value}", active=active, set_at=NOW - timedelta(minutes=minutes_ago))


def test_rule_above_250():
    r250 = rule(RuleCondition.above, 250)
    assert rules.matching_rules([r250], checked(260, confirmed=True)) == [r250]
    assert rules.matching_rules([r250], checked(240)) == []


def test_rule_context_and_inactive():
    after_meal = rule(RuleCondition.above, 200, Context.post_meal)
    off = rule(RuleCondition.above, 100, active=False)
    assert rules.matching_rules([after_meal, off], checked(220)) == []
    assert rules.matching_rules([after_meal, off], checked(220, Context.post_meal)) == [after_meal]


def test_rule_hi_lo_and_order():
    old, new = rule(RuleCondition.above, 250, minutes_ago=60), rule(RuleCondition.above, 300)
    hi = check_reading(entry(value=None, meter_flag=MeterFlag.HI), now=NOW)
    assert rules.matching_rules([old, new], hi) == [new, old]  # most recent first
    lo = check_reading(entry(value=None, meter_flag=MeterFlag.LO), now=NOW)
    assert rules.matching_rules([old], lo) == []


# ---------- FR-03 delivery schedule (TC-09)
def test_daily_delivery_at_20():
    plan = DeliveryIn(mode="daily", time=time(20, 0))
    day = date(2026, 12, 24)
    at = lambda h, m=0: datetime.combine(day, time(h, m), tzinfo=TZ)
    morning = at(9)
    assert not delivery.visible_to_physician(morning, False, plan, True, now=at(18))   # before 20:00
    assert delivery.visible_to_physician(morning, True, plan, True, now=at(18))        # critical: now
    assert not delivery.visible_to_physician(morning, True, plan, False, now=at(18))   # bypass switched off
    assert delivery.visible_to_physician(morning, False, plan, True, now=at(20, 1))    # after 20:00
    assert delivery.next_delivery_time(plan, at(18), TZ) == at(20)


def test_weekly_and_realtime():
    sunday = 6
    plan = DeliveryIn(mode="weekly", time=time(9, 0), weekdays=[sunday])
    thu = datetime(2026, 12, 24, 12, 0, tzinfo=TZ)        # Thursday
    nxt = delivery.next_delivery_time(plan, thu, TZ)
    assert nxt.weekday() == sunday and nxt.hour == 9
    assert delivery.visible_to_physician(thu, False, DeliveryIn(), True, now=thu)


# ---------- FR-11 timeline (TC-10)
def test_timeline_by_hour():
    day = date(2026, 12, 24)
    def ro(h):
        t = datetime.combine(day, time(h, 30), tzinfo=TZ)
        return ReadingOut(id=uuid4(), value_mgdl=100, range_flag="none", original_unit="mg/dL", context="other",
                          source="text", measured_at=t, created_at=t)
    hours = timeline.day_by_hour([ro(7), ro(13), ro(13), ro(22)], day, TZ)
    assert len(hours) == 24
    assert [len(h["entries"]) for h in hours if h["entries"]] == [1, 2, 1]
    assert hours[13]["hour"] == 13 and len(hours[13]["entries"]) == 2
