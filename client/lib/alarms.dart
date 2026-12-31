import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// A daily alarm that reminds the patient to check their glucose. The patient chooses the time; the app suggests none.
class CheckAlarm {
  const CheckAlarm(this.minute, {this.on = true});
  final int minute; // since midnight, 0-1439
  final bool on;

  static List<CheckAlarm> decode(String? text) => [
        for (final a in jsonDecode(text ?? '[]') as List) CheckAlarm(a['minute'] as int, on: a['on'] as bool),
      ];
  static String encode(List<CheckAlarm> alarms) => jsonEncode([for (final a in alarms) {'minute': a.minute, 'on': a.on}]);
}

/// ready: rings on time. late: the phone may delay it by some minutes. blocked: notifications are not allowed.
enum AlarmStatus { ready, late, blocked, failed }

/// The phone's alarms. Tests replace them; the browser has none.
abstract class PhoneAlarms {
  /// Replaces all alarms on the phone with these.
  Future<AlarmStatus> set(List<CheckAlarm> alarms, {required String title, required String channel});

  /// Asks for whatever is still missing: notifications first, then exact times.
  Future<void> askPermission();
}

/// Next time the clock shows [minute]. By the clock, so it stays right when summer time starts or ends.
tz.TZDateTime nextRing(int minute, tz.TZDateTime now) {
  tz.TZDateTime on(int day) => tz.TZDateTime(now.location, now.year, now.month, day, minute ~/ 60, minute % 60);
  final today = on(now.day);
  return today.isAfter(now) ? today : on(now.day + 1);
}

/// Android keeps these alarms itself: they ring without internet, with the app closed and after a restart.
class AndroidAlarms implements PhoneAlarms {
  final _plugin = FlutterLocalNotificationsPlugin();
  late final Future<void> _started = _start();

  AndroidFlutterLocalNotificationsPlugin get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()!;

  Future<void> _start() async {
    tzdata.initializeTimeZones();
    await _plugin.initialize(
        settings: const InitializationSettings(android: AndroidInitializationSettings('ic_check_alarm')));
  }

  @override
  Future<AlarmStatus> set(List<CheckAlarm> alarms, {required String title, required String channel}) async {
    await _started;
    // read every time: the patient may have travelled
    final zone = tz.getLocation((await FlutterTimezone.getLocalTimezone()).identifier);
    final exact = await _android.canScheduleExactNotifications() ?? false;
    await _plugin.cancelAll();
    for (final a in alarms.where((a) => a.on)) {
      await _plugin.zonedSchedule(
        id: a.minute,
        title: title,
        scheduledDate: nextRing(a.minute, tz.TZDateTime.now(zone)),
        matchDateTimeComponents: DateTimeComponents.time, // every day
        androidScheduleMode: exact ? AndroidScheduleMode.alarmClock : AndroidScheduleMode.inexactAllowWhileIdle,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            'check_alarm',
            channel,
            importance: Importance.max,
            priority: Priority.max,
            category: AndroidNotificationCategory.alarm,
            audioAttributesUsage: AudioAttributesUsage.alarm, // alarm volume, also when the ringer is silent
            sound: const UriAndroidNotificationSound('content://settings/system/alarm_alert'),
            vibrationPattern: Int64List.fromList([0, 800, 400, 800, 400, 800]),
          ),
        ),
      );
    }
    if (!(await _android.areNotificationsEnabled() ?? false)) return AlarmStatus.blocked;
    return exact ? AlarmStatus.ready : AlarmStatus.late;
  }

  @override
  Future<void> askPermission() async {
    await _started;
    if (!(await _android.areNotificationsEnabled() ?? false)) {
      if (!(await _android.requestNotificationsPermission() ?? false)) return;
    }
    if (!(await _android.canScheduleExactNotifications() ?? false)) await _android.requestExactAlarmsPermission();
  }
}
