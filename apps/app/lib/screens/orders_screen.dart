import 'dart:async';
import 'dart:math';

import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../customer_state.dart';
import '../payment.dart';
import '../photo.dart';
import 'checkout_screen.dart';
import 'order_cards.dart';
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

  /// Puts the same eggs in the cart again and opens it; prices and stock are checked there.
  Future<void> _again(Order o) async {
    final st = CustomerScope.read(context);
    if (st.selected == null) return showSnack(context, context.tr('addr.none'));
    for (final l in o.items) {
      st.setQty(l.productId, l.saleUnit, max(l.unitCount, st.qty(l.productId, l.saleUnit)));
    }
    await Navigator.push(context, MaterialPageRoute(builder: (_) => const CheckoutScreen()));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('orders.detail'))),
    body: AsyncView<Order>(
      key: _view,
      load: () =>
          context.api.getCached('/customer/orders/${widget.orderId}', (j) => Order.fromJson(j as Map<String, dynamic>)),
      builder: (context, o) => ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: o.isOpen ? _open(context, o) : _closed(context, o),
      ),
    ),
  );

  List<Widget> _open(BuildContext context, Order o) => [
    ArrivalCard(o),
    if (o.deliveryCode != null) DeliveryCodeCard(o.deliveryCode!),
    if (o.needsOnlinePayment) PayNowCard(order: o, onPaid: () => _view.currentState?.reload()),
    if (o.status == OrderStatus.failed)
      Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Text(context.tr('orders.failedInfo'), style: TextStyle(color: SoftColors.bad)),
        ),
      )
    else
      StepsCard(o),
    ShopCard(o),
    ItemsCard(o),
    BillCard(o),
    OrderFactsCard(o),
    if (o.status != OrderStatus.out && o.status != OrderStatus.failed)
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        child: OutlinedButton.icon(
          icon: const Icon(Icons.close),
          label: Text(context.tr('orders.cancel')),
          onPressed: () => _cancel(o),
        ),
      ),
  ];

  List<Widget> _closed(BuildContext context, Order o) {
    final delivered = o.status == OrderStatus.delivered;
    return [
      OutcomeCard(o),
      if (o.needsOnlinePayment) PayNowCard(order: o, onPaid: () => _view.currentState?.reload()),
      if (delivered) ...[RatingCard(o, onRated: _rated), SupportCard(o, onOpen: () => _support(o))],
      ItemsCard(o),
      BillCard(o),
      if (o.deliveryPhotoId != null)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: ServerPhoto(o.deliveryPhotoId!, label: context.tr('photo.delivery')),
          ),
        ),
      ShopCard(o),
      OrderFactsCard(o),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: FilledButton(onPressed: () => _again(o), child: Text(context.tr('orders.again'))),
      ),
    ];
  }
}
