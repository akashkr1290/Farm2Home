import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'api_exception.dart';
import 'config.dart';
import 'offline_cache.dart';
import 'session.dart';

/// Result of a GET that may have come from the offline cache.
class Fetched<T> {
  Fetched(this.data, {this.offlineSince});
  final T data;

  /// Set when the server was unreachable and this is the last saved copy.
  final DateTime? offlineSince;
  bool get isOffline => offlineSince != null;
}

/// Thin JSON client for the EDIDS REST API.
///
/// - adds the Bearer token and refreshes it before it expires (one refresh at a time)
/// - turns error bodies into [ApiException]
/// - [getCached] keeps the last good answer for offline viewing
class ApiClient {
  ApiClient(this.sessions, this.cache, {http.Client? client, String? baseUrl})
    : _http = client ?? _defaultClient(),
      _base = baseUrl ?? AppConfig.apiBase;

  final SessionStore sessions;
  final OfflineCache cache;
  final http.Client _http;
  final String _base;
  Future<void>? _refreshing;

  /// Called when the refresh token is no longer valid, so the app can show login.
  void Function()? onSessionExpired;

  static http.Client _defaultClient() {
    final io = HttpClient()..connectionTimeout = AppConfig.timeout;
    if (AppConfig.allowSelfSigned) io.badCertificateCallback = (_, _, _) => true;
    return IOClient(io);
  }

  Uri _uri(String path, [Map<String, Object?>? query]) {
    final q = <String, String>{};
    query?.forEach((k, v) {
      if (v != null && v.toString().isNotEmpty) q[k] = v.toString();
    });
    return Uri.parse('$_base$path').replace(queryParameters: q.isEmpty ? null : q);
  }

  Future<dynamic> get(String path, {Map<String, Object?>? query}) => _send('GET', path, query: query);

  Future<dynamic> post(String path, {Object? body, Map<String, Object?>? query, Map<String, String>? headers}) =>
      _send('POST', path, body: body, query: query, headers: headers);

  Future<dynamic> put(String path, {Object? body}) => _send('PUT', path, body: body);

  Future<dynamic> delete(String path) => _send('DELETE', path);

  /// GET that falls back to the cached copy when the phone is offline.
  Future<Fetched<T>> getCached<T>(String path, T Function(dynamic json) parse, {Map<String, Object?>? query}) async {
    final key = _uri(path, query).toString();
    try {
      final json = await get(path, query: query);
      await cache.put(key, json);
      return Fetched(parse(json));
    } on ApiException catch (e) {
      final c = e.isNetwork ? cache.get(key) : null;
      if (c == null) rethrow;
      return Fetched(parse(c.data), offlineSince: c.savedAt);
    }
  }

  Future<dynamic> _send(
    String method,
    String path, {
    Object? body,
    Map<String, Object?>? query,
    Map<String, String>? headers,
    bool retried = false,
  }) async {
    final s = sessions.current;
    if (s != null && s.expiringSoon && !path.startsWith('/auth/')) await _refresh();

    final req = http.Request(method, _uri(path, query))
      ..headers['Accept'] = 'application/json'
      ..headers.addAll(headers ?? const {});
    final token = sessions.current?.accessToken;
    if (token != null && !path.startsWith('/auth/')) req.headers['Authorization'] = 'Bearer $token';
    if (body != null) {
      req.headers['Content-Type'] = 'application/json';
      req.body = jsonEncode(body);
    }

    http.Response res;
    try {
      res = await http.Response.fromStream(await _http.send(req).timeout(AppConfig.timeout));
    } on SocketException {
      throw ApiException.network();
    } on TimeoutException {
      throw ApiException.network();
    } on http.ClientException {
      throw ApiException.network();
    } on HandshakeException {
      throw ApiException(0, 'TLS', 'Secure connection failed');
    }

    if (res.statusCode == 401 && !retried && sessions.current != null && !path.startsWith('/auth/')) {
      await _refresh();
      if (sessions.current != null) {
        return _send(method, path, body: body, query: query, headers: headers, retried: true);
      }
    }

    final text = utf8.decode(res.bodyBytes);
    final json = text.isEmpty ? null : _tryJson(text);
    if (res.statusCode >= 200 && res.statusCode < 300) return json;
    throw ApiException.fromBody(res.statusCode, json is Map<String, dynamic> ? json : null);
  }

  static Object? _tryJson(String text) {
    try {
      return jsonDecode(text);
    } on FormatException {
      return text;
    }
  }

  Future<void> _refresh() => _refreshing ??= _doRefresh().whenComplete(() => _refreshing = null);

  Future<void> _doRefresh() async {
    final s = sessions.current;
    if (s == null) return;
    try {
      final t = await post('/auth/refresh', body: {'refreshToken': s.refreshToken});
      await sessions.save(Session.fromTokens(t as Map<String, dynamic>));
    } on ApiException catch (e) {
      if (e.isNetwork) return; // keep the session; try again when online
      await sessions.clear();
      onSessionExpired?.call();
    }
  }

  // ---------------------------------------------------------------- auth

  Future<Map<String, dynamic>> sendOtp(String mobile, String role) async =>
      await post('/auth/otp/send', body: {'mobile': mobile, 'role': role}) as Map<String, dynamic>;

  /// Returns true when this is a new account (ask for the name).
  Future<bool> verifyOtp(String mobile, String role, String otp, {String? fullName}) async {
    final t = await post(
      '/auth/otp/verify',
      body: {'mobile': mobile, 'role': role, 'otp': otp, 'fullName': ?fullName},
    ) as Map<String, dynamic>;
    await sessions.save(Session.fromTokens(t));
    return t['newUser'] == true;
  }

  Future<void> passwordLogin(String mobile, String role, String password) async {
    final t =
        await post('/auth/login', body: {'mobile': mobile, 'role': role, 'password': password}) as Map<String, dynamic>;
    await sessions.save(Session.fromTokens(t));
  }

  /// Extra clean-up on logout, e.g. dropping the push token.
  Future<void> Function()? beforeLogout;

  Future<void> logout() async {
    await beforeLogout?.call();
    final s = sessions.current;
    if (s != null) {
      try {
        await post('/auth/logout', body: {'refreshToken': s.refreshToken});
      } on ApiException {
        // logging out locally is enough when offline
      }
    }
    await sessions.clear();
    await cache.clearAll();
  }

  /// Registers the phone for push notifications (FCM token).
  Future<void> registerDevice(String token) =>
      post('/me/devices', body: {'token': token, 'platform': Platform.isIOS ? 'IOS' : 'ANDROID'});
}
