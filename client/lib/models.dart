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

const mealNames = ['breakfast', 'lunch', 'dinner'];
bool isAboutMeal(String context) => context == 'pre_meal' || context == 'post_meal';

/// The likely meal of a check before or after eating; the patient can change it. After a meal, it was about 2 hours earlier.
String suggestMeal(DateTime local, String context) {
  final hour = local.subtract(Duration(hours: context == 'post_meal' ? 2 : 0)).hour;
  return hour >= 4 && hour < 11 ? 'breakfast' : (hour >= 11 && hour < 17 ? 'lunch' : 'dinner');
}

/// The text key of a check, for example "after breakfast".
String checkKey(String context, String? mealName) => mealName == null ? context : '${context}_$mealName';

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

/// The same word however it is typed: without vowel marks, hamza or the Arabic article. Same as the backend.
String simpleWords(String text) => RegExp(r'[\p{L}\p{N}]+', unicode: true)
    .allMatches(text
        .toLowerCase()
        .replaceAll(RegExp('[\u064B-\u0652\u0640]'), '')
        .replaceAll(RegExp('[أإآ]'), 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي'))
    .map((m) => m[0]!)
    .map((w) => w.startsWith('ال') && w.length > 4 ? w.substring(2) : w)
    .join(' ');

const specialties = ['endocrinology', 'internal', 'pediatric', 'family', 'other'];
const governorates = [
  'jenin', 'tubas', 'tulkarm', 'nablus', 'qalqilya', 'salfit', 'ramallah', 'jericho', 'jerusalem', 'bethlehem', 'hebron',
  'north_gaza', 'gaza', 'deir_al_balah', 'khan_yunis', 'rafah', //
];

/// What patients see about a physician.
class Doctor {
  Doctor.fromJson(Map<String, dynamic> j)
      : id = j['physician_id'],
        name = j['name'],
        specialty = j['specialty'],
        governorate = j['governorate'],
        workplace = j['workplace'],
        about = j['about'];
  final String id, name, specialty, governorate, workplace;
  final String? about;
}

/// The patient's request to a physician: waiting, accepted, declined or expired.
class CareRequest {
  CareRequest.fromJson(Map<String, dynamic> j)
      : status = j['status'],
        physician = j['physician_name'],
        code = j['code'];
  final String status, physician;
  final String? code; // accepted: opens the offered plan
}

/// A patient who asked the physician for care.
class WaitingRequest {
  WaitingRequest.fromJson(Map<String, dynamic> j)
      : id = j['id'],
        name = j['patient_name'],
        message = j['message'],
        at = _time(j['created_at'])!;
  final String id, name;
  final String? message;
  final DateTime at;
}

/// One standard portion from the Palestinian food table (FR-07).
class Food {
  Food({required this.id, required this.nameAr, required this.nameEn, required this.portion, required this.carbs});
  final String id, nameAr, nameEn, portion;
  final double carbs;
  factory Food.fromJson(Map<String, dynamic> j) =>
      Food(id: j['id'], nameAr: j['name_ar'], nameEn: j['name_en'], portion: j['portion'], carbs: _num(j['carbs_g'])!);
}

/// Names that begin with the words come first.
List<Food> searchFoods(List<Food> foods, String text) {
  final q = simpleWords(text), words = q.split(' ');
  final ar = {for (final f in foods) f: simpleWords(f.nameAr)}, en = {for (final f in foods) f: simpleWords(f.nameEn)};
  final found = [for (final f in foods) if (words.every((w) => ar[f]!.contains(w) || en[f]!.contains(w))) f];
  bool first(Food f) => ar[f]!.startsWith(q) || en[f]!.startsWith(q);
  return [...found.where(first), ...found.where((f) => !first(f))];
}

class Meal {
  Meal({required this.description, this.portion, this.carbs, this.foodId, this.at, this.source = 'text'});
  final String description;
  final String? portion;
  final double? carbs;
  final String? foodId; // row of the Palestinian food table the carbohydrates come from
  final String source;
  final DateTime? at;

  factory Meal.fromJson(Map<String, dynamic> j) =>
      Meal(description: j['description'], portion: j['portion'], carbs: _num(j['carbs_g']), at: _time(j['eaten_at']));
  Map<String, dynamic> toJson() => {
        'description': description,
        'portion': ?portion,
        'carbs_g': ?carbs,
        'food_item_id': ?foodId,
        'source': source,
        if (at != null) 'eaten_at': isoUtc(at!),
      };
}

class Exercise {
  Exercise({required this.type, required this.minutes, this.intensity, this.at, this.source = 'text'});
  final String type, source;
  final int? minutes; // null only in a voice draft: the patient must complete it
  final String? intensity;
  final DateTime? at;

  factory Exercise.fromJson(Map<String, dynamic> j) => Exercise(
      type: j['type'], minutes: j['duration_min'], intensity: j['intensity'], at: _time(j['started_at']));
  Map<String, dynamic> toJson() => {
        'type': type,
        'duration_min': minutes,
        'intensity': ?intensity,
        'source': source,
        if (at != null) 'started_at': isoUtc(at!),
      };
}

class Insulin {
  Insulin({required this.kind, required this.units, this.at, this.source = 'text'});
  final String? kind; // kind and units are null only in a voice draft: the patient must complete them
  final double? units;
  final String source;
  final DateTime? at;

  factory Insulin.fromJson(Map<String, dynamic> j) =>
      Insulin(kind: j['kind'], units: _num(j['units']), at: _time(j['taken_at']));
  Map<String, dynamic> toJson() => {'kind': kind, 'units': units, 'source': source, if (at != null) 'taken_at': isoUtc(at!)};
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
      : id = j['id'],
        valueMgdl = _num(j['value_mgdl']),
        flag = j['range_flag'],
        unit = j['original_unit'],
        context = j['context'],
        mealName = j['meal_name'],
        source = j['source'],
        at = _time(j['measured_at'])!,
        alerts = (j['alerts'] as List).cast<Map<String, dynamic>>(),
        instructions = [for (final i in j['instructions'] ?? []) Instruction.fromJson(i)],
        meals = [for (final m in j['meals'] ?? []) Meal.fromJson(m)],
        exercise = j['exercise'] == null ? null : Exercise.fromJson(j['exercise']),
        insulin = [for (final i in j['insulin'] ?? []) Insulin.fromJson(i)],
        note = j['notes']?['text'];

  final double? valueMgdl;
  final String id, flag, unit, context, source;
  final String? mealName;
  String get check => checkKey(context, mealName);
  final DateTime at;
  final List<Map<String, dynamic>> alerts;
  final List<Instruction> instructions;
  final List<Meal> meals;
  final Exercise? exercise;
  final List<Insulin> insulin;
  final String? note;

  bool get needsReview => alerts.any((a) => a['reviewed'] != true);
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

// ---------------- physician dashboard

/// One row of the patient list (FR-16).
class DoctorPatient {
  DoctorPatient.fromJson(Map<String, dynamic> j)
      : linkId = j['link_id'],
        id = j['patient_id'],
        name = j['patient_name'],
        status = j['status'],
        attention = j['attention'],
        openAlerts = j['open_alerts'] ?? 0,
        pending = j['pending_suggestions'] ?? 0,
        lastEntry = _time(j['last_entry_at']),
        code = j['code'],
        plan = CarePlan.fromJson(j);

  final String linkId, name, status;
  final String? id, attention, code;
  final int openAlerts, pending;
  final DateTime? lastEntry;
  final CarePlan plan;

  /// "Expiring soon" in the last 7 days (FR-LINK-003).
  bool get endsSoon =>
      status == 'active' && plan.end != null && plan.end!.isBefore(DateTime.now().add(const Duration(days: 7)));
}

/// Limits in mg/dL, set by the physician (FR-12).
class Limits {
  Limits.fromJson(Map<String, dynamic> j)
      : criticalLow = _num(j['critical_low'])!,
        low = _num(j['low'])!,
        high = _num(j['high'])!,
        criticalHigh = _num(j['critical_high'])!,
        postMeal = _num(j['post_meal_high']);
  final double criticalLow, low, high, criticalHigh;
  final double? postMeal;

  /// -1 below, 0 inside, 1 above. HI and LO count too.
  int side(Reading r) {
    if (r.flag == 'below_range') return -1;
    if (r.flag == 'above_range') return 1;
    return r.valueMgdl! < low ? -1 : (r.valueMgdl! > high ? 1 : 0);
  }
}

/// An instruction the patient sees when a reading matches (FR-13).
class Rule {
  Rule.fromJson(Map<String, dynamic> j)
      : id = j['id'],
        condition = j['condition'],
        value = _num(j['value_mgdl'])!,
        context = j['context'],
        message = j['message'],
        active = j['active'];
  final String id, condition, message;
  final double value;
  final String? context;
  final bool active;
}

class ReportEvent {
  ReportEvent.fromJson(Map<String, dynamic> j)
      : kind = j['kind'],
        at = _time(j['at'])!,
        source = j['source'],
        text = j['text'],
        portion = j['portion'],
        amount = _num(j['amount']);
  final String kind, source, text;
  final DateTime at;
  final String? portion;
  final double? amount;
}

class ReportRow {
  ReportRow.fromJson(Map<String, dynamic> j)
      : at = _time(j['measured_at'])!,
        value = j['range_flag'] == 'above_range' ? 'HI' : (j['range_flag'] == 'below_range' ? 'LO' : plain(j['value_mgdl'])),
        check = checkKey(j['context'], j['meal_name']),
        source = j['source'],
        status = j['severity'] == 'watch'
            ? GlucoseStatus.postMeal
            : switch ((j['direction'], j['severity'])) {
                ('low', 'critical') => GlucoseStatus.veryLow,
                ('low', _) => GlucoseStatus.low,
                (_, 'critical') => GlucoseStatus.veryHigh,
                _ => GlucoseStatus.high,
              },
        events = [for (final e in j['events']) ReportEvent.fromJson(e)],
        reasons = (j['reasons'] as List).cast<String>();
  final DateTime at;
  final String value, check, source;
  final GlucoseStatus status;
  final List<ReportEvent> events;
  final List<String> reasons;
}

/// Abnormal readings with what was recorded before them, and the AI-worded summary (FR-17, FR-18).
class Report {
  Report.fromJson(Map<String, dynamic> j)
      : readings = j['stats']['readings'],
        low = j['stats']['low'],
        high = j['stats']['high'],
        rows = [for (final r in j['rows']) ReportRow.fromJson(r)],
        summary = j['summary'],
        summaryStatus = j['summary_status'];
  final int readings, low, high;
  final List<ReportRow> rows;
  final String? summary;
  final String summaryStatus;
}

/// An abnormal reading behind a draft.
class AdviceEvidence {
  AdviceEvidence.fromJson(Map<String, dynamic> j)
      : at = _time(j['measured_at'])!,
        value = j['range_flag'] == 'above_range' ? 'HI' : (j['range_flag'] == 'below_range' ? 'LO' : plain(j['value_mgdl'])),
        low = j['direction'] == 'low';
  final DateTime at;
  final String value;
  final bool low;
}

/// Lifestyle advice on the physician dashboard. [message] is null until the physician approves it.
class Advice {
  Advice.fromJson(Map<String, dynamic> j)
      : id = j['id'],
        category = j['category'],
        draft = j['draft'],
        message = j['message'],
        decidedAt = _time(j['decided_at']),
        evidence = [for (final e in j['evidence']) AdviceEvidence.fromJson(e)];
  final String id, category, draft;
  final String? message;
  final DateTime? decidedAt;
  final List<AdviceEvidence> evidence;
}

/// Approved advice, as the patient gets it.
class MyAdvice {
  MyAdvice.fromJson(Map<String, dynamic> j)
      : category = j['category'],
        message = j['message'],
        physician = j['physician_name'],
        at = _time(j['approved_at'])!;
  final String category, message, physician;
  final DateTime at;
}

/// One version of ICR and ISF, set or approved by a physician (FR-21).
class Therapy {
  Therapy.fromJson(Map<String, dynamic> j)
      : version = j['version'] ?? 0,
        icr = _num(j['icr']),
        isf = _num(j['isf']),
        physician = j['physician_name'] ?? j['approved_by'],
        at = _time(j['approved_at'])!;
  final int version;
  final double? icr, isf;
  final String physician;
  final DateTime at;
}

/// What the physician sees: every version, newest first, and the suggestions waiting for a decision.
class PatientTherapy {
  PatientTherapy.fromJson(Map<String, dynamic> j)
      : history = [for (final t in j['history']) Therapy.fromJson(t)],
        suggestions = [for (final s in j['suggestions']) Suggestion.fromJson(s)],
        _ranges = j['ranges'];
  final List<Therapy> history;
  final List<Suggestion> suggestions;
  final Map<String, dynamic>? _ranges;

  (double, double)? range(String parameter) => switch (_ranges?[parameter]) { [num a, num b] => (a.toDouble(), b.toDouble()), _ => null };
}

/// One meal or correction dose behind a suggestion, with the reading after it.
class TherapyCase {
  TherapyCase.fromJson(Map<String, dynamic> j)
      : at = _time(j['measured_at'])!,
        value = j['range_flag'] == 'above_range' ? 'HI' : (j['range_flag'] == 'below_range' ? 'LO' : plain(j['value_mgdl'])),
        result = j['result'],
        carbs = _num(j['carbs_g']),
        units = _num(j['units'])!,
        before = _num(j['before_mgdl']);
  final DateTime at;
  final String value, result;
  final double units;
  final double? carbs, before;
}

/// Pending approval. Exists only on the physician dashboard (BR-02).
class Suggestion {
  Suggestion.fromJson(Map<String, dynamic> j)
      : id = j['id'],
        parameter = j['parameter'],
        current = _num(j['current_value'])!,
        proposed = _num(j['proposed_value'])!,
        high = j['evidence']['high'],
        low = j['evidence']['low'],
        rulesBy = j['evidence']['rules_by'],
        rulesOn = j['evidence']['rules_on'],
        cases = [for (final c in j['evidence']['cases']) TherapyCase.fromJson(c)];
  final String id, parameter, rulesBy, rulesOn;
  final double current, proposed;
  final int high, low;
  final List<TherapyCase> cases;
}

/// What happened, never a glucose or therapy value (FR-22). The patient is there for physicians only.
class AppNotification {
  AppNotification.fromJson(Map<String, dynamic> j)
      : id = j['id'],
        type = j['type'],
        at = _time(j['created_at'])!,
        read = j['read'],
        patientId = j['patient_id'],
        patientName = j['patient_name'];
  final String id, type;
  final DateTime at;
  final bool read;
  final String? patientId, patientName;
}
