import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insulink/main.dart';
import 'package:insulink/strings.dart';
import 'package:insulink/widgets.dart';

import 'fake_server.dart';

void main() {
  late FakeServer server;
  setUp(() {
    server = FakeServer();
    WidgetController.hitTestWarningShouldBeFatal = true;
  });

  /// Enough time for page and dialog animations. (A spinner may still turn behind a dialog, so pumpAndSettle would never end.)
  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> open(WidgetTester t, {bool signedIn = true, String language = 'en'}) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 2.75; // a common phone: 393 dp wide
    addTearDown(t.view.reset);
    await t.runAsync(() async {
      server.store.values['language'] = language;
      signedIn ? await server.signedIn(language: language) : await server.state.start();
    });
    await t.pumpWidget(InsulinkApp(state: server.state));
    await settle(t);
  }

  Future<void> press(WidgetTester t, String text) async {
    await settle(t); // let a focused field finish scrolling into view
    final button = find.descendant(of: find.byType(ActionButton), matching: txt(text));
    final target = button.evaluate().isNotEmpty ? button : txt(text).last; // not a page title with the same words
    await t.ensureVisible(target);
    await settle(t);
    await t.tap(target);
    await settle(t);
  }

  Finder field(String label) => find.widgetWithText(TextFormField, tr(label));
  const saved = '/api/v1/entries/readings';

  testWidgets('sign up, then no way on without consent (FR-01, FR-24)', (t) async {
    server.profile = false;
    await open(t, signedIn: false);
    await press(t, 'No account yet? Create one');
    await t.enterText(field('Email'), 'lina@example.com');
    await t.enterText(field('Password'), 'short');
    await press(t, 'Create account');
    expect(txt('At least 8 characters'), findsOneWidget);
    await t.enterText(field('Password'), 'long-enough');
    await press(t, 'Create account');
    await t.enterText(field('Full name'), 'Lina');
    await press(t, 'Continue');
    expect(server.posted['/api/v1/me/profile'], isNull);
    await press(t, 'I agree to the processing of my health data');
    await press(t, 'Continue');
    expect(server.posted['/api/v1/me/profile']!.single,
        {'role': 'patient', 'full_name': 'Lina', 'language': 'ar', 'accept_processing': true, 'consent_text_version': '1.1'});
    expect(txt('Hello Lina'), findsOneWidget);
  });

  testWidgets('email confirmation and wrong password are explained', (t) async {
    server.confirmEmail = true;
    await open(t, signedIn: false);
    await press(t, 'No account yet? Create one');
    await t.enterText(field('Email'), 'lina@example.com');
    await t.enterText(field('Password'), 'long-enough');
    await press(t, 'Create account');
    expect(has('confirmation link'), findsOneWidget);
    await t.enterText(field('Password'), 'wrong-password');
    await press(t, 'Sign in');
    expect(txt('Wrong email or password.'), findsOneWidget);
  });

  testWidgets('a physician sees the dashboard, not the patient app (FR-01)', (t) async {
    server.role = 'physician';
    await open(t);
    expect(txt('Patients'), findsOneWidget);
    expect(txt('New reading'), findsNothing);
  });

  testWidgets('the plan and price are shown before joining (FR-03)', (t) async {
    await open(t);
    await press(t, 'I have a code from my physician');
    await t.enterText(field('Code'), 'WRONG234');
    await press(t, 'Show the plan');
    expect(has('not valid'), findsOneWidget);
    await t.enterText(field('Code'), 'abcd 2345');
    await press(t, 'Show the plan');
    expect(txt('Dr. A'), findsOneWidget);
    expect(txt('${ltr('150 ILS')} per month'), findsOneWidget);
    expect(txt('الاثنين، الأحد الساعة 20:00'), findsOneWidget);
    await press(t, 'Join my physician'); // not accepted yet
    expect(server.posted['/api/v1/links/join'], isNull);
    await press(t, 'I accept the plan and the price, and agree to share my health data with this physician');
    await press(t, 'Join my physician');
    expect(server.posted['/api/v1/links/join']!.single['code'], 'ABCD2345');
    expect(txt('Dr. A'), findsOneWidget); // now on the home screen
  });

  testWidgets('a reading needs a possible value (FR-05, FR-10 a)', (t) async {
    await open(t);
    await press(t, 'New reading');
    await press(t, 'Save');
    expect(txt('This field is required'), findsOneWidget);
    await t.enterText(field('Glucose'), '2000');
    await press(t, 'No, I did not');
    await press(t, 'Save');
    expect(txt('Enter a number from 1 to 1500'), findsOneWidget);
    expect(server.posted[saved], isNull);
  });

  testWidgets('saves a reading with a meal, exercise, insulin and a note (FR-07, FR-08)', (t) async {
    await open(t);
    await press(t, 'New reading');
    await t.enterText(field('Glucose'), '١٨٠');
    await press(t, 'Meal');
    await t.enterText(field('What did you eat?'), 'مقلوبة');
    await t.enterText(field('Carbohydrates (g)'), '75.5');
    await press(t, 'Add');
    await press(t, 'Exercise');
    await t.enterText(field('Type of exercise'), 'Walking');
    await t.enterText(field('Duration (minutes)'), '30');
    await press(t, 'Add');
    await press(t, 'Add an extra dose');
    await press(t, 'Rapid-acting');
    await t.enterText(field('Units'), '4.5');
    await press(t, 'Add');
    await press(t, 'Notes');
    await t.enterText(field('Notes'), 'Felt tired');
    await press(t, 'Save');
    final e = server.posted[saved]!.single;
    expect(e['value'], 180);
    expect(e['context'], 'post_meal'); // suggested because a meal was added
    expect(e['meals'].single, containsPair('carbs_g', 75.5));
    expect(e['exercise'], containsPair('duration_min', 30));
    expect(e['insulin'].single, containsPair('units', 4.5));
    expect(e['notes'], {'text': 'Felt tired', 'is_medical': false, 'source': 'text'});
    expect(e['measured_at'], endsWith('Z'));
    expect(txt('Reading saved'), findsOneWidget);
  });

  testWidgets('an extreme value asks first, and is saved only after yes (FR-10 b)', (t) async {
    server.onReading = (e) => e['confirmed_extreme'] == true
        ? FakeServer.json(reading(value: 650, alerts: [{'type': 'extreme', 'severity': 'critical', 'message': 'Extreme reading: 650 mg/dL'}]), 201)
        : FakeServer.error(422, 'confirm_extreme');
    await open(t);
    await press(t, 'New reading');
    await t.enterText(field('Glucose'), '650');
    await press(t, 'No, I did not');
    await press(t, 'Save');
    expect(txt('Are you sure?'), findsOneWidget);
    await press(t, 'Cancel');
    expect(server.posted[saved]!.length, 1);
    expect(txt('650'), findsOneWidget); // still in the form
    await press(t, 'Save');
    await press(t, 'Yes, save');
    expect(server.posted[saved]!.last['confirmed_extreme'], isTrue);
    expect(txt('Very high'), findsOneWidget);
    await press(t, 'OK');
    expect(txt('Reading saved'), findsOneWidget);
  });

  testWidgets('the meter can show HI', (t) async {
    await open(t);
    await press(t, 'New reading');
    await press(t, 'HI');
    await press(t, 'No, I did not');
    server.onReading = (_) => FakeServer.json(reading(value: null, flag: 'above_range'), 201);
    await press(t, 'Save');
    final e = server.posted[saved]!.single;
    expect(e['meter_flag'], 'HI');
    expect(e.containsKey('value'), isFalse);
  });

  testWidgets("the physician's instruction appears word for word (FR-13)", (t) async {
    const words = 'خذ 2–3 وحدات وافحص بعد ساعتين. {a}\nCall me if > 300!';
    server.onReading = (_) => FakeServer.json(
        reading(value: 260, instructions: [{'message': words, 'physician_name': 'Dr. A', 'set_at': '2026-12-20T10:00:00Z'}]), 201);
    await open(t);
    await press(t, 'New reading');
    await t.enterText(field('Glucose'), '260');
    await press(t, 'No, I did not');
    await press(t, 'Save');
    expect(txt(words), findsOneWidget);
    expect(has(RegExp(r'Dr\. A · الأحد.*20.*2026')), findsOneWidget);
    await press(t, 'OK');
    expect(txt(words), findsNothing);
  });

  testWidgets('losing the connection keeps what was typed (NFR-10)', (t) async {
    await open(t);
    await press(t, 'New reading');
    await t.enterText(field('Glucose'), '143');
    await press(t, 'No, I did not');
    server.offline = true;
    await press(t, 'Save');
    expect(has('could not be reached'), findsOneWidget);
    expect(txt('143'), findsOneWidget);
    server.offline = false;
    await press(t, 'Save');
    expect(server.posted[saved]!.single['value'], 143);
  });

  testWidgets('timeline: hour, label, details and filters (FR-11)', (t) async {
    final now = DateTime.now();
    server.today = [
      reading(value: 65, at: DateTime(now.year, now.month, now.day, 0, 5),
          alerts: [{'type': 'limit', 'severity': 'warning', 'message': '65 mg/dL is below the low limit (70)'}]),
      reading(value: 180, at: DateTime(now.year, now.month, now.day, 1, 10), extra: {
        'meals': [{'description': 'Maqluba', 'portion': '1 plate', 'carbs_g': 75.0, 'eaten_at': null}],
      }),
    ];
    await open(t);
    await press(t, 'Timeline');
    expect(txt('Low'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_downward), findsOneWidget);
    expect(find.text('Maqluba'), findsOneWidget);
    expect(find.text('1 plate · ${const S('ar')('grams', {'a': '75'})}'), findsOneWidget);
    expect(find.text('الليل'), findsOneWidget); // only the parts of the day with entries
    expect(txt('Morning'), findsNothing);
    expect(find.text('!'), findsOneWidget); // the hour of the low reading
    await press(t, 'Meals');
    expect(find.byType(GlucoseValue), findsOneWidget);
    await press(t, 'Insulin');
    expect(txt('Nothing recorded on this day'), findsOneWidget);
    await t.tap(find.byTooltip(tr('Previous day')));
    await settle(t);
    await press(t, 'All');
    expect(find.byType(GlucoseValue), findsNothing);
  });

  testWidgets('Arabic is right to left, and large text fits on a small phone (NFR-13)', (t) async {
    server.linked = true;
    await open(t, language: 'ar');
    t.view.physicalSize = const Size(720, 1280);
    t.view.devicePixelRatio = 2; // 360 dp wide
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await settle(t);
    expect(Directionality.of(t.element(txt('قراءة جديدة'))), TextDirection.rtl);
    for (final screen in ['السجل اليومي', 'قراءة جديدة']) {
      await press(t, screen); // an overflow fails the test
      await t.tap(find.byType(BackButton));
      await settle(t);
    }
  });

  testWidgets('Arabic text keeps 0-9 digits and the order of value and unit', (t) async {
    server.onReading = (_) => FakeServer.error(422, 'confirm_extreme');
    await open(t, language: 'ar');
    await press(t, 'قراءة جديدة');
    expect(has(RegExp(r'\d\d:\d\d')), findsWidgets);
    expect(has(RegExp('[٠-٩]')), findsNothing);
    await t.enterText(field('السكر'), '650');
    await press(t, 'لا، لم آخذ');
    await press(t, 'حفظ');
    expect(has('\u2066650 mg/dL\u2069'), findsOneWidget);
  });

  testWidgets('signing out closes everything', (t) async {
    await open(t);
    await t.tap(find.byTooltip(tr('Sign out')));
    await settle(t);
    expect(txt('Sign in'), findsOneWidget);
    expect(server.store.values.containsKey('refresh_token'), isFalse);
  });
}
