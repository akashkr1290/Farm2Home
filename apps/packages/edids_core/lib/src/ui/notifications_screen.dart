import 'package:material_ui/material_ui.dart';

import '../models/json.dart';
import '../models/notification.dart';
import 'app_scope.dart';
import 'format.dart';
import 'widgets.dart';

/// In-app notifications for any role (GET /me/notifications).
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key, this.onOpen});

  /// Called when a notification about an order or dispatch is tapped.
  final void Function(BuildContext context, AppNotification n)? onOpen;

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  final _view = GlobalKey<AsyncViewState<List<AppNotification>>>();

  Future<void> _markAll() async {
    await guard(context, () => context.api.post('/me/notifications/read'));
    _view.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(context.tr('notifications')),
      actions: [
        IconButton(tooltip: context.tr('notifications.markAll'), icon: const Icon(Icons.done_all), onPressed: _markAll),
      ],
    ),
    body: AsyncView<List<AppNotification>>(
      key: _view,
      load: () => context.api.getCached(
        '/me/notifications',
        (j) => asList((j as Map<String, dynamic>)['items'], AppNotification.fromJson),
        query: {'size': 50},
      ),
      isEmpty: (l) => l.isEmpty,
      builder: (context, list) => ListView.separated(
        itemCount: list.length,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (context, i) {
          final n = list[i];
          return ListTile(
            leading: Icon(
              n.read ? Icons.notifications_none : Icons.notifications_active,
              color: n.read ? null : Theme.of(context).colorScheme.primary,
            ),
            title: Text(n.title, style: TextStyle(fontWeight: n.read ? FontWeight.normal : FontWeight.bold)),
            subtitle: Text('${n.body}\n${dateTimeText(n.createdAt)}'),
            isThreeLine: true,
            onTap: () async {
              if (!n.read) context.api.post('/me/notifications/read', query: {'id': n.id}).ignore();
              widget.onOpen?.call(context, n);
            },
          );
        },
      ),
    ),
  );
}

/// Bell icon with the unread count.
class NotificationBell extends StatefulWidget {
  const NotificationBell({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  State<NotificationBell> createState() => NotificationBellState();
}

class NotificationBellState extends State<NotificationBell> {
  int _unread = 0;

  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh() async {
    try {
      final j = await context.api.get('/me/notifications', query: {'size': 1}) as Map<String, dynamic>;
      if (mounted) setState(() => _unread = asInt(j['unread']));
    } catch (_) {
      // badge is optional
    }
  }

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: context.tr('notifications'),
    onPressed: () {
      widget.onTap();
      setState(() => _unread = 0);
    },
    icon: Badge(isLabelVisible: _unread > 0, label: Text('$_unread'), child: const Icon(Icons.notifications_outlined)),
  );
}
