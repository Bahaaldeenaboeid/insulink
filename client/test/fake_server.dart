import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:insulink/alarms.dart';
import 'package:insulink/api.dart';
import 'package:insulink/app_state.dart';
import 'package:insulink/devices.dart';
import 'package:insulink/strings.dart';

/// Tests are written with the English texts. Where the app is in Arabic, this gives the Arabic one, or [en] if it is not an app text.
String tr(String en) {
  if (FakeServer.current.state.locale == const Locale('en')) return en;
  if (texts.values.where((t) => t[1] == en).firstOrNull case final t?) return t[0];
  final value = RegExp(r'\{\w\}');
  final templates = texts.values.where((t) => value.hasMatch(t[1]) && t[1].replaceAll(value, '').trim().length > 1).toList()
    ..sort((a, b) => b[1].length - a[1].length);
  for (final t in templates) {
    final names = [for (final m in value.allMatches(t[1])) m[0]!];
    final m = RegExp('^${t[1].split(value).map(RegExp.escape).join('(.*)')}\$', dotAll: true).firstMatch(en);
    if (m != null) return [for (final (i, n) in names.indexed) (n, m[i + 1]!)].fold(t[0], (s, x) => s.replaceAll(x.$1, x.$2));
  }
  return en;
}

/// Part of a text of the app: any whole text that contains [en].
String trPart(String en) {
  if (tr(en) case final whole when whole != en || FakeServer.current.state.locale == const Locale('en')) return whole;
  final t = en.length < 8 ? null : texts.values.where((t) => t[1].contains(en)).firstOrNull;
  return t == null ? en : (t[0].split(RegExp(r'\{\w\}'))..sort((a, b) => b.length - a.length)).first;
}

Finder txt(String en) => find.text(tr(en));
Finder has(Pattern en) => find.textContaining(en is String ? trPart(en) : en);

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
  FakeServer() {
    current = this;
  }
  static late FakeServer current;
  bool? web; // the website; by default for physicians only
  int requests = 0;
  bool priceAccepted = true;
  Future<void>? wait; // holds back the answers until it completes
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
  List<Map<String, dynamic>> advice = [], newDrafts = [], myAdvice = [];
  String draftStatus = 'ready';
  List<Map<String, dynamic>> notifications = []; // newest first
  List<Map<String, dynamic>> doctors = [], waitingRequests = [];
  Map<String, dynamic>? careRequest, listing;
  List<Map<String, dynamic>> therapy = [], suggestions = []; // newest first
  String checkStatus = 'no_change';
  List<Map<String, dynamic>> foods = [];
  final uploads = <String, String>{}; // path -> body of the upload
  List<Map<String, dynamic>> today = [];
  final posted = <String, List<Map<String, dynamic>>>{};
  http.Response Function(Map<String, dynamic> entry)? onReading;

  FakeAlarms? alarms = FakeAlarms();
  final store = MemoryStore();
  late final api = Api(store: store, apiUrl: 'http://api', authUrl: 'http://auth', anonKey: 'anon', client: MockClient(_answer));
  late final state = AppState(api, web: web ?? role == 'physician', devices: Devices(
      alarms: alarms,
      recorder: () => FakeRecorder(this),
      photo: ({required camera}) async {
        usedCamera = camera;
        return photo;
      }));

  /// Starts signed in. The language is the physician's choice; patients always get Arabic.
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
    requests++;
    if (offline) throw http.ClientException('no connection');
    final path = r.url.path;
    final upload = r.headers['content-type']?.startsWith('multipart') ?? false;
    if (upload) uploads[path] = latin1.decode(r.bodyBytes);
    final body = upload || r.body.isEmpty ? <String, dynamic>{} : jsonDecode(r.body) as Map<String, dynamic>;
    if (r.method != 'GET') posted.putIfAbsent(path, () => []).add(body);
    if (wait != null) await wait;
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
    if (path == '/api/v1/foods') return json(foods);
    if (path.startsWith('/api/v1/patients/') && (path.endsWith('/therapy') || path.contains('/suggestions/'))) {
      void add(Object? icr, Object? isf) => therapy.insert(0, {
            'version': therapy.length + 1, 'icr': icr, 'isf': isf, 'physician_name': 'Dr. A', 'approved_at': DateTime.now().toUtc().toIso8601String()
          });
      if (path.endsWith('/check')) return json({'status': checkStatus});
      if (r.method == 'GET') return json({'history': therapy, 'suggestions': suggestions, 'ranges': null});
      if (r.method == 'PUT') {
        if (body['version'] != therapy.length) return error(409, 'values_changed');
        add(body['icr'], body['isf']);
        return json(therapy.first);
      }
      final x = suggestions.removeAt(0), now = {...therapy.first};
      if (body['action'] == 'approve') {
        now[x['parameter']] = body['value'];
        add(now['icr'], now['isf']);
      }
      return json(x);
    }
    if (path.startsWith('/api/v1/patients/') && path.contains('/advice')) {
      if (path.endsWith('/drafts')) {
        advice = [...advice.where((a) => a['status'] == 'approved'), ...newDrafts];
        return json({'status': draftStatus});
      }
      if (path.endsWith('/decision')) {
        final a = advice.where((a) => a['id'] == path.split('/')[6]).firstOrNull;
        if (a == null) return error(409, 'already_decided');
        if (body['decision'] == 'approve') {
          a.addAll({'status': 'approved', 'message': body['message'], 'decided_at': DateTime.now().toUtc().toIso8601String()});
        } else {
          advice.remove(a);
        }
        return json(a);
      }
      return http.Response.bytes(utf8.encode(jsonEncode(advice)), 200);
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
      case '/doctors':
        return http.Response.bytes(utf8.encode(jsonEncode(doctors)), 200);
      case '/me/care-request':
        if (r.method == 'POST') careRequest = {'status': 'waiting', 'physician_name': 'Dr. A', 'code': null};
        if (r.method == 'DELETE') careRequest = null;
        return r.method == 'DELETE' ? http.Response('', 204) : json({'request': careRequest});
      case '/physician/requests':
        return http.Response.bytes(utf8.encode(jsonEncode(waitingRequests)), 200);
      case '/physician/requests/q/accept' || '/physician/requests/q/decline':
        waitingRequests.clear();
        return http.Response('', 204);
      case '/physician/listing':
        if (r.method == 'PUT') listing = {...body, 'physician_id': 'd', 'name': 'Dr. A', 'approved': false};
        return r.method == 'PUT' ? json(listing!) : json({'listing': listing, 'workplace': 'Clinic A'});
      case '/notifications':
        return http.Response.bytes(utf8.encode(jsonEncode(notifications)), 200);
      case '/notifications/read':
        for (final n in notifications) {
          if ((body['ids'] as List).contains(n['id'])) n['read'] = true;
        }
        return http.Response('', 204);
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
      case '/me/therapy-settings':
        return json({'current': therapy.firstOrNull, 'history': therapy.skip(1).toList()});
      case '/me/advice':
        return http.Response.bytes(utf8.encode(jsonEncode(myAdvice)), 200);
      case '/me/care-plan':
        return json({'care_plan': linked ? {...plan, 'price_accepted': priceAccepted} : null, 'physician_name': linked ? 'Dr. A' : null});
      case '/me/care-plan/accept-price':
        priceAccepted = true;
        return json({...plan, 'price_accepted': true});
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
