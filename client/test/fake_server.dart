import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:insulink/alarms.dart';
import 'package:insulink/api.dart';
import 'package:insulink/app_state.dart';
import 'package:insulink/devices.dart';

class MemoryStore implements Store {
  final values = <String, String>{};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String? value) async =>
      value == null ? values.remove(key) : values[key] = value;
}

Map<String, dynamic> reading({num? value = 120, List alerts = const [], List instructions = const [], String flag = 'none',
        String unit = 'mg/dL', DateTime? at, Map<String, dynamic> extra = const {}}) =>
    {
      'id': 'r', 'value_mgdl': value, 'range_flag': flag, 'original_unit': unit, 'context': 'other', 'source': 'text',
      'measured_at': (at ?? DateTime.now()).toUtc().toIso8601String(), 'alerts': alerts, 'instructions': instructions, ...extra,
    };

class FakeRecorder implements VoiceRecorder {
  FakeRecorder(this.server);
  final FakeServer server;
  @override
  Future<bool> start() async => server.microphone;
  @override
  Future<Uint8List> stop() async => wavFile(Uint8List(8), 16000);
  @override
  Future<void> dispose() async => server.recordersClosed++;
}

class FakeAlarms implements PhoneAlarms {
  var status = AlarmStatus.ready;
  int asked = 0;
  String? title;
  List<int> ringing = []; // minutes of the alarms on the phone
  @override
  Future<AlarmStatus> set(List<CheckAlarm> alarms, {required String title, required String channel}) async {
    this.title = title;
    ringing = [for (final a in alarms) if (a.on) a.minute];
    return status;
  }

  @override
  Future<void> askPermission() async {
    asked++;
    status = AlarmStatus.ready;
  }
}

/// Answers like the backend and Supabase Auth. Tests change the fields to choose the answers.
class FakeServer {
  bool profile = true, linked = false, offline = false, confirmEmail = false, refreshWorks = true;
  String role = 'patient';
  int expiresIn = 3600, refreshes = 0;
  bool reject401Once = false, aiConsent = true, microphone = true;
  int recordersClosed = 0;
  Uint8List? photo = Uint8List(4);
  bool? usedCamera;
  http.Response Function()? onVoice, onPhoto;
  List<Map<String, dynamic>> patients = [], patientReadings = [], rules = [];
  Map<String, dynamic>? limits;
  Map<String, dynamic>? report;
  final uploads = <String, String>{}; // path -> body of the upload
  List<Map<String, dynamic>> today = [];
  final posted = <String, List<Map<String, dynamic>>>{};
  http.Response Function(Map<String, dynamic> entry)? onReading;

  FakeAlarms? alarms = FakeAlarms();
  final store = MemoryStore();
  late final api = Api(store: store, apiUrl: 'http://api', authUrl: 'http://auth', anonKey: 'anon', client: MockClient(_answer));
  late final state = AppState(api, devices: Devices(
      alarms: alarms,
      recorder: () => FakeRecorder(this),
      photo: ({required camera}) async {
        usedCamera = camera;
        return photo;
      }));

  /// Starts signed in, in English unless the test says otherwise.
  Future<void> signedIn({String language = 'en'}) async {
    store.values.addAll({'refresh_token': 'old', 'language': language});
    await state.start();
  }

  static http.Response json(Object body, [int status = 200]) =>
      http.Response.bytes(utf8.encode(jsonEncode(body)), status, headers: {'content-type': 'application/json'});
  static http.Response error(int status, String code) =>
      json({'error': {'code': code, 'message': 'English text from the server'}}, status);

  static const plan = {
    'care_end': null, 'critical_bypass': true, 'delivery': {'mode': 'weekdays', 'time': '20:00:00', 'weekdays': [0, 6]},
    'price': {'amount': 150.0, 'currency': 'ILS', 'period': 'per_month'},
  };

  Future<http.Response> _answer(http.Request r) async {
    if (offline) throw http.ClientException('no connection');
    final path = r.url.path;
    final upload = r.headers['content-type']?.startsWith('multipart') ?? false;
    if (upload) uploads[path] = latin1.decode(r.bodyBytes);
    final body = upload || r.body.isEmpty ? <String, dynamic>{} : jsonDecode(r.body) as Map<String, dynamic>;
    if (r.method != 'GET') posted.putIfAbsent(path, () => []).add(body);
    if (path.startsWith('/auth/v1/')) {
      if (r.url.queryParameters['grant_type'] == 'refresh_token') {
        refreshes++;
        await Future<void>.delayed(const Duration(milliseconds: 1));
        if (!refreshWorks) return json({'error_code': 'refresh_token_not_found'}, 400);
      } else if (body['password'] == 'wrong-password') {
        return json({'error_code': 'invalid_credentials'}, 400);
      }
      if (path.endsWith('signup') && confirmEmail) return json({'id': 'u'});
      return json({'access_token': 'a$refreshes', 'refresh_token': 'r$refreshes', 'expires_in': expiresIn});
    }
    if (reject401Once) {
      reject401Once = false;
      return error(401, 'invalid_token');
    }
    if (path.startsWith('/api/v1/patients/')) {
      switch (path.split('/').skip(5).join('/')) {
        case 'readings':
          return json({'readings': patientReadings, 'waiting_for_next_delivery': 0, 'next_delivery': null});
        case 'thresholds':
          if (r.method == 'PUT') limits = body;
          return json({'thresholds': limits});
        case 'unusual':
          return json({'status': 'ready', 'reading_ids': ['odd']});
        case 'instruction-rules':
          if (r.method == 'POST') rules.add({'id': '1', ...body, 'active': true});
          return r.method == 'POST' ? json(rules.last, 201) : http.Response.bytes(utf8.encode(jsonEncode(rules)), 200);
        case 'reports':
          return json(report!);
      }
      return http.Response('', 204); // mark reviewed
    }
    switch (path.replaceFirst('/api/v1', '')) {
      case '/ai/voice':
        return onVoice!();
      case '/ai/meter-photo':
        return onPhoto!();
      case '/consents':
        aiConsent = true;
        return json({'ai_consent': true}, 201);
      case '/consents/cross_border':
        aiConsent = false;
        return json({'ai_consent': false});
      case '/physician/patients':
        return r.method == 'POST'
            ? json({...plan, ...body, 'link_id': 'l', 'patient_id': null, 'status': 'pending', 'code': 'CODE2345'}, 201)
            : http.Response.bytes(utf8.encode(jsonEncode(patients)), 200);
      case '/me':
        return profile ? json({'id': 'u', 'role': role, 'name': 'Lina', 'ai_consent': aiConsent}) : error(403, 'no_profile');
      case '/me/profile':
        profile = true;
        return json({'id': 'u'}, 201);
      case '/me/care-plan':
        return json({'care_plan': linked ? {...plan, 'price_accepted': true} : null, 'physician_name': linked ? 'Dr. A' : null});
      case '/links/preview':
        return body['code'] == 'ABCD2345' ? json({...plan, 'physician_name': 'Dr. A'}) : error(409, 'code_invalid');
      case '/links/join':
        linked = true;
        return json({});
      case '/entries/readings':
        return onReading?.call(body) ?? json(reading(value: body['value']), 201);
      case '/entries/timeline':
        final now = DateTime.now();
        final isToday = r.url.queryParameters['day'] ==
            '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
        return json({
          'hours': [
            for (var h = 0; h < 24; h++)
              {'hour': h, 'entries': [if (isToday) ...today.where((e) => DateTime.parse(e['measured_at']).toLocal().hour == h)]}
          ]
        });
    }
    return error(404, 'not_found');
  }
}
