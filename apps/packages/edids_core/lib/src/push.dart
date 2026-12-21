import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'api_client.dart';

/// Push notifications through Firebase Cloud Messaging (FR-050).
///
/// Works only when the app was built with android/app/google-services.json.
/// Without it [init] quietly does nothing and the apps fall back to the in-app
/// notification list and screen refresh.
///
/// Uses FCM registration tokens because the backend sends with `message.token`
/// (HTTP v1). The newer installation-ID API needs backend changes first.
// ignore_for_file: deprecated_member_use
class Push {
  Push._();

  static bool _ready = false;
  static StreamSubscription<String>? _tokenSub;

  /// [onMessage] gets messages that arrive while the app is open.
  /// [onOpen] gets the data of a notification the user tapped.
  static Future<void> init(
    ApiClient api, {
    void Function(RemoteMessage m)? onMessage,
    void Function(Map<String, dynamic> data)? onOpen,
  }) async {
    try {
      await Firebase.initializeApp();
      _ready = true;
    } catch (e) {
      debugPrint('Push disabled: $e');
      return;
    }
    final fm = FirebaseMessaging.instance;
    await fm.requestPermission();
    if (onMessage != null) FirebaseMessaging.onMessage.listen(onMessage);
    if (onOpen != null) {
      FirebaseMessaging.onMessageOpenedApp.listen((m) => onOpen(m.data));
      final first = await fm.getInitialMessage();
      if (first != null) onOpen(first.data);
    }
    // register the phone whenever someone is logged in
    Future<void> register() async {
      if (!api.sessions.loggedIn) return;
      try {
        final t = await fm.getToken();
        if (t != null) await api.registerDevice(t);
      } catch (e) {
        debugPrint('Push token not registered: $e');
      }
    }

    api.sessions.addListener(register);
    _tokenSub = fm.onTokenRefresh.listen((t) {
      if (api.sessions.loggedIn) api.registerDevice(t).ignore();
    });
    await register();
  }

  /// Stops pushes to this phone (on logout).
  static Future<void> forget() async {
    if (!_ready) return;
    try {
      await FirebaseMessaging.instance.deleteToken();
    } catch (_) {}
  }

  static Future<void> dispose() async => _tokenSub?.cancel();
}
