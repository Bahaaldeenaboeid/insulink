import 'dart:async';

import 'package:flutter/material.dart';

import '../api.dart';
import '../app_state.dart';
import '../models.dart';
import '../strings.dart';
import '../widgets.dart';
import 'doctor/patient.dart';

/// The bell with the number of unread notifications. Looks for new ones every minute while it is on the screen.
class NotificationBell extends StatefulWidget {
  const NotificationBell({super.key, required this.onClosed});

  /// The list was closed: what it was about may have changed the page behind it.
  final VoidCallback onClosed;
  @override
  State<NotificationBell> createState() => _NotificationBellState();
}

class _NotificationBellState extends State<NotificationBell> with WidgetsBindingObserver {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _look());
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => _look());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _look();
  }

  Future<void> _look() async {
    final life = WidgetsBinding.instance.lifecycleState;
    if (!mounted || (life != null && life != AppLifecycleState.resumed)) return;
    try {
      await AppState.of(context).loadNotifications();
    } on ApiError {
      // tried again in a minute; the list itself shows errors
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context), unread = AppState.of(context).unread;
    return IconButton(
      icon: Badge(isLabelVisible: unread > 0, label: Text('$unread'), child: const Icon(Icons.notifications_outlined)),
      tooltip: unread > 0 ? s('n_unread', {'a': '$unread'}) : s('notifications'),
      onPressed: () async {
        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NotificationsScreen()));
        if (mounted) widget.onClosed();
      },
    );
  }
}

/// Everything that happened, newest first (FR-22).
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});
  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  String? _error;
  bool _started = false, _opening = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _load();
    }
  }

  Future<void> _load() async {
    try {
      await AppState.of(context).loadNotifications();
      if (mounted) setState(() => _error = null);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.code);
    }
  }

  Future<void> _read(List<AppNotification> list) async {
    try {
      await AppState.of(context).readNotifications(list);
    } on ApiError catch (e) {
      if (mounted) showError(context, e);
    }
  }

  /// The patient finds the news on the home page, the physician on the page of the patient.
  Future<void> _open(AppNotification n) async {
    if (_opening) return;
    _opening = true;
    try {
      final app = AppState.of(context);
      if (!n.read) await _read([n]);
      if (!mounted) return;
      if (n.patientId == null) return closePage(context);
      final p = (await app.api.patients()).where((p) => p.id == n.patientId && p.status == 'active').firstOrNull;
      if (!mounted) return;
      if (p == null) return showError(context, ApiError('not_your_patient'));
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => PatientScreen(patient: p)));
    } on ApiError catch (e) {
      if (mounted) showError(context, e);
    } finally {
      _opening = false;
    }
  }

  static IconData _icon(String type) => switch (type) {
        'critical_alert' => Icons.warning,
        'data_delivered' => Icons.move_to_inbox,
        'suggestion_new' || 'therapy_changed' => Icons.calculate_outlined,
        'advice_approved' => Icons.tips_and_updates_outlined,
        'patient_joined' || 'request_new' => Icons.person_add,
        'request_accepted' => Icons.event_available,
        'request_declined' => Icons.event_busy,
        'listing_approved' => Icons.verified_outlined,
        'price_accepted' => Icons.payments_outlined,
        'care_plan_changed' || 'care_plan_ended' => Icons.event_note,
        _ => Icons.notifications_outlined,
      };

  @override
  Widget build(BuildContext context) {
    final s = S.of(context), app = AppState.of(context), colors = Theme.of(context).colorScheme;
    final list = app.notifications;
    final unread = [...?list?.where((n) => !n.read)];
    return Scaffold(
      appBar: AppBar(title: Text(s('notifications')), actions: [const LanguageButton()]),
      body: _error != null
          ? Failed(code: _error!, onRetry: _load)
          : list == null
              ? const Center(child: CircularProgressIndicator())
              : PageBody(children: [
                  if (unread.isNotEmpty)
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: TextButton.icon(
                          onPressed: () => _read(unread), icon: const Icon(Icons.done_all), label: Text(s('n_read_all'))),
                    ),
                  if (list.isEmpty) Text(s('n_none'), textAlign: TextAlign.center),
                  for (final n in list)
                    Card(
                      margin: EdgeInsets.zero,
                      shape: n.read
                          ? null
                          : RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16), side: BorderSide(color: colors.primary, width: 2)),
                      child: ListTile(
                        leading: Icon(_icon(n.type), color: n.type == 'critical_alert' ? colors.error : null),
                        title: Text(
                            s(texts.containsKey('n_${n.type}') ? 'n_${n.type}' : 'n_other', {'a': n.patientName ?? ''}),
                            style: n.read ? null : const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text('${fmtDay(context, n.at)} · ${fmtTime(context, n.at)}'),
                        // a word, not only a colour (SRS 4.1)
                        trailing: n.read ? null : Text(s('n_new'), style: TextStyle(color: colors.primary)),
                        onTap: () => _open(n),
                      ),
                    ),
                ]),
    );
  }
}
