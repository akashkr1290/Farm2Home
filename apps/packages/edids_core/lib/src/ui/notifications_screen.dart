import 'package:material_ui/material_ui.dart';

import '../api_exception.dart';
import '../models/json.dart';
import '../models/notification.dart';
import 'app_scope.dart';
import 'format.dart';
import 'soft.dart';
import 'widgets.dart';

typedef OpenNotification = void Function(BuildContext context, AppNotification n);

/// Notifications for any role: one box for each kind, a tap opens the messages of that kind.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key, this.onOpen});

  /// Called when a notification about an order or dispatch is tapped.
  final OpenNotification? onOpen;

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  final _view = GlobalKey<AsyncViewState<List<NotificationGroup>>>();

  Future<void> _open(String group) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => _GroupScreen(group, onOpen: widget.onOpen)));
    _view.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('notifications'))),
    body: AsyncView<List<NotificationGroup>>(
      key: _view,
      load: () => context.api.getCached('/me/notifications/groups', (j) => asList(j, NotificationGroup.fromJson)),
      isEmpty: (l) => l.isEmpty,
      emptyText: context.tr('notifications.none'),
      builder: (context, groups) => ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [for (final g in groups) _GroupBox(g, onTap: () => _open(g.group))],
      ),
    ),
  );
}

(IconData, Color) _groupLook(String group) => switch (group) {
  'PROBLEMS' => (Icons.warning_rounded, SoftColors.bad),
  'STOCK' => (Icons.inventory_2, SoftColors.warn),
  'PAYMENTS' => (Icons.payments, SoftColors.good),
  'RATINGS' => (Icons.star_rounded, SoftColors.goldDark),
  _ => (Icons.receipt_long, SoftColors.goldDark),
};

/// Outcomes and deliveries stand out within their kind.
(IconData, Color) _look(String group, String type) => switch (type) {
  'DELIVERED' || 'COMPLAINT_SETTLED' || 'BATCH_REQUEST_ACCEPTED' => (Icons.check_circle, SoftColors.good),
  'ORDER_CANCELLED' ||
  'SHOP_CANCELLED_ORDER' ||
  'DELIVERY_FAILED' ||
  'PAYMENT_FAILED' ||
  'REFUND_FAILED' ||
  'BATCH_REQUEST_REJECTED' ||
  'ORDER_NOT_ACCEPTED' ||
  'RETAILER_CANNOT_FULFIL' => (Icons.cancel, SoftColors.bad),
  'OUT_FOR_DELIVERY' => (Icons.delivery_dining, SoftColors.info),
  'BATCH_REQUEST' || 'DISPATCH_CREATED' => (Icons.local_shipping, SoftColors.info),
  _ => _groupLook(group),
};

class _GroupBox extends StatelessWidget {
  const _GroupBox(this.g, {required this.onTap});
  final NotificationGroup g;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = _groupLook(g.group);
    final at = g.createdAt;
    final when = at == null
        ? ''
        : daysLeft(at) == 0
        ? timeText(at)
        : _day(context, at);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Icon(icon, color: color, size: 26),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(context.tr('ngroup.${g.group}'), style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 3),
                    Text(
                      '$when · ${g.title}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: SoftColors.muted, fontSize: 13),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              if (g.unread == 0)
                Icon(Icons.chevron_right, color: SoftColors.muted)
              else
                Badge(
                  label: Text(g.unread > 99 ? '99+' : '${g.unread}'),
                  largeSize: 28,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                  backgroundColor: SoftColors.goldFill,
                  textColor: Colors.white,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Today", "Yesterday" or the date.
String _day(BuildContext context, DateTime d) => switch (daysLeft(d)) {
  0 => context.tr('day.today'),
  -1 => context.tr('day.yesterday'),
  _ => dateText(d),
};

/// Messages of one kind under their days.
class _GroupScreen extends StatefulWidget {
  const _GroupScreen(this.group, {this.onOpen});
  final String group;
  final OpenNotification? onOpen;

  @override
  State<_GroupScreen> createState() => _GroupScreenState();
}

class _GroupScreenState extends State<_GroupScreen> {
  final _view = GlobalKey<AsyncViewState<List<AppNotification>>>();

  Future<void> _markAll() async {
    await guard(context, () => context.api.post('/me/notifications/read', query: {'group': widget.group}));
    _view.currentState?.reload();
  }

  Future<void> _tap(AppNotification n) async {
    widget.onOpen?.call(context, n);
    if (n.read) return;
    try {
      await context.api.post('/me/notifications/read', query: {'id': n.id});
      _view.currentState?.reload();
    } on ApiException {
      // it stays unread
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(context.tr('ngroup.${widget.group}')),
      actions: [TextButton(onPressed: _markAll, child: Text(context.tr('notifications.markRead')))],
    ),
    body: AsyncView<List<AppNotification>>(
      key: _view,
      load: () => context.api.getCached(
        '/me/notifications',
        (j) => asList((j as Map<String, dynamic>)['items'], AppNotification.fromJson),
        query: {'group': widget.group, 'size': 100},
      ),
      isEmpty: (l) => l.isEmpty,
      builder: (context, list) => ListView.builder(
        padding: const EdgeInsets.only(bottom: 24),
        itemCount: list.length,
        itemBuilder: (context, i) {
          final day = _day(context, list[i].createdAt ?? DateTime.now());
          final newDay = i == 0 || day != _day(context, list[i - 1].createdAt ?? DateTime.now());
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (newDay)
                Padding(
                  padding: EdgeInsets.fromLTRB(20, i == 0 ? 8 : 28, 20, 4),
                  child: Text(
                    day,
                    style: TextStyle(color: SoftColors.muted, fontWeight: FontWeight.w600),
                  ),
                )
              else
                const Divider(height: 1, indent: 20, endIndent: 20),
              _Message(list[i], widget.group, onTap: () => _tap(list[i])),
            ],
          );
        },
      ),
    ),
  );
}

class _Message extends StatelessWidget {
  const _Message(this.n, this.group, {required this.onTap});
  final AppNotification n;
  final String group;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = _look(group, n.type);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 23,
              backgroundColor: color.withValues(alpha: 0.14),
              child: Icon(icon, color: color, size: 23),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(n.title, style: TextStyle(fontSize: 15, fontWeight: n.read ? FontWeight.w500 : FontWeight.w700)),
                  if (n.body.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(n.body, style: TextStyle(fontSize: 13, color: SoftColors.muted)),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 10),
            Text(timeText(n.createdAt), style: TextStyle(fontSize: 12, color: SoftColors.muted)),
            Padding(
              padding: const EdgeInsets.only(left: 8, top: 4),
              child: Semantics(
                label: n.read ? null : context.tr('notifications.unread'),
                child: CircleAvatar(radius: 4.5, backgroundColor: n.read ? Colors.transparent : SoftColors.bad),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bell icon with the unread count.
class NotificationBell extends StatefulWidget {
  const NotificationBell({super.key, required this.onTap});

  /// Opens the notifications; the count is loaded again when they are closed.
  final Future<Object?> Function() onTap;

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
    if (!mounted) return;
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
    onPressed: () async {
      await widget.onTap();
      await refresh();
    },
    icon: Badge(isLabelVisible: _unread > 0, label: Text('$_unread'), child: const Icon(Icons.notifications_outlined)),
  );
}
