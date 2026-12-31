import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insulink/main.dart';
import 'package:insulink/models.dart';
import 'package:insulink/screens/home.dart';
import 'package:insulink/strings.dart';

import 'fake_server.dart';

void main() {
  late FakeServer server;
  setUp(() => server = FakeServer());
  String ar(String key) => S('ar')(key);
  String en(String key) => S('en')(key); // the website in these tests

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f.first);
    await settle(t);
    await t.tap(f.first);
    await settle(t);
  }

  Future<void> start(WidgetTester t, {Size size = const Size(360, 1400)}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.runAsync(() => server.signedIn());
    await t.pumpWidget(InsulinkApp(state: server.state));
    await settle(t);
  }

  Map<String, dynamic> doctor(String id, String name, String specialty, String governorate) => {
        'physician_id': id, 'name': name, 'specialty': specialty, 'governorate': governorate, 'workplace': 'عيادة $id',
        'about': null, 'listed': true, 'approved': true,
      };

  test('every specialty and governorate has a name', () {
    for (final k in [for (final x in specialties) 'specialty_$x', for (final g in governorates) 'governorate_$g']) {
      expect(texts.containsKey(k), isTrue, reason: k);
    }
  });

  testWidgets('the patient filters, searches and sends a request', (t) async {
    server.doctors = [
      doctor('a', 'د. أحمد', 'endocrinology', 'bethlehem'),
      doctor('b', 'د. سارة', 'pediatric', 'hebron'),
      doctor('c', 'د. ليلى', 'endocrinology', 'hebron'),
    ];
    await start(t);
    await tap(t, find.text(ar('find_doctor')));
    expect(find.byType(ListTile), findsNWidgets(3));
    await tap(t, find.text(ar('governorate')));
    expect(find.text(ar('governorate_gaza')), findsNothing); // nobody there
    await tap(t, find.text(ar('governorate_hebron')).last);
    expect(find.byType(ListTile), findsNWidgets(2));
    await tap(t, find.text(ar('specialty')));
    await tap(t, find.text(ar('specialty_endocrinology')).last);
    expect(find.text('د. ليلى'), findsOneWidget);
    expect(find.byType(ListTile), findsOneWidget);
    await t.enterText(find.byType(TextField).first, 'احمد'); // not in Hebron
    await settle(t);
    expect(find.text(ar('doctors_none')), findsOneWidget);
    await t.enterText(find.byType(TextField).first, 'ليلي'); // however it is typed
    await settle(t);
    await tap(t, find.text('د. ليلى'));
    expect(find.text(ar('request_help')), findsOneWidget);
    await t.enterText(find.byType(TextField), 'مرحبا');
    await tap(t, find.byKey(const ValueKey('send')));
    expect(server.posted['/api/v1/me/care-request']!.single, {'physician_id': 'c', 'message': 'مرحبا'});
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text(ar('rq_waiting').replaceAll('{a}', 'Dr. A')), findsOneWidget);
    expect(find.text(ar('find_doctor')), findsNothing); // one request at a time
    await tap(t, find.text(ar('request_take_back')));
    expect(find.text(ar('find_doctor')), findsOneWidget);
  });

  testWidgets('an accepted request opens the plan without typing a code', (t) async {
    server.careRequest = {'status': 'accepted', 'physician_name': 'Dr. A', 'code': 'ABCD2345'};
    await start(t);
    await tap(t, find.text(ar('show_plan')));
    expect(find.byType(TextFormField), findsNothing);
    await tap(t, find.byType(CheckboxListTile));
    await tap(t, find.byKey(const ValueKey('join')));
    expect(server.posted['/api/v1/links/join']!.single['code'], 'ABCD2345');
  });

  testWidgets('after a refusal the patient can choose again', (t) async {
    server.careRequest = {'status': 'declined', 'physician_name': 'Dr. A', 'code': null};
    await start(t);
    expect(find.text(ar('rq_declined').replaceAll('{a}', 'Dr. A')), findsOneWidget);
    expect(find.text(ar('find_doctor')), findsOneWidget);
  });

  group('physician', () {
    setUp(() => server
      ..role = 'physician'
      ..patients = []
      ..waitingRequests = [
        {'id': 'q', 'patient_name': 'Huda', 'message': 'Type 1', 'created_at': DateTime.now().toUtc().toIso8601String()}
      ]);

    testWidgets('accepts with a care plan', (t) async {
      await start(t, size: const Size(1000, 1600));
      expect(find.text('Type 1'), findsOneWidget);
      await tap(t, find.widgetWithText(FilledButton, en('accept')));
      expect(find.text('Huda'), findsOneWidget);
      expect(find.text(en('patient_name')), findsNothing); // known already
      await tap(t, find.text(en('accept')));
      expect(server.posted['/api/v1/physician/requests/q/accept']!.single['delivery'], isNotNull);
      expect(find.text('Type 1'), findsNothing);
    });

    testWidgets('declines only after a question', (t) async {
      await start(t, size: const Size(1000, 1600));
      await tap(t, find.text(en('decline')));
      expect(server.posted['/api/v1/physician/requests/q/decline'], isNull);
      await tap(t, find.byKey(const ValueKey('decline_yes')));
      expect(server.posted['/api/v1/physician/requests/q/decline'], hasLength(1));
      expect(find.text('Type 1'), findsNothing);
    });

    testWidgets('fills in the page for patients', (t) async {
      await start(t, size: const Size(1000, 1600));
      await tap(t, find.byIcon(Icons.badge_outlined));
      expect(find.text('Clinic A'), findsOneWidget); // from sign-up
      await tap(t, find.text(en('save')));
      expect(server.listing, isNull); // specialty and governorate are missing
      await tap(t, find.byKey(const ValueKey('specialty')));
      await tap(t, find.text(en('specialty_internal')).last);
      await tap(t, find.byKey(const ValueKey('governorate')));
      await tap(t, find.text(en('governorate_jenin')).last);
      await tap(t, find.text(en('save')));
      expect(server.listing, containsPair('governorate', 'jenin'));
      await tap(t, find.byIcon(Icons.badge_outlined));
      expect(find.text(en('listing_waiting')), findsOneWidget);
    });
  });
}
