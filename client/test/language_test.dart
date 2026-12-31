import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insulink/main.dart';

import 'fake_server.dart';

/// Patients: Arabic only. Physicians: Arabic or English.
void main() {
  late FakeServer server;
  setUp(() => server = FakeServer());

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> open(WidgetTester t, {bool signedIn = true}) async {
    t.view.physicalSize = const Size(1080, 6000);
    t.view.devicePixelRatio = 2.75;
    addTearDown(t.view.reset);
    server.store.values['language'] = 'en'; // chosen by a physician on this device
    await t.runAsync(() => signedIn ? server.signedIn() : server.state.start());
    await t.pumpWidget(InsulinkApp(state: server.state));
    await settle(t);
  }

  /// Every text on the screen that has a Latin word, except names and units.
  List<String> latin(WidgetTester t) {
    final allowed = RegExp(r'Lina|Dr\. A|mg/dL|mmol/L|ILS|ICR|ISF|HI|LO|Groq|Google|Gemini');
    return [
      for (final x in t.widgetList<RichText>(find.byType(RichText)))
        if (x.text.toPlainText().replaceAll(allowed, '') case final s when RegExp('[A-Za-z]{2,}').hasMatch(s)) s
    ];
  }

  testWidgets('the patient app is all Arabic, without a switch', (t) async {
    server
      ..linked = true
      ..priceAccepted = false
      ..today = [reading(value: 65, extra: {'meals': [{'description': 'مقلوبة', 'portion': 'صحن', 'carbs_g': 75.0, 'eaten_at': null}]})]
      ..therapy = [{'version': 1, 'icr': 10, 'isf': 50, 'physician_name': 'Dr. A', 'approved_at': DateTime.now().toUtc().toIso8601String()}];
    await open(t);
    expect(find.byIcon(Icons.language), findsNothing);
    expect(latin(t), isEmpty);
    for (final page in ['New reading', 'Timeline', 'Check alarms']) {
      await t.tap(txt(page));
      await settle(t);
      expect(latin(t), isEmpty, reason: page);
      await t.tap(find.byType(BackButton));
      await settle(t);
    }
  });

  testWidgets('sign-in on the phone is Arabic, without a switch', (t) async {
    await open(t, signedIn: false);
    expect(find.byIcon(Icons.language), findsNothing);
    expect(latin(t), isEmpty);
  });

  testWidgets('the website offers both languages, but a patient is sent to the app, in Arabic', (t) async {
    server.web = true;
    await open(t, signedIn: false);
    await t.tap(find.byIcon(Icons.language));
    await settle(t);
    expect(find.text('تسجيل الدخول'), findsOneWidget);
    await t.tap(find.byIcon(Icons.language));
    await settle(t);
    await t.enterText(find.byType(TextFormField).first, 'a@b.co');
    await t.enterText(find.byType(TextFormField).last, 'long-enough');
    await t.tap(find.text('Sign in'));
    await settle(t);
    expect(find.textContaining('تطبيق إنسولينك على هاتفك'), findsOneWidget);
    expect(find.text('قراءة جديدة'), findsNothing);
    expect(find.byIcon(Icons.language), findsNothing);
    await t.tap(find.text('تسجيل الخروج'));
    await settle(t);
    expect(find.text('Sign in'), findsOneWidget); // a physician can use this computer again
  });

  testWidgets('a physician in the phone app is sent to the website', (t) async {
    server
      ..web = false
      ..role = 'physician';
    await open(t);
    expect(find.textContaining('موقع إنسولينك'), findsOneWidget);
    expect(find.text('المرضى'), findsNothing);
  });

  testWidgets('a physician switches at once: nothing is loaded again and the choice is kept', (t) async {
    server.role = 'physician';
    await open(t);
    expect(find.text('Patients'), findsOneWidget);
    final before = server.requests;
    await t.tap(find.byIcon(Icons.language));
    await settle(t);
    expect(find.text('المرضى'), findsOneWidget);
    expect(Directionality.of(t.element(find.text('المرضى'))), TextDirection.rtl);
    expect(server.requests, before);
    expect(server.store.values['language'], 'ar');
  });
}
