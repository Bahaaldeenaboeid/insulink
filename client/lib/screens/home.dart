import 'package:flutter/material.dart';

import '../api.dart';
import '../app_state.dart';
import '../models.dart';
import '../strings.dart';
import '../widgets.dart';
import 'join.dart';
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
  ({Reading? last, CarePlan? plan})? _data;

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
      Reading? last;
      for (final day in [now, DateTime(now.year, now.month, now.day - 1)]) {
        last ??= (await api.timeline(day)).expand((h) => h).lastOrNull;
      }
      final data = (last: last, plan: await plan);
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
        const LanguageButton(),
        IconButton(icon: const Icon(Icons.logout), tooltip: s('sign_out'), onPressed: app.api.signOut),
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
                          Text('${s(r.context)} · ${fmtDay(context, r.at)} · ${fmtTime(context, r.at)}'),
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
                  OutlinedButton.icon(
                    onPressed: () => _open(const TimelineScreen()),
                    icon: const Icon(Icons.view_timeline_outlined),
                    label: Text(s('timeline')),
                  ),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
                        Text(s('care_plan'), style: titles),
                        if (data.plan case final p?)
                          PlanDetails(p)
                        else ...[
                          Text(s('no_plan')),
                          OutlinedButton(onPressed: () => _open(const JoinScreen()), child: Text(s('join'))),
                        ],
                      ]),
                    ),
                  ),
                ]),
    );
  }
}
