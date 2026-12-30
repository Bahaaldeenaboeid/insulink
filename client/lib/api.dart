import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart' show MediaType;

import 'models.dart';

/// `code` is translated by `S.error`; `network` = the server could not be reached.
class ApiError implements Exception {
  ApiError(this.code, [this.status = 0, this.transcript]);
  final String code;
  final int status;

  /// Voice failed after the speech was understood: the text is kept for the patient (FR-09).
  final String? transcript;
  @override
  String toString() => 'ApiError($status, $code)';
}

/// Small encrypted storage for the session and settings.
abstract class Store {
  Future<String?> read(String key);
  Future<void> write(String key, String? value);
}

class SecureStore implements Store {
  final _s = const FlutterSecureStorage();
  @override
  Future<String?> read(String key) => _s.read(key: key);
  @override
  Future<void> write(String key, String? value) =>
      value == null ? _s.delete(key: key) : _s.write(key: key, value: value);
}

/// A recording or photo to send.
class Upload {
  const Upload(this.field, this.name, this.type, this.bytes, [this.fields = const {}]);
  final String field, name, type;
  final Uint8List bytes;
  final Map<String, String> fields;
}

class Api {
  Api({required this.store, required this.apiUrl, required this.authUrl, required this.anonKey, http.Client? client})
      : _client = client ?? http.Client();

  final Store store;
  final String apiUrl, authUrl, anonKey;
  final http.Client _client;

  /// True while a request is slow: the free server may be waking up (NFR-04).
  final connecting = ValueNotifier(false);
  VoidCallback? onSignedOut;

  String? _access, _refresh;
  DateTime _expires = DateTime(0);
  Future<void>? _refreshing;
  int _slow = 0;

  bool get signedIn => _refresh != null;

  // ---------------- session (Supabase Auth)
  Future<void> restore() async {
    _refresh = await store.read('refresh_token');
  }

  Future<void> signIn(String email, String password) async =>
      _keep(await _auth('token?grant_type=password', {'email': email, 'password': password}));

  /// False = the account exists but the email must be confirmed first.
  Future<bool> signUp(String email, String password) async {
    final j = await _auth('signup', {'email': email, 'password': password});
    if (j['access_token'] == null) return false;
    await _keep(j);
    return true;
  }

  Future<void> signOut() async {
    _access = _refresh = null;
    await store.write('refresh_token', null);
    onSignedOut?.call();
  }

  Future<Map<String, dynamic>> _auth(String path, Map<String, dynamic> body) async {
    final r = await _send('POST', Uri.parse('$authUrl/auth/v1/$path'), {'apikey': anonKey}, body);
    final j = _map(r);
    if (r.statusCode >= 400) throw ApiError('${j['error_code'] ?? j['error'] ?? 'unknown'}', r.statusCode);
    return j;
  }

  Future<void> _keep(Map<String, dynamic> j) async {
    _access = j['access_token'];
    _refresh = j['refresh_token'];
    _expires = DateTime.now().add(Duration(seconds: j['expires_in'] as int));
    await store.write('refresh_token', _refresh);
  }

  /// A refresh token works once, so requests made together share one refresh.
  Future<void> _renew() => _refreshing ??= () async {
        final used = _refresh;
        try {
          final j = await _auth('token?grant_type=refresh_token', {'refresh_token': used});
          if (_refresh != used) throw ApiError('signed_out', 401); // signed out meanwhile: stay signed out
          await _keep(j);
        } on ApiError catch (e) {
          if (_refresh != used) throw ApiError('signed_out', 401);
          if (e.status != 400 && e.status != 401 && e.status != 403) rethrow; // no connection: stay signed in
          await signOut();
          throw ApiError('signed_out', 401);
        } finally {
          _refreshing = null;
        }
      }();

  // ---------------- requests
  Future<http.Response> _send(String method, Uri uri, Map<String, String> headers, [Object? body]) async {
    var counted = false;
    final slow = Timer(const Duration(seconds: 3), () {
      counted = true;
      connecting.value = ++_slow > 0;
    });
    try {
      final http.BaseRequest request;
      if (body is Upload) {
        request = http.MultipartRequest(method, uri)
          ..fields.addAll(body.fields)
          ..files.add(http.MultipartFile.fromBytes(body.field, body.bytes,
              filename: body.name, contentType: MediaType.parse(body.type)));
      } else {
        final r = request = http.Request(method, uri);
        if (body != null) {
          r.headers['Content-Type'] = 'application/json';
          r.body = jsonEncode(body);
        }
      }
      request.headers.addAll(headers);
      return await _client.send(request).then(http.Response.fromStream).timeout(const Duration(seconds: 95));
    } on TimeoutException {
      throw ApiError('network');
    } on http.ClientException {
      throw ApiError('network');
    } finally {
      slow.cancel();
      if (counted) connecting.value = --_slow > 0;
    }
  }

  static dynamic _json(http.Response r) {
    try {
      return jsonDecode(utf8.decode(r.bodyBytes));
    } catch (_) {
      return null; // for example an HTML error page from the host
    }
  }

  static Map<String, dynamic> _map(http.Response r) => switch (_json(r)) { final Map<String, dynamic> m => m, _ => {} };

  Future<Map<String, dynamic>> _call(String method, String path, [Object? body]) async => _map(await _request(method, path, body));

  Future<List<dynamic>> _list(String path) async => _json(await _request('GET', path)) as List;

  Future<http.Response> _request(String method, String path, [Object? body]) async {
    if (!signedIn) throw ApiError('signed_out', 401);
    if (_access == null || DateTime.now().isAfter(_expires.subtract(const Duration(minutes: 1)))) await _renew();
    final uri = Uri.parse('$apiUrl/api/v1$path');
    var r = await _send(method, uri, {'Authorization': 'Bearer $_access'}, body);
    if (r.statusCode == 401) {
      await _renew();
      r = await _send(method, uri, {'Authorization': 'Bearer $_access'}, body);
    }
    if (r.statusCode >= 400) {
      final e = _map(r)['error'] as Map?;
      throw ApiError('${e?['code'] ?? 'unknown'}', r.statusCode, e?['transcript'] as String?);
    }
    return r;
  }

  // ---------------- the API
  /// Null = signed up, but no profile yet.
  Future<({String name, String role, bool aiConsent})?> me() async {
    try {
      final j = await _call('GET', '/me');
      return (name: j['name'] as String, role: j['role'] as String, aiConsent: j['ai_consent'] == true);
    } on ApiError catch (e) {
      if (e.code == 'no_profile') return null;
      rethrow;
    }
  }

  /// Specialty and workplace are for physicians (FR-AUTH-004).
  Future<void> createProfile(String name, String language, String consentVersion, {String? specialty, String? workplace}) =>
      _call('POST', '/me/profile', {
        'role': specialty == null ? 'patient' : 'physician',
        'full_name': name,
        'language': language,
        'accept_processing': true,
        'consent_text_version': consentVersion,
        'specialty': ?specialty,
        'workplace': ?workplace,
      });

  // ---------------- AI-assisted entry: drafts only, nothing is saved (FR-06, FR-09)
  Future<void> setAiConsent(bool agree, String consentVersion) => agree
      ? _call('POST', '/consents', {'type': 'cross_border', 'text_version': consentVersion})
      : _call('DELETE', '/consents/cross_border');

  Future<Map<String, dynamic>> readVoice(Uint8List wav) =>
      _call('POST', '/ai/voice', Upload('audio', 'note.wav', 'audio/wav', wav));

  /// Without [takenAt] the server uses the time stored in the photo.
  Future<Map<String, dynamic>> readMeterPhoto(Uint8List image, DateTime? takenAt) => _call('POST', '/ai/meter-photo',
      Upload('image', 'meter.jpg', 'image/jpeg', image, {if (takenAt != null) 'taken_at': isoUtc(takenAt)}));

  Future<CarePlan?> carePlan() async {
    final j = await _call('GET', '/me/care-plan');
    return j['care_plan'] == null ? null : CarePlan.fromJson(j['care_plan'], physicianName: j['physician_name']);
  }

  Future<CarePlan> previewPlan(String code) async =>
      CarePlan.fromJson(await _call('POST', '/links/preview', {'code': code}));

  Future<void> join(String code, String consentVersion) => _call('POST', '/links/join',
      {'code': code, 'accept_plan_and_price': true, 'consent_text_version': consentVersion});

  // ---------------- search for a physician
  Future<List<Doctor>> doctors() async => [for (final j in await _list('/doctors')) Doctor.fromJson(j)];

  Future<CareRequest?> careRequest() async {
    final j = (await _call('GET', '/me/care-request'))['request'];
    return j == null ? null : CareRequest.fromJson(j);
  }

  Future<void> sendRequest(String physician, String? note) =>
      _call('POST', '/me/care-request', {'physician_id': physician, 'message': ?note});

  Future<void> takeRequestBack() => _call('DELETE', '/me/care-request');

  /// The price the patient saw: the server refuses if there is a newer one.
  Future<void> acceptPrice(CarePlan p) =>
      _call('POST', '/me/care-plan/accept-price', {'amount': p.amount, 'currency': p.currency, 'period': p.period});

  Future<Reading> saveReading(Map<String, dynamic> entry) async =>
      Reading.fromJson(await _call('POST', '/entries/readings', entry));

  /// 24 lists, one for each hour of the day.
  Future<List<List<Reading>>> timeline(DateTime day) async {
    final j = await _call('GET', '/entries/timeline?day=${isoDay(day)}');
    return [
      for (final h in j['hours']) [for (final e in h['entries']) Reading.fromJson(e)]
    ];
  }

  /// Lifestyle advice the physician approved.
  Future<List<MyAdvice>> myAdvice() async => [for (final j in await _list('/me/advice')) MyAdvice.fromJson(j)];

  /// The Palestinian food table (FR-07).
  Future<List<Food>> foods() async => [for (final j in await _list('/foods')) Food.fromJson(j)];

  /// Approved ICR and ISF, newest first (FR-21).
  Future<List<Therapy>> myTherapy() async {
    final j = await _call('GET', '/me/therapy-settings');
    return [for (final t in [?j['current'], ...j['history']]) Therapy.fromJson(t)];
  }

  // ---------------- notifications (FR-22), for both sides
  Future<List<AppNotification>> notifications() async =>
      [for (final j in await _list('/notifications')) AppNotification.fromJson(j)];

  Future<void> readNotifications(List<String> ids) => _call('POST', '/notifications/read', {'ids': ids});

  // ---------------- physician dashboard
  Future<List<DoctorPatient>> patients() async => [for (final j in await _list('/physician/patients')) DoctorPatient.fromJson(j)];

  /// The new plan with the one-time code for the patient (FR-02).
  Future<DoctorPatient> addPatient(Map<String, dynamic> plan) async =>
      DoctorPatient.fromJson(await _call('POST', '/physician/patients', plan));

  Future<List<WaitingRequest>> requests() async => [for (final j in await _list('/physician/requests')) WaitingRequest.fromJson(j)];
  Future<void> acceptRequest(String id, Map<String, dynamic> plan) => _call('POST', '/physician/requests/$id/accept', plan);
  Future<void> declineRequest(String id) => _call('POST', '/physician/requests/$id/decline');

  Future<({Doctor? page, bool approved, bool listed, String? workplace})> myListing() async {
    final j = await _call('GET', '/physician/listing'), l = j['listing'];
    return (
      page: l == null ? null : Doctor.fromJson(l),
      approved: l?['approved'] == true,
      listed: l == null || l['listed'] == true,
      workplace: j['workplace'] as String?,
    );
  }

  Future<void> saveListing(Map<String, dynamic> page) => _call('PUT', '/physician/listing', page);

  Future<void> changePlan(String linkId, Map<String, dynamic> changes) => _call('PATCH', '/links/$linkId', changes);

  Future<Limits?> limits(String patient) async {
    final j = (await _call('GET', '/patients/$patient/thresholds'))['thresholds'];
    return j == null ? null : Limits.fromJson(j);
  }

  Future<void> saveLimits(String patient, Map<String, dynamic> limits) => _call('PUT', '/patients/$patient/thresholds', limits);

  Future<({List<Reading> readings, int waiting, DateTime? next})> patientReadings(String patient, int days) async {
    final j = await _call('GET', '/patients/$patient/readings?days=$days');
    return (
      readings: [for (final r in j['readings']) Reading.fromJson(r)],
      waiting: j['waiting_for_next_delivery'] as int,
      next: j['next_delivery'] == null ? null : DateTime.parse(j['next_delivery']).toLocal(),
    );
  }

  /// Null = not enough data yet (FR-15).
  Future<Set<String>?> unusual(String patient) async {
    final j = await _call('GET', '/patients/$patient/unusual');
    return j['status'] == 'ready' ? {...(j['reading_ids'] as List).cast<String>()} : null;
  }

  Future<void> markReviewed(String patient, String reading) => _call('POST', '/patients/$patient/readings/$reading/review');

  Future<List<Rule>> rules(String patient) async =>
      [for (final j in await _list('/patients/$patient/instruction-rules')) Rule.fromJson(j)];
  Future<void> addRule(String patient, Map<String, dynamic> rule) => _call('POST', '/patients/$patient/instruction-rules', rule);
  Future<void> setRuleActive(String patient, String rule, bool active) =>
      _call('PATCH', '/patients/$patient/instruction-rules/$rule', {'active': active});
  Future<void> deleteRule(String patient, String rule) => _call('DELETE', '/patients/$patient/instruction-rules/$rule');

  /// Drafts waiting for a decision and advice already sent.
  Future<List<Advice>> advice(String patient) async => [for (final j in await _list('/patients/$patient/advice')) Advice.fromJson(j)];

  /// ready, no_pattern, no_consent or unavailable.
  Future<String> draftAdvice(String patient, String language) async =>
      (await _call('POST', '/patients/$patient/advice/drafts', {'language': language}))['status'];

  /// approve (with the exact words), reject or withdraw.
  Future<void> decideAdvice(String patient, String id, String decision, [String? message]) =>
      _call('POST', '/patients/$patient/advice/$id/decision', {'decision': decision, 'message': message});

  Future<PatientTherapy> therapy(String patient) async => PatientTherapy.fromJson(await _call('GET', '/patients/$patient/therapy'));

  /// [version] is the version on the screen: the server refuses if there is a newer one.
  Future<void> saveTherapy(String patient, double? icr, double? isf, int version) =>
      _call('PUT', '/patients/$patient/therapy', {'icr': icr, 'isf': isf, 'version': version});

  /// ready, no_change, rules_not_set, values_not_set or limits_not_set.
  Future<String> checkSuggestions(String patient) async => (await _call('POST', '/patients/$patient/suggestions/check'))['status'];

  Future<void> decideSuggestion(String patient, String id, String action, {double? value, String? note}) =>
      _call('POST', '/patients/$patient/suggestions/$id/decision', {'action': action, 'value': ?value, 'note': ?note});

  Future<Report> report(String patient, DateTime from, DateTime to, String language) async => Report.fromJson(
      await _call('POST', '/patients/$patient/reports', {'from': isoDay(from), 'to': isoDay(to), 'language': language}));
}
