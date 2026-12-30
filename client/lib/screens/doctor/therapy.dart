import 'package:flutter/material.dart';

import '../../api.dart';
import '../../app_state.dart';
import '../../models.dart';
import '../../strings.dart';
import '../../widgets.dart';
import '../reading_form.dart' show number;
import 'charts.dart';

/// ICR and ISF: the physician sets them, and decides on every suggestion (FR-19, FR-20). The app offers no values of its own.
class TherapyScreen extends StatefulWidget {
  const TherapyScreen({super.key, required this.patient, required this.readings, required this.limits, required this.days});
  final DoctorPatient patient;
  final List<Reading> readings;
  final Limits? limits;
  final int days;
  @override
  State<TherapyScreen> createState() => _TherapyScreenState();
}

class _TherapyScreenState extends State<TherapyScreen> {
  final _form = GlobalKey<FormState>();
  final _icr = TextEditingController(), _isf = TextEditingController();
  PatientTherapy? _data;
  String? _error, _check;
  bool _started = false;

  String get _id => widget.patient.id!;
  Api get _api => AppState.of(context).api;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _load(check: true);
    }
  }

  @override
  void dispose() {
    _icr.dispose();
    _isf.dispose();
    super.dispose();
  }

  Future<void> _load({bool check = false}) async {
    try {
      final status = check ? await _api.checkSuggestions(_id) : _check;
      if (!mounted) return;
      final data = await _api.therapy(_id);
      if (!mounted) return;
      setState(() {
        _data = data;
        _check = status;
        _error = null;
        final now = data.history.firstOrNull;
        _icr.text = now?.icr == null ? '' : plain(now!.icr!);
        _isf.text = now?.isf == null ? '' : plain(now!.isf!);
      });
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.code);
    }
  }

  /// The patient gets the new number at once, so the physician sees old and new once more.
  Future<bool> _sure(List<(String, double?, double?)> changes) async {
    final s = S.of(context);
    String show(double? v) => v == null ? '–' : plain(v);
    return await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(s('t_sure')),
            content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
              for (final (name, old, now) in changes)
                Text(ltr('${name.toUpperCase()}: ${show(old)} → ${show(now)}'), style: Theme.of(c).textTheme.titleLarge),
              Text(s('t_sure_help')),
            ]),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: Text(s('cancel'))),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(s('t_yes'))),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final now = _data!.history.firstOrNull, icr = parseNumber(_icr.text), isf = parseNumber(_isf.text);
    final changes = [
      if (icr != now?.icr) ('icr', now?.icr, icr),
      if (isf != now?.isf) ('isf', now?.isf, isf),
    ];
    if (changes.isEmpty || !await _sure(changes) || !mounted) return;
    await _api.saveTherapy(_id, icr, isf, now?.version ?? 0);
    if (mounted) await _load(check: true);
  }

  Future<void> _approve(Suggestion x, double value) async {
    if (!await _sure([(x.parameter, x.current, value)]) || !mounted) return;
    await _api.decideSuggestion(_id, x.id, 'approve', value: value);
    if (mounted) await _load();
  }

  Future<void> _reject(Suggestion x, String note) async {
    await _api.decideSuggestion(_id, x.id, 'reject', note: note);
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context), t = Theme.of(context).textTheme, data = _data;
    Widget field(TextEditingController c, String name) => TextFormField(
          controller: c,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(labelText: s('t_$name'), helperText: s('t_${name}_help'), helperMaxLines: 3, suffixText: s('t_${name}_unit')),
          validator: (v) => name == 'isf' && _icr.text.trim().isEmpty && v!.trim().isEmpty
              ? s('required')
              : number(s, data?.range(name)?.$1 ?? 0.1, data?.range(name)?.$2 ?? 999, optional: true)(v),
        );
    return Scaffold(
      appBar: AppBar(title: Text(s('therapy'))),
      body: _error != null
          ? Failed(code: _error!, onRetry: () => _load(check: true))
          : data == null
              ? const Center(child: CircularProgressIndicator())
              : PageBody(children: [
                  Text(widget.patient.name, style: t.headlineSmall),
                  if (data.suggestions.isNotEmpty) ...[
                    Text(s('t_pending'), style: t.titleLarge),
                    Text(s('t_pending_help')),
                    for (final x in data.suggestions)
                      _SuggestionCard(x, key: ValueKey(x.id), range: data.range(x.parameter), onApprove: _approve, onReject: _reject),
                    if (widget.readings.isNotEmpty) GlucoseChart(readings: widget.readings, limits: widget.limits, days: widget.days),
                  ] else if (_check case final c?)
                    Card(
                      margin: EdgeInsets.zero,
                      child: ListTile(leading: const Icon(Icons.info_outline), title: Text(s('t_$c'))),
                    ),
                  Text(s('t_current'), style: t.titleLarge),
                  Form(
                    key: _form,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 16, children: [
                      field(_icr, 'icr'),
                      field(_isf, 'isf'),
                      ActionButton(label: s('save'), onPressed: _save),
                    ]),
                  ),
                  if (data.history.isNotEmpty) ...[
                    Text(s('t_history'), style: t.titleLarge),
                    for (final h in data.history) TherapyLine(h),
                  ],
                ]),
    );
  }
}

class _SuggestionCard extends StatefulWidget {
  const _SuggestionCard(this.suggestion, {super.key, required this.range, required this.onApprove, required this.onReject});
  final Suggestion suggestion;
  final (double, double)? range;
  final Future<void> Function(Suggestion x, double value) onApprove;
  final Future<void> Function(Suggestion x, String note) onReject;
  @override
  State<_SuggestionCard> createState() => _SuggestionCardState();
}

class _SuggestionCardState extends State<_SuggestionCard> {
  final _form = GlobalKey<FormState>();
  late final _value = TextEditingController(text: plain(widget.suggestion.proposed));
  final _note = TextEditingController();

  @override
  void dispose() {
    _value.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context), t = Theme.of(context).textTheme, x = widget.suggestion;
    final after = x.parameter == 'icr' ? 'meal' : 'correction';
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _form,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 12, children: [
            Text(ltr('${x.parameter.toUpperCase()}: ${plain(x.current)} → ${plain(x.proposed)}'), style: t.headlineSmall),
            Text(s(x.proposed < x.current ? 't_more_insulin' : 't_less_insulin')),
            Text(s('t_why_$after', {'a': '${x.cases.length}', 'b': '${x.high}', 'c': '${x.low}'})),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(s('t_cases', {'a': '${x.cases.length}'})),
              children: [
                for (final c in x.cases)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(switch (c.result) { 'high' => Icons.arrow_upward, 'low' => Icons.arrow_downward, _ => Icons.check }),
                    title: Text('${ltr('${c.before == null ? '' : '${plain(c.before!)} → '}${c.value} mg/dL')} · ${s('t_r_${after}_${c.result}')}'),
                    subtitle: Text([
                      if (c.carbs != null) s('grams', {'a': plain(c.carbs!)}),
                      s('n_units', {'a': plain(c.units)}),
                      fmtDay(context, c.at),
                      fmtTime(context, c.at),
                    ].join(' · ')),
                  ),
              ],
            ),
            Text(s('t_rules_by', {'a': x.rulesBy, 'b': x.rulesOn}), style: t.bodySmall),
            TextFormField(
              controller: _value,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(labelText: s('t_value'), suffixText: s('t_${x.parameter}_unit')),
              validator: number(s, widget.range?.$1 ?? 0.1, widget.range?.$2 ?? 999),
            ),
            ActionButton(
                label: s('advice_approve'),
                onPressed: () async {
                  if (_form.currentState!.validate()) await widget.onApprove(x, parseNumber(_value.text)!);
                }),
            const Divider(),
            TextField(controller: _note, maxLength: 500, decoration: InputDecoration(labelText: s('t_note'))),
            ActionButton(label: s('advice_reject'), outlined: true, onPressed: () => widget.onReject(x, _note.text)),
          ]),
        ),
      ),
    );
  }
}
