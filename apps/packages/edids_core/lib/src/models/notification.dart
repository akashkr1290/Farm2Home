import 'json.dart';

class AppNotification {
  AppNotification({
    required this.id,
    required this.title,
    required this.body,
    this.refType,
    this.refId,
    this.read = false,
    this.createdAt,
  });

  final int id;
  final String title;
  final String body;
  final String? refType;
  final int? refId;
  final bool read;
  final DateTime? createdAt;

  factory AppNotification.fromJson(Map<String, dynamic> j) => AppNotification(
    id: asInt(j['id']),
    title: asStr(j['title']) ?? '',
    body: asStr(j['body']) ?? '',
    refType: asStr(j['refType']),
    refId: asIntOrNull(j['refId']),
    read: asBool(j['isRead'] ?? j['read']),
    createdAt: asUtcTime(j['createdAt']),
  );
}
