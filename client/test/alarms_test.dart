import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insulink/alarms.dart';
import 'package:insulink/main.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'fake_server.dart';

void main() {
  late FakeServer server;
  setUp(() => server = FakeServer());

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> open(WidgetTester t, {String? stored, String language = 'en'}) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 2.75;
    addTearDown(t.view.reset);
    if (stored != null) server.store.values['alarms'] = stored;
    await t.runAsync(() => server.signedIn(language: language));
    await t.pumpWidget(InsulinkApp(state: server.state));
    await settle(t);
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await settle(t);
    await t.tap(f);
    await settle(t);
  }

  const two = '[{"minute":480,"on":true},{"minute":1230,"on":false}]';

  test('rings at the next such time, by the clock when summer time starts', () {
    tzdata.initializeTimeZones();
    final z = tz.getLocation('Asia/Hebron');
    final now = tz.TZDateTime(z, 2026, 12, 31, 8, 0, 30);
    expect(nextRing(481, now), tz.TZDateTime(z, 2026, 12, 31, 8, 1));
    expect(nextRing(480, now), tz.TZDateTime(z, 2027, 1, 1, 8)); // passed today; also over the end of the year
    var day = tz.TZDateTime(z, 2027, 1, 1, 12);
    while (tz.TZDateTime(z, day.year, day.month, day.day + 1, 12).timeZoneOffset.inMilliseconds == day.timeZoneOffset.inMilliseconds) {
      day = tz.TZDateTime(z, day.year, day.month, day.day + 1, 12);
    }
    final ring = nextRing(480, day);
    expect((ring.hour, ring.minute, ring.day), (8, 0, tz.TZDateTime(z, day.year, day.month, day.day + 1).day));
  });

  testWidgets('add a time: saved, on the phone, and shown on the home screen', (t) async {
    await open(t);
    await tap(t, find.text('Check alarms'));
    expect(find.text('No alarms set'), findsOneWidget);
    await tap(t, find.text('Add a time'));
    await tap(t, find.text('OK')); // the time now
    expect(server.alarms!.ringing, hasLength(1));
    expect(server.alarms!.title, 'Time for your check');
    expect(CheckAlarm.decode(server.store.values['alarms']).single.minute, server.alarms!.ringing.single);
    await t.pageBack();
    await settle(t);
    expect(find.text('No alarms set'), findsNothing);
  });

  testWidgets('switch off, remove, and set again when the app starts', (t) async {
    await open(t, stored: two);
    expect(server.alarms!.ringing, [480]);
    await tap(t, find.text('Check alarms'));
    await tap(t, find.byType(Switch).last);
    expect(server.alarms!.ringing, [480, 1230]);
    await tap(t, find.byTooltip('Remove 08:00'));
    expect(server.alarms!.ringing, [1230]);
    await tap(t, find.byTooltip('Remove 20:30'));
    expect(server.store.values.containsKey('alarms'), isFalse);
  });

  testWidgets('says clearly when alarms will not ring, and asks', (t) async {
    server.alarms!.status = AlarmStatus.blocked;
    await open(t, stored: two);
    expect(find.textContaining('Alarms will not ring'), findsOneWidget);
    await tap(t, find.text('Check alarms'));
    await tap(t, find.text('Allow'));
    expect(server.alarms!.asked, 1);
    expect(find.textContaining('Alarms will not ring'), findsNothing);
  });

  testWidgets('signing out removes the alarms; an expired session keeps them', (t) async {
    await open(t, stored: two);
    await t.runAsync(server.api.signOut); // what the app does when the session has expired
    expect(server.alarms!.ringing, [480]);
    await t.runAsync(server.state.signOut);
    expect(server.alarms!.ringing, isEmpty);
    expect(server.store.values.containsKey('alarms'), isFalse);
  });

  testWidgets('Arabic', (t) async {
    await open(t, stored: two, language: 'ar');
    expect(server.alarms!.title, 'حان وقت الفحص');
    await tap(t, find.text('منبّهات الفحص'));
    expect(t.takeException(), isNull);
    expect(find.text('إضافة وقت'), findsOneWidget);
  });

  testWidgets('not offered where the phone has no alarms', (t) async {
    server.alarms = null;
    await open(t);
    expect(find.text('Check alarms'), findsNothing);
  });
}
