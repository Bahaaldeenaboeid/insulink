import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'alarms.dart';
import 'api.dart';
import 'config.dart';
import 'devices.dart';
import 'strings.dart';

enum Stage { loading, offline, signedOut, needsProfile, wrongSide, physician, ready }

/// Who is signed in, which screen comes first, and the chosen language and unit.
class AppState extends ChangeNotifier {
  AppState(this.api, {this.devices = const Devices(), this.web = kIsWeb}) {
    api.onSignedOut = () {
      name = '';
      _go(Stage.signedOut);
    };
  }

  final Api api;
  final Devices devices;

  /// The website is for physicians, the phone app for patients.
  final bool web;

  /// The patient agreed that voice notes, photos and report data go to AI services abroad (SRS 8.3).
  bool aiConsent = false;
  /// Daily check alarms, earliest first. Kept on this phone.
  List<CheckAlarm> alarms = [];
  AlarmStatus alarmStatus = AlarmStatus.ready;
  bool _settingAlarms = false, _alarmsChanged = false;
  Stage stage = Stage.loading;
  String name = '';
  String _language = 'ar'; // the physician's choice
  String unit = 'mg/dL';

  /// Physicians choose the language. Patients use Arabic only, also in the message that sends them to the app.
  bool get canSwitchLanguage => web && stage != Stage.wrongSide;
  Locale get locale => Locale(canSwitchLanguage ? _language : 'ar');

  void _go(Stage s) {
    stage = s;
    notifyListeners();
  }

  Future<void> start() async {
    if (await api.store.read('language') case final l?) _language = l;
    unit = await api.store.read('unit') ?? unit;
    alarms = CheckAlarm.decode(await api.store.read('alarms'));
    if (alarms.isNotEmpty) syncAlarms(); // the time zone or a permission may have changed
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
      aiConsent = me.aiConsent;
      final patient = me.role == 'patient';
      _go(patient == web ? Stage.wrongSide : (patient ? Stage.ready : Stage.physician));
    } on ApiError catch (e) {
      if (e.code != 'signed_out') _go(Stage.offline);
    }
  }

  Future<void> setAiConsent(bool agree) async {
    await api.setAiConsent(agree, Config.consentVersion);
    aiConsent = agree;
    notifyListeners();
  }

  /// The text key of what stops the alarms from ringing on time, or null.
  String? get alarmProblem => alarms.any((a) => a.on) && alarmStatus != AlarmStatus.ready ? 'alarm_${alarmStatus.name}' : null;

  /// Puts the alarms on the phone again. A change made meanwhile is set right after, so the last one always wins.
  Future<void> syncAlarms() async {
    final phone = devices.alarms;
    if (phone == null) return;
    _alarmsChanged = true;
    if (_settingAlarms) return;
    _settingAlarms = true;
    while (_alarmsChanged) {
      _alarmsChanged = false;
      const s = S('ar'); // only patients have alarms
      try {
        alarmStatus = await phone.set(alarms, title: s('alarm_title'), channel: s('alarms'));
      } catch (e) {
        debugPrint('alarms: $e');
        alarmStatus = AlarmStatus.failed;
      }
    }
    _settingAlarms = false;
    notifyListeners();
  }

  Future<void> _saveAlarms(List<CheckAlarm> list) async {
    alarms = list..sort((a, b) => a.minute - b.minute);
    notifyListeners();
    await api.store.write('alarms', list.isEmpty ? null : CheckAlarm.encode(list));
    await syncAlarms();
  }

  Future<void> setAlarm(CheckAlarm alarm, {CheckAlarm? replacing}) => _saveAlarms(
      [...alarms.where((a) => a.minute != alarm.minute && a.minute != replacing?.minute), alarm]);

  Future<void> removeAlarm(CheckAlarm alarm) => _saveAlarms([...alarms.where((a) => a.minute != alarm.minute)]);

  Future<void> askAlarmPermission() async {
    await devices.alarms?.askPermission();
    await syncAlarms();
  }

  /// The patient signs out: the alarms go too. A session that only expired keeps them ringing.
  Future<void> signOut() async {
    if (alarms.isNotEmpty) await _saveAlarms([]);
    await api.signOut();
  }

  void toggleLanguage() {
    _language = _language == 'ar' ? 'en' : 'ar';
    api.store.write('language', _language);
    notifyListeners(); // both languages are in the app: nothing is loaded again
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
