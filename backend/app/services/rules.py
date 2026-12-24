"""Alerts from physician limits (FR-12) and physician instruction rules (FR-13).

The system never calculates or changes a dose (BR-04): instruction messages are written by
the physician and shown to the patient word for word.
"""
from __future__ import annotations

from typing import Iterable, Optional

from ..models import AlertOut, Context, RangeFlag, Rule, RuleCondition, Severity, Thresholds
from .validation import CheckedReading


def extreme_alert(r: CheckedReading) -> Optional[AlertOut]:
    """FR-10: very high/low values and HI/LO are always critical, even before limits are set."""
    if not r.is_extreme:
        return None
    if r.range_flag == RangeFlag.above_range:
        text = "Meter showed HI (above the meter's range)"
    elif r.range_flag == RangeFlag.below_range:
        text = "Meter showed LO (below the meter's range)"
    else:
        text = f"Extreme reading: {r.value_mgdl:g} mg/dL"
    return AlertOut(type="extreme", severity=Severity.critical, message=text)


def limit_alert(r: CheckedReading, t: Optional[Thresholds]) -> Optional[AlertOut]:
    """FR-12: compare a reading with the patient's limits. No limits → no limit alert."""
    if t is None or r.value_mgdl is None:
        return None
    v = r.value_mgdl
    if v < t.critical_low:
        return AlertOut(type="limit", severity=Severity.critical, message=f"{v:g} mg/dL is below the critical-low limit ({t.critical_low:g})")
    if v > t.critical_high:
        return AlertOut(type="limit", severity=Severity.critical, message=f"{v:g} mg/dL is above the critical-high limit ({t.critical_high:g})")
    if v < t.low:
        return AlertOut(type="limit", severity=Severity.warning, message=f"{v:g} mg/dL is below the low limit ({t.low:g})")
    if v > t.high:
        return AlertOut(type="limit", severity=Severity.warning, message=f"{v:g} mg/dL is above the high limit ({t.high:g})")
    if r.context == Context.post_meal and t.post_meal_high is not None and v > t.post_meal_high:
        return AlertOut(type="limit", severity=Severity.watch, message=f"{v:g} mg/dL after a meal is above {t.post_meal_high:g}")
    return None


def reading_alerts(r: CheckedReading, t: Optional[Thresholds]) -> list[AlertOut]:
    out: list[AlertOut] = []
    ex = extreme_alert(r)
    if ex:
        out.append(ex)
    lim = limit_alert(r, t)
    # an extreme value already gives a critical alert; do not repeat it as a limit alert
    if lim and not (ex and lim.severity == Severity.critical):
        out.append(lim)
    return out


def rule_matches(rule: Rule, r: CheckedReading) -> bool:
    if not rule.active:
        return False
    if rule.context is not None and rule.context != r.context:
        return False
    if r.range_flag == RangeFlag.above_range:
        return rule.condition == RuleCondition.above
    if r.range_flag == RangeFlag.below_range:
        return rule.condition == RuleCondition.below
    if rule.condition == RuleCondition.above:
        return r.value_mgdl > rule.value_mgdl
    return r.value_mgdl < rule.value_mgdl


def matching_rules(rules: Iterable[Rule], r: CheckedReading) -> list[Rule]:
    """FR-RULE-001: all matching rules, most recent first."""
    hits = [rule for rule in rules if rule_matches(rule, r)]
    return sorted(hits, key=lambda x: x.set_at, reverse=True)
