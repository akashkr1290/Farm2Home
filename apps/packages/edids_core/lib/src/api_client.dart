import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'api_exception.dart';
import 'config.dart';
import 'http_io.dart' if (dart.library.js_interop) 'http_web.dart' as platform;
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

  static http.Client _defaultClient() => platform.createHttpClient();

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

  /// Sends a photo as it is. Slow networks get more time than for a normal call.
  Future<dynamic> upload(String path, Uint8List photo) =>
      _send('POST', path, body: photo, timeout: const Duration(seconds: 60));

  /// Loads a photo.
  Future<Uint8List> getBytes(String path) async => await _send('GET', path, binary: true) as Uint8List;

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
    Duration timeout = AppConfig.timeout,
    bool binary = false,
    bool retried = false,
  }) async {
    final s = sessions.current;
    if (s != null && s.expiringSoon && !path.startsWith('/auth/')) await _refresh();

    final req = http.Request(method, _uri(path, query))
      ..headers['Accept'] = binary ? '*/*' : 'application/json'
      ..headers.addAll(headers ?? const {});
    final token = sessions.current?.accessToken;
    if (token != null && !path.startsWith('/auth/')) req.headers['Authorization'] = 'Bearer $token';
    if (body is Uint8List) {
      req.headers['Content-Type'] = 'image/jpeg';
      req.bodyBytes = body;
    } else if (body != null) {
      req.headers['Content-Type'] = 'application/json';
      req.body = jsonEncode(body);
    }

    http.Response res;
    try {
      res = await http.Response.fromStream(await _http.send(req).timeout(timeout));
    } on TimeoutException {
      throw ApiException.network();
    } on http.ClientException {
      throw ApiException.network();
    } catch (e) {
      if (platform.isNetworkError(e)) throw ApiException.network();
      rethrow;
    }

    if (res.statusCode == 401 && !retried && sessions.current != null && !path.startsWith('/auth/')) {
      await _refresh();
      if (sessions.current != null) {
        return _send(
          method,
          path,
          body: body,
          query: query,
          headers: headers,
          timeout: timeout,
          binary: binary,
          retried: true,
        );
      }
    }

    if (binary && res.statusCode == 200) return res.bodyBytes;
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

  /// [login] is a mobile number or a confirmed email.
  Future<void> passwordLogin(String login, String role, String password) async {
    final t =
        await post('/auth/login', body: {'login': login, 'role': role, 'password': password}) as Map<String, dynamic>;
    await sessions.save(Session.fromTokens(t));
  }

  /// Whether the server can send codes by SMS; email always works.
  Future<bool> smsCodesOffered() async => (await get('/auth/options') as Map<String, dynamic>)['sms'] == true;

  /// Sends a code; [confirmRegistration] then creates the account.
  Future<void> register(Map<String, Object?> details) => post('/auth/register', body: details);

  Future<void> confirmRegistration(String destination, String code) async {
    final t = await post('/auth/register/verify', body: {'destination': destination, 'otp': code});
    await sessions.save(Session.fromTokens(t as Map<String, dynamic>));
  }

  Future<void> forgotPassword(String login, String role) =>
      post('/auth/password/forgot', body: {'login': login, 'role': role});

  Future<void> resetPassword(String login, String role, String code, String newPassword) =>
      post('/auth/password/reset', body: {'login': login, 'role': role, 'otp': code, 'newPassword': newPassword});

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
      post('/me/devices', body: {'token': token, 'platform': platform.devicePlatform()});
}
