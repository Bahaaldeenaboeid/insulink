import 'package:flutter/material.dart';

import '../alarms.dart';
import '../app_state.dart';
import '../strings.dart';
import '../widgets.dart';

String alarmTime(BuildContext c, CheckAlarm a) => fmtTime(c, DateTime(2024, 1, 1, a.minute ~/ 60, a.minute % 60));

/// The patient's daily check times. They are kept on this phone only.
class AlarmsScreen extends StatefulWidget {
  const AlarmsScreen({super.key});
  @override
  State<AlarmsScreen> createState() => _AlarmsScreenState();
}

class _AlarmsScreenState extends State<AlarmsScreen> {
  // The patient may come back from the phone's settings with a permission changed.
  late final _life = AppLifecycleListener(onResume: () => AppState.of(context).syncAlarms());

  @override
  void initState() {
    super.initState();
    _life;
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  Future<void> _pick([CheckAlarm? old]) async {
    final app = AppState.of(context);
    final start = old == null ? TimeOfDay.now() : TimeOfDay(hour: old.minute ~/ 60, minute: old.minute % 60);
    final t = await showTimePicker(
      context: context,
      initialTime: start,
      builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(alwaysUse24HourFormat: true), child: child!),
    );
    if (t == null) return;
    await app.setAlarm(CheckAlarm(t.hour * 60 + t.minute), replacing: old);
    if (app.alarmStatus == AlarmStatus.blocked || app.alarmStatus == AlarmStatus.late) await app.askAlarmPermission();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context), app = AppState.of(context);
    final problem = app.alarmProblem;
    return Scaffold(
      appBar: AppBar(title: Text(s('alarms'))),
      body: PageBody(children: [
        Text(s('alarms_help')),
        if (problem != null)
          Card(
            color: Theme.of(context).colorScheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 12, children: [
                Row(spacing: 12, children: [const Icon(Icons.notifications_off), Expanded(child: Text(s(problem)))]),
                OutlinedButton(
                  onPressed: app.alarmStatus == AlarmStatus.failed ? app.syncAlarms : app.askAlarmPermission,
                  child: Text(s(app.alarmStatus == AlarmStatus.failed ? 'retry' : 'alarm_allow')),
                ),
              ]),
            ),
          ),
        if (app.alarms.isEmpty) Text(s('alarms_none')),
        for (final a in app.alarms)
          Card(
            child: ListTile(
              leading: Switch(value: a.on, onChanged: (on) => app.setAlarm(CheckAlarm(a.minute, on: on), replacing: a)),
              title: Text(alarmTime(context, a), style: Theme.of(context).textTheme.headlineSmall),
              onTap: () => _pick(a),
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline),
                tooltip: '${s('remove')} ${alarmTime(context, a)}',
                onPressed: () => app.removeAlarm(a),
              ),
            ),
          ),
        FilledButton.icon(onPressed: _pick, icon: const Icon(Icons.add_alarm), label: Text(s('alarm_add'))),
      ]),
    );
  }
}
