import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import 'models.dart';

/// `code` is translated by `S.error`; `network` = the server could not be reached.
class ApiError implements Exception {
  ApiError(this.code, [this.status = 0]);
  final String code;
  final int status;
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
    final j = _json(r);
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
        try {
          await _keep(await _auth('token?grant_type=refresh_token', {'refresh_token': _refresh}));
        } on ApiError catch (e) {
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
      final request = http.Request(method, uri)..headers.addAll(headers);
      if (body != null) {
        request.headers['Content-Type'] = 'application/json';
        request.body = jsonEncode(body);
      }
      return await http.Response.fromStream(await _client.send(request)).timeout(const Duration(seconds: 95));
    } on TimeoutException {
      throw ApiError('network');
    } on http.ClientException {
      throw ApiError('network');
    } finally {
      slow.cancel();
      if (counted) connecting.value = --_slow > 0;
    }
  }

  static Map<String, dynamic> _json(http.Response r) {
    try {
      return jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      return {}; // for example an HTML error page from the host
    }
  }

  Future<Map<String, dynamic>> _call(String method, String path, [Object? body]) async {
    if (!signedIn) throw ApiError('signed_out', 401);
    if (_access == null || DateTime.now().isAfter(_expires.subtract(const Duration(minutes: 1)))) await _renew();
    final uri = Uri.parse('$apiUrl/api/v1$path');
    var r = await _send(method, uri, {'Authorization': 'Bearer $_access'}, body);
    if (r.statusCode == 401) {
      await _renew();
      r = await _send(method, uri, {'Authorization': 'Bearer $_access'}, body);
    }
    final j = _json(r);
    if (r.statusCode >= 400) throw ApiError('${(j['error'] as Map?)?['code'] ?? 'unknown'}', r.statusCode);
    return j;
  }

  // ---------------- the API
  /// Null = signed up, but no profile yet.
  Future<({String name, String role})?> me() async {
    try {
      final j = await _call('GET', '/me');
      return (name: j['name'] as String, role: j['role'] as String);
    } on ApiError catch (e) {
      if (e.code == 'no_profile') return null;
      rethrow;
    }
  }

  Future<void> createProfile(String name, String language, String consentVersion) => _call('POST', '/me/profile', {
        'role': 'patient',
        'full_name': name,
        'language': language,
        'accept_processing': true,
        'consent_text_version': consentVersion,
      });

  Future<CarePlan?> carePlan() async {
    final j = await _call('GET', '/me/care-plan');
    return j['care_plan'] == null ? null : CarePlan.fromJson(j['care_plan'], physicianName: j['physician_name']);
  }

  Future<CarePlan> previewPlan(String code) async =>
      CarePlan.fromJson(await _call('POST', '/links/preview', {'code': code}));

  Future<void> join(String code, String consentVersion) => _call('POST', '/links/join',
      {'code': code, 'accept_plan_and_price': true, 'consent_text_version': consentVersion});

  Future<Reading> saveReading(Map<String, dynamic> entry) async =>
      Reading.fromJson(await _call('POST', '/entries/readings', entry));

  /// 24 lists, one for each hour of the day.
  Future<List<List<Reading>>> timeline(DateTime day) async {
    final j = await _call('GET', '/entries/timeline?day=${isoDay(day)}');
    return [
      for (final h in j['hours']) [for (final e in h['entries']) Reading.fromJson(e)]
    ];
  }
}
