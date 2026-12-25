import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show Bidi;

import '../api.dart';
import '../app_state.dart';
import '../models.dart';
import '../strings.dart';
import '../widgets.dart';

/// Checks a typed number against the same limits as the backend.
FormFieldValidator<String> number(S s, num min, num max, {bool optional = false, bool whole = false}) => (v) {
      if (v!.trim().isEmpty) return optional ? null : s('required');
      final n = parseNumber(v);
      final ok = n != null && n >= min && n <= max && (!whole || n == n.roundToDouble());
      return ok ? null : s('bad_number', {'a': plain(min), 'b': plain(max)});
    };

const _decimal = TextInputType.numberWithOptions(decimal: true);

/// A new reading with optional meals, exercise, insulin and notes (FR-05, FR-07, FR-08, FR-10).
class ReadingFormScreen extends StatefulWidget {
  const ReadingFormScreen({super.key});
  @override
  State<ReadingFormScreen> createState() => _ReadingFormScreenState();
}

class _ReadingFormScreenState extends State<ReadingFormScreen> {
  final _form = GlobalKey<FormState>();
  final _value = TextEditingController();
  final _note = TextEditingController();
  String? _meter; // null = a number, otherwise HI or LO
  String? _unit;
  DateTime _at = DateTime.now();
  String? _context; // null = use the suggestion
  final _meals = <Meal>[];
  final _insulin = <Insulin>[];
  Exercise? _exercise;
  bool _medical = false;

  String get _shownContext => _context ?? suggestContext(_at, hasMeal: _meals.isNotEmpty);
  bool get _dirty =>
      _value.text.isNotEmpty || _meter != null || _note.text.isNotEmpty || _meals.isNotEmpty || _insulin.isNotEmpty || _exercise != null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _unit ??= AppState.of(context).unit;
  }

  @override
  void dispose() {
    _value.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickTime() async {
    final now = DateTime.now();
    final d = await showDatePicker(
        context: context, initialDate: _at, firstDate: now.subtract(const Duration(days: 29)), lastDate: now);
    if (d == null || !mounted) return;
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_at));
    if (t == null || !mounted) return;
    setState(() => _at = DateTime(d.year, d.month, d.day, t.hour, t.minute));
  }

  Map<String, dynamic> _entry() => {
        if (_meter == null) 'value': parseNumber(_value.text) else 'meter_flag': _meter,
        'unit': _unit,
        'context': _shownContext,
        'measured_at': isoUtc(_at),
        'source': 'text',
        'meals': [for (final m in _meals) m.toJson()],
        'exercise': ?_exercise?.toJson(),
        'insulin': [for (final i in _insulin) i.toJson()],
        if (_note.text.trim().isNotEmpty) 'notes': {'text': _note.text.trim(), 'is_medical': _medical},
      };

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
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

  Future<void> _addMeal() async {
    final m = await showDialog<Meal>(context: context, builder: (_) => _MealDialog(at: _at));
    if (m != null) setState(() => _meals.add(m));
  }

  Future<void> _addExercise() async {
    final x = await showDialog<Exercise>(context: context, builder: (_) => _ExerciseDialog(at: _at));
    if (x != null) setState(() => _exercise = x);
  }

  Future<void> _addInsulin() async {
    final i = await showDialog<Insulin>(context: context, builder: (_) => _InsulinDialog(at: _at));
    if (i != null) setState(() => _insulin.add(i));
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context), titles = Theme.of(context).textTheme.titleMedium;
    Widget item(IconData icon, String title, String detail, VoidCallback remove) => Card(
          child: ListTile(
            leading: Icon(icon),
            title: Text(title),
            subtitle: Text(detail),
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
        body: Form(
          key: _form,
          child: PageBody(children: [
            if (_meter == null)
              Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 12, children: [
                Expanded(
                  child: TextFormField(
                    key: const ValueKey('glucose'),
                    controller: _value,
                    autofocus: true,
                    keyboardType: _decimal,
                    textDirection: TextDirection.ltr,
                    style: Theme.of(context).textTheme.headlineMedium,
                    decoration: InputDecoration(labelText: s('glucose')),
                    validator: _unit == 'mg/dL' ? number(s, 1, 1500) : number(s, 0.1, 83.3),
                  ),
                ),
                DropdownMenu<String>(
                  initialSelection: _unit,
                  requestFocusOnTap: false,
                  width: 130,
                  onSelected: (u) => setState(() => _unit = u),
                  dropdownMenuEntries: const [
                    DropdownMenuEntry(value: 'mg/dL', label: 'mg/dL'),
                    DropdownMenuEntry(value: 'mmol/L', label: 'mmol/L'),
                  ],
                ),
              ]),
            Row(spacing: 12, children: [
              Text(s('meter_shows')),
              Expanded(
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
            OutlinedButton.icon(
              onPressed: _pickTime,
              icon: const Icon(Icons.schedule),
              label: Text('${fmtDay(context, _at)} · ${fmtTime(context, _at)}'),
            ),
            Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
              Text(s('context'), style: titles),
              Wrap(spacing: 8, runSpacing: 4, children: [
                for (final c in contexts)
                  ChoiceChip(
                      label: Text(s(c)), selected: c == _shownContext, onSelected: (_) => setState(() => _context = c)),
              ]),
              if (_context == null) Text(s('suggested'), style: Theme.of(context).textTheme.bodySmall),
            ]),
            const Divider(),
            Text(s('optional'), style: titles),
            for (final m in _meals)
              item(
                  Icons.restaurant,
                  m.description,
                  [fmtTime(context, m.at!), ?m.portion, if (m.carbs != null) s('grams', {'a': plain(m.carbs!)})].join(' · '),
                  () => _meals.remove(m)),
            if (_exercise case final x?)
              item(
                  Icons.directions_walk,
                  x.type,
                  [fmtTime(context, x.at!), s('min', {'a': '${x.minutes}'}), if (x.intensity != null) s(x.intensity!)].join(' · '),
                  () => _exercise = null),
            for (final i in _insulin)
              item(Icons.vaccines_outlined, s(i.kind),
                  [fmtTime(context, i.at!), s('n_units', {'a': plain(i.units)})].join(' · '), () => _insulin.remove(i)),
            Wrap(spacing: 8, runSpacing: 8, children: [
              ActionChip(avatar: const Icon(Icons.restaurant), label: Text(s('meal')), onPressed: _addMeal),
              if (_exercise == null)
                ActionChip(avatar: const Icon(Icons.directions_walk), label: Text(s('exercise')), onPressed: _addExercise),
              ActionChip(avatar: const Icon(Icons.vaccines_outlined), label: Text(s('insulin')), onPressed: _addInsulin),
            ]),
            TextFormField(
              controller: _note,
              maxLength: 2000,
              minLines: 1,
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
            ActionButton(label: s('save'), onPressed: _save),
          ]),
        ),
      ),
    );
  }
}

/// Common frame of the three "add" dialogs: fields, the time it happened, Add / Cancel.
class _AddDialog extends StatefulWidget {
  const _AddDialog({required this.title, required this.at, required this.fields, required this.result});
  final String title;
  final DateTime at;
  final List<Widget> fields;
  final Object Function(DateTime at) result;
  @override
  State<_AddDialog> createState() => _AddDialogState();
}

class _AddDialogState extends State<_AddDialog> {
  final _form = GlobalKey<FormState>();
  late DateTime _at = widget.at;

  Future<void> _pick() async {
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_at));
    if (t == null || !mounted) return;
    final r = widget.at;
    var at = DateTime(r.year, r.month, r.day, t.hour, t.minute);
    if (at.isAfter(r)) at = DateTime(r.year, r.month, r.day - 1, t.hour, t.minute); // it was before the reading
    setState(() => _at = at);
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
            label: Text('${s('time')}: ${fmtDay(context, _at)} · ${fmtTime(context, _at)}'),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s('cancel'))),
        FilledButton(
          onPressed: () {
            if (_form.currentState!.validate()) Navigator.pop(context, widget.result(_at));
          },
          child: Text(s('add')),
        ),
      ],
    );
  }
}

class _MealDialog extends StatefulWidget {
  const _MealDialog({required this.at});
  final DateTime at;
  @override
  State<_MealDialog> createState() => _MealDialogState();
}

class _MealDialogState extends State<_MealDialog> {
  final _food = TextEditingController(), _portion = TextEditingController(), _carbs = TextEditingController();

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
      result: (at) => Meal(
          description: _food.text.trim(),
          portion: _portion.text.trim().isEmpty ? null : _portion.text.trim(),
          carbs: parseNumber(_carbs.text),
          at: at),
      fields: [
        TextFormField(
          controller: _food,
          autofocus: true,
          maxLength: 200,
          decoration: InputDecoration(labelText: s('food'), counterText: ''),
          validator: (v) => v!.trim().isEmpty ? s('required') : null,
        ),
        TextFormField(
            controller: _portion, maxLength: 100, decoration: InputDecoration(labelText: s('portion'), counterText: '')),
        TextFormField(
          controller: _carbs,
          keyboardType: _decimal,
          decoration: InputDecoration(labelText: s('carbs')),
          validator: number(s, 0, 400, optional: true),
        ),
      ],
    );
  }
}

class _ExerciseDialog extends StatefulWidget {
  const _ExerciseDialog({required this.at});
  final DateTime at;
  @override
  State<_ExerciseDialog> createState() => _ExerciseDialogState();
}

class _ExerciseDialogState extends State<_ExerciseDialog> {
  final _type = TextEditingController(), _minutes = TextEditingController();
  String? _intensity;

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
      result: (at) => Exercise(
          type: _type.text.trim(), minutes: parseNumber(_minutes.text)!.toInt(), intensity: _intensity, at: at),
      fields: [
        TextFormField(
          controller: _type,
          autofocus: true,
          maxLength: 100,
          decoration: InputDecoration(labelText: s('exercise_type'), counterText: ''),
          validator: (v) => v!.trim().isEmpty ? s('required') : null,
        ),
        TextFormField(
          controller: _minutes,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: s('minutes')),
          validator: number(s, 1, 600, whole: true),
        ),
        DropdownButtonFormField<String>(
          isExpanded: true,
          decoration: InputDecoration(labelText: s('intensity')),
          items: [
            for (final i in ['low', 'moderate', 'high']) DropdownMenuItem(value: i, child: Text(s(i)))
          ],
          onChanged: (v) => _intensity = v,
        ),
      ],
    );
  }
}

/// Records insulin already taken. The app never suggests a dose (BR-04).
class _InsulinDialog extends StatefulWidget {
  const _InsulinDialog({required this.at});
  final DateTime at;
  @override
  State<_InsulinDialog> createState() => _InsulinDialogState();
}

class _InsulinDialogState extends State<_InsulinDialog> {
  final _units = TextEditingController();
  String? _kind;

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
      result: (at) => Insulin(kind: _kind!, units: parseNumber(_units.text)!, at: at),
      fields: [
        DropdownButtonFormField<String>(
          isExpanded: true,
          decoration: InputDecoration(labelText: s('kind')),
          items: [
            for (final k in ['rapid', 'basal']) DropdownMenuItem(value: k, child: Text(s(k)))
          ],
          onChanged: (v) => _kind = v,
          validator: (v) => v == null ? s('required') : null,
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
