import 'dart:async';

import 'package:flutter/material.dart';

import '../../api.dart';
import '../../app_state.dart';
import '../../models.dart';
import '../../strings.dart';
import '../../widgets.dart';
import 'advice.dart';
import 'charts.dart';
import 'patients.dart' show WidePage;
import 'plan_form.dart';
import 'report.dart';
import 'settings.dart';
import 'therapy.dart';

typedef _Data = ({List<Reading> readings, int waiting, DateTime? next, Limits? limits});

/// One patient: charts, every delivered reading, and the way to the report, limits and instructions (FR-16).
class PatientScreen extends StatefulWidget {
  const PatientScreen({super.key, required this.patient});
  final DoctorPatient patient;
  @override
  State<PatientScreen> createState() => _PatientScreenState();
}

class _PatientScreenState extends State<PatientScreen> {
  int _days = 14;
  _Data? _data;
  ({Set<String>? ids})? _unusual; // null = still loading; ids null = not enough data yet
  String? _error;
  bool _started = false;

  String get _id => widget.patient.id!;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _load();
    }
  }

  Future<void> _load() async {
    final api = AppState.of(context).api, days = _days;
    setState(() => _error = null);
    try {
      _loadUnusual(api);
      final (r, limits) = await (api.patientReadings(_id, days), api.limits(_id)).wait;
      if (!mounted || days != _days) return; // another period was chosen meanwhile
      setState(() => _data = (readings: r.readings, waiting: r.waiting, next: r.next, limits: limits));
    } on ParallelWaitError<dynamic, (AsyncError?, AsyncError?)> catch (e) {
      final first = (e.errors.$1 ?? e.errors.$2)?.error;
      if (mounted) setState(() => _error = first is ApiError ? first.code : 'unknown');
    }
  }

  /// Slower than the rest on a small server, so the page does not wait for it.
  Future<void> _loadUnusual(Api api) async {
    try {
      final ids = await api.unusual(_id);
      if (mounted) setState(() => _unusual = (ids: ids));
    } on ApiError {
      // only a hint: the page works without it
    }
  }

  Future<void> _open(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    if (mounted) await _load();
  }

  Future<void> _review(Reading r) async {
    try {
      await AppState.of(context).api.markReviewed(_id, r.id);
      if (mounted) await _load();
    } on ApiError catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context), data = _data, unusual = _unusual?.ids ?? const <String>{};
    return Scaffold(
      appBar: AppBar(title: Text(widget.patient.name), actions: [
        IconButton(icon: const Icon(Icons.refresh), tooltip: s('refresh'), onPressed: _load),
        const ThemeButton(),
        const LanguageButton(),
      ]),
      body: _error != null
          ? Failed(code: _error!, onRetry: _load)
          : data == null
              ? const Center(child: CircularProgressIndicator())
              : WidePage(children: [
                  Wrap(spacing: 12, runSpacing: 12, children: [
                    FilledButton.icon(
                        onPressed: () => _open(ReportScreen(patient: widget.patient)),
                        icon: const Icon(Icons.summarize_outlined),
                        label: Text(s('report'))),
                    for (final (icon, label, screen) in [
                      (Icons.tips_and_updates_outlined, 'advice', AdviceScreen(patient: widget.patient)),
                      (Icons.calculate_outlined, 'therapy',
                          TherapyScreen(patient: widget.patient, readings: data.readings, limits: data.limits, days: _days)),
                      (Icons.tune, 'limits', LimitsScreen(patientId: _id, limits: data.limits)),
                      (Icons.chat_outlined, 'rules', RulesScreen(patientId: _id)),
                      (Icons.event_note, 'care_plan', PlanFormScreen(patient: widget.patient)),
                    ])
                      OutlinedButton.icon(onPressed: () => _open(screen), icon: Icon(icon), label: Text(s(label))),
                  ]),
                  if (data.limits == null)
                    Card(margin: EdgeInsets.zero, child: ListTile(leading: const Icon(Icons.warning_amber), title: Text(s('no_limits')))),
                  if (data.waiting > 0 && data.next != null)
                    Text(s('waiting', {'a': '${data.waiting}', 'b': '${fmtDay(context, data.next!)} · ${fmtTime(context, data.next!)}'})),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: SegmentedButton<int>(
                      showSelectedIcon: false,
                      segments: [for (final d in [7, 14, 30, 90]) ButtonSegment(value: d, label: Text(s('days', {'a': '$d'})))],
                      selected: {_days},
                      onSelectionChanged: (v) {
                        _days = v.first;
                        _load();
                      },
                    ),
                  ),
                  if (data.readings.isEmpty)
                    Text(s('no_readings'))
                  else ...[
                    if (data.limits case final l?) LimitShares(readings: data.readings, limits: l),
                    GlucoseChart(readings: data.readings, limits: data.limits, days: _days, unusual: unusual),
                    GlucoseChart(readings: data.readings, limits: data.limits, unusual: unusual),
                    Text(s('readings'), style: Theme.of(context).textTheme.titleLarge),
                    if (_unusual case final u?) Text(s(u.ids == null ? 'unusual_off' : 'unusual_on')),
                    for (final r in data.readings)
                      _ReadingRow(r, unusual: unusual.contains(r.id), onReview: () => _review(r)),
                  ],
                ]),
    );
  }
}

class _ReadingRow extends StatelessWidget {
  const _ReadingRow(this.r, {required this.unusual, required this.onReview});
  final Reading r;
  final bool unusual;
  final VoidCallback onReview;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    Widget detail(IconData icon, Iterable<String?> parts) => Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
          Icon(icon, size: 18),
          Expanded(child: Text(parts.nonNulls.join(' · '))),
        ]);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 12, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 4, children: [
              Wrap(spacing: 10, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                GlucoseValue(r),
                if (unusual) Chip(avatar: const Icon(Icons.auto_graph, size: 18), label: Text(s('unusual'))),
              ]),
              Text('${fmtDay(context, r.at)} · ${fmtTime(context, r.at)} · ${s(r.context)} · ${s('src_${r.source}')}'),
              for (final m in r.meals)
                detail(Icons.restaurant, [m.description, m.portion, if (m.carbs != null) s('grams', {'a': plain(m.carbs!)})]),
              for (final i in r.insulin) detail(Icons.vaccines_outlined, [s(i.kind!), s('n_units', {'a': plain(i.units!)})]),
              if (r.exercise case final x?) detail(Icons.directions_walk, [x.type, s('min', {'a': '${x.minutes}'})]),
              if (r.note != null) detail(Icons.notes, [r.note]),
            ]),
          ),
          if (r.alerts.isNotEmpty)
            r.needsReview
                ? OutlinedButton(onPressed: onReview, child: Text(s('review')))
                : Row(spacing: 4, children: [const Icon(Icons.done_all, size: 18), Text(s('reviewed'))]),
        ]),
      ),
    );
  }
}
