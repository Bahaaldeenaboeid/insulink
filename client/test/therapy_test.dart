import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insulink/main.dart';

import 'fake_server.dart';

void main() {
  late FakeServer server;
  final now = DateTime.now().toUtc().toIso8601String();
  Map<String, dynamic> version(int v, num? icr, num? isf) =>
      {'version': v, 'icr': icr, 'isf': isf, 'physician_name': 'Dr. A', 'approved_at': now};
  Map<String, dynamic> suggestion() => {
        'id': 's', 'parameter': 'icr', 'current_value': 10.0, 'proposed_value': 9.0,
        'evidence': {
          'days': 14, 'high': 2, 'low': 0, 'lows_in_period': 0, 'rules_by': 'Dr. Partner', 'rules_on': '2026-12-01',
          'cases': [
            for (final v in [240, 250])
              {'reading_id': 'r$v', 'measured_at': now, 'value_mgdl': v, 'range_flag': 'none', 'result': 'high', 'carbs_g': 60, 'units': 6, 'before_mgdl': null}
          ],
        },
      };

  setUp(() {
    server = FakeServer()
      ..role = 'physician'
      ..patients = [
        {
          ...FakeServer.plan, 'link_id': 'l', 'patient_id': 'p', 'patient_name': 'Huda', 'status': 'active', 'price_accepted': true,
          'attention': 'stable', 'open_alerts': 0, 'pending_suggestions': 1, 'last_entry_at': null, 'care_start': '2026-12-01', 'code': null,
        }
      ];
  });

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
    final f = find.text(text).last;
    await t.ensureVisible(f);
    await settle(t);
    await t.tap(f);
    await settle(t);
  }

  Future<void> openTherapy(WidgetTester t) async {
    await open(t);
    await press(t, 'Huda');
    await press(t, 'ICR and ISF');
  }

  const put = '/api/v1/patients/p/therapy', decision = '/api/v1/patients/p/suggestions/s/decision';

  testWidgets('first values are typed by the physician and confirmed', (t) async {
    server.checkStatus = 'rules_not_set';
    await openTherapy(t);
    expect(find.textContaining('Suggestions are off'), findsOneWidget);
    expect(t.widgetList<TextFormField>(find.byType(TextFormField)).every((f) => f.controller!.text.isEmpty), isTrue); // no value offered
    await press(t, 'Save');
    expect(server.posted[put], isNull);
    await t.enterText(find.byType(TextFormField).first, '10');
    await press(t, 'Save');
    expect(find.textContaining('ICR: – → 10'), findsOneWidget);
    await press(t, 'Cancel');
    expect(server.posted[put], isNull);
    await press(t, 'Save');
    await press(t, 'Yes, change it');
    expect(server.posted[put]!.single, {'icr': 10.0, 'isf': null, 'version': 0});
    expect(find.textContaining('ICR 10'), findsOneWidget);
  });

  testWidgets('a suggestion is edited, confirmed and approved', (t) async {
    server
      ..therapy = [version(1, 10, 50)]
      ..suggestions = [suggestion()];
    await open(t);
    expect(find.text('1 ICR/ISF suggestions pending'), findsOneWidget);
    await press(t, 'Huda');
    await press(t, 'ICR and ISF');
    expect(find.textContaining('ICR: 10 → 9'), findsOneWidget);
    expect(find.text('A lower value means more insulin'), findsOneWidget);
    expect(find.textContaining('Dr. Partner'), findsOneWidget);
    await press(t, 'Every case checked (2)');
    expect(find.textContaining('240 mg/dL'), findsOneWidget);
    await t.enterText(find.byType(TextFormField).first, '9.5');
    await press(t, 'Approve and send');
    expect(server.posted[decision], isNull); // not before the confirmation
    expect(find.textContaining('ICR: 10 → 9.5'), findsOneWidget);
    await press(t, 'Yes, change it');
    expect(server.posted[decision]!.single, {'action': 'approve', 'value': 9.5});
    expect(find.text('Pending your approval'), findsNothing);
    expect(find.textContaining('ICR 9.5 · ISF 50'), findsOneWidget);
  });

  testWidgets('reject with a note', (t) async {
    server
      ..therapy = [version(1, 10, 50)]
      ..suggestions = [suggestion()];
    await openTherapy(t);
    await t.enterText(find.widgetWithText(TextField, 'Note if you reject (optional, not shown to the patient)'), 'cold');
    await press(t, 'Reject');
    expect(server.posted[decision]!.single, {'action': 'reject', 'note': 'cold'});
    expect(server.therapy, hasLength(1));
  });

  for (final language in ['ar', 'en']) {
    testWidgets('the patient sees approved values and never a suggestion, on a small phone ($language)', (t) async {
      server
        ..role = 'patient'
        ..therapy = [version(2, 9.5, 50), version(1, 10, 50)]
        ..suggestions = [suggestion()];
      await open(t, size: const Size(720, 1280), ratio: 2, language: language);
      expect(find.textContaining('ICR 9.5 · ISF 50'), findsOneWidget);
      expect(find.textContaining('→'), findsNothing);
      await press(t, language == 'ar' ? 'القيم السابقة' : 'Earlier values');
      expect(find.textContaining('ICR 10 · ISF 50'), findsOneWidget);
      expect(server.posted.keys.where((k) => k.contains('suggest')), isEmpty);
      expect(t.takeException(), isNull);
    });
  }
}
