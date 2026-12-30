import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../app_state.dart';
import '../../models.dart';
import '../../strings.dart';
import '../../widgets.dart';
import '../reading_form.dart' show number;

/// A new patient, or changes to a care plan: end date, delivery, price, end of care (FR-02 – FR-04).
class PlanFormScreen extends StatefulWidget {
  const PlanFormScreen({super.key, this.patient, this.request});
  final WaitingRequest? request; // accepted with this plan
  final DoctorPatient? patient; // null = a new patient
  @override
  State<PlanFormScreen> createState() => _PlanFormScreenState();
}

class _PlanFormScreenState extends State<PlanFormScreen> {
  final _form = GlobalKey<FormState>();
  late final CarePlan? _plan = widget.patient?.plan;
  final _name = TextEditingController();
  late final _amount = TextEditingController(text: _plan?.amount == null ? '' : plain(_plan!.amount!));
  late DateTime? _end = _plan?.end;
  late String _mode = _plan?.mode ?? 'daily', _currency = _plan?.currency ?? 'ILS', _period = _plan?.period ?? 'per_month';
  late TimeOfDay _time = switch (_plan?.time?.split(':')) {
    [final h, final m] => TimeOfDay(hour: int.parse(h), minute: int.parse(m)),
    _ => const TimeOfDay(hour: 20, minute: 0),
  };
  late final Set<int> _days = {...?_plan?.weekdays};
  late bool _critical = _plan?.criticalNow ?? true;
  bool _dayMissing = false;

  bool get _needsDays => _mode == 'weekdays' || _mode == 'weekly';

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final ok = _form.currentState!.validate();
    setState(() => _dayMissing = _needsDays && _days.isEmpty);
    if (!ok || _dayMissing) return;
    final api = AppState.of(context).api;
    final amount = parseNumber(_amount.text);
    final body = {
      'care_end': _end == null ? null : isoDay(_end!),
      'delivery': {
        'mode': _mode,
        if (_mode != 'realtime') 'time': '${'${_time.hour}'.padLeft(2, '0')}:${'${_time.minute}'.padLeft(2, '0')}',
        if (_needsDays) 'weekdays': _days.toList()..sort(),
      },
      'critical_bypass': _critical,
      'price': amount == null ? null : {'amount': amount, 'currency': _currency, 'period': _period},
    };
    if (widget.patient case final p?) {
      await api.changePlan(p.linkId, body);
      if (mounted) closePage(context);
    } else if (widget.request case final r?) {
      await api.acceptRequest(r.id, {...body, 'patient_name': r.name});
      if (mounted) closePage(context, true);
    } else {
      final added = await api.addPatient({...body, 'patient_name': _name.text.trim()});
      if (mounted) closePage(context, added);
    }
  }

  Future<void> _endCare() async {
    final p = widget.patient!, api = AppState.of(context).api, nav = Navigator.of(context);
    final sure = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        icon: const Icon(Icons.warning_amber),
        title: Text(S.of(c)('end_care')),
        content: Text(S.of(c)('end_care_sure', {'a': p.name})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(S.of(c)('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(S.of(c)('end_care'))),
        ],
      ),
    );
    if (sure != true) return;
    try {
      await api.changePlan(p.linkId, {'end_now': true});
      if (mounted) nav.popUntil((r) => r.isFirst);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context), titles = Theme.of(context).textTheme.titleMedium, now = DateTime.now();
    return Scaffold(
      appBar: AppBar(title: Text(widget.patient?.name ?? widget.request?.name ?? s('add_patient'))),
      body: Form(
        key: _form,
        child: PageBody(children: [
          if (widget.patient == null && widget.request == null)
            TextFormField(
              controller: _name,
              autofocus: true,
              maxLength: 120,
              decoration: InputDecoration(labelText: s('patient_name')),
              validator: (v) => v!.trim().isEmpty ? s('required') : null,
            ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event),
            title: Text(_end == null ? s('open_ended') : fmtDay(context, _end!)),
            subtitle: Text(s('end_date')),
            trailing: Wrap(children: [
              if (_end != null) TextButton(onPressed: () => setState(() => _end = null), child: Text(s('clear'))),
              TextButton(
                onPressed: () async {
                  final first = _end != null && _end!.isBefore(now) ? _end! : now;
                  final d = await showDatePicker(
                      context: context, initialDate: _end ?? now, firstDate: first, lastDate: DateTime(now.year + 5));
                  if (d != null && mounted) setState(() => _end = d);
                },
                child: Text(s('change')),
              ),
            ]),
          ),
          Text(s('when_sent'), style: titles),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final m in ['realtime', 'daily', 'weekdays', 'weekly'])
              ChoiceChip(
                label: Text(s(m)),
                selected: _mode == m,
                onSelected: (_) => setState(() {
                  _mode = m;
                  if (m == 'weekly' && _days.length > 1) _days.clear();
                }),
              ),
          ]),
          if (_needsDays)
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (var d = 0; d < 7; d++) // 0 = Monday; 1 January 2024 was a Monday
                FilterChip(
                  label: Text(DateFormat.EEEE(s.lang).format(DateTime(2024, 1, 1 + d))),
                  selected: _days.contains(d),
                  onSelected: (on) => setState(() {
                    if (_mode == 'weekly') _days.clear();
                    on ? _days.add(d) : _days.remove(d);
                    _dayMissing = false;
                  }),
                ),
            ]),
          if (_dayMissing) Text(s('pick_day'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
          if (_mode != 'realtime') ...[
            OutlinedButton.icon(
              icon: const Icon(Icons.schedule),
              label: Text(s('at_time', {'a': ltr(fmtTime(context, DateTime(2024, 1, 1, _time.hour, _time.minute)))})),
              onPressed: () async {
                final t = await showTimePicker(context: context, initialTime: _time);
                if (t != null && mounted) setState(() => _time = t);
              },
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _critical,
              onChanged: (v) => setState(() => _critical = v),
              title: Text(s('critical_switch')),
            ),
          ],
          Text(s('price_optional'), style: titles),
          Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 12, children: [
            Expanded(
              child: TextFormField(
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: s('price')),
                validator: number(s, 0, 1000000, optional: true),
              ),
            ),
            for (final (label, value, items, set) in [
              ('currency', _currency, {'ILS': 'ILS', 'JOD': 'JOD', 'USD': 'USD'}, (String v) => _currency = v),
              (
                'per',
                _period,
                {for (final p in ['per_month', 'per_week', 'per_care_period']) p: s('p_$p')},
                (String v) => _period = v
              ),
            ])
              Expanded(
                child: DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: value,
                  decoration: InputDecoration(labelText: s(label)),
                  items: [for (final i in items.entries) DropdownMenuItem(value: i.key, child: Text(i.value))],
                  onChanged: (v) => set(v!),
                ),
              ),
          ]),
          if (_plan?.amount != null) Text(s('price_note')),
          ActionButton(label: s(widget.request == null ? 'save' : 'accept'), onPressed: _save),
          if (widget.patient != null)
            OutlinedButton.icon(onPressed: _endCare, icon: const Icon(Icons.person_off_outlined), label: Text(s('end_care'))),
        ]),
      ),
    );
  }
}
