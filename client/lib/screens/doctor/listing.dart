import 'package:flutter/material.dart';

import '../../api.dart';
import '../../app_state.dart';
import '../../models.dart';
import '../../strings.dart';
import '../../widgets.dart';

/// What patients see about the physician in the doctor search.
class ListingScreen extends StatefulWidget {
  const ListingScreen({super.key});
  @override
  State<ListingScreen> createState() => _ListingScreenState();
}

class _ListingScreenState extends State<ListingScreen> {
  final _form = GlobalKey<FormState>();
  final _workplace = TextEditingController(), _about = TextEditingController();
  String? _specialty, _governorate, _error;
  bool _listed = true, _saved = false, _approved = false, _loaded = false, _started = false;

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
    _workplace.dispose();
    _about.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final (:page, :approved, :listed, :workplace) = await AppState.of(context).api.myListing();
      if (!mounted) return;
      setState(() {
        _error = null;
        _loaded = true;
        _saved = page != null;
        _approved = approved;
        _listed = listed;
        _workplace.text = page?.workplace ?? workplace ?? '';
        _about.text = page?.about ?? '';
        _specialty = page?.specialty;
        _governorate = page?.governorate;
      });
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.code);
    }
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final s = S.of(context), messenger = ScaffoldMessenger.of(context), about = _about.text.trim();
    await AppState.of(context).api.saveListing({
      'specialty': _specialty,
      'governorate': _governorate,
      'workplace': _workplace.text.trim(),
      'about': about.isEmpty ? null : about,
      'listed': _listed,
    });
    messenger.showSnackBar(SnackBar(content: Text(s('listing_saved'))));
    if (mounted) closePage(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s('listing')), actions: const [LanguageButton()]),
      body: _error != null
          ? Failed(code: _error!, onRetry: _load)
          : !_loaded
              ? const Center(child: CircularProgressIndicator())
              : Form(
                  key: _form,
                  child: PageBody(children: [
                    Text(s('listing_help')),
                    if (_saved)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(!_approved ? Icons.hourglass_empty : _listed ? Icons.verified_outlined : Icons.visibility_off_outlined),
                        title: Text(s(!_approved ? 'listing_waiting' : _listed ? 'listing_on' : 'listing_off')),
                      ),
                    for (final (label, value, items, set) in [
                      ('specialty', _specialty, specialties, (String? v) => _specialty = v),
                      ('governorate', _governorate, governorates, (String? v) => _governorate = v),
                    ])
                      DropdownButtonFormField<String>(
                        key: ValueKey(label),
                        isExpanded: true,
                        initialValue: value,
                        decoration: InputDecoration(labelText: s(label)),
                        items: [for (final i in items) DropdownMenuItem(value: i, child: Text(s('${label}_$i')))],
                        onChanged: set,
                        validator: (v) => v == null ? s('required') : null,
                      ),
                    TextFormField(
                      controller: _workplace,
                      maxLength: 200,
                      decoration: InputDecoration(labelText: s('workplace')),
                      validator: (v) => v!.trim().isEmpty ? s('required') : null,
                    ),
                    TextFormField(
                      controller: _about,
                      maxLength: 300,
                      minLines: 2,
                      maxLines: 5,
                      decoration: InputDecoration(labelText: s('listing_about')),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _listed,
                      onChanged: (v) => setState(() => _listed = v),
                      title: Text(s('listing_switch')),
                    ),
                    ActionButton(label: s('save'), onPressed: _save),
                  ]),
                ),
    );
  }
}
