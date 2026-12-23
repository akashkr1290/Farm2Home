import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Logged-in user, kept in the phone's encrypted storage.
class Session {
  Session({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAt,
    required this.userId,
    required this.role,
    this.retailerId,
    this.fullName,
  });

  final String accessToken;
  final String refreshToken;
  final DateTime expiresAt;
  final int userId;
  final String role;
  final int? retailerId;
  final String? fullName;

  bool get isAdmin => role == 'ADMIN';

  /// The admin can do everything the owner can.
  bool get isOwner => role == 'OWNER' || isAdmin;
  bool get isStaff => role == 'FARM_STAFF';
  bool get isRetailer => role == 'RETAILER';
  bool get isCustomer => role == 'CUSTOMER';

  bool get expiringSoon => DateTime.now().isAfter(expiresAt.subtract(const Duration(seconds: 60)));

  factory Session.fromTokens(Map<String, dynamic> t) => Session(
    accessToken: t['accessToken'] as String,
    refreshToken: t['refreshToken'] as String,
    expiresAt: DateTime.now().add(Duration(seconds: (t['expiresIn'] as num).toInt())),
    userId: (t['userId'] as num).toInt(),
    role: t['role'] as String,
    retailerId: (t['retailerId'] as num?)?.toInt(),
    fullName: t['fullName'] as String?,
  );

  Map<String, dynamic> toJson() => {
    'accessToken': accessToken,
    'refreshToken': refreshToken,
    'expiresAt': expiresAt.toIso8601String(),
    'userId': userId,
    'role': role,
    'retailerId': retailerId,
    'fullName': fullName,
  };

  factory Session.fromJson(Map<String, dynamic> j) => Session(
    accessToken: j['accessToken'] as String,
    refreshToken: j['refreshToken'] as String,
    expiresAt: DateTime.parse(j['expiresAt'] as String),
    userId: j['userId'] as int,
    role: j['role'] as String,
    retailerId: j['retailerId'] as int?,
    fullName: j['fullName'] as String?,
  );
}

/// Holds the current session and tells listeners when it changes (login/logout).
class SessionStore extends ChangeNotifier {
  SessionStore({FlutterSecureStorage? storage}) : _storage = storage ?? const FlutterSecureStorage();

  static const _key = 'edids_session';
  final FlutterSecureStorage _storage;
  Session? _current;

  Session? get current => _current;
  bool get loggedIn => _current != null;

  Future<void> load() async {
    try {
      final raw = await _storage.read(key: _key);
      if (raw != null) _current = Session.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      await _storage.delete(key: _key);
    }
    notifyListeners();
  }

  Future<void> save(Session s) async {
    _current = s;
    await _storage.write(key: _key, value: jsonEncode(s.toJson()));
    notifyListeners();
  }

  Future<void> clear() async {
    _current = null;
    await _storage.delete(key: _key);
    notifyListeners();
  }
}
