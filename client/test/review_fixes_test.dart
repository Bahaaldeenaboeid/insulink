import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:insulink/api.dart';
import 'package:insulink/main.dart';

import 'fake_server.dart';

/// Accepts the connection and never answers.
class SilentClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) => Completer<http.StreamedResponse>().future;
}

/// Cases found in the code review.
void main() {
  late FakeServer server;
  setUp(() => server = FakeServer());

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> open(WidgetTester t, {Size size = const Size(1080, 2340), double ratio = 2.75}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = ratio;
    addTearDown(t.view.reset);
    await t.runAsync(() => server.signedIn());
    await t.pumpWidget(InsulinkApp(state: server.state));
    await settle(t);
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await settle(t); // let a focused field finish scrolling into view
    await t.ensureVisible(f);
    await settle(t);
    await t.tap(f);
    await settle(t);
  }

  Finder field(String label) => find.widgetWithText(TextFormField, tr(label));

  test('signing out while the session is renewed stays signed out', () async {
    server.store.values['refresh_token'] = 'old';
    await server.api.restore();
    final gate = Completer<void>();
    server.wait = gate.future;
    final request = expectLater(server.api.me(), throwsA(isA<ApiError>().having((e) => e.code, 'code', 'signed_out')));
    await pumpEventQueue();
    await server.api.signOut();
    gate.complete();
    await request;
    expect(server.api.signedIn, isFalse);
    expect(server.store.values.containsKey('refresh_token'), isFalse);
  });

  testWidgets('a server that never answers ends in an error', (t) async {
    final api = Api(store: MemoryStore(), apiUrl: 'http://api', authUrl: 'http://auth', anonKey: 'anon', client: SilentClient());
    String? code;
    api.signIn('a@b.co', 'password').catchError((Object e) => code = (e as ApiError).code).ignore();
    await t.pump(const Duration(seconds: 94));
    expect(code, isNull);
    await t.pump(const Duration(seconds: 2));
    expect(code, 'network');
  });

  testWidgets('a meal without its own time follows the time of the reading', (t) async {
    await open(t);
    await tap(t, txt('New reading'));
    await t.enterText(field('Glucose'), '180');
    await tap(t, txt('No, I did not'));
    await tap(t, txt('Meal'));
    await t.enterText(field('What did you eat?'), 'Rice');
    await tap(t, txt('Add'));
    await tap(t, txt('Save'));
    expect((server.posted['/api/v1/entries/readings']!.single['meals'] as List).single['eaten_at'], isNull);
  });

  testWidgets('the time of an old photo can be corrected', (t) async {
    server.onPhoto = () => FakeServer.json({
          'value': 142, 'unit': 'mg/dL', 'meter_flag': null, 'context': 'fasting', 'time_source': 'photo', 'issues': [{'code': 'time_too_old'}],
          'measured_at': DateTime.now().subtract(const Duration(days: 60)).toUtc().toIso8601String(),
        });
    await open(t);
    await tap(t, txt('Meter photo'));
    await tap(t, txt('Choose a photo'));
    await tap(t, find.byIcon(Icons.schedule));
    expect(t.takeException(), isNull);
    expect(find.byType(DatePickerDialog), findsOneWidget);
  });

  testWidgets('leaving while joining closes nothing else', (t) async {
    await open(t);
    await tap(t, txt('I have a code from my physician'));
    await t.enterText(field('Code'), 'ABCD2345');
    await tap(t, txt('Show the plan'));
    await tap(t, find.byType(Checkbox));
    final gate = Completer<void>();
    server.wait = gate.future;
    await tap(t, find.byKey(const ValueKey('join')));
    expect(server.posted['/api/v1/links/join'], hasLength(1));
    await t.tap(find.byType(BackButton));
    await settle(t);
    gate.complete();
    await settle(t);
    expect(txt('New reading'), findsOneWidget); // still on the home page
  });

  testWidgets('a changed price can be accepted (FR-04)', (t) async {
    server
      ..linked = true
      ..priceAccepted = false;
    await open(t);
    expect(txt('The new price is waiting for your approval'), findsOneWidget);
    await tap(t, txt('Accept the new price'));
    expect(server.posted['/api/v1/me/care-plan/accept-price']!.single, {'amount': 150.0, 'currency': 'ILS', 'period': 'per_month'});
    expect(txt('Accept the new price'), findsNothing);
  });

  testWidgets('a click beside the one-time code does not close it', (t) async {
    server.role = 'physician';
    await open(t, size: const Size(1280, 900), ratio: 1);
    await tap(t, txt('Add a patient'));
    await t.enterText(field('Patient name'), 'Sami');
    await tap(t, txt('Save'));
    expect(txt('CODE2345'), findsOneWidget);
    await t.tapAt(const Offset(5, 5));
    await settle(t);
    expect(txt('CODE2345'), findsOneWidget);
  });
}
