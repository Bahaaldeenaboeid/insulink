import 'package:flutter/foundation.dart';

/// Addresses are given at build time, for example:
///   flutter run --dart-define=API_URL=https://… --dart-define=SUPABASE_URL=https://… --dart-define=SUPABASE_ANON_KEY=…
/// Without them the app talks to backend/dev_server.py on this computer.
/// Only the public "anon" key may ever be used here, never a service-role or AI key (NFR-07).
class Config {
  static const _api = String.fromEnvironment('API_URL');
  static const _auth = String.fromEnvironment('SUPABASE_URL');
  static const anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  /// An Android emulator reaches the computer it runs on at 10.0.2.2.
  static String get _local => !kIsWeb && defaultTargetPlatform == TargetPlatform.android
      ? 'http://10.0.2.2:8000'
      : 'http://127.0.0.1:8000';

  static String get apiUrl => _api.isNotEmpty ? _api : _local;
  static String get authUrl => _auth.isNotEmpty ? _auth : _local;

  static const consentVersion = '1.0';
}
