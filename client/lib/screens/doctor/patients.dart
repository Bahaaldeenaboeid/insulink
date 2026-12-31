import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../api.dart';
import '../../app_state.dart';
import '../../models.dart';
import '../../strings.dart';
import '../../widgets.dart';
import '../notifications.dart';
import 'listing.dart';
import 'patient.dart';
import 'plan_form.dart';

/// Dashboard pages are wide: the physician works in a browser (SRS 4.1).
class WidePage extends StatelessWidget {
  const WidePage({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1200),
            child: ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: children.length,
              separatorBuilder: (_, _) => const SizedBox(height: 16),
              itemBuilder: (_, i) => children[i],
            ),
          ),
        ),
      );
}

/// Always an icon and words, never colour alone (SRS 4.1).
class AttentionBadge extends StatelessWidget {
  const AttentionBadge(this.attention, {super.key});
  final String attention;
  @override
  Widget build(BuildContext context) {
    final (icon, color) = switch (attention) {
      'critical' => (Icons.warning, const Color(0xFFB71C1C)),
      'needs_review' => (Icons.flag, const Color(0xFF9A4A00)),
      'limits_not_set' => (Icons.tune, const Color(0xFF455A64)),
      _ => (Icons.check, const Color(0xFF1B5E20)),
    };
    return Chip(
      avatar: Icon(icon, size: 18, color: Colors.white),
      label: Text(S.of(context)('at_$attention'), style: const TextStyle(color: Colors.white)),
      backgroundColor: color,
      side: BorderSide.none,
    );
  }
}

/// All patients of the physician; critical ones first (FR-16).
class PatientsScreen extends StatefulWidget {
  const PatientsScreen({super.key});
  @override
  State<PatientsScreen> createState() => _PatientsScreenState();
}

class _PatientsScreenState extends State<PatientsScreen> {
  List<DoctorPatient>? _patients;
  List<WaitingRequest> _requests = const [];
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
    try {
      final api = AppState.of(context).api, waiting = api.requests()..ignore();
      final p = await api.patients(), requests = await waiting;
      if (mounted) {
        setState(() {
          _patients = p;
          _requests = requests;
          _error = null;
        });
      }
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.code);
    }
  }

  Future<void> _add() async {
    final p = await Navigator.of(context).push<DoctorPatient>(MaterialPageRoute(builder: (_) => const PlanFormScreen()));
    if (p == null || !mounted) return;
    _load();
    await showDialog(
      context: context,
      barrierDismissible: false, // the code is shown only here
      builder: (c) => AlertDialog(
        title: Text(S.of(c)('code_title')),
        scrollable: true,
        content: Column(mainAxisSize: MainAxisSize.min, spacing: 16, children: [
          Text(p.name),
          SelectableText(p.code!, textDirection: TextDirection.ltr, style: Theme.of(c).textTheme.displaySmall),
          Text(S.of(c)('code_help')),
        ]),
        actions: [
          TextButton(onPressed: () => Clipboard.setData(ClipboardData(text: p.code!)), child: Text(MaterialLocalizations.of(c).copyButtonLabel)),
          FilledButton(onPressed: () => Navigator.pop(c), child: Text(S.of(c)('ok'))),
        ],
      ),
    );
  }

  Future<void> _accept(WaitingRequest r) async {
    final s = S.of(context), messenger = ScaffoldMessenger.of(context);
    final done = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => PlanFormScreen(request: r)));
    if (done == true) messenger.showSnackBar(SnackBar(content: Text(s('request_accepted_done', {'a': r.name}))));
    if (mounted) await _load();
  }

  Future<void> _decline(WaitingRequest r) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(S.of(c)('decline')),
        content: Text(S.of(c)('decline_sure', {'a': r.name})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(S.of(c)('cancel'))),
          FilledButton(key: const ValueKey('decline_yes'), onPressed: () => Navigator.pop(c, true), child: Text(S.of(c)('decline'))),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    try {
      await AppState.of(context).api.declineRequest(r.id);
    } on ApiError catch (e) {
      if (mounted) showError(context, e);
    }
    if (mounted) await _load();
  }

  Future<void> _open(DoctorPatient p) async {
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => p.status == 'active' ? PatientScreen(patient: p) : PlanFormScreen(patient: p)));
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context), app = AppState.of(context), red = Theme.of(context).colorScheme.error;
    final patients = _patients;
    return Scaffold(
      appBar: AppBar(title: Text(s('patients')), actions: [
        NotificationBell(onClosed: _load),
        IconButton(icon: const Icon(Icons.refresh), tooltip: s('refresh'), onPressed: _load),
        const ThemeButton(),
        const LanguageButton(),
        IconButton(icon: const Icon(Icons.logout), tooltip: s('sign_out'), onPressed: app.api.signOut),
      ]),
      floatingActionButton:
          FloatingActionButton.extended(onPressed: _add, icon: const Icon(Icons.person_add), label: Text(s('add_patient'))),
      body: _error != null
          ? Failed(code: _error!, onRetry: _load)
          : patients == null
              ? const Center(child: CircularProgressIndicator())
              : WidePage(children: [
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: OutlinedButton.icon(
                        icon: const Icon(Icons.badge_outlined),
                        label: Text(s('listing')),
                        onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ListingScreen()))),
                  ),
                  if (_requests.isNotEmpty) Text(s('requests'), style: Theme.of(context).textTheme.titleLarge),
                  for (final r in _requests)
                    Card(
                      margin: EdgeInsets.zero,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
                          Text(r.name, style: Theme.of(context).textTheme.titleMedium),
                          Text('${fmtDay(context, r.at)} · ${fmtTime(context, r.at)}'),
                          if (r.message case final m?) Text(m),
                          Wrap(spacing: 12, runSpacing: 8, children: [
                            FilledButton(onPressed: () => _accept(r), child: Text(s('accept'))),
                            OutlinedButton(onPressed: () => _decline(r), child: Text(s('decline'))),
                          ]),
                        ]),
                      ),
                    ),
                  if (_requests.isNotEmpty) Text(s('patients'), style: Theme.of(context).textTheme.titleLarge),
                  if (patients.isEmpty) Text(s('no_patients'), textAlign: TextAlign.center),
                  for (final p in patients)
                    Card(
                      margin: EdgeInsets.zero,
                      child: ListTile(
                        enabled: p.status != 'ended',
                        onTap: () => _open(p),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        title: Text(p.name, style: Theme.of(context).textTheme.titleMedium),
                        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 4, children: [
                          Text(p.status != 'active'
                              ? s('st_${p.status}')
                              : p.lastEntry == null
                                  ? s('no_entries')
                                  : s('last_entry', {'a': '${fmtDay(context, p.lastEntry!)} · ${fmtTime(context, p.lastEntry!)}'})),
                          if (p.openAlerts > 0) Text(s('to_review', {'a': '${p.openAlerts}'})),
                          if (p.pending > 0) Text(s('t_waiting', {'a': '${p.pending}'})),
                          if (p.endsSoon)
                            Row(spacing: 4, children: [
                              Icon(Icons.event_busy, size: 18, color: red),
                              Flexible(child: Text(s('ends_soon', {'a': fmtDay(context, p.plan.end!)}), style: TextStyle(color: red))),
                            ]),
                          if (p.attention case final a?) AttentionBadge(a),
                        ]),
                        trailing: const Icon(Icons.chevron_right),
                      ),
                    ),
                  const SizedBox(height: 64), // room for the button
                ]),
    );
  }
}
