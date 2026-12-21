/// Small helpers so models stay readable. The backend sends money as JSON numbers,
/// dates as `2026-12-21` and times as `2026-12-21T10:15:30` (UTC).
int asInt(Object? v) => v == null ? 0 : (v is num ? v.toInt() : int.parse(v.toString()));
int? asIntOrNull(Object? v) => v == null ? null : asInt(v);
double asDouble(Object? v) => v == null ? 0 : (v is num ? v.toDouble() : double.parse(v.toString()));
double? asDoubleOrNull(Object? v) => v == null ? null : asDouble(v);
bool asBool(Object? v) => v == true || v == 1 || v == '1' || v == 'true';
String? asStr(Object? v) => v?.toString();
DateTime? asDate(Object? v) => v == null ? null : DateTime.tryParse(v.toString());

/// Server timestamps have no zone and are UTC; show them in phone time.
DateTime? asUtcTime(Object? v) {
  if (v == null) return null;
  final s = v.toString();
  final d = DateTime.tryParse(s.endsWith('Z') || s.contains('+') ? s : '${s}Z');
  return d?.toLocal();
}

List<T> asList<T>(Object? v, T Function(Map<String, dynamic>) f) =>
    (v as List? ?? const []).map((e) => f(e as Map<String, dynamic>)).toList();

String isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
