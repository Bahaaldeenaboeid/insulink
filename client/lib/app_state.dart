import 'package:flutter/widgets.dart';

import 'api.dart';

enum Stage { loading, offline, signedOut, needsProfile, physician, ready }

/// Who is signed in, which screen comes first, and the chosen language and unit.
class AppState extends ChangeNotifier {
  AppState(this.api) {
    api.onSignedOut = () {
      name = '';
      _go(Stage.signedOut);
    };
  }

  final Api api;
  Stage stage = Stage.loading;
  String name = '';
  Locale locale = const Locale('ar');
  String unit = 'mg/dL';

  void _go(Stage s) {
    stage = s;
    notifyListeners();
  }

  Future<void> start() async {
    if (await api.store.read('language') case final l?) locale = Locale(l);
    unit = await api.store.read('unit') ?? unit;
    await api.restore();
    await refresh();
  }

  Future<void> refresh() async {
    if (!api.signedIn) return _go(Stage.signedOut);
    _go(Stage.loading);
    try {
      final me = await api.me();
      if (me == null) return _go(Stage.needsProfile);
      name = me.name;
      _go(me.role == 'patient' ? Stage.ready : Stage.physician);
    } on ApiError catch (e) {
      if (e.code != 'signed_out') _go(Stage.offline);
    }
  }

  void toggleLanguage() {
    locale = Locale(locale.languageCode == 'ar' ? 'en' : 'ar');
    api.store.write('language', locale.languageCode);
    notifyListeners();
  }

  void rememberUnit(String u) {
    unit = u;
    api.store.write('unit', u);
  }

  static AppState of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child}) : super(notifier: state);
}
