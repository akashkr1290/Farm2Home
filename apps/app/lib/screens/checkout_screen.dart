import 'dart:math';

import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../customer_state.dart';
import '../payment.dart';
import 'orders_screen.dart';
import 'shop_screen.dart';
import 'shops_screen.dart';

/// Review the cart with fresh stock and prices, choose payment, place the order (FR-026..FR-030).
class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({super.key});

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  /// Same key for every retry of this checkout, so a lost reply never creates two orders.
  final String _idempotencyKey = _newKey();
  Availability? _av;
  Object? _error;
  String _payment = 'COD';
  bool _placing = false;

  static String _newKey() {
    final r = Random.secure();
    return List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final st = CustomerScope.read(context);
    setState(() => _error = null);
    try {
      final j = await context.api.get('/customer/availability', query: st.stockQuery);
      if (mounted) setState(() => _av = Availability.fromJson(j as Map<String, dynamic>));
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _place(Bill bill) async {
    final st = CustomerScope.read(context);
    setState(() => _placing = true);
    try {
      final j = await context.api.post(
        '/customer/orders',
        headers: {'Idempotency-Key': _idempotencyKey},
        body: {
          'addressId': st.selected!.id,
          'paymentMethod': _payment,
          'expectedDeliveryCharge': bill.deliveryCharge,
          // without a choice of the customer the server may take the next shop when this one runs out
          if (st.shopId != null) 'retailerId': bill.av.retailerId,
          'items': [
            for (final l in bill.lines)
              {'productId': l.product.productId, 'saleUnit': l.size.saleUnit, 'unitCount': l.units},
          ],
        },
      );
      final order = Order.fromJson(j as Map<String, dynamic>);
      st.clearCart();
      if (!mounted) return;
      await onOrderPlaced(context, order);
      if (!mounted) return;
      // the order is already confirmed; payment follows (and can be retried from the order screen)
      if (order.paymentMethod == 'ONLINE') await payOnline(context, order.id);
      if (!mounted) return;
      // replace checkout with live tracking; `true` tells the shop screen to refresh stock
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => OrderDetailScreen(orderId: order.id)),
        result: true,
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      showError(context, e);
      // stock, shop or delivery charge changed: show the latest numbers
      if (e.status == 409 || e.status == 422) _refresh();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _placing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = CustomerScope.of(context);
    final av = _av;
    Widget body;
    if (av == null) {
      body = _error == null
          ? const Center(child: CircularProgressIndicator())
          : ErrorView(error: _error!, onRetry: _refresh);
    } else if (!av.serviceable) {
      body = EmptyView(text: context.tr(av.message == 'SHOP_CLOSED' ? 'shop.closed' : 'shop.notServiceable'));
    } else {
      final bill = Bill(st.lines(av), av);
      body = _billView(context, st, bill);
    }
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('cart.title'))),
      body: body,
    );
  }

  Widget _billView(BuildContext context, CustomerState st, Bill bill) {
    final cs = Theme.of(context).colorScheme;
    final canPlace = bill.lines.isNotEmpty && !bill.belowMinimum && bill.stockOk && !_placing;
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        OtherShopNote(bill.av),
        ShopStrip(bill.av, onChanged: _refresh),
        Card(
          child: ListTile(
            leading: const Icon(Icons.location_on_outlined),
            title: Text(context.tr('addr.deliverTo')),
            subtitle: Text(st.selected!.oneLine),
          ),
        ),
        SectionTitle(context.tr('cart.items')),
        if (bill.lines.isEmpty && bill.missing.isEmpty) EmptyView(text: context.tr('cart.empty')),
        for (final l in bill.lines)
          Card(
            child: ListTile(
              title: Text(l.product.localName(context.isHindi)),
              subtitle: Text(
                bill.enough(l.product)
                    ? '${l.units} × ${context.tr('size.${l.size.saleUnit}')}'
                          '${l.units == 1 || l.size.unitSize == 1 ? '' : ' · ${qtyText(context, l.eggs, l.product.baseUnit)}'}'
                    : context.tr('shop.onlyEggsLeft', {
                        'n': qtyText(context, l.product.availableEggs, l.product.baseUnit),
                      }),
                style: bill.enough(l.product) ? null : TextStyle(color: cs.error),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(money(l.total), style: const TextStyle(fontWeight: FontWeight.bold)),
                  IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => setState(() => st.setQty(l.product.productId, l.size.saleUnit, 0)),
                  ),
                ],
              ),
            ),
          ),
        for (final l in bill.missing)
          Card(
            child: ListTile(
              title: Text(
                '${l.product.localName(context.isHindi)} · ${context.tr('size.${l.size.saleUnit}')}',
                style: TextStyle(color: SoftColors.muted),
              ),
              subtitle: Text(context.tr('cart.notInShop'), style: TextStyle(color: cs.error)),
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline),
                onPressed: () => st.setQty(l.product.productId, l.size.saleUnit, 0),
              ),
            ),
          ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                InfoRow(context.tr('cart.itemsTotal'), money(bill.itemsTotal)),
                InfoRow(
                  bill.deliveryCharge > 0 && bill.av.chargeFrom != null
                      ? '${context.tr('cart.delivery')}\n${chargeTime(bill.av)}'
                      : context.tr('cart.delivery'),
                  bill.deliveryCharge == 0 ? context.tr('shop.freeDelivery') : money(bill.deliveryCharge),
                ),
                const Divider(),
                InfoRow(context.tr('cart.toPay'), money(bill.grandTotal), bold: true),
                if (bill.belowMinimum)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      context.tr('cart.addMore', {'amt': money(bill.shortOfMinimum)}),
                      style: TextStyle(color: cs.error),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (bill.lines.isNotEmpty && !bill.belowMinimum && bill.shortOfFree > 0)
          Container(
            margin: const EdgeInsets.all(8),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: SoftColors.goldTint, borderRadius: BorderRadius.circular(16)),
            child: Text(context.tr('cart.moreForFree', {'amt': money(bill.shortOfFree)})),
          ),
        SectionTitle(context.tr('cart.payment')),
        ..._paymentOptions(context),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: canPlace ? () => _place(bill) : null,
          child: _placing
              ? const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(context.tr('cart.place', {'amt': money(bill.grandTotal)})),
        ),
      ],
    );
  }

  List<Widget> _paymentOptions(BuildContext context) => [
    RadioGroup<String>(
      groupValue: _payment,
      onChanged: (v) => setState(() => _payment = v ?? 'COD'),
      child: Column(
        children: [
          for (final m in availablePaymentMethods)
            RadioListTile<String>(
              value: m,
              title: Text(context.tr('pay.$m')),
              subtitle: Text(context.tr('cart.pay.$m')),
            ),
        ],
      ),
    ),
  ];
}

/// Payment methods offered at checkout.
const availablePaymentMethods = ['COD', 'ONLINE'];

/// Shows the confirmation after an order is placed.
Future<void> onOrderPlaced(BuildContext context, Order order) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (c) => AlertDialog(
    icon: Icon(Icons.check_circle, color: SoftColors.good, size: 56),
    title: Text(context.tr('cart.placed')),
    content: Text(context.tr('cart.placedBody', {'no': order.orderNo, 'shop': order.shopName ?? ''})),
    actions: [FilledButton(onPressed: () => Navigator.pop(c), child: Text(context.tr('ok')))],
  ),
);
