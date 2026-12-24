import 'dart:async';

import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../payment.dart';
import '../photo.dart';
import 'rating_card.dart';
import 'support_screen.dart';

/// My orders, newest first (FR-033).
class OrdersScreen extends StatefulWidget {
  const OrdersScreen({super.key});

  @override
  State<OrdersScreen> createState() => OrdersScreenState();
}

class OrdersScreenState extends State<OrdersScreen> {
  final _view = GlobalKey<AsyncViewState<List<OrderSummary>>>();

  void reload() => _view.currentState?.reload();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('tab.orders'))),
    body: AsyncView<List<OrderSummary>>(
      key: _view,
      load: () =>
          context.api.getCached('/customer/orders', (j) => asList(j, OrderSummary.fromJson), query: {'size': 50}),
      isEmpty: (l) => l.isEmpty,
      emptyText: context.tr('orders.none'),
      builder: (context, list) => ListView.builder(
        itemCount: list.length,
        itemBuilder: (context, i) {
          final o = list[i];
          return Card(
            child: ListTile(
              title: Row(
                children: [
                  Expanded(
                    child: Text(o.orderNo, style: const TextStyle(fontWeight: FontWeight.bold)),
                  ),
                  StatusChip(o.status),
                ],
              ),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (o.summary != null) Text(o.summary!, maxLines: 2, overflow: TextOverflow.ellipsis),
                  Text(
                    '${money(o.grandTotal)} · ${context.tr('pay.${o.paymentMethod}')} · ${dateTimeText(o.confirmedAt)}',
                  ),
                ],
              ),
              isThreeLine: true,
              onTap: () async {
                await Navigator.push(context, MaterialPageRoute(builder: (_) => OrderDetailScreen(orderId: o.id)));
                reload();
              },
            ),
          );
        },
      ),
    ),
  );
}

/// Live order tracking with delivery code, shop contact, bill and history (FR-034, FR-035).
class OrderDetailScreen extends StatefulWidget {
  const OrderDetailScreen({super.key, required this.orderId});
  final int orderId;

  @override
  State<OrderDetailScreen> createState() => _OrderDetailScreenState();
}

class _OrderDetailScreenState extends State<OrderDetailScreen> {
  final _view = GlobalKey<AsyncViewState<Order>>();
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    // refresh while the screen is open; push notifications also arrive
    _poll = Timer.periodic(const Duration(seconds: 30), (_) => _view.currentState?.reload());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _cancel(Order o) async {
    final reason = await askText(context, context.tr('orders.cancelWhy'));
    if (reason == null || !mounted) return;
    final ok = await guard(
      context,
      () => context.api.post('/customer/orders/${o.id}/cancel', body: {'reason': reason}),
    );
    if (ok != null && mounted) {
      showSnack(context, context.tr('orders.cancelled'));
      _view.currentState?.reload();
    }
  }

  Future<void> _rated(Order o) async {
    _view.currentState?.reload();
    if (o.rating! > 2 || !o.canComplain) return showSnack(context, context.tr('rate.thanks'));
    final go = await showModalBottomSheet<bool>(context: context, builder: (_) => const LowRatingSheet());
    if (go == true && mounted) await _support(o);
  }

  Future<void> _support(Order o) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => o.complaintId == null ? ComplaintFormScreen(o) : const SupportScreen()),
    );
    _view.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('orders.detail'))),
    body: AsyncView<Order>(
      key: _view,
      load: () =>
          context.api.getCached('/customer/orders/${widget.orderId}', (j) => Order.fromJson(j as Map<String, dynamic>)),
      builder: (context, o) => ListView(
        padding: const EdgeInsets.all(12),
        children: [
          _Header(o),
          if (o.isOpen && o.deliveryCode != null) _DeliveryCode(o.deliveryCode!),
          if (o.needsOnlinePayment) PayNowCard(order: o, onPaid: () => _view.currentState?.reload()),
          if (o.isOpen && o.status != OrderStatus.out && o.status != OrderStatus.failed)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              child: OutlinedButton.icon(
                icon: const Icon(Icons.close),
                label: Text(context.tr('orders.cancel')),
                onPressed: () => _cancel(o),
              ),
            ),
          if (o.status == OrderStatus.delivered) RatingCard(o, onRated: _rated),
          if (o.status == OrderStatus.delivered) SupportCard(o, onOpen: () => _support(o)),
          _Bill(o),
          if (o.deliveryPhotoId != null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: ServerPhoto(o.deliveryPhotoId!, label: context.tr('photo.delivery')),
              ),
            ),
          _Timeline(o),
        ],
      ),
    ),
  );
}

class _Header extends StatelessWidget {
  const _Header(this.o);
  final Order o;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final step = OrderStatus.flow.indexOf(o.status);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(o.orderNo, style: Theme.of(context).textTheme.titleMedium)),
                StatusChip(o.status),
              ],
            ),
            const SizedBox(height: 12),
            if (step >= 0)
              for (var i = 0; i < OrderStatus.flow.length; i++)
                Row(
                  children: [
                    Icon(
                      i <= step ? Icons.check_circle : Icons.radio_button_unchecked,
                      color: i <= step ? SoftColors.good : cs.outline,
                      size: 22,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      context.tr('status.${OrderStatus.flow[i]}'),
                      style: TextStyle(fontWeight: i == step ? FontWeight.bold : FontWeight.normal, height: 2),
                    ),
                  ],
                )
            else if (o.status == OrderStatus.failed)
              Text(context.tr('orders.failedInfo'), style: TextStyle(color: cs.error))
            else if (o.cancelReason != null)
              Text('${context.tr('reason')}: ${o.cancelReason}'),
            const Divider(height: 24),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.storefront),
              title: Text(o.shopName ?? ''),
              subtitle: Text(o.deliveryAddress ?? ''),
              trailing: o.shopMobile == null
                  ? null
                  : IconButton.filledTonal(
                      tooltip: context.tr('call'),
                      icon: const Icon(Icons.call),
                      onPressed: () => launchUrl(Uri(scheme: 'tel', path: o.shopMobile)),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DeliveryCode extends StatelessWidget {
  const _DeliveryCode(this.code);
  final String code;

  @override
  Widget build(BuildContext context) => Card(
    color: Theme.of(context).colorScheme.secondaryContainer,
    child: ListTile(
      leading: const Icon(Icons.pin_outlined, size: 32),
      title: Text(context.tr('orders.code')),
      subtitle: Text(context.tr('orders.codeHint')),
      trailing: Text(code, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold, letterSpacing: 4)),
    ),
  );
}

class _Bill extends StatelessWidget {
  const _Bill(this.o);
  final Order o;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          for (final l in o.items) InfoRow('${l.unitCount} × ${l.productName}', money(l.lineTotal)),
          const Divider(),
          InfoRow(context.tr('cart.itemsTotal'), money(o.itemsTotal)),
          InfoRow(context.tr('cart.delivery'), money(o.deliveryCharge)),
          InfoRow(context.tr('total'), money(o.grandTotal), bold: true),
          InfoRow(
            context.tr('cart.payment'),
            '${context.tr('pay.${o.paymentMethod}')} · ${context.tr('payst.${o.paymentStatus}')}',
          ),
        ],
      ),
    ),
  );
}

class _Timeline extends StatelessWidget {
  const _Timeline(this.o);
  final Order o;

  @override
  Widget build(BuildContext context) => Card(
    child: ExpansionTile(
      title: Text(context.tr('orders.history')),
      children: [
        for (final e in o.timeline.reversed)
          ListTile(
            dense: true,
            title: Text(context.tr('status.${e.toStatus}')),
            subtitle: e.reason == null ? null : Text(e.reason!),
            trailing: Text(dateTimeText(e.changedAt)),
          ),
      ],
    ),
  );
}
