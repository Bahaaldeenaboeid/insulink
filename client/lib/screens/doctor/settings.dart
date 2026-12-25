import 'package:flutter/material.dart';

import '../../api.dart';
import '../../app_state.dart';
import '../../models.dart';
import '../../strings.dart';
import '../../widgets.dart';
import '../reading_form.dart' show number;

/// The limits are the physician's decision; the app offers no values (FR-12, SRS Appendix C).
class LimitsScreen extends StatefulWidget {
  const LimitsScreen({super.key, required this.patientId, required this.limits});
  final String patientId;
  final Limits? limits;
  @override
  State<LimitsScreen> createState() => _LimitsScreenState();
}

class _LimitsScreenState extends State<LimitsScreen> {
  final _form = GlobalKey<FormState>();
  late final _fields = <String, TextEditingController>{
    for (final (key, v) in [
      ('critical_low', widget.limits?.criticalLow),
      ('low', widget.limits?.low),
      ('high', widget.limits?.high),
      ('critical_high', widget.limits?.criticalHigh),
      ('post_meal', widget.limits?.postMeal),
    ])
      key: TextEditingController(text: v == null ? '' : plain(v)),
  };
  bool _wrongOrder = false;

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final v = {for (final f in _fields.entries) f.key: parseNumber(f.value.text)};
    final ordered = v['critical_low']! < v['low']! && v['low']! < v['high']! && v['high']! < v['critical_high']!;
    setState(() => _wrongOrder = !ordered);
    if (!ordered) return;
    final nav = Navigator.of(context);
    await AppState.of(context).api.saveLimits(widget.patientId, {
      for (final k in ['critical_low', 'low', 'high', 'critical_high']) k: v[k],
      'post_meal_high': ?v['post_meal'],
    });
    nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s('limits'))),
      body: Form(
        key: _form,
        child: PageBody(children: [
          Text(s('limits_help')),
          for (final f in _fields.entries)
            TextFormField(
              controller: f.value,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(labelText: s('l_${f.key}'), suffixText: 'mg/dL'),
              validator: number(s, 1, 1500, optional: f.key == 'post_meal'),
            ),
          if (_wrongOrder) Text(s('limits_order'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ActionButton(label: s('save'), onPressed: _save),
        ]),
      ),
    );
  }
}

/// The physician's own messages, shown to the patient word for word (FR-13). The app never writes one (BR-04).
class RulesScreen extends StatefulWidget {
  const RulesScreen({super.key, required this.patientId});
  final String patientId;
  @override
  State<RulesScreen> createState() => _RulesScreenState();
}

class _RulesScreenState extends State<RulesScreen> {
  final _form = GlobalKey<FormState>();
  final _value = TextEditingController(), _message = TextEditingController();
  String _condition = 'above';
  String? _context;
  List<Rule>? _rules;
  String? _error;
  bool _started = false;

  Api get _api => AppState.of(context).api;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _load();
    }
  }

  @override
  void dispose() {
    _value.dispose();
    _message.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await _api.rules(widget.patientId);
      if (mounted) {
        setState(() {
          _rules = r;
          _error = null;
        });
      }
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.code);
    }
  }

  Future<void> _add() async {
    if (!_form.currentState!.validate()) return;
    await _api.addRule(widget.patientId, {
      'condition': _condition,
      'value_mgdl': parseNumber(_value.text),
      'context': _context,
      'message': _message.text.trim(),
    });
    _value.clear();
    _message.clear();
    if (mounted) await _load();
  }

  Future<void> _change(Future<void> action) async {
    try {
      await action;
    } on ApiError catch (e) {
      if (mounted) showError(context, e);
    }
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context), rules = _rules;
    return Scaffold(
      appBar: AppBar(title: Text(s('rules'))),
      body: _error != null
          ? Failed(code: _error!, onRetry: _load)
          : rules == null
              ? const Center(child: CircularProgressIndicator())
              : Form(
                  key: _form,
                  child: PageBody(children: [
                    Text(s('rules_help')),
                    if (rules.isEmpty) Text(s('no_rules')),
                    for (final r in rules)
                      Card(
                        margin: EdgeInsets.zero,
                        child: ListTile(
                          title: Text(r.message),
                          subtitle: Text('${s(r.condition)} ${ltr('${plain(r.value)} mg/dL')} · ${s(r.context ?? 'any_time')}'),
                          leading: Switch(value: r.active, onChanged: (on) => _change(_api.setRuleActive(widget.patientId, r.id, on))),
                          trailing: IconButton(
                              icon: const Icon(Icons.delete_outline),
                              tooltip: s('delete'),
                              onPressed: () => _change(_api.deleteRule(widget.patientId, r.id))),
                        ),
                      ),
                    const Divider(),
                    SegmentedButton<String>(
                      segments: [for (final c in ['above', 'below']) ButtonSegment(value: c, label: Text(s(c)))],
                      selected: {_condition},
                      onSelectionChanged: (v) => setState(() => _condition = v.first),
                    ),
                    TextFormField(
                      controller: _value,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      textDirection: TextDirection.ltr,
                      decoration: InputDecoration(labelText: s('glucose'), suffixText: 'mg/dL'),
                      validator: number(s, 1, 1500),
                    ),
                    DropdownButtonFormField<String?>(
                      isExpanded: true,
                      initialValue: _context,
                      decoration: InputDecoration(labelText: s('context')),
                      items: [
                        for (final c in [null, ...contexts]) DropdownMenuItem(value: c, child: Text(s(c ?? 'any_time')))
                      ],
                      onChanged: (v) => _context = v,
                    ),
                    TextFormField(
                      controller: _message,
                      maxLength: 300,
                      minLines: 2,
                      maxLines: 5,
                      decoration: InputDecoration(labelText: s('message')),
                      validator: (v) => v!.trim().isEmpty ? s('required') : null,
                    ),
                    ActionButton(label: s('add'), onPressed: _add),
                  ]),
                ),
    );
  }
}
