import 'package:flutter_test/flutter_test.dart';
import 'package:insulink/api.dart';
import 'package:insulink/models.dart';
import 'package:insulink/strings.dart';

import 'fake_server.dart';

void main() {
  test('the meal is suggested from the time; after eating, from 2 hours earlier', () {
    String at(int h, String check) => suggestMeal(DateTime(2026, 1, 1, h), check);
    expect([at(8, 'pre_meal'), at(12, 'post_meal')], ['breakfast', 'breakfast']);
    expect([at(13, 'pre_meal'), at(16, 'post_meal')], ['lunch', 'lunch']);
    expect([at(19, 'pre_meal'), at(21, 'post_meal'), at(0, 'post_meal')], ['dinner', 'dinner', 'dinner']);
  });

  test('numbers in Western and Arabic digits', () {
    expect(parseNumber('120'), 120);
    expect(parseNumber(' ١٢٠ '), 120);
    expect(parseNumber('۷٫۵'), 7.5);
    expect(parseNumber('7,5'), 7.5);
    for (final bad in ['', '-5', '1e3', 'abc', '1.2.3', '.', '5.', 'NaN']) {
      expect(parseNumber(bad), isNull, reason: bad);
    }
  });

  test('suggested context matches the backend', () {
    String at(int h, {bool meal = false}) => suggestContext(DateTime(2026, 1, 1, h), hasMeal: meal);
    expect([0, 4, 5, 8, 9, 21, 22, 23].map(at),
        ['night', 'night', 'fasting', 'fasting', 'other', 'other', 'bedtime', 'bedtime']);
    expect(at(3, meal: true), 'post_meal');
  });

  test('every text exists in both languages with the same values', () {
    final value = RegExp(r'\{\w\}');
    Set<String?> values(String t) => value.allMatches(t).map((m) => m[0]).toSet();
    texts.forEach((key, t) {
      expect(t.length, 2, reason: key);
      expect(t.every((x) => x.trim().isNotEmpty), isTrue, reason: key);
      expect(values(t[0]), values(t[1]), reason: key);
    });
  });

  test('status comes only from the server alerts', () {
    GlucoseStatus? status(num? v, List alerts, {String flag = 'none'}) =>
        Reading.fromJson(reading(value: v, alerts: alerts, flag: flag)).status;
    Map<String, dynamic> a(String type, String severity, [String message = '']) => {'type': type, 'severity': severity, 'message': message};
    expect(status(300, []), isNull); // limits not set: no label, and never "normal"
    expect(status(35, [a('extreme', 'critical', 'Extreme reading: 35 mg/dL')]), GlucoseStatus.veryLow);
    expect(status(650, [a('extreme', 'critical', 'Extreme reading: 650 mg/dL')]), GlucoseStatus.veryHigh);
    expect(status(50, [a('limit', 'critical', '50 mg/dL is below the critical-low limit (54)')]), GlucoseStatus.veryLow);
    expect(status(65, [a('limit', 'warning', '65 mg/dL is below the low limit (70)')]), GlucoseStatus.low);
    expect(status(200, [a('limit', 'warning', '200 mg/dL is above the high limit (180)')]), GlucoseStatus.high);
    expect(status(170, [a('limit', 'watch', '170 mg/dL after a meal is above 160')]), GlucoseStatus.postMeal);
    expect(status(null, [a('extreme', 'critical')], flag: 'above_range'), GlucoseStatus.veryHigh);
    expect(status(null, [a('extreme', 'critical')], flag: 'below_range'), GlucoseStatus.veryLow);
  });

  test('readings show the unit the patient used', () {
    expect(Reading.fromJson(reading(value: 126, unit: 'mmol/L')).display, '7.0');
    expect(Reading.fromJson(reading(value: 126.0)).display, '126');
    expect(Reading.fromJson(reading(value: null, flag: 'above_range')).display, 'HI');
  });

  group('session', () {
    test('requests made together share one refresh', () async {
      final server = FakeServer();
      server.store.values['refresh_token'] = 'old';
      await server.api.restore();
      await Future.wait([server.api.me(), server.api.carePlan(), server.api.timeline(DateTime.now())]);
      expect(server.refreshes, 1);
      expect(server.store.values['refresh_token'], 'r1'); // the new one is kept
    });

    test('a rejected token is renewed once and the request repeated', () async {
      final server = FakeServer();
      await server.api.signIn('a@b.co', 'password');
      server.reject401Once = true;
      expect((await server.api.me())!.name, 'Lina');
      expect(server.refreshes, 1);
    });

    test('no connection keeps the session; a refused refresh ends it', () async {
      final server = FakeServer();
      server.store.values['refresh_token'] = 'old';
      await server.api.restore();
      server.offline = true;
      await expectLater(server.api.me(), throwsA(isA<ApiError>().having((e) => e.code, 'code', 'network')));
      expect(server.api.signedIn, isTrue);
      server
        ..offline = false
        ..refreshWorks = false;
      await expectLater(server.api.me(), throwsA(isA<ApiError>().having((e) => e.code, 'code', 'signed_out')));
      expect(server.api.signedIn, isFalse);
      expect(server.store.values.containsKey('refresh_token'), isFalse);
    });
  });
}
