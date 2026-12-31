import 'package:flutter/material.dart';

import '../../api.dart';
import '../../app_state.dart';
import '../../models.dart';
import '../../strings.dart';
import '../../widgets.dart';

/// Lifestyle advice: the AI drafts it, the physician corrects it and decides. Never insulin or medicines (BR-04).
class AdviceScreen extends StatefulWidget {
  const AdviceScreen({super.key, required this.patient});
  final DoctorPatient patient;
  @override
  State<AdviceScreen> createState() => _AdviceScreenState();
}

class _AdviceScreenState extends State<AdviceScreen> {
  List<Advice>? _items;
  String? _error;
  String? _result; // why there are no new drafts
  bool _started = false;

  String get _id => widget.patient.id!;
  Api get _api => AppState.of(context).api;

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
      final items = await _api.advice(_id);
      if (mounted) {
        setState(() {
          _items = items;
          _error = null;
        });
      }
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.code);
    }
  }

  Future<void> _draft() async {
    setState(() => _result = null);
    final status = await _api.draftAdvice(_id, 'ar'); // the patient reads it, and patients use Arabic
    if (!mounted) return;
    setState(() => _result = status == 'ready' ? null : status);
    await _load();
  }

  /// Also after an error: another window may have decided it already.
  Future<void> _decide(Advice a, String decision, [String? message]) async {
    try {
      await _api.decideAdvice(_id, a.id, decision, message);
    } on ApiError catch (e) {
      if (mounted) showError(context, e);
    }
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context), t = Theme.of(context).textTheme, items = _items;
    final drafts = items?.where((a) => a.message == null) ?? const [], sent = items?.where((a) => a.message != null) ?? const [];
    return Scaffold(
      appBar: AppBar(title: Text(s('advice'))),
      body: _error != null
          ? Failed(code: _error!, onRetry: _load)
          : items == null
              ? const Center(child: CircularProgressIndicator())
              : PageBody(children: [
                  Text(widget.patient.name, style: t.headlineSmall),
                  Text(s('advice_help')),
                  ActionButton(label: s(drafts.isEmpty ? 'advice_draft' : 'advice_draft_again'), onPressed: _draft),
                  if (_result case final r?) Text(s('advice_$r')),
                  if (drafts.isNotEmpty) Text(s('advice_waiting'), style: t.titleLarge),
                  for (final a in drafts) _DraftCard(a, key: ValueKey(a.id), onDecide: _decide),
                  if (sent.isNotEmpty) Text(s('advice_sent'), style: t.titleLarge),
                  for (final a in sent)
                    Card(
                      margin: EdgeInsets.zero,
                      child: ListTile(
                        leading: Icon(adviceIcon(a.category)),
                        title: Text(a.message!),
                        subtitle: Text(fmtDay(context, a.decidedAt!)),
                        trailing: TextButton(onPressed: () => _decide(a, 'withdraw'), child: Text(s('advice_withdraw'))),
                      ),
                    ),
                ]),
    );
  }
}

class _DraftCard extends StatefulWidget {
  const _DraftCard(this.advice, {super.key, required this.onDecide});
  final Advice advice;
  final Future<void> Function(Advice a, String decision, [String? message]) onDecide;
  @override
  State<_DraftCard> createState() => _DraftCardState();
}

class _DraftCardState extends State<_DraftCard> {
  late final _text = TextEditingController(text: widget.advice.draft);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context), t = Theme.of(context).textTheme, a = widget.advice;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 12, children: [
          Row(spacing: 8, children: [
            Icon(adviceIcon(a.category)),
            Expanded(child: Text(s('advice_${a.category}'), style: t.titleMedium)),
            const Icon(Icons.auto_awesome, size: 18),
            Text(s('advice_by_ai')),
          ]),
          TextField(
            controller: _text,
            maxLength: 300,
            minLines: 2,
            maxLines: 6,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: s('advice_text')),
          ),
          Text(s('advice_because'), style: t.labelLarge),
          for (final e in a.evidence)
            Text('• ${ltr(const {'HI', 'LO'}.contains(e.value) ? e.value : '${e.value} mg/dL')} · ${s(e.low ? 's_low' : 's_high')} · '
                '${fmtDay(context, e.at)} · ${fmtTime(context, e.at)}'),
          ActionButton(
              label: s('advice_approve'),
              onPressed: _text.text.trim().isEmpty ? null : () => widget.onDecide(a, 'approve', _text.text.trim())),
          OutlinedButton(onPressed: () => widget.onDecide(a, 'reject'), child: Text(s('advice_reject'))),
        ]),
      ),
    );
  }
}
