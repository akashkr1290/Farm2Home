import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../customer_state.dart';
import 'addresses_screen.dart';
import 'checkout_screen.dart';

/// Eggs available from the nearest eligible shop for the chosen address (FR-023..FR-025).
class ShopScreen extends StatefulWidget {
  const ShopScreen({super.key});

  @override
  State<ShopScreen> createState() => _ShopScreenState();
}

class _ShopScreenState extends State<ShopScreen> {
  final _view = GlobalKey<AsyncViewState<Availability>>();
  int? _loadedFor;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final id = CustomerScope.of(context).selected?.id;
    if (id != _loadedFor) {
      _loadedFor = id;
      _view.currentState?.reload();
    }
  }

  Future<Fetched<Availability>> _load() {
    final a = CustomerScope.read(context).selected!;
    return context.api.getCached(
      '/customer/availability',
      (j) => Availability.fromJson(j as Map<String, dynamic>),
      query: {'addressId': a.id},
    );
  }

  @override
  Widget build(BuildContext context) {
    final st = CustomerScope.of(context);
    final a = st.selected;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 8,
        title: InkWell(
          onTap: () =>
              Navigator.push(context, MaterialPageRoute(builder: (_) => const AddressesScreen(pickMode: true))),
          child: Row(
            children: [
              const Icon(Icons.location_on_outlined),
              const SizedBox(width: 4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(context.tr('addr.deliverTo'), style: Theme.of(context).textTheme.labelSmall),
                    Text(
                      a == null
                          ? context.tr('addr.choose')
                          : (a.label?.isNotEmpty == true ? '${a.label} · ${a.pincode}' : a.oneLine),
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 16),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.expand_more),
            ],
          ),
        ),
      ),
      body: a == null
          ? _NoAddress(
              onAdd: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AddressFormScreen())),
            )
          : AsyncView<Availability>(
              key: _view,
              load: _load,
              builder: (context, av) => av.serviceable ? _Products(av) : _NotServiceable(av),
            ),
      bottomNavigationBar: a == null || st.cartUnits == 0
          ? null
          : _CartBar(onOrdered: () => _view.currentState?.reload()),
    );
  }
}

class _NoAddress extends StatelessWidget {
  const _NoAddress({required this.onAdd});
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          EmptyView(text: context.tr('addr.none'), icon: Icons.add_location_alt_outlined),
          FilledButton.icon(onPressed: onAdd, icon: const Icon(Icons.add), label: Text(context.tr('addr.add'))),
        ],
      ),
    ),
  );
}

class _NotServiceable extends StatelessWidget {
  const _NotServiceable(this.av);
  final Availability av;

  @override
  Widget build(BuildContext context) => ListView(
    children: [
      SizedBox(
        height: 360,
        child: EmptyView(
          text: context.tr(av.message == 'SHOP_CLOSED' ? 'shop.closed' : 'shop.notServiceable'),
          icon: Icons.storefront_outlined,
        ),
      ),
    ],
  );
}

class _Products extends StatelessWidget {
  const _Products(this.av);
  final Availability av;

  @override
  Widget build(BuildContext context) {
    final items = [...av.products]..sort((a, b) => (b.inStock ? 1 : 0) - (a.inStock ? 1 : 0));
    return ListView(
      padding: const EdgeInsets.only(bottom: 96),
      children: [
        ShopHeader(av),
        if (items.isEmpty) EmptyView(text: context.tr('shop.noStock')),
        for (final p in items) ProductTile(p, trailing: p.inStock ? QtyStepper(p) : null),
      ],
    );
  }
}

/// Which shop will deliver, how far, how soon, and delivery charges.
class ShopHeader extends StatelessWidget {
  const ShopHeader(this.av, {super.key});
  final Availability av;

  @override
  Widget build(BuildContext context) {
    final lines = <String>[
      if (av.distanceKm != null) context.tr('shop.distance', {'km': av.distanceKm!.toStringAsFixed(1)}),
      if (av.expectedDelivery != null) context.tr('shop.eta', {'eta': av.expectedDelivery}),
      if ((av.minOrderValue ?? 0) > 0) context.tr('shop.minOrder', {'amt': money(av.minOrderValue!)}),
      if ((av.deliveryCharge ?? 0) > 0)
        (av.freeDeliveryAbove ?? 0) > 0
            ? context.tr('shop.chargeFree', {'amt': money(av.deliveryCharge!), 'free': money(av.freeDeliveryAbove!)})
            : context.tr('shop.charge', {'amt': money(av.deliveryCharge!)})
      else
        context.tr('shop.freeDelivery'),
    ];
    return Card(
      color: Theme.of(context).colorScheme.primaryContainer,
      child: ListTile(
        leading: const Icon(Icons.storefront, size: 36),
        title: Text(av.shopName ?? '', style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(lines.join(' · ')),
      ),
    );
  }
}

/// One product with price, freshness and live stock.
class ProductTile extends StatelessWidget {
  const ProductTile(this.p, {super.key, this.trailing});
  final ProductAvailability p;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final low = p.inStock && p.availableUnits <= 5;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            CircleAvatar(
              radius: 28,
              backgroundColor: cs.secondaryContainer,
              child: Text('${p.unitSize}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(p.localName(context.isHindi), style: Theme.of(context).textTheme.titleMedium),
                  Text(
                    '${context.tr('unit.${p.saleUnit}')} · ${money(p.price)}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  if (p.collectionDate != null)
                    Text(
                      context.tr('shop.collected', {'date': dateText(p.collectionDate)}),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  Text(
                    !p.inStock
                        ? context.tr('shop.outOfStock')
                        : low
                        ? context.tr('shop.onlyLeft', {'n': p.availableUnits})
                        : context.tr('shop.inStock'),
                    style: TextStyle(color: !p.inStock || low ? cs.error : Colors.green.shade700, fontSize: 13),
                  ),
                ],
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}

/// - 2 + buttons, limited by live stock.
class QtyStepper extends StatelessWidget {
  const QtyStepper(this.p, {super.key});
  final ProductAvailability p;

  @override
  Widget build(BuildContext context) {
    final st = CustomerScope.of(context);
    final q = st.qty(p.productId);
    if (q == 0) {
      return FilledButton.tonal(
        style: FilledButton.styleFrom(minimumSize: const Size(88, 44)),
        onPressed: () => st.setQty(p.productId, 1),
        child: Text(context.tr('cart.add')),
      );
    }
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).colorScheme.primary),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(icon: const Icon(Icons.remove), onPressed: () => st.setQty(p.productId, q - 1)),
          Text('$q', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          IconButton(
            icon: const Icon(Icons.add),
            onPressed: q >= p.availableUnits || q >= 500 ? null : () => st.setQty(p.productId, q + 1),
          ),
        ],
      ),
    );
  }
}

class _CartBar extends StatelessWidget {
  const _CartBar({required this.onOrdered});
  final VoidCallback onOrdered;

  @override
  Widget build(BuildContext context) {
    final st = CustomerScope.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: FilledButton(
          onPressed: () async {
            final placed = await Navigator.push<bool>(
              context,
              MaterialPageRoute(builder: (_) => const CheckoutScreen()),
            );
            if (placed == true) onOrdered();
          },
          child: Text(context.tr('cart.view', {'n': st.cartUnits})),
        ),
      ),
    );
  }
}
