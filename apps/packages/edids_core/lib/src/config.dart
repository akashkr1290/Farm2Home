import 'package:flutter/foundation.dart';

/// Build-time settings, passed with --dart-define.
class AppConfig {
  AppConfig._();

  /// Base URL of the REST API, e.g. https://eggs.example.com/api/v1
  static const String apiBase = String.fromEnvironment('API_BASE', defaultValue: 'https://10.0.2.2/api/v1');

  /// Accept the self-signed bootstrap certificate. Ignored in release builds.
  static const bool _allowSelfSigned = bool.fromEnvironment('ALLOW_SELF_SIGNED');
  static bool get allowSelfSigned => _allowSelfSigned && !kReleaseMode;

  static const Duration timeout = Duration(seconds: 20);
}
