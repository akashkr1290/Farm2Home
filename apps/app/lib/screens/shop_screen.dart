import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../customer_state.dart';
import '../location/location_field.dart';
import 'account_screen.dart';
import 'active_orders.dart';
import 'addresses_screen.dart';
import 'checkout_screen.dart';

/// Eggs available from the nearest eligible shop for the chosen address (FR-023..FR-025).
class ShopScreen extends StatefulWidget {
  const ShopScreen({super.key, required this.onShowOrders});
  final VoidCallback onShowOrders;

  @override
  State<ShopScreen> createState() => ShopScreenState();
}

class ShopScreenState extends State<ShopScreen> {
  final _view = GlobalKey<AsyncViewState<Availability>>();
  final _orders = GlobalKey<ActiveOrdersState>();
  int? _loadedFor;

  /// Latest stock and order status.
  void reload() {
    _view.currentState?.reload();
    _orders.currentState?.reload();
  }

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
    final name = context.sessions.current?.fullName?.trim() ?? '';
    return Scaffold(
      appBar: SoftHeader(
        icon: Icons.egg_alt_outlined,
        title: name.isEmpty ? context.tr('home.helloNoName') : context.tr('home.hello', {'name': name}),
        subtitle: context.tr('login.tagline'),
        actions: [
          NotificationBell(
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CustomerNotifications())),
          ),
        ],
      ),
      body: Stack(
        children: [
          Positioned.fill(
            child: a == null
                ? _NoAddress(
                    onAdd: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AddressFormScreen())),
                  )
                : AsyncView<Availability>(
                    key: _view,
                    load: _load,
                    builder: (context, av) => Column(
                      children: [
                        _AddressBar(a),
                        Expanded(child: av.serviceable ? _Products(av) : _NotServiceable(av)),
                      ],
                    ),
                  ),
          ),
          // the menu, the order status and the cart float above the eggs; the cart moves up when there is a status
          Positioned(
            left: 0,
            right: 0,
            bottom: MediaQuery.paddingOf(context).bottom,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (a != null && a.serviceable)
                  Padding(
                    padding: const EdgeInsets.only(right: 16),
                    child: _CartButton(onOrdered: reload),
                  ),
                ActiveOrders(key: _orders, onShowAll: widget.onShowOrders),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Chosen delivery address; tap to change it.
class _AddressBar extends StatelessWidget {
  const _AddressBar(this.a);
  final Address a;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
    child: Semantics(
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AddressesScreen(pickMode: true))),
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: context.tr('addr.deliverTo'),
            prefixIcon: Icon(Icons.location_on_outlined, color: SoftColors.goldDark),
            suffixIcon: const Icon(Icons.expand_more),
          ),
          child: Text(
            a.label?.isNotEmpty == true ? '${a.label} · ${a.city}' : a.oneLine,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    ),
  );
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

/// Shows the eggs and prices, but nothing can be ordered.
class _NotServiceable extends StatelessWidget {
  const _NotServiceable(this.av);
  final Availability av;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      if (av.message == 'SHOP_CLOSED')
        EmptyView(text: context.tr('shop.closed'), icon: Icons.storefront_outlined)
      else
        const Padding(padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8), child: NoServiceBox()),
      Expanded(
        child: AsyncView<List<Product>>(
          load: () => context.api.getCached('/public/products', (j) => asList(j, Product.fromJson)),
          builder: (context, items) => ListView(
            children: [
              SectionTitle(context.tr('home.eggs')),
              for (final p in items)
                Card(
                  child: ListTile(
                    leading: Icon(Icons.egg_alt_outlined, color: SoftColors.goldDark),
                    title: Text(p.localName(context.isHindi)),
                    subtitle: Text('${context.tr('unit.${p.saleUnit}')} · ${money(p.currentPrice)}'),
                  ),
                ),
            ],
          ),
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
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 140),
      children: [
        ShopHeader(av),
        SectionTitle(context.tr('home.eggs')),
        if (items.isEmpty) EmptyView(text: context.tr('shop.noStock')),
        for (final p in items) ProductTile(p, trailing: p.inStock ? QtyStepper(p) : null),
      ],
    );
  }
}

/// "08:00 PM – 10:00 PM" for a charge that applies only now.
String chargeTime(Availability av) => '${clockText(av.chargeFrom!)} – ${clockText(av.chargeUntil!)}';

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
    return GlowCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.storefront, size: 28),
              const SizedBox(width: 10),
              Expanded(child: Text(av.shopName ?? '', style: Theme.of(context).textTheme.titleLarge)),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [for (final l in lines) SoftPill(l)]),
          if (av.chargeFrom != null) ...[
            const SizedBox(height: 8),
            Text(context.tr('shop.chargeTime', {'time': chargeTime(av)}), style: const TextStyle(fontSize: 13)),
          ],
        ],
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
            Glass(
              radius: 16,
              blur: false,
              child: SizedBox.square(
                dimension: 56,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.egg_alt_outlined, size: 20, color: SoftColors.goldDark),
                    Text('${p.unitSize}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                  ],
                ),
              ),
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
                    style: TextStyle(color: !p.inStock || low ? cs.error : SoftColors.good, fontSize: 13),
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
      decoration: BoxDecoration(color: SoftColors.goldTint, borderRadius: BorderRadius.circular(24)),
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

/// Round cart button with the number of trays, packs or eggs in the cart.
class _CartButton extends StatelessWidget {
  const _CartButton({required this.onOrdered});
  final VoidCallback onOrdered;

  Future<void> _open(BuildContext context) async {
    final placed = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const CheckoutScreen()));
    if (placed == true) onOrdered();
  }

  @override
  Widget build(BuildContext context) {
    final n = CustomerScope.of(context).cartUnits;
    return Badge(
      isLabelVisible: n > 0,
      label: Text('$n'),
      largeSize: 24,
      textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      backgroundColor: const Color(0xFFC62828),
      textColor: Colors.white,
      child: Glass(
        radius: 29,
        color: SoftColors.goldFill,
        child: Tooltip(
          message: context.tr('cart.view', {'n': n}),
          child: InkWell(
            onTap: () => n == 0 ? showSnack(context, context.tr('cart.empty')) : _open(context),
            child: const SizedBox.square(
              dimension: 58,
              child: Icon(Icons.shopping_cart_outlined, size: 27, color: Colors.white),
            ),
          ),
        ),
      ),
    );
  }
}
