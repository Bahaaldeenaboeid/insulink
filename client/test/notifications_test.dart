import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insulink/main.dart';
import 'package:insulink/screens/doctor/patient.dart';
import 'package:insulink/screens/home.dart';

import 'fake_server.dart';

void main() {
  late FakeServer server;
  setUp(() => server = FakeServer());

  Map<String, dynamic> note(String id, String type, {String? patient, bool read = false}) => {
        'id': id, 'type': type, 'created_at': DateTime.now().toUtc().toIso8601String(), 'read': read,
        'patient_id': patient, 'patient_name': patient == null ? null : 'Huda',
      };

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> start(WidgetTester t, {Size size = const Size(1000, 1600)}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.runAsync(() => server.signedIn());
    await t.pumpWidget(InsulinkApp(state: server.state));
    await settle(t);
  }

  Finder badge(String n) => find.descendant(of: find.byType(Badge), matching: find.text(n));

  Future<void> bell(WidgetTester t) async {
    await t.tap(find.byIcon(Icons.notifications_outlined));
    await settle(t);
  }

  void doctor() => server
    ..role = 'physician'
    ..patients = [
      {
        ...FakeServer.plan, 'link_id': 'l', 'patient_id': 'p', 'patient_name': 'Huda', 'status': 'active', 'price_accepted': true,
        'attention': 'critical', 'open_alerts': 1, 'last_entry_at': null, 'care_start': '2026-12-01', 'code': null,
      }
    ]
    ..notifications = [note('1', 'critical_alert', patient: 'p'), note('2', 'patient_joined', patient: 'p', read: true)];

  testWidgets('the patient sees the news in Arabic and returns to the home page', (t) async {
    server.notifications = [note('1', 'therapy_changed'), note('2', 'advice_approved'), note('3', 'from_a_newer_server', read: true)];
    await start(t, size: const Size(360, 740));
    expect(badge('2'), findsOneWidget);
    await bell(t);
    expect(find.text('حدّث طبيبك قيم ICR أو ISF'), findsOneWidget);
    expect(find.text('أرسل لك طبيبك نصيحة جديدة'), findsOneWidget);
    expect(find.text('يوجد تحديث جديد'), findsOneWidget);
    expect(find.text('جديد'), findsNWidgets(2));
    await t.tap(find.text('حدّث طبيبك قيم ICR أو ISF'));
    await settle(t);
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(server.posted['/api/v1/notifications/read'], [{'ids': ['1']}]);
    expect(badge('1'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('the physician opens the patient of a critical reading', (t) async {
    doctor();
    await start(t);
    await bell(t);
    expect(find.text('Patient joined: Huda'), findsOneWidget);
    await t.tap(find.text('Critical reading: Huda'));
    await settle(t);
    expect(find.byType(PatientScreen), findsOneWidget);
    expect(server.state.unread, 0);
  });

  testWidgets('a patient no longer under care does not open', (t) async {
    doctor();
    server.patients.single['status'] = 'ended';
    await start(t);
    await bell(t);
    await t.tap(find.text('Critical reading: Huda'));
    await settle(t);
    expect(find.byType(PatientScreen), findsNothing);
    expect(txt('This patient is not under your active care.'), findsOneWidget);
  });

  testWidgets('mark all as read sends only the unread ones', (t) async {
    doctor();
    server.notifications.insert(0, note('3', 'data_delivered', patient: 'p'));
    await start(t);
    await bell(t);
    await t.tap(find.text('Mark all as read'));
    await settle(t);
    expect(server.posted['/api/v1/notifications/read'], [{'ids': ['3', '1']}]);
    expect(find.text('New'), findsNothing);
    expect(find.text('Mark all as read'), findsNothing);
  });

  testWidgets('new ones appear by themselves, and a lost connection does not disturb', (t) async {
    doctor();
    server.notifications = [];
    await start(t);
    expect(find.text('1'), findsNothing);
    server.offline = true;
    await t.pump(const Duration(minutes: 1));
    await settle(t);
    expect(find.byType(SnackBar), findsNothing);
    server
      ..offline = false
      ..notifications = [note('1', 'critical_alert', patient: 'p')];
    await t.pump(const Duration(minutes: 1));
    await settle(t);
    expect(badge('1'), findsOneWidget);
  });

  testWidgets('signing out removes them', (t) async {
    server.notifications = [note('1', 'advice_approved')];
    await start(t);
    expect(server.state.unread, 1);
    await t.runAsync(() => server.state.signOut());
    await settle(t);
    expect(server.state.notifications, isNull);
  });

  testWidgets('an empty list and an error are explained', (t) async {
    await start(t);
    await bell(t);
    expect(txt('No notifications'), findsOneWidget);
    await t.tap(find.byType(BackButton));
    await settle(t);
    server.offline = true;
    await bell(t);
    expect(txt('Try again'), findsOneWidget);
  });
}
