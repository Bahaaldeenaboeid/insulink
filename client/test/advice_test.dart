import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insulink/main.dart';
import 'package:insulink/widgets.dart';

import 'fake_server.dart';

void main() {
  late FakeServer server;
  setUp(() {
    server = FakeServer()
      ..role = 'physician'
      ..patients = [
        {
          ...FakeServer.plan, 'link_id': 'l', 'patient_id': 'p', 'patient_name': 'Huda', 'status': 'active', 'price_accepted': true,
          'attention': 'stable', 'open_alerts': 0, 'last_entry_at': null, 'care_start': '2026-12-01', 'code': null,
        }
      ];
  });

  Map<String, dynamic> draft(String id, String text) => {
        'id': id, 'category': 'exercise', 'draft': text, 'message': null, 'status': 'draft', 'decided_at': null,
        'evidence': [
          for (final v in [58, 61])
            {'reading_id': 'r$v', 'measured_at': DateTime.now().toUtc().toIso8601String(), 'value_mgdl': v, 'range_flag': 'none', 'direction': 'low'}
        ],
      };

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> open(WidgetTester t, {Size size = const Size(1280, 900), double ratio = 1, String language = 'en'}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = ratio;
    addTearDown(t.view.reset);
    await t.runAsync(() => server.signedIn(language: language));
    await t.pumpWidget(InsulinkApp(state: server.state));
    await settle(t);
  }

  Future<void> press(WidgetTester t, String text) async {
    final f = txt(text).last;
    await t.ensureVisible(f);
    await settle(t);
    await t.tap(f);
    await settle(t);
  }

  testWidgets('draft, correct, approve, then withdraw', (t) async {
    server.newDrafts = [draft('1', 'Have a snack before exercise.'), draft('2', 'Sleep at a regular time.')];
    await open(t);
    await press(t, 'Huda');
    await press(t, 'Lifestyle advice');
    await press(t, 'Draft advice');
    expect(server.posted['/api/v1/patients/p/advice/drafts']!.single['language'], 'ar'); // the patient reads it
    expect(has('58 mg/dL'), findsNWidgets(2)); // the readings behind each draft
    await t.enterText(find.byType(TextField).first, 'Eat half a banana before football.');
    await press(t, 'Reject'); // the second draft
    expect(txt('Sleep at a regular time.'), findsNothing);
    await press(t, 'Approve and send');
    expect(server.posted['/api/v1/patients/p/advice/1/decision']!.single, {'decision': 'approve', 'message': 'Eat half a banana before football.'});
    expect(txt('Waiting for your decision'), findsNothing);
    expect(txt('The patient sees now'), findsOneWidget);
    await press(t, 'Withdraw');
    expect(txt('Eat half a banana before football.'), findsNothing);
  });

  testWidgets('empty text cannot be sent, and the reason is shown when there are no drafts', (t) async {
    server.newDrafts = [draft('1', 'Have a snack before exercise.')];
    await open(t);
    await press(t, 'Huda');
    await press(t, 'Lifestyle advice');
    await press(t, 'Draft advice');
    await t.enterText(find.byType(TextField), '  ');
    await settle(t);
    expect(t.widget<ActionButton>(find.byType(ActionButton).last).onPressed, isNull);
    server
      ..newDrafts = []
      ..draftStatus = 'no_pattern';
    await press(t, 'Replace the drafts');
    expect(has('No repeated pattern'), findsOneWidget);
  });

  for (final language in ['ar', 'en']) {
    testWidgets('the patient sees approved advice on a small phone ($language)', (t) async {
      server
        ..role = 'patient'
        ..myAdvice = [
          {'id': '1', 'category': 'food', 'message': 'Eat half a banana before football.', 'physician_name': 'Dr. A',
            'approved_at': DateTime.now().toUtc().toIso8601String()}
        ];
      await open(t, size: const Size(720, 1280), ratio: 2, language: language);
      expect(txt('Eat half a banana before football.'), findsOneWidget);
      expect(txt(language == 'ar' ? 'نصائح من طبيبك' : 'Advice from your physician'), findsOneWidget);
      expect(has('Dr. A'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('no advice, no card', (t) async {
    server.role = 'patient';
    await open(t);
    expect(txt('Advice from your physician'), findsNothing);
  });
}
