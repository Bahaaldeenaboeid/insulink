import 'package:flutter/material.dart';

import '../api.dart';
import '../app_state.dart';
import '../config.dart';
import '../models.dart';
import '../strings.dart';
import '../widgets.dart';

/// Enter the physician's code, see the plan and price, then accept (FR-03).
class JoinScreen extends StatefulWidget {
  const JoinScreen({super.key, this.code});
  final String? code; // from an accepted request
  @override
  State<JoinScreen> createState() => _JoinScreenState();
}

class _JoinScreenState extends State<JoinScreen> {
  final _form = GlobalKey<FormState>();
  late final _code = TextEditingController(text: widget.code);
  CarePlan? _plan;
  bool _agree = false;

  @override
  void initState() {
    super.initState();
    if (widget.code != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        try {
          await _preview();
        } on ApiError catch (e) {
          if (mounted) showError(context, e); // the button tries again
        }
      });
    }
  }

  String get _clean => _code.text.replaceAll(RegExp(r'[\s-]'), '').toUpperCase();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _preview() async {
    if (!_form.currentState!.validate()) return;
    final plan = await AppState.of(context).api.previewPlan(_clean);
    if (!mounted) return;
    setState(() {
      _plan = plan;
      _agree = false;
    });
  }

  Future<void> _join() async {
    final s = S.of(context), messenger = ScaffoldMessenger.of(context);
    await AppState.of(context).api.join(_clean, Config.consentVersion);
    messenger.showSnackBar(SnackBar(content: Text(s('joined', {'a': _plan!.physician}))));
    if (mounted) closePage(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s('join'))),
      body: Form(
        key: _form,
        child: PageBody(children: [
          if (widget.code == null) Text(s('join_help')),
          if (widget.code == null) TextFormField(
            controller: _code,
            decoration: InputDecoration(labelText: s('code')),
            textCapitalization: TextCapitalization.characters,
            textDirection: TextDirection.ltr,
            autocorrect: false,
            onChanged: (_) {
              if (_plan != null) setState(() => _plan = null); // the plan shown must belong to this code
            },
            validator: (_) => _clean.length == 8 ? null : s('bad_code'),
          ),
          if (_plan == null)
            ActionButton(key: const ValueKey('preview'), label: s('show_plan'), onPressed: _preview)
          else ...[
            Card(child: Padding(padding: const EdgeInsets.all(16), child: PlanDetails(_plan!))),
            CheckboxListTile(
              value: _agree,
              onChanged: (v) => setState(() => _agree = v!),
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(s('join_agree')),
            ),
            ActionButton(key: const ValueKey('join'), label: s('join'), onPressed: _agree ? _join : null),
          ],
        ]),
      ),
    );
  }
}
