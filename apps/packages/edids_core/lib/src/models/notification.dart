import 'json.dart';

class AppNotification {
  AppNotification({
    required this.id,
    required this.type,
    required this.title,
    required this.body,
    this.refType,
    this.refId,
    this.read = false,
    this.createdAt,
  });

  final int id;
  final String type;
  final String title;
  final String body;
  final String? refType;
  final int? refId;
  final bool read;
  final DateTime? createdAt;

  factory AppNotification.fromJson(Map<String, dynamic> j) => AppNotification(
    id: asInt(j['id']),
    type: asStr(j['type']) ?? '',
    title: asStr(j['title']) ?? '',
    body: asStr(j['body']) ?? '',
    refType: asStr(j['refType']),
    refId: asIntOrNull(j['refId']),
    read: asBool(j['isRead'] ?? j['read']),
    createdAt: asUtcTime(j['createdAt']),
  );
}

/// Unread count and newest message of one kind, e.g. STOCK (GET /me/notifications/groups).
class NotificationGroup {
  NotificationGroup(this.group, this.unread, this.title, this.createdAt);
  final String group;
  final int unread;
  final String title;
  final DateTime? createdAt;

  factory NotificationGroup.fromJson(Map<String, dynamic> j) =>
      NotificationGroup(j['group'] as String, asInt(j['unread']), asStr(j['title']) ?? '', asUtcTime(j['createdAt']));
}
