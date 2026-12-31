import 'package:flutter/material.dart';

import '../api.dart';
import '../app_state.dart';
import '../models.dart';
import '../strings.dart';
import '../widgets.dart';

/// Search and filter the approved physicians, then send one of them a request.
class DoctorsScreen extends StatefulWidget {
  const DoctorsScreen({super.key});
  @override
  State<DoctorsScreen> createState() => _DoctorsScreenState();
}

class _DoctorsScreenState extends State<DoctorsScreen> {
  final _search = TextEditingController();
  String? _governorate, _specialty; // null = all
  List<Doctor>? _doctors;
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

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final list = await AppState.of(context).api.doctors();
      if (mounted) {
        setState(() {
          _doctors = list;
          _error = null;
        });
      }
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.code);
    }
  }

  Future<void> _open(Doctor d) async {
    final sent = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => DoctorScreen(d)));
    if (sent == true && mounted) closePage(context);
  }

  Widget _filter(String label, String? value, List<String> items, void Function(String?) set) {
    final s = S.of(context);
    return DropdownButtonFormField<String?>(
      isExpanded: true,
      initialValue: value,
      decoration: InputDecoration(labelText: s(label)),
      items: [for (final i in [null, ...items]) DropdownMenuItem(value: i, child: Text(s(i == null ? 'all' : '${label}_$i')))],
      onChanged: (v) => setState(() => set(v)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context), doctors = _doctors, words = simpleWords(_search.text);
    final found = [
      for (final d in doctors ?? const <Doctor>[])
        if ((_governorate == null || d.governorate == _governorate) &&
            (_specialty == null || d.specialty == _specialty) &&
            simpleWords('${d.name} ${d.workplace}').contains(words))
          d
    ];
    return Scaffold(
      appBar: AppBar(title: Text(s('find_doctor'))),
      body: _error != null
          ? Failed(code: _error!, onRetry: _load)
          : doctors == null
              ? const Center(child: CircularProgressIndicator())
              : PageBody(children: [
                  TextField(
                    controller: _search,
                    decoration: InputDecoration(labelText: s('doctor_search'), prefixIcon: const Icon(Icons.search)),
                    onChanged: (_) => setState(() {}),
                  ),
                  // only what exists can be chosen
                  _filter('governorate', _governorate, [for (final g in governorates) if (doctors.any((d) => d.governorate == g)) g],
                      (v) => _governorate = v),
                  _filter('specialty', _specialty, [for (final x in specialties) if (doctors.any((d) => d.specialty == x)) x],
                      (v) => _specialty = v),
                  Text(found.isEmpty ? s('doctors_none') : s('doctors_found', {'a': '${found.length}'})),
                  for (final d in found)
                    Card(
                      margin: EdgeInsets.zero,
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        leading: const Icon(Icons.medical_services_outlined),
                        title: Text(d.name, style: Theme.of(context).textTheme.titleMedium),
                        subtitle: Text('${s('specialty_${d.specialty}')}\n${d.workplace} · ${s('governorate_${d.governorate}')}'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _open(d),
                      ),
                    ),
                ]),
    );
  }
}

/// One physician, and the request. The physician sees the name and the note, no readings.
class DoctorScreen extends StatefulWidget {
  const DoctorScreen(this.doctor, {super.key});
  final Doctor doctor;
  @override
  State<DoctorScreen> createState() => _DoctorScreenState();
}

class _DoctorScreenState extends State<DoctorScreen> {
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final s = S.of(context), messenger = ScaffoldMessenger.of(context), note = _note.text.trim();
    await AppState.of(context).api.sendRequest(widget.doctor.id, note.isEmpty ? null : note);
    messenger.showSnackBar(SnackBar(content: Text(s('request_sent', {'a': widget.doctor.name}))));
    if (mounted) closePage(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context), d = widget.doctor;
    return Scaffold(
      appBar: AppBar(title: Text(d.name)),
      body: PageBody(children: [
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
              Text(s('specialty_${d.specialty}'), style: Theme.of(context).textTheme.titleMedium),
              Text('${d.workplace} · ${s('governorate_${d.governorate}')}'),
              if (d.about case final about?) Text(about),
            ]),
          ),
        ),
        TextField(
          controller: _note,
          maxLength: 300,
          minLines: 2,
          maxLines: 5,
          decoration: InputDecoration(labelText: s('request_note')),
        ),
        Text(s('request_help')),
        ActionButton(key: const ValueKey('send'), label: s('request_send'), onPressed: _send),
      ]),
    );
  }
}
