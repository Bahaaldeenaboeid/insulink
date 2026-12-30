import 'package:flutter/material.dart';

import '../api.dart';
import '../app_state.dart';
import '../models.dart';
import '../strings.dart';
import '../widgets.dart';
import 'ai_entry.dart';
import 'alarms.dart';
import 'doctors.dart';
import 'join.dart';
import 'notifications.dart';
import 'reading_form.dart';
import 'timeline.dart';

/// Last reading, care plan, and the way to a new reading.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _started = false;
  String? _error;
  ({Reading? last, CarePlan? plan, CareRequest? request, List<MyAdvice> advice, List<Therapy> therapy})? _data;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _load();
    }
  }

  Future<void> _load() async {
    final api = AppState.of(context).api;
    try {
      final now = DateTime.now();
      final plan = api.carePlan()..ignore(); // its error is handled where it is awaited
      final advice = api.myAdvice()..ignore(), therapy = api.myTherapy()..ignore();
      final request = api.careRequest()..ignore();
      Reading? last;
      for (final day in [now, DateTime(now.year, now.month, now.day - 1)]) {
        last ??= (await api.timeline(day)).expand((h) => h).lastOrNull;
      }
      final data = (last: last, plan: await plan, request: await request, advice: await advice, therapy: await therapy);
      if (!mounted) return;
      setState(() {
        _data = data;
        _error = null;
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      if (_data == null) {
        setState(() => _error = e.code);
      } else {
        showError(context, e);
      }
    }
  }

  Future<void> _open(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    if (mounted) await _load();
  }

  Future<void> _takeBack() async {
    try {
      await AppState.of(context).api.takeRequestBack();
    } on ApiError catch (e) {
      if (mounted) showError(context, e);
    }
    if (mounted) await _load();
  }

  Future<void> _acceptPrice(CarePlan p) async {
    try {
      await AppState.of(context).api.acceptPrice(p);
    } on ApiError catch (e) {
      if (mounted) showError(context, e);
    }
    if (mounted) await _load(); // also after an error: shows the newest price
  }

  /// Consent can be withdrawn at any time and applies at once (FR-PRV-001).
  Future<void> _aiConsent(bool on) async {
    if (on) {
      await agreeToAi(context);
      return;
    }
    try {
      await AppState.of(context).setAiConsent(false);
    } on ApiError catch (e) {
      if (mounted) showError(context, e);
    }
  }

  void _retry() {
    setState(() => _error = null);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context), app = AppState.of(context), titles = Theme.of(context).textTheme.titleMedium;
    final data = _data;
    return Scaffold(
      appBar: AppBar(title: Text(s('hello', {'a': app.name})), actions: [
        NotificationBell(onClosed: _load),
        const ThemeButton(),
        IconButton(icon: const Icon(Icons.logout), tooltip: s('sign_out'), onPressed: app.signOut),
      ]),
      body: _error != null
          ? Failed(code: _error!, onRetry: _retry)
          : data == null
              ? const Center(child: CircularProgressIndicator())
              : PageBody(children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
                        Text(s('last_reading'), style: titles),
                        if (data.last case final r?) ...[
                          GlucoseValue(r, large: true),
                          Text('${s(r.check)} · ${fmtDay(context, r.at)} · ${fmtTime(context, r.at)}'),
                        ] else
                          Text(s('no_recent')),
                      ]),
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: () => _open(const ReadingFormScreen()),
                    icon: const Icon(Icons.add),
                    label: Text(s('new_reading')),
                  ),
                  Row(spacing: 12, children: [
                    Expanded(
                      child: FilledButton.tonalIcon(
                          onPressed: () => _open(const ReadingFormScreen(start: StartWith.voice)),
                          icon: const Icon(Icons.mic),
                          label: Text(s('voice'))),
                    ),
                    Expanded(
                      child: FilledButton.tonalIcon(
                          onPressed: () => _open(const ReadingFormScreen(start: StartWith.photo)),
                          icon: const Icon(Icons.photo_camera),
                          label: Text(s('photo'))),
                    ),
                  ]),
                  OutlinedButton.icon(
                    onPressed: () => _open(const TimelineScreen()),
                    icon: const Icon(Icons.view_timeline_outlined),
                    label: Text(s('timeline')),
                  ),
                  if (app.devices.alarms != null)
                    Card(
                      child: ListTile(
                        leading: Icon(app.alarmProblem == null ? Icons.alarm : Icons.notifications_off),
                        title: Text(s('alarms')),
                        subtitle: Text(switch (app.alarmProblem) {
                          final p? => s(p),
                          _ when app.alarms.any((a) => a.on) =>
                            [for (final a in app.alarms.where((a) => a.on)) alarmTime(context, a)].join(' · '),
                          _ => s('alarms_none'),
                        }),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _open(const AlarmsScreen()),
                      ),
                    ),
                  if (data.advice.isNotEmpty)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
                          Text(s('my_advice'), style: titles),
                          for (final a in data.advice)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(adviceIcon(a.category)),
                              title: Text(a.message),
                              subtitle: Text('${a.physician} · ${fmtDay(context, a.at)}'),
                            ),
                          Text(s('my_advice_note'), style: Theme.of(context).textTheme.bodySmall),
                        ]),
                      ),
                    ),
                  if (data.therapy.isNotEmpty)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
                          Text(s('my_therapy'), style: titles),
                          TherapyLine(data.therapy.first, large: true),
                          Text(s('my_therapy_help'), style: Theme.of(context).textTheme.bodySmall),
                          Text(s('my_advice_note'), style: Theme.of(context).textTheme.bodySmall),
                          if (data.therapy.length > 1)
                            ExpansionTile(
                              tilePadding: EdgeInsets.zero,
                              expandedCrossAxisAlignment: CrossAxisAlignment.start,
                              title: Text(s('t_earlier')),
                              children: [
                                for (final h in data.therapy.skip(1))
                                  Padding(padding: const EdgeInsets.only(bottom: 8), child: TherapyLine(h)),
                              ],
                            ),
                        ]),
                      ),
                    ),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
                        Text(s('care_plan'), style: titles),
                        if (data.plan case final p?)
                          ...[
                          PlanDetails(p),
                          if (!p.priceAccepted && p.amount != null)
                            ActionButton(label: s('price_accept'), onPressed: () => _acceptPrice(p)),
                        ] else ...[
                          Text(data.request == null ? s('no_plan') : s('rq_${data.request!.status}', {'a': data.request!.physician})),
                          if (data.request case CareRequest(:final code?))
                            FilledButton(onPressed: () => _open(JoinScreen(code: code)), child: Text(s('show_plan'))),
                          if (const {'waiting', 'accepted'}.contains(data.request?.status))
                            OutlinedButton(onPressed: _takeBack, child: Text(s('request_take_back')))
                          else
                            FilledButton.icon(
                                onPressed: () => _open(const DoctorsScreen()), icon: const Icon(Icons.search), label: Text(s('find_doctor'))),
                          TextButton(onPressed: () => _open(const JoinScreen()), child: Text(s('have_code'))),
                        ],
                      ]),
                    ),
                  ),
                  SwitchListTile(
                    value: app.aiConsent,
                    onChanged: _aiConsent,
                    title: Text(s('ai_switch')),
                    subtitle: Text(s('ai_switch_help')),
                  ),
                ]),
    );
  }
}
