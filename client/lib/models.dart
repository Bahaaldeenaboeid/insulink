/// Data sent to and received from the backend (SRS Appendix E).
library;

const contexts = ['fasting', 'pre_meal', 'post_meal', 'bedtime', 'night', 'other'];

/// Same suggestion as the backend (FR-05): the patient can always change it.
String suggestContext(DateTime local, {bool hasMeal = false}) {
  if (hasMeal) return 'post_meal';
  if (local.hour < 5) return 'night';
  if (local.hour < 9) return 'fasting';
  if (local.hour >= 22) return 'bedtime';
  return 'other';
}

/// Reads a number typed with Western or Arabic digits, and with "." "," or "٫" as the decimal mark.
double? parseNumber(String text) {
  final out = StringBuffer();
  for (final c in text.trim().runes) {
    if (c >= 0x660 && c <= 0x669) {
      out.write(c - 0x660);
    } else if (c >= 0x6F0 && c <= 0x6F9) {
      out.write(c - 0x6F0);
    } else if (c == 0x66B || c == 0x2C) {
      out.write('.');
    } else {
      out.writeCharCode(c);
    }
  }
  final s = out.toString();
  return RegExp(r'^\d+(\.\d+)?$').hasMatch(s) ? double.parse(s) : null;
}

String plain(num n) => n == n.roundToDouble() ? n.toInt().toString() : n.toString();
String isoUtc(DateTime t) => t.toUtc().toIso8601String();
String isoDay(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime? _time(dynamic v) => v == null ? null : DateTime.parse(v as String).toLocal();
double? _num(dynamic v) => (v as num?)?.toDouble();

class Meal {
  Meal({required this.description, this.portion, this.carbs, this.at});
  final String description;
  final String? portion;
  final double? carbs;
  final DateTime? at;

  factory Meal.fromJson(Map<String, dynamic> j) =>
      Meal(description: j['description'], portion: j['portion'], carbs: _num(j['carbs_g']), at: _time(j['eaten_at']));
  Map<String, dynamic> toJson() => {
        'description': description,
        'portion': ?portion,
        'carbs_g': ?carbs,
        if (at != null) 'eaten_at': isoUtc(at!),
      };
}

class Exercise {
  Exercise({required this.type, required this.minutes, this.intensity, this.at});
  final String type;
  final int minutes;
  final String? intensity;
  final DateTime? at;

  factory Exercise.fromJson(Map<String, dynamic> j) => Exercise(
      type: j['type'], minutes: j['duration_min'], intensity: j['intensity'], at: _time(j['started_at']));
  Map<String, dynamic> toJson() => {
        'type': type,
        'duration_min': minutes,
        'intensity': ?intensity,
        if (at != null) 'started_at': isoUtc(at!),
      };
}

class Insulin {
  Insulin({required this.kind, required this.units, this.at});
  final String kind;
  final double units;
  final DateTime? at;

  factory Insulin.fromJson(Map<String, dynamic> j) =>
      Insulin(kind: j['kind'], units: _num(j['units'])!, at: _time(j['taken_at']));
  Map<String, dynamic> toJson() => {'kind': kind, 'units': units, if (at != null) 'taken_at': isoUtc(at!)};
}

class Instruction {
  Instruction.fromJson(Map<String, dynamic> j)
      : message = j['message'],
        physician = j['physician_name'],
        setAt = _time(j['set_at'])!;
  final String message;
  final String physician;
  final DateTime setAt;
}

enum GlucoseStatus { veryLow, low, high, veryHigh, postMeal }

class Reading {
  Reading.fromJson(Map<String, dynamic> j)
      : valueMgdl = _num(j['value_mgdl']),
        flag = j['range_flag'],
        unit = j['original_unit'],
        context = j['context'],
        source = j['source'],
        at = _time(j['measured_at'])!,
        alerts = (j['alerts'] as List).cast<Map<String, dynamic>>(),
        instructions = [for (final i in j['instructions'] ?? []) Instruction.fromJson(i)],
        meals = [for (final m in j['meals'] ?? []) Meal.fromJson(m)],
        exercise = j['exercise'] == null ? null : Exercise.fromJson(j['exercise']),
        insulin = [for (final i in j['insulin'] ?? []) Insulin.fromJson(i)],
        note = j['notes']?['text'];

  final double? valueMgdl;
  final String flag, unit, context, source;
  final DateTime at;
  final List<Map<String, dynamic>> alerts;
  final List<Instruction> instructions;
  final List<Meal> meals;
  final Exercise? exercise;
  final List<Insulin> insulin;
  final String? note;

  bool get isCritical => alerts.any((a) => a['severity'] == 'critical');

  /// In the unit the patient used; "HI" / "LO" when the meter gave no number.
  String get display {
    if (flag == 'above_range') return 'HI';
    if (flag == 'below_range') return 'LO';
    return unit == 'mmol/L' ? (valueMgdl! / 18).toStringAsFixed(1) : plain(valueMgdl!);
  }

  /// Only what the server flagged. Null does not mean "normal": the physician may not have set limits (FR-12).
  GlucoseStatus? get status {
    if (alerts.isEmpty) return null;
    if (flag == 'above_range') return GlucoseStatus.veryHigh;
    if (flag == 'below_range') return GlucoseStatus.veryLow;
    if (!isCritical && alerts.every((a) => a['severity'] == 'watch')) return GlucoseStatus.postMeal;
    // extreme readings are < 40 or > 600; limit alerts say on which side of the limit the value is
    final low = alerts.any((a) => a['type'] == 'extreme' ? valueMgdl! < 40 : (a['message'] as String).contains(' below '));
    if (isCritical) return low ? GlucoseStatus.veryLow : GlucoseStatus.veryHigh;
    return low ? GlucoseStatus.low : GlucoseStatus.high;
  }
}

/// Care plan, both as a preview before joining and as the active plan.
class CarePlan {
  CarePlan.fromJson(Map<String, dynamic> j, {String? physicianName})
      : physician = physicianName ?? j['physician_name'] ?? '',
        end = j['care_end'] == null ? null : DateTime.parse(j['care_end']),
        mode = j['delivery']['mode'],
        time = (j['delivery']['time'] as String?)?.substring(0, 5),
        weekdays = [for (final d in j['delivery']['weekdays'] ?? []) d as int],
        criticalNow = j['critical_bypass'],
        amount = _num(j['price']?['amount']),
        currency = j['price']?['currency'],
        period = j['price']?['period'],
        priceAccepted = j['price_accepted'] ?? true;

  final String physician, mode;
  final DateTime? end;
  final String? time, currency, period;
  final List<int> weekdays;
  final bool criticalNow, priceAccepted;
  final double? amount;
}
