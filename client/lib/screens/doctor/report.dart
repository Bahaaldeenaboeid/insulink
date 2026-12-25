import 'dart:convert' show HtmlEscape;

import 'package:flutter/material.dart';

import '../../api.dart';
import '../../app_state.dart';
import '../../models.dart';
import '../../platform/print_stub.dart' if (dart.library.js_interop) '../../platform/print_web.dart';
import '../../strings.dart';
import '../../widgets.dart';
import 'patients.dart' show WidePage;

/// Every abnormal reading of a period with what was recorded before it, and an AI-worded summary (FR-17, FR-18).
class ReportScreen extends StatefulWidget {
  const ReportScreen({super.key, required this.patient});
  final DoctorPatient patient;
  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  DateTimeRange _period = () {
    final today = DateUtils.dateOnly(DateTime.now());
    return DateTimeRange(start: DateUtils.addDaysToDate(today, -6), end: today);
  }();
  Report? _report;
  String? _error;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _load();
    }
  }

  Future<void> _load() async {
    final period = _period;
    setState(() {
      _report = null;
      _error = null;
    });
    try {
      final r = await AppState.of(context).api.report(widget.patient.id!, period.start, period.end, S.of(context).lang);
      if (mounted && period == _period) setState(() => _report = r);
    } on ApiError catch (e) {
      if (mounted && period == _period) setState(() => _error = e.code);
    }
  }

  Future<void> _pick() async {
    final now = DateTime.now();
    final p = await showDateRangePicker(
        context: context, initialDateRange: _period, firstDate: DateUtils.addDaysToDate(now, -365), lastDate: now);
    if (p == null || !mounted) return;
    // the server accepts up to 90 days
    final first = DateUtils.addDaysToDate(p.end, -89);
    _period = DateTimeRange(start: p.start.isBefore(first) ? first : p.start, end: p.end);
    _load();
  }

  String _when(DateTime t) => '${fmtDay(context, t)} · ${fmtTime(context, t)}';
  String _statusText(ReportRow r) => S.of(context)(switch (r.status) {
        GlucoseStatus.veryLow => 's_very_low',
        GlucoseStatus.low => 's_low',
        GlucoseStatus.high => 's_high',
        GlucoseStatus.veryHigh => 's_very_high',
        GlucoseStatus.postMeal => 's_post_meal',
      });

  String _event(ReportEvent e) {
    final s = S.of(context), a = e.amount == null ? null : {'a': plain(e.amount!)};
    return [
      fmtTime(context, e.at),
      if (e.kind == 'insulin') s(e.text) else e.text,
      ?e.portion,
      if (a != null) s(switch (e.kind) { 'meal' => 'grams', 'insulin' => 'n_units', _ => 'min' }, a),
      s('src_${e.source}'),
    ].join(' · ');
  }

  String _summary(Report r) => r.summary ?? S.of(context)(r.summaryStatus == 'no_consent' ? 'sum_no_consent' : 'sum_unavailable');
  String get _periodText => S.of(context)('period', {'a': fmtDay(context, _period.start), 'b': fmtDay(context, _period.end)});
  String _counts(Report r) => S.of(context)(
      'report_counts', {'a': '${r.rows.length}', 'b': '${r.readings}', 'c': '${r.low}', 'd': '${r.high}'});

  void _print(Report r) {
    final s = S.of(context), e = const HtmlEscape().convert;
    String lines(Iterable<String> v) => v.map((x) => '<div>${e(x)}</div>').join();
    final rows = [
      for (final x in r.rows)
        '<tr><td>${e(_when(x.at))}</td><td><b dir="ltr">${e(x.value)}</b> ${e(_statusText(x))}</td>'
            '<td>${e(s(x.context))}<br>${e(s('src_${x.source}'))}</td><td>${lines(x.events.map(_event))}</td>'
            '<td>${lines(x.reasons.map((k) => s('r_$k')))}</td></tr>'
    ].join();
    printHtml('<!doctype html><html lang="${s.lang}" dir="${s.lang == 'ar' ? 'rtl' : 'ltr'}"><head><meta charset="utf-8"><title>${e(s('report'))}</title>'
        '<style>body{font:13px sans-serif}table{border-collapse:collapse;width:100%}th,td{border:1px solid #999;padding:5px;text-align:start;vertical-align:top}'
        'tr{break-inside:avoid}</style></head><body><h2>${e(s('report'))}</h2><p>${e(widget.patient.name)}<br>${e(_periodText)}<br>${e(_counts(r))}</p>'
        '${r.rows.isEmpty ? '' : '<h3>${e(s('summary'))}</h3><p>${e(_summary(r))}</p>${r.summary == null ? '' : '<p><small>${e(s('summary_ai'))}</small></p>'}'}'
        '${r.rows.isEmpty ? '<p>${e(s('none_abnormal'))}</p>' : '<table><tr>${[s('time'), 'mg/dL', s('context'), s('before'), s('reasons')].map((h) => '<th>${e(h)}</th>').join()}</tr>$rows</table>'}'
        '</body></html>');
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context), t = Theme.of(context).textTheme, r = _report;
    return Scaffold(
      appBar: AppBar(title: Text(s('report'))),
      body: _error != null
          ? Failed(code: _error!, onRetry: _load)
          : WidePage(children: [
              Text(widget.patient.name, style: t.headlineSmall),
              Wrap(spacing: 12, runSpacing: 12, children: [
                OutlinedButton.icon(onPressed: _pick, icon: const Icon(Icons.date_range), label: Text(_periodText)),
                if (canPrint)
                  OutlinedButton.icon(
                      onPressed: r == null ? null : () => _print(r), icon: const Icon(Icons.print_outlined), label: Text(s('print'))),
              ]),
              if (r == null)
                const Center(child: CircularProgressIndicator())
              else if (r.rows.isEmpty)
                Text(s('none_abnormal'), style: t.titleMedium)
              else ...[
                Text(_counts(r), style: t.titleMedium),
                Card(
                  margin: EdgeInsets.zero,
                  color: Theme.of(context).colorScheme.secondaryContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
                      Row(spacing: 8, children: [const Icon(Icons.auto_awesome), Text(s('summary'), style: t.titleMedium)]),
                      SelectableText(_summary(r), style: t.bodyLarge),
                      if (r.summary != null) Text(s('summary_ai'), style: t.bodySmall),
                    ]),
                  ),
                ),
                for (final x in r.rows)
                  Card(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
                        Wrap(spacing: 10, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                          Text(ltr(const {'HI', 'LO'}.contains(x.value) ? x.value : '${x.value} mg/dL'), style: t.titleLarge),
                          StatusBadge(x.status),
                          Text('${_when(x.at)} · ${s(x.context)} · ${s('src_${x.source}')}'),
                        ]),
                        Text(s('before'), style: t.labelLarge),
                        if (x.events.isEmpty) Text(s('nothing_before')),
                        for (final e in x.events)
                          Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
                            Icon(
                                switch (e.kind) {
                                  'meal' => Icons.restaurant,
                                  'insulin' => Icons.vaccines_outlined,
                                  'exercise' => Icons.directions_walk,
                                  _ => Icons.notes,
                                },
                                size: 18),
                            Expanded(child: Text(_event(e))),
                          ]),
                        if (x.reasons.isNotEmpty) ...[
                          Text(s('reasons'), style: t.labelLarge),
                          for (final k in x.reasons) Text('• ${s('r_$k')}'),
                        ],
                      ]),
                    ),
                  ),
              ],
            ]),
    );
  }
}
