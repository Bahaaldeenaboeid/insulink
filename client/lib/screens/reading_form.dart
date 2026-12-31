import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show Bidi;

import '../api.dart';
import '../app_state.dart';
import '../models.dart';
import '../strings.dart';
import '../widgets.dart';
import 'ai_entry.dart';

/// Checks a typed number against the same limits as the backend.
FormFieldValidator<String> number(S s, num min, num max, {bool optional = false, bool whole = false}) => (v) {
      if (v!.trim().isEmpty) return optional ? null : s('required');
      final n = parseNumber(v);
      final ok = n != null && n >= min && n <= max && (!whole || n == n.roundToDouble());
      return ok ? null : s('bad_number', {'a': plain(min), 'b': plain(max)});
    };

const _decimal = TextInputType.numberWithOptions(decimal: true);

/// A new reading with optional meals, exercise, insulin and notes (FR-05, FR-07, FR-08, FR-10).
enum StartWith { typing, voice, photo }

class ReadingFormScreen extends StatefulWidget {
  const ReadingFormScreen({super.key, this.start = StartWith.typing});
  final StartWith start;
  @override
  State<ReadingFormScreen> createState() => _ReadingFormScreenState();
}

class _ReadingFormScreenState extends State<ReadingFormScreen> {
  final _form = GlobalKey<FormState>();
  bool _noInsulin = false; // the patient said so; a missing answer is not a no
  bool _showNote = false;
  final _value = TextEditingController();
  final _note = TextEditingController();
  String? _meter; // null = a number, otherwise HI or LO
  String? _unit;
  DateTime _at = DateTime.now();
  String? _context; // null = use the suggestion
  static const _otherMeal = 'other_meal';
  String? _mealName; // null = use the suggestion
  final _meals = <Meal>[];
  final _insulin = <Insulin>[];
  Exercise? _exercise;
  bool _medical = false;
  String _source = 'text', _noteSource = 'text'; // how the value and the note were entered (FR-10 e)
  String? _transcript;
  List<({String code, String detail})> _check = const []; // what the patient should look at in a draft

  bool get _usesAi => [_source, if (_note.text.trim().isNotEmpty) _noteSource, ?_exercise?.source,
        for (final m in _meals) m.source, for (final i in _insulin) i.source].any((x) => x != 'text');
  bool get _incomplete =>
      (_exercise != null && _exercise!.minutes == null) || _insulin.any((i) => i.kind == null || i.units == null);

  @override
  void initState() {
    super.initState();
    if (widget.start != StartWith.typing) {
      WidgetsBinding.instance.addPostFrameCallback((_) => widget.start == StartWith.voice ? _speak() : _photograph());
    }
  }

  /// The dose for a meal belongs to the check before it. The check after it only asks about an extra dose.
  bool get _afterMeal => _shownContext == 'post_meal';
  bool get _beforeMeal => const {'fasting', 'pre_meal'}.contains(_shownContext);
  bool get _insulinMissing => !_afterMeal && _insulin.isEmpty && !_noInsulin;

  List<Reading>? _today; // to show the dose of the meal; null = not loaded
  Future<void> _loadToday(AppState app) async {
    try {
      final hours = await app.api.timeline(DateTime.now());
      if (mounted) setState(() => _today = [for (final h in hours) ...h]);
    } on ApiError {
      // only a help for the patient
    }
  }

  /// What was recorded in the 4 hours before this check, or null if that is not known.
  String? _mealDose(S s) {
    final from = _at.subtract(const Duration(hours: 4));
    if (_today == null || !DateUtils.isSameDay(from, DateTime.now()) || !DateUtils.isSameDay(_at, DateTime.now())) return null;
    final doses = [
      for (final r in _today!)
        for (final i in r.insulin)
          if (i.kind == 'rapid' && i.units != null)
            if (i.at ?? r.at case final t when !t.isBefore(from) && t.isBefore(_at)) '${s('n_units', {'a': plain(i.units!)})} · ${fmtTime(context, t)}'
    ];
    return doses.isEmpty ? s('insulin_none_before') : s('insulin_before', {'a': doses.join('، ')});
  }

  String get _shownContext => _context ?? suggestContext(_at, hasMeal: _meals.isNotEmpty);
  String get _shownMeal => _mealName ?? suggestMeal(_at, _shownContext);
  bool get _dirty =>
      _value.text.isNotEmpty || _meter != null || _note.text.isNotEmpty || _meals.isNotEmpty || _insulin.isNotEmpty || _exercise != null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_unit == null) _loadToday(AppState.of(context));
    _unit ??= AppState.of(context).unit;
  }

  @override
  void dispose() {
    _value.dispose();
    _note.dispose();
    super.dispose();
  }

  // ---------------- filled in by AI, checked by the patient (FR-06, FR-09, BR-03)
  Future<void> _speak() async {
    if (!await agreeToAi(context) || !mounted) return;
    final r = await showDialog<VoiceResult>(context: context, barrierDismissible: false, builder: (_) => const VoiceDialog());
    if (r == null || !mounted) return;
    setState(() {
      _transcript = r.transcript;
      if (r.draft case final j?) {
        _useVoice(j);
      } else if (r.transcript case final text?) {
        _addNote(text, medical: false); // keep what was said
      }
    });
  }

  void _addNote(String text, {required bool medical}) {
    _note.text = [_note.text.trim(), text].where((x) => x.isNotEmpty).join('\n');
    _noteSource = 'voice';
    _showNote = true;
    _medical = _medical || medical;
  }

  List<({String code, String detail})> _issues(Map<String, dynamic> j) => [
        for (final i in j['issues']) (code: i['code'] as String, detail: ''),
      ];

  void _useReading(Map<String, dynamic> r, String source) {
    _source = source;
    _meter = r['meter_flag'];
    _value.text = r['value'] == null ? '' : plain(r['value']);
    _unit = r['unit'];
    _at = DateTime.parse(r['measured_at']).toLocal();
    if (source == 'voice') _mealName = r['meal_name'];
    if (source == 'voice') _context = r['context']; // a photo says nothing about meals: keep the choice or the suggestion
  }

  void _useVoice(Map<String, dynamic> j) {
    final d = j['draft'], r = d['reading'] as Map<String, dynamic>;
    var check = _issues(j);
    final said = r['value'] != null || r['meter_flag'] != null;
    final filled = _value.text.trim().isNotEmpty || _meter != null;
    if (said && !filled) {
      _useReading(r, 'voice');
      if (r['time_found'] != true) check.add((code: 'time_now', detail: ''));
    } else if (filled) {
      // a value already typed or read from the photo is never replaced by voice
      check = [for (final i in check) if (!const {'missing_value', 'check_unit', 'typing_error', 'confirm_extreme'}.contains(i.code)) i];
      if (said) check.add((code: 'kept_value', detail: '${r['meter_flag'] ?? plain(r['value'])}'));
    }
    DateTime? at(dynamic v) => v == null ? null : DateTime.parse(v).toLocal();
    for (final m in d['meals']) {
      _meals.add(Meal(description: m['description'], portion: m['portion'], carbs: (m['carbs_g'] as num?)?.toDouble(),
          foodId: m['food_item_id'], at: at(m['eaten_at']), source: 'voice'));
    }
    if (d['exercise'] case final x?) {
      _exercise = Exercise(type: x['type'], minutes: x['duration_min'], intensity: x['intensity'], at: at(x['started_at']), source: 'voice');
    }
    for (final i in d['insulin']) {
      _noInsulin = false;
      _insulin.add(Insulin(kind: i['kind'], units: (i['units'] as num?)?.toDouble(), at: at(i['taken_at']), source: 'voice'));
    }
    if (d['notes'] case final n?) _addNote(n['text'], medical: n['is_medical']);
    _check = check;
  }

  Future<void> _photograph() async {
    if (!await agreeToAi(context) || !mounted) return;
    final j = await showDialog<Map<String, dynamic>>(context: context, barrierDismissible: false, builder: (_) => const PhotoDialog());
    if (j == null || !mounted) return;
    setState(() {
      _useReading(j, 'photo');
      _check = [..._issues(j), if (j['time_source'] == 'photo') (code: 'time_photo', detail: '')];
    });
  }

  Future<void> _pickTime() async {
    final now = DateTime.now(), first = now.subtract(const Duration(days: 29));
    // an old photo may give a time outside the allowed days
    final start = _at.isBefore(first) ? first : (_at.isAfter(now) ? now : _at);
    final d = await showDatePicker(context: context, initialDate: start, firstDate: first, lastDate: now);
    if (d == null || !mounted) return;
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_at));
    if (t == null || !mounted) return;
    setState(() => _at = DateTime(d.year, d.month, d.day, t.hour, t.minute));
  }

  Map<String, dynamic> _entry() => {
        if (_meter == null) 'value': parseNumber(_value.text) else 'meter_flag': _meter,
        'unit': _unit,
        'context': _shownContext,
        if (isAboutMeal(_shownContext) && _shownMeal != _otherMeal) 'meal_name': _shownMeal,
        'measured_at': isoUtc(_at),
        'source': _source,
        if (_usesAi) 'confirmed': true, // the patient saw the draft and pressed Save (BR-03)
        'meals': [for (final m in _meals) m.toJson()],
        'exercise': ?_exercise?.toJson(),
        'insulin': [for (final i in _insulin) i.toJson()],
        if (_note.text.trim().isNotEmpty) 'notes': {'text': _note.text.trim(), 'is_medical': _medical, 'source': _noteSource},
      };

  Future<void> _save() async {
    final missing = _form.currentState!.validateGranularly();
    if (missing.isNotEmpty) {
      // Save is always visible, the question may have scrolled away
      await Scrollable.ensureVisible(missing.first.context, duration: const Duration(milliseconds: 250), alignment: 0.2);
      return;
    }
    if (_incomplete) throw ApiError('incomplete');
    final app = AppState.of(context), s = S.of(context);
    final messenger = ScaffoldMessenger.of(context), nav = Navigator.of(context);
    final entry = _entry();
    Reading saved;
    try {
      saved = await app.api.saveReading(entry);
    } on ApiError catch (e) {
      if (e.code != 'confirm_extreme' || !mounted) rethrow;
      if (!await _confirmExtreme('${_value.text.trim()} $_unit')) return;
      saved = await app.api.saveReading({...entry, 'confirmed_extreme': true});
    }
    app.rememberUnit(_unit!);
    if (!mounted) return;
    if (saved.isCritical) await _critical(saved);
    for (final i in saved.instructions) {
      if (mounted) await _instruction(i);
    }
    messenger.showSnackBar(SnackBar(content: Text(s('saved'))));
    nav.pop();
  }

  Future<bool> _confirmExtreme(String value) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          icon: const Icon(Icons.warning_amber),
          title: Text(S.of(c)('sure')),
          content: Text(S.of(c)('sure_text', {'a': ltr(value)})),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(S.of(c)('cancel'))),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(S.of(c)('yes_save'))),
          ],
        ),
      ) ??
      false;

  Future<void> _critical(Reading r) => showDialog(
        context: context,
        barrierDismissible: false,
        builder: (c) => AlertDialog(
          title: Center(child: StatusBadge(r.status!)),
          content: Text(S.of(c)('critical_text')),
          actions: [FilledButton(onPressed: () => Navigator.pop(c), child: Text(S.of(c)('ok')))],
        ),
      );

  /// The physician's own words, never changed (FR-13, BR-04).
  Future<void> _instruction(Instruction i) => showDialog(
        context: context,
        barrierDismissible: false,
        builder: (c) => AlertDialog(
          icon: const Icon(Icons.medical_information_outlined),
          title: Text(S.of(c)('doctor_says')),
          scrollable: true,
          content: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 16, children: [
            // the direction follows the language of the message, so "2–3 units." keeps its order in an Arabic app
            Text(i.message,
                textDirection: Bidi.detectRtlDirectionality(i.message) ? TextDirection.rtl : TextDirection.ltr,
                style: Theme.of(c).textTheme.titleMedium),
            Text(S.of(c)('set_on', {'a': i.physician, 'b': fmtDay(c, i.setAt)})),
          ]),
          actions: [FilledButton(onPressed: () => Navigator.pop(c), child: Text(S.of(c)('ok')))],
        ),
      );

  Future<void> _tryLeave() async {
    final nav = Navigator.of(context);
    final leave = !_dirty ||
        (await showDialog<bool>(
              context: context,
              builder: (c) => AlertDialog(title: Text(S.of(c)('leave')), actions: [
                TextButton(onPressed: () => Navigator.pop(c, false), child: Text(S.of(c)('cancel'))),
                FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(S.of(c)('leave_yes'))),
              ]),
            ) ??
            false);
    if (leave) nav.pop();
  }

  // Without `old` a new item is added; with it that item is corrected.
  Future<void> _editMeal([Meal? old]) async {
    final m = await showDialog<Meal>(context: context, builder: (_) => _MealDialog(at: _at, old: old));
    if (m != null) setState(() => old == null ? _meals.add(m) : _meals[_meals.indexOf(old)] = m);
  }

  Future<void> _editExercise([Exercise? old]) async {
    final x = await showDialog<Exercise>(context: context, builder: (_) => _ExerciseDialog(at: _at, old: old));
    if (x != null) setState(() => _exercise = x);
  }

  Future<void> _editInsulin([Insulin? old]) async {
    final i = await showDialog<Insulin>(context: context, builder: (_) => _InsulinDialog(at: _at, old: old));
    if (i == null) return;
    setState(() {
      _context ??= _shownContext; // the answer is about this check, also if a meal is added later
      _noInsulin = false;
      old == null ? _insulin.add(i) : _insulin[_insulin.indexOf(old)] = i;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context), titles = Theme.of(context).textTheme.titleMedium;
    Widget item(IconData icon, String title, String detail, VoidCallback edit, VoidCallback remove, {bool complete = true}) => Card(
          child: ListTile(
            leading: Icon(icon),
            title: Text(title),
            subtitle: Text(complete ? detail : '$detail\n${s('tap_complete')}',
                style: complete ? null : TextStyle(color: Theme.of(context).colorScheme.error)),
            onTap: edit,
            trailing: IconButton(icon: const Icon(Icons.close), tooltip: s('remove'), onPressed: () => setState(remove)),
          ),
        );
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _tryLeave();
      },
      child: Scaffold(
        appBar: AppBar(title: Text(s('new_reading'))),
        body: Column(children: [
          Expanded(child: MediaQuery.removePadding(context: context, removeBottom: true, child: _fields(s, titles, item))),
          _SaveBar(child: ActionButton(label: s(_usesAi ? 'confirm_save' : 'save'), onPressed: _save)),
        ]),
      ),
    );
  }

  Widget _fields(S s, TextStyle? titles, _Item item) {
    final colors = Theme.of(context).colorScheme, now = DateTime.now();
    final today = DateUtils.isSameDay(_at, now);
    return Form(
      key: _form,
      child: PageBody(children: [
        Row(spacing: 12, children: [
          Expanded(child: OutlinedButton.icon(onPressed: _speak, icon: const Icon(Icons.mic), label: Text(s('voice')))),
          Expanded(child: OutlinedButton.icon(onPressed: _photograph, icon: const Icon(Icons.photo_camera), label: Text(s('photo')))),
        ]),
        if (_usesAi || _transcript != null)
          Card(
            margin: EdgeInsets.zero,
            color: colors.secondaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
                Row(spacing: 8, children: [
                  const Icon(Icons.auto_awesome),
                  Expanded(child: Text(s('ai_filled'), style: titles)),
                ]),
                if (_transcript != null) Text(s('you_said', {'a': _transcript!})),
                for (final i in _check)
                  Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
                    const Icon(Icons.error_outline, size: 20),
                    Expanded(child: Text(s.check(i.code, i.detail))),
                  ]),
              ]),
            ),
          ),
        _Section(title: s('how_much_sugar'), children: [
          if (_meter == null) ...[
            TextFormField(
              key: const ValueKey('glucose'),
              controller: _value,
              autofocus: widget.start == StartWith.typing,
              keyboardType: _decimal,
              textDirection: TextDirection.ltr,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.displayMedium,
              decoration: InputDecoration(labelText: s('glucose')),
              validator: _unit == 'mg/dL' ? number(s, 1, 1500) : number(s, 0.1, 83.3),
            ),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'mg/dL', label: Text('mg/dL')),
                ButtonSegment(value: 'mmol/L', label: Text('mmol/L')),
              ],
              selected: {_unit!},
              onSelectionChanged: (v) => setState(() => _unit = v.first),
            ),
          ],
          Row(spacing: 12, children: [
            Flexible(child: Text(s('meter_shows'))),
            Expanded(
              flex: 3,
              child: SegmentedButton<String>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: '', label: Text(s('m_number'))),
                  const ButtonSegment(value: 'HI', label: Text('HI')),
                  const ButtonSegment(value: 'LO', label: Text('LO')),
                ],
                selected: {_meter ?? ''},
                onSelectionChanged: (v) => setState(() => _meter = v.first.isEmpty ? null : v.first),
              ),
            ),
          ]),
        ]),
        _Section(title: s('context'), children: [
          OutlinedButton.icon(
            onPressed: _pickTime,
            icon: const Icon(Icons.schedule),
            label: Text('${today ? s('today') : fmtDay(context, _at)} · ${fmtTime(context, _at)}'),
          ),
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (final c in contexts)
              ChoiceChip(label: Text(s(c)), selected: c == _shownContext, onSelected: (_) => setState(() => _context = c)),
          ]),
          if (isAboutMeal(_shownContext)) ...[
            Text(s('which_meal'), style: Theme.of(context).textTheme.titleSmall),
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final m in [...mealNames, _otherMeal])
                ChoiceChip(label: Text(s(m)), selected: m == _shownMeal, onSelected: (_) => setState(() => _mealName = m)),
            ]),
          ],
          if (_context == null || (isAboutMeal(_shownContext) && _mealName == null)) Text(s('suggested'), style: Theme.of(context).textTheme.bodySmall),
        ]),
        FormField<bool>(
          key: const ValueKey('insulin'),
          validator: (_) => _insulinMissing ? s('insulin_answer') : null,
          builder: (field) => _Section(title: s(_afterMeal ? 'insulin_extra' : _beforeMeal ? 'insulin_meal' : 'insulin_question'), children: [
            if (_afterMeal)
              if (_mealDose(s) case final dose?) Text(dose),
            if (!_afterMeal) SegmentedButton<bool>(
              emptySelectionAllowed: true, // nothing is chosen for the patient
              segments: [
                ButtonSegment(value: true, label: Text(s('insulin_yes'))),
                ButtonSegment(value: false, label: Text(s('insulin_no'))),
              ],
              selected: {if (_insulin.isNotEmpty) true else if (_noInsulin) false},
              onSelectionChanged: (v) {
                if (v.isEmpty) return; // the same answer again
                if (v.first) {
                  _editInsulin();
                } else {
                  setState(() {
                    _context ??= _shownContext;
                    _insulin.clear();
                    _noInsulin = true;
                  });
                }
              },
            ),
            if (field.hasError && _insulinMissing)
              Text(field.errorText!, style: TextStyle(color: colors.error)),
            for (final i in _insulin)
              item(
                  Icons.vaccines_outlined,
                  s(i.kind ?? 'insulin'),
                  [fmtTime(context, i.at ?? _at), if (i.units != null) s('n_units', {'a': plain(i.units!)})].join(' · '),
                  () => _editInsulin(i),
                  () => _insulin.remove(i),
                  complete: i.kind != null && i.units != null),
            if (_afterMeal && _insulin.isEmpty)
              FilledButton.tonalIcon(onPressed: _editInsulin, icon: const Icon(Icons.vaccines_outlined), label: Text(s('insulin_extra_add')))
            else if (_insulin.isNotEmpty)
              TextButton.icon(onPressed: _editInsulin, icon: const Icon(Icons.add), label: Text(s('insulin_more'))),
          ]),
        ),
        Text(s('optional'), style: titles),
        for (final m in _meals)
          item(
              Icons.restaurant,
              m.description,
              [fmtTime(context, m.at ?? _at), ?m.portion, if (m.carbs != null) s('grams', {'a': plain(m.carbs!)})].join(' · '),
              () => _editMeal(m),
              () => _meals.remove(m)),
        if (_exercise case final x?)
          item(
              Icons.directions_walk,
              x.type,
              [fmtTime(context, x.at ?? _at), if (x.minutes != null) s('min', {'a': '${x.minutes}'}), if (x.intensity != null) s(x.intensity!)].join(' · '),
              () => _editExercise(x),
              () => _exercise = null,
              complete: x.minutes != null),
        if (_showNote) ...[
          TextFormField(
            controller: _note,
            maxLength: 2000,
            minLines: 2,
            maxLines: 5,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: s('notes')),
          ),
          if (_note.text.trim().isNotEmpty)
            CheckboxListTile(
              value: _medical,
              onChanged: (v) => setState(() => _medical = v!),
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(s('medical_note')),
            ),
        ],
        LayoutBuilder(
          builder: (_, box) => Wrap(spacing: 12, runSpacing: 12, children: [
            for (final (icon, key, add) in [
              (Icons.restaurant, 'meal', () => _editMeal()),
              if (_exercise == null) (Icons.directions_walk, 'exercise', () => _editExercise()),
              if (!_showNote) (Icons.edit_note, 'notes', () async => setState(() => _showNote = true)),
            ])
              SizedBox(
                width: (box.maxWidth - 12) / 2,
                child: FilledButton.tonalIcon(onPressed: add, icon: Icon(icon), label: Text(s(key))),
              ),
          ]),
        ),
      ]),
    );
  }
}

typedef _Item = Widget Function(IconData icon, String title, String detail, VoidCallback edit, VoidCallback remove, {bool complete});

/// One question of the form.
class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children});
  final String title;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 12, children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            ...children,
          ]),
        ),
      );
}

/// Keeps Save in reach at the bottom, also above the keyboard.
class _SaveBar extends StatelessWidget {
  const _SaveBar({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Material(
        color: Theme.of(context).cardTheme.color,
        child: SafeArea(
          top: false,
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 12), child: child),
            ),
          ),
        ),
      );
}

/// A question answered by one tap.
class _Choices<T> extends StatelessWidget {
  const _Choices({this.title, required this.options, required this.selected, required this.onSelected});
  final String? title;
  final Map<T, String> options;
  final T? selected;
  final ValueChanged<T> onSelected;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 4, children: [
        if (title != null) Text(title!),
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final MapEntry(:key, :value) in options.entries)
            ChoiceChip(label: Text(value), selected: key == selected, onSelected: (_) => onSelected(key)),
        ]),
      ]);
}

/// Common frame of the three "add" dialogs: fields, the time it happened, Add / Cancel.
class _AddDialog extends StatefulWidget {
  const _AddDialog({required this.title, required this.at, required this.fields, required this.result, this.oldAt, this.edit = false});
  final String title;
  final DateTime at; // time of the reading
  final DateTime? oldAt;
  final bool edit;
  final List<Widget> fields;
  final Object Function(DateTime? at) result; // null = the time of the reading, also if that changes later
  @override
  State<_AddDialog> createState() => _AddDialogState();
}

class _AddDialogState extends State<_AddDialog> {
  final _form = GlobalKey<FormState>();
  late DateTime? _chosen = widget.oldAt;
  DateTime get _at => _chosen ?? widget.at;

  Future<void> _pick() async {
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_at));
    if (t == null || !mounted) return;
    final r = widget.at;
    var at = DateTime(r.year, r.month, r.day, t.hour, t.minute);
    if (at.isAfter(r)) at = DateTime(r.year, r.month, r.day - 1, t.hour, t.minute); // it was before the reading
    setState(() => _chosen = at);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return AlertDialog(
      title: Text(widget.title),
      scrollable: true,
      content: Form(
        key: _form,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 12, children: [
          const SizedBox(width: 400),
          ...widget.fields,
          OutlinedButton.icon(
            onPressed: _pick,
            icon: const Icon(Icons.schedule),
            label: Text('${DateUtils.isSameDay(_at, DateTime.now()) ? s('today') : fmtDay(context, _at)} · ${fmtTime(context, _at)}'),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s('cancel'))),
        FilledButton(
          onPressed: () {
            if (_form.currentState!.validate()) Navigator.pop(context, widget.result(_chosen));
          },
          child: Text(s(widget.edit ? 'ok' : 'add')),
        ),
      ],
    );
  }
}

class _MealDialog extends StatefulWidget {
  const _MealDialog({required this.at, this.old});
  final DateTime at;
  final Meal? old;
  @override
  State<_MealDialog> createState() => _MealDialogState();
}

class _MealDialogState extends State<_MealDialog> {
  late final _food = TextEditingController(text: widget.old?.description);
  late final _portion = TextEditingController(text: widget.old?.portion);
  late final _carbs = TextEditingController(text: widget.old?.carbs == null ? '' : plain(widget.old!.carbs!));
  static final _sizes = {0.5: '½', 1.0: '1', 1.5: '1.5', 2.0: '2', 3.0: '3'};
  List<Food>? _foods; // null = not loaded; then everything is typed
  Food? _picked;
  double _size = 1;

  bool _asked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_asked) _load(AppState.of(context));
    _asked = true;
  }

  Future<void> _load(AppState app) async {
    try {
      final foods = await app.foods();
      if (mounted) setState(() => _foods = foods);
    } on ApiError {
      // typing always works
    }
  }

  void _pick(Food f, [double size = 1]) => setState(() {
        _picked = f;
        _size = size;
        _food.text = f.nameAr;
        _portion.text = size == 1 ? f.portion : '${_sizes[size]} × ${f.portion}';
        _carbs.text = plain((f.carbs * size * 10).round() / 10);
      });

  /// Another food: the portion and the carbohydrates of the first one no longer count.
  void _typed(String text) => setState(() {
        if (_picked == null || text == _picked!.nameAr) return;
        _picked = null;
        _portion.clear();
        _carbs.clear();
      });

  @override
  void dispose() {
    _food.dispose();
    _portion.dispose();
    _carbs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return _AddDialog(
      title: s('meal'),
      at: widget.at,
      oldAt: widget.old?.at,
      edit: widget.old != null,
      result: (at) {
        final carbs = parseNumber(_carbs.text), old = widget.old, f = _picked;
        final fromTable = f != null ? carbs == (f.carbs * _size * 10).round() / 10 : carbs == old?.carbs && _food.text.trim() == old?.description;
        return Meal(
            description: _food.text.trim(),
            portion: _portion.text.trim().isEmpty ? null : _portion.text.trim(),
            carbs: carbs,
            foodId: fromTable ? f?.id ?? old?.foodId : null, // otherwise it is the patient's own number
            at: at,
            source: old?.source ?? 'text');
      },
      fields: [
        TextFormField(
          controller: _food,
          onChanged: _typed,
          maxLength: 200,
          decoration: InputDecoration(labelText: s('food'), counterText: '', prefixIcon: const Icon(Icons.search)),
          validator: (v) => v!.trim().isEmpty ? s('required') : null,
        ),
        if (_picked == null && widget.old == null && _foods != null) ..._list(s),
        if (_picked case final f?)
          _Choices(title: '${s('how_many')} ${f.portion}', options: _sizes, selected: _size, onSelected: (x) => _pick(f, x))
        else
          TextFormField(
              controller: _portion, maxLength: 100, decoration: InputDecoration(labelText: s('portion'), counterText: '')),
        TextFormField(
          controller: _carbs,
          keyboardType: _decimal,
          decoration: InputDecoration(labelText: s('carbs')),
          validator: number(s, 0, 400, optional: true),
        ),
        if (_picked != null) Text(s('food_estimate'), style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }

  List<Widget> _list(S s) {
    final found = searchFoods(_foods!, _food.text);
    if (found.isEmpty) return [Text(s('food_missing'))];
    return [
      SizedBox(
        width: 400, // a fixed size, because a dialog cannot measure a list
        height: found.length < 3 ? found.length * 72 : 216,
        child: Material(
          type: MaterialType.transparency,
          child: ListView.builder(
            padding: EdgeInsets.zero,
            itemCount: found.length,
            itemExtent: 72,
            itemBuilder: (_, i) {
              final f = found[i];
              return ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(f.nameAr, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text('${s('grams', {'a': plain(f.carbs)})} · ${f.portion}', maxLines: 1, overflow: TextOverflow.ellipsis),
                onTap: () {
                  FocusScope.of(context).unfocus();
                  _pick(f);
                },
              );
            },
          ),
        ),
      ),
    ];
  }
}

class _ExerciseDialog extends StatefulWidget {
  const _ExerciseDialog({required this.at, this.old});
  final DateTime at;
  final Exercise? old;
  @override
  State<_ExerciseDialog> createState() => _ExerciseDialogState();
}

class _ExerciseDialogState extends State<_ExerciseDialog> {
  late final _type = TextEditingController(text: widget.old?.type);
  late final _minutes = TextEditingController(text: widget.old?.minutes?.toString());
  late String? _intensity = widget.old?.intensity;

  @override
  void dispose() {
    _type.dispose();
    _minutes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return _AddDialog(
      title: s('exercise'),
      at: widget.at,
      oldAt: widget.old?.at,
      edit: widget.old != null,
      result: (at) => Exercise(
          type: _type.text.trim(),
          minutes: parseNumber(_minutes.text)!.toInt(),
          intensity: _intensity,
          at: at,
          source: widget.old?.source ?? 'text'),
      fields: [
        TextFormField(
          controller: _type,
          onChanged: (_) => setState(() {}),
          maxLength: 100,
          decoration: InputDecoration(labelText: s('exercise_type'), counterText: ''),
          validator: (v) => v!.trim().isEmpty ? s('required') : null,
        ),
        _Choices(
            options: {for (final x in ['x_walk', 'x_run', 'x_football', 'x_bike', 'x_house']) s(x): s(x)},
            selected: _type.text.trim(),
            onSelected: (x) => setState(() => _type.text = x)),
        TextFormField(
          controller: _minutes,
          onChanged: (_) => setState(() {}),
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: s('minutes')),
          validator: number(s, 1, 600, whole: true),
        ),
        _Choices(
            options: {for (final m in [15, 30, 45, 60]) m: s('min', {'a': '$m'})},
            selected: parseNumber(_minutes.text)?.round(),
            onSelected: (m) => setState(() => _minutes.text = '$m')),
        _Choices(
            title: s('intensity'),
            options: {for (final i in ['low', 'moderate', 'high']) i: s(i)},
            selected: _intensity,
            onSelected: (i) => setState(() => _intensity = i == _intensity ? null : i)),
      ],
    );
  }
}

/// Records insulin already taken. The app never suggests a dose (BR-04).
class _InsulinDialog extends StatefulWidget {
  const _InsulinDialog({required this.at, this.old});
  final DateTime at;
  final Insulin? old;
  @override
  State<_InsulinDialog> createState() => _InsulinDialogState();
}

class _InsulinDialogState extends State<_InsulinDialog> {
  late final _units = TextEditingController(text: widget.old?.units == null ? '' : plain(widget.old!.units!));
  late String? _kind = widget.old?.kind;

  @override
  void dispose() {
    _units.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return _AddDialog(
      title: s('insulin_taken'),
      at: widget.at,
      oldAt: widget.old?.at,
      edit: widget.old != null,
      result: (at) => Insulin(kind: _kind!, units: parseNumber(_units.text)!, at: at, source: widget.old?.source ?? 'text'),
      fields: [
        FormField<String>(
          initialValue: _kind,
          validator: (_) => _kind == null ? s('required') : null,
          builder: (field) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _Choices(
                title: s('kind'),
                options: {for (final k in ['rapid', 'basal']) k: s(k)},
                selected: _kind,
                onSelected: (k) {
                  setState(() => _kind = k);
                  field.didChange(k);
                }),
            if (field.errorText case final e?) Text(e, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ]),
        ),
        TextFormField(
          controller: _units,
          keyboardType: _decimal,
          decoration: InputDecoration(labelText: s('units')),
          validator: number(s, 0.5, 100),
        ),
      ],
    );
  }
}
