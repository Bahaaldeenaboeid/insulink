import 'package:flutter/material.dart';

import '../app_state.dart';
import '../config.dart';
import '../strings.dart';
import '../widgets.dart';

/// Sign in or create an account (FR-01).
class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key});
  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _create = false, _checkEmail = false;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final app = AppState.of(context);
    final email = _email.text.trim();
    if (_create) {
      if (!await app.api.signUp(email, _password.text)) {
        if (mounted) setState(() => _create = !(_checkEmail = true));
        return;
      }
    } else {
      await app.api.signIn(email, _password.text);
    }
    await app.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(actions: const [ThemeButton(), LanguageButton()]),
      body: Form(
        key: _form,
        child: PageBody(children: [
          Icon(Icons.water_drop, size: 56, color: Theme.of(context).colorScheme.primary),
          Text(s('app'), textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineMedium),
          if (_checkEmail)
            Card(child: ListTile(leading: const Icon(Icons.mark_email_read), title: Text(s('check_email')))),
          TextFormField(
            controller: _email,
            decoration: InputDecoration(labelText: s('email')),
            keyboardType: TextInputType.emailAddress,
            textDirection: TextDirection.ltr,
            autofillHints: const [AutofillHints.email],
            validator: (v) => RegExp(r'^\S+@\S+\.\S+$').hasMatch(v!.trim()) ? null : s('bad_email'),
          ),
          TextFormField(
            controller: _password,
            decoration: InputDecoration(labelText: s('password')),
            obscureText: true,
            textDirection: TextDirection.ltr,
            validator: (v) => v!.isEmpty ? s('required') : (_create && v.length < 8 ? s('short_password') : null),
          ),
          ActionButton(label: s(_create ? 'sign_up' : 'sign_in'), onPressed: _submit),
          TextButton(
            onPressed: () => setState(() => _create = !_create),
            child: Text(s(_create ? 'to_sign_in' : 'to_sign_up')),
          ),
        ]),
      ),
    );
  }
}

/// Name and consent, once after sign-up. Nothing continues without consent (FR-24).
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController(), _specialty = TextEditingController(), _workplace = TextEditingController();
  bool _agree = false;
  bool get _physician => AppState.of(context).web;

  @override
  void dispose() {
    _name.dispose();
    _specialty.dispose();
    _workplace.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final app = AppState.of(context);
    await app.api.createProfile(_name.text.trim(), app.locale.languageCode, Config.consentVersion,
        specialty: _physician ? _specialty.text.trim() : null, workplace: _physician ? _workplace.text.trim() : null);
    await app.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s('your_profile')), actions: const [ThemeButton(), LanguageButton()]),
      body: Form(
        key: _form,
        child: PageBody(children: [
          Text(s(_physician ? 'side_web' : 'side_phone')),
          TextFormField(
            controller: _name,
            maxLength: 120,
            decoration: InputDecoration(labelText: s('full_name')),
            validator: (v) => v!.trim().isEmpty ? s('required') : null,
          ),
          if (_physician)
            for (final (c, label, max) in [(_specialty, 'specialty', 120), (_workplace, 'workplace', 200)])
              TextFormField(
                controller: c,
                maxLength: max,
                decoration: InputDecoration(labelText: s(label)),
                validator: (v) => v!.trim().isEmpty ? s('required') : null,
              ),
          Text(s('consent_title'), style: Theme.of(context).textTheme.titleMedium),
          Text(s(_physician ? 'consent_text_physician' : 'consent_text')),
          CheckboxListTile(
            value: _agree,
            onChanged: (v) => setState(() => _agree = v!),
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(s(_physician ? 'consent_agree_physician' : 'consent_agree')),
          ),
          ActionButton(label: s('continue'), onPressed: _agree ? _submit : null),
          TextButton(onPressed: AppState.of(context).api.signOut, child: Text(s('sign_out'))),
        ]),
      ),
    );
  }
}

/// A patient on the website, or a physician in the phone app.
class WrongSideScreen extends StatelessWidget {
  const WrongSideScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context), app = AppState.of(context);
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, spacing: 24, children: [
            Icon(app.web ? Icons.phone_android : Icons.computer, size: 64, color: Theme.of(context).colorScheme.primary),
            Text(s(app.web ? 'use_phone' : 'use_web'), textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
            FilledButton(onPressed: app.signOut, child: Text(s('sign_out'))),
          ]),
        ),
      ),
    );
  }
}
