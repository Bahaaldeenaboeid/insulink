import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insulink/devices.dart';
import 'package:insulink/main.dart';
import 'package:insulink/models.dart';
import 'package:insulink/screens/doctor/charts.dart';
import 'package:insulink/widgets.dart';

import 'fake_server.dart';

void main() {
  late FakeServer server;
  setUp(() {
    server = FakeServer();
    WidgetController.hitTestWarningShouldBeFatal = true;
  });

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> open(WidgetTester t, {Size size = const Size(1080, 2340), double ratio = 2.75, String language = 'en'}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = ratio;
    addTearDown(t.view.reset);
    await t.runAsync(() => server.signedIn(language: language));
    await t.pumpWidget(InsulinkApp(state: server.state));
    await settle(t);
  }

  Future<void> press(WidgetTester t, String text) async {
    await settle(t);
    final button = find.descendant(of: find.byType(ActionButton), matching: find.text(text));
    final target = button.evaluate().isNotEmpty ? button : find.text(text).last;
    await t.ensureVisible(target);
    await settle(t);
    await t.tap(target);
    await settle(t);
  }

  const save = '/api/v1/entries/readings';
  Map<String, dynamic> voice({Map<String, dynamic> reading = const {}, Map<String, dynamic> draft = const {}, List<String> issues = const []}) => {
        'transcript': 'sugar 180 after lunch', 'language': 'en',
        'draft': {
          'reading': {'value': 180.0, 'unit': 'mg/dL', 'meter_flag': null, 'range_flag': 'none', 'context': 'post_meal',
            'measured_at': DateTime.now().toUtc().toIso8601String(), 'time_found': false, ...reading},
          'meals': [], 'exercise': null, 'insulin': [], 'notes': null, ...draft,
        },
        'issues': [for (final c in issues) {'field': 'x', 'code': c, 'message': 'server text'}],
      };

  group('voice (FR-09)', () {
    testWidgets('three taps: speak, done, confirm; nothing is saved before (NFR-12, BR-03)', (t) async {
      server.onVoice = () => FakeServer.json(voice(draft: {
            'meals': [{'description': 'Maqluba', 'portion': '1 plate', 'carbs_g': 75.0, 'food_item_id': 'f1', 'eaten_at': null}],
          }));
      await open(t);
      await press(t, 'Speak');
      expect(find.byIcon(Icons.mic), findsWidgets);
      await press(t, 'Done');
      expect(server.uploads['/api/v1/ai/voice'], allOf(contains('name="audio"'), contains('note.wav'), contains('RIFF')));
      expect(find.text('What we heard: “sugar 180 after lunch”'), findsOneWidget);
      expect(find.text('180'), findsOneWidget);
      expect(find.text('You did not say when, so the time now is used.'), findsOneWidget);
      expect(server.posted[save], isNull);
      expect(server.recordersClosed, 1);
      await press(t, 'Confirm and save');
      final e = server.posted[save]!.single;
      expect((e['value'], e['source'], e['confirmed'], e['context']), (180, 'voice', true, 'post_meal'));
      expect(e['meals'].single, {'description': 'Maqluba', 'portion': '1 plate', 'carbs_g': 75.0, 'food_item_id': 'f1', 'source': 'voice'});
    });

    testWidgets('missing insulin units must be completed by the patient (BR-04)', (t) async {
      server.onVoice = () => FakeServer.json(voice(issues: ['missing_units'], draft: {
            'insulin': [{'kind': 'rapid', 'units': null, 'taken_at': null}],
          }));
      await open(t);
      await press(t, 'Speak');
      await press(t, 'Done');
      expect(find.text('Enter the insulin units you took.'), findsOneWidget);
      await press(t, 'Confirm and save');
      expect(server.posted[save], isNull);
      expect(find.text('Complete the missing details or remove them.'), findsOneWidget);
      await press(t, 'Rapid-acting');
      await t.enterText(find.widgetWithText(TextFormField, 'Units'), '5');
      await press(t, 'OK');
      await press(t, 'Confirm and save');
      expect(server.posted[save]!.single['insulin'].single, allOf(containsPair('units', 5), containsPair('source', 'voice')));
    });

    testWidgets('if AI fails, the words are kept and typing goes on (NFR-10)', (t) async {
      server.onVoice = () => FakeServer.json({'error': {'code': 'voice_unavailable', 'message': 'x', 'transcript': 'sugar 150'}}, 503);
      await open(t);
      await press(t, 'Speak');
      await press(t, 'Done');
      expect(find.text('Voice is not available now. Please type the reading.'), findsOneWidget);
      await press(t, 'Type instead');
      expect(find.widgetWithText(TextFormField, 'sugar 150'), findsOneWidget); // in the notes
      await t.enterText(find.byKey(const ValueKey('glucose')), '150');
      await press(t, 'Confirm and save');
      expect(server.posted[save]!.single['source'], 'text');
      expect(server.posted[save]!.single['notes'], {'text': 'sugar 150', 'is_medical': false, 'source': 'voice'});
    });

    testWidgets('no microphone, and recording stops after 60 seconds', (t) async {
      server.microphone = false;
      await open(t);
      await press(t, 'Speak');
      expect(find.textContaining('microphone cannot be used'), findsOneWidget);
      server.microphone = true;
      server.onVoice = () => FakeServer.error(422, 'no_speech');
      await press(t, 'Record again');
      expect(server.uploads, isEmpty);
      await t.pump(const Duration(seconds: 61));
      for (var i = 0; i < 61; i++) {
        await t.pump(const Duration(seconds: 1));
      }
      await settle(t);
      expect(server.uploads, hasLength(1));
      expect(find.text('No speech was heard. Please try again.'), findsOneWidget);
    });
  });

  group('meter photo (FR-06)', () {
    Map<String, dynamic> photo({num? value = 142, String? flag}) => {
          'value': value, 'unit': 'mg/dL', 'meter_flag': flag, 'range_flag': 'none', 'measured_at': '2026-12-20T06:30:00Z',
          'time_source': 'photo', 'context': 'fasting', 'issues': [],
        };

    testWidgets('fills in the value; adding voice keeps it', (t) async {
      server.onPhoto = () => FakeServer.json(photo());
      server.onVoice = () => FakeServer.json(voice(draft: {'exercise': {'type': 'Walking', 'duration_min': 30, 'intensity': null, 'started_at': null}}));
      await open(t);
      await press(t, 'Meter photo');
      await press(t, 'Take a photo');
      expect(server.usedCamera, isTrue);
      expect(server.uploads['/api/v1/ai/meter-photo'], contains('name="taken_at"'));
      expect(find.text('142'), findsOneWidget);
      await press(t, 'Speak');
      await press(t, 'Done');
      expect(find.text('You said 180, but the value already in the form was kept.'), findsOneWidget);
      await press(t, 'Confirm and save');
      final e = server.posted[save]!.single;
      expect((e['value'], e['source'], e['measured_at'], e['confirmed']), (142, 'photo', '2026-12-20T06:30:00.000Z', true));
      expect(e['exercise'], containsPair('source', 'voice'));
    });

    testWidgets('a photo after a meal was added is still "after a meal"', (t) async {
      server.onPhoto = () => FakeServer.json(photo());
      server.onVoice = () => FakeServer.json(voice(reading: {'context': 'post_meal'}));
      await open(t);
      await press(t, 'Speak');
      await press(t, 'Done');
      await press(t, 'Meter photo');
      await press(t, 'Take a photo');
      await press(t, 'Confirm and save');
      final e = server.posted[save]!.single;
      expect((e['value'], e['source'], e['context']), (142, 'photo', 'post_meal'));
    });

    testWidgets('an unreadable photo can be taken again; a gallery photo sends no time', (t) async {
      server.onPhoto = () => FakeServer.error(422, 'no_value');
      await open(t);
      await press(t, 'Meter photo');
      await press(t, 'Choose a photo');
      expect(server.uploads['/api/v1/ai/meter-photo'], isNot(contains('taken_at')));
      expect(find.textContaining('could not be read'), findsOneWidget);
      server.onPhoto = () => FakeServer.json(photo(value: null, flag: 'HI'));
      await press(t, 'Take a photo');
      await press(t, 'Confirm and save');
      expect(server.posted[save]!.single['meter_flag'], 'HI');
    });
  });

  testWidgets('AI is used only after consent, which can be withdrawn (SRS 8.3)', (t) async {
    server.aiConsent = false;
    await open(t);
    await press(t, 'Speak');
    expect(find.textContaining('outside Palestine'), findsOneWidget);
    await press(t, 'No, I will type');
    expect(server.posted['/api/v1/consents'], isNull);
    expect(find.text('Done'), findsNothing);
    await press(t, 'Speak');
    await press(t, 'I agree');
    expect(server.posted['/api/v1/consents']!.single['type'], 'cross_border');
    await press(t, 'Cancel');
    await t.tap(find.byType(BackButton));
    await settle(t);
    await press(t, 'Use AI services');
    expect(server.aiConsent, isFalse);
  });

  test('WAV header', () {
    final w = wavFile(server.photo!, 16000);
    expect(w.length, 48);
    expect(String.fromCharCodes(w.sublist(0, 4)) + String.fromCharCodes(w.sublist(8, 12)), 'RIFFWAVE');
  });

  group('physician', () {
    const wide = Size(1280, 3000);
    Map<String, dynamic> patient(String name, {String? attention = 'critical', int alerts = 1, String status = 'active'}) => {
          ...FakeServer.plan, 'link_id': 'l', 'patient_id': 'p', 'patient_name': name, 'status': status, 'attention': attention,
          'open_alerts': alerts, 'last_entry_at': '2026-12-24T10:00:00Z',
        };
    final limits = {'critical_low': 54.0, 'low': 70.0, 'high': 180.0, 'critical_high': 250.0, 'post_meal_high': null};
    setUp(() => server.role = 'physician');

    testWidgets('sign-up asks for specialty and workplace (FR-AUTH-004)', (t) async {
      server.profile = false;
      await open(t);
      await press(t, 'I am a physician');
      await t.enterText(find.widgetWithText(TextFormField, 'Full name'), 'Dr. A');
      await press(t, 'I agree to the processing of my data');
      await press(t, 'Continue');
      expect(server.posted['/api/v1/me/profile'], isNull);
      await t.enterText(find.widgetWithText(TextFormField, 'Specialty'), 'Endocrinology');
      await t.enterText(find.widgetWithText(TextFormField, 'Workplace'), 'Clinic');
      await press(t, 'Continue');
      expect(server.posted['/api/v1/me/profile']!.single,
          allOf(containsPair('role', 'physician'), containsPair('specialty', 'Endocrinology'), containsPair('workplace', 'Clinic')));
      expect(find.text('Add a patient'), findsOneWidget);
    });

    testWidgets('list, new patient and one-time code (FR-02, FR-16)', (t) async {
      server.patients = [patient('Huda'), patient('Omar', attention: null, alerts: 0, status: 'pending')];
      await open(t, size: wide, ratio: 1);
      expect(find.text('Critical'), findsOneWidget);
      expect(find.text('Waiting for the code to be used'), findsOneWidget);
      await press(t, 'Add a patient');
      await t.enterText(find.widgetWithText(TextFormField, 'Patient name'), 'Sami');
      await press(t, 'Once a week');
      await press(t, 'Save');
      expect(server.posted['/api/v1/physician/patients'], isNull);
      expect(find.text('Choose a day'), findsOneWidget);
      await press(t, 'Sunday');
      await press(t, 'Save');
      expect(server.posted['/api/v1/physician/patients']!.single, {
        'patient_name': 'Sami', 'care_end': null, 'critical_bypass': true,
        'delivery': {'mode': 'weekly', 'time': '20:00', 'weekdays': [6]},
      });
      expect(find.text('CODE2345'), findsOneWidget);
    });

    testWidgets('patient: shares match the readings, unusual, review (FR-15, FR-16)', (t) async {
      final now = DateTime.now().subtract(const Duration(hours: 1));
      server.patients = [patient('Huda')];
      server.limits = limits;
      server.patientReadings = [
        reading(value: 200, at: now, alerts: [{'type': 'limit', 'severity': 'warning', 'message': '200 mg/dL is above the high limit (180)', 'reviewed': false}]),
        reading(value: 120, at: now, extra: {'id': 'odd'}),
        reading(value: null, flag: 'below_range', at: now, alerts: [{'type': 'extreme', 'severity': 'critical', 'message': 'LO', 'reviewed': true}]),
        reading(value: 110, at: now),
      ];
      await open(t, size: wide, ratio: 1);
      await press(t, 'Huda');
      expect(find.byType(GlucoseChart), findsNWidgets(2));
      expect(find.text('25%'), findsNWidgets(2));
      expect(find.text('Within limits (2)'), findsOneWidget);
      expect(find.text('Unusual for this patient'), findsOneWidget);
      expect(find.text('Reviewed'), findsOneWidget);
      await press(t, 'Mark reviewed');
      expect(server.posted.keys, contains('/api/v1/patients/p/readings/r/review'));
    });

    testWidgets('limits must be in order; instructions are sent as written (FR-12, FR-13)', (t) async {
      server.patients = [patient('Huda')];
      await open(t, size: wide, ratio: 1);
      await press(t, 'Huda');
      expect(find.textContaining("Set this patient's limits"), findsOneWidget);
      await press(t, 'Limits');
      final f = find.byType(TextFormField);
      for (final (i, v) in ['54', '70', '60', '250'].indexed) {
        await t.enterText(f.at(i), v);
      }
      await press(t, 'Save');
      expect(server.limits, isNull);
      await t.enterText(f.at(2), '180');
      await press(t, 'Save');
      expect(server.limits, {'critical_low': 54, 'low': 70, 'high': 180, 'critical_high': 250});
      await press(t, 'Instructions');
      await t.enterText(find.widgetWithText(TextFormField, 'Glucose'), '250');
      await t.enterText(find.widgetWithText(TextFormField, 'Your message'), 'Call me!');
      await press(t, 'Add');
      expect(server.posted['/api/v1/patients/p/instruction-rules']!.single,
          {'condition': 'above', 'value_mgdl': 250, 'context': null, 'message': 'Call me!'});
      expect(find.text('Call me!'), findsWidgets);
    });

    Map<String, dynamic> report({String? summary, String status = 'ready'}) => {
          'from': '2026-12-19', 'to': '2026-12-25', 'stats': {'readings': 9, 'abnormal': 1, 'low': 1, 'high': 0},
          'rows': [{
            'reading_id': 'r', 'measured_at': '2026-12-24T20:00:00Z', 'value_mgdl': 58.0, 'range_flag': 'none', 'context': 'bedtime',
            'source': 'voice', 'direction': 'low', 'severity': 'warning', 'reviewed': false,
            'events': [{'kind': 'exercise', 'at': '2026-12-24T17:00:00Z', 'source': 'text', 'text': 'Football', 'portion': null, 'amount': 60.0, 'is_medical': false}],
            'reasons': ['exercise'],
          }],
          'summary': summary, 'summary_status': status,
        };

    testWidgets('report with AI summary, and without it (FR-17, FR-18, TC-07)', (t) async {
      server.patients = [patient('Huda')];
      server.report = report(summary: 'One low reading of 58 mg/dL.');
      await open(t, size: wide, ratio: 1);
      await press(t, 'Huda');
      await press(t, 'Report of abnormal readings');
      expect(server.posted['/api/v1/patients/p/reports']!.single['language'], 'en');
      expect(find.text('One low reading of 58 mg/dL.'), findsOneWidget);
      expect(find.textContaining('Written by AI'), findsOneWidget);
      expect(find.textContaining('Football'), findsOneWidget);
      expect(find.text('• Exercise before it'), findsOneWidget);
      expect(find.text('1 abnormal of 9 readings: 1 low, 0 high'), findsOneWidget);
      await t.tap(find.byType(BackButton));
      await settle(t);
      server.report = report(status: 'unavailable');
      await press(t, 'Report of abnormal readings');
      expect(find.textContaining('Summary not available'), findsOneWidget);
      expect(find.textContaining('Football'), findsOneWidget);
    });

    testWidgets('Arabic dashboard fits a phone too', (t) async {
      server.patients = [patient('هدى')];
      server.limits = limits;
      server.patientReadings = [reading(value: 200)];
      server.report = report(summary: 'ملخص');
      await open(t, language: 'ar', size: const Size(720, 5000), ratio: 2);
      await press(t, 'هدى'); // an overflow fails the test
      await press(t, 'تقرير القراءات غير الطبيعية');
      expect(find.text('ملخص'), findsNWidgets(2));
    });
  });

  test('HI and LO count as outside the limits', () {
    final l = Limits.fromJson({'critical_low': 54, 'low': 70, 'high': 180, 'critical_high': 250});
    int side(num? v, [String flag = 'none']) => l.side(Reading.fromJson(reading(value: v, flag: flag)));
    expect([side(70), side(69), side(180), side(181), side(null, 'above_range'), side(null, 'below_range')], [0, -1, 0, 1, 1, -1]);
  });
}
