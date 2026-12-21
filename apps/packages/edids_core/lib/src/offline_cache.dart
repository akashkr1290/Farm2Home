import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Last good response of read-only screens, shown when the network is down (NFR-027).
class OfflineCache {
  OfflineCache._(this._prefs);

  static const _prefix = 'cache:';
  final SharedPreferences _prefs;

  static Future<OfflineCache> open() async => OfflineCache._(await SharedPreferences.getInstance());

  Future<void> put(String key, Object? json) => _prefs.setString(
        '$_prefix$key',
        jsonEncode({'at': DateTime.now().toIso8601String(), 'data': json}),
      );

  CachedValue? get(String key) {
    final raw = _prefs.getString('$_prefix$key');
    if (raw == null) return null;
    final m = jsonDecode(raw) as Map<String, dynamic>;
    return CachedValue(m['data'], DateTime.parse(m['at'] as String));
  }

  Future<void> clearAll() async {
    for (final k in _prefs.getKeys().where((k) => k.startsWith(_prefix)).toList()) {
      await _prefs.remove(k);
    }
  }
}

class CachedValue {
  CachedValue(this.data, this.savedAt);
  final Object? data;
  final DateTime savedAt;
}
