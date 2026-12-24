import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../customer_state.dart';
import '../location/location_field.dart';
import 'account_screen.dart';
import 'active_orders.dart';
import 'addresses_screen.dart';
import 'checkout_screen.dart';
import 'egg_boxes.dart';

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
            padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 24),
            children: eggSections(context, [
              for (final p in items)
                for (final s in p.sizes) (size: s, box: EggBox(p.localName(context.isHindi), s, imageUrl: p.imageUrl)),
            ]),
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
    final st = CustomerScope.of(context);
    final inStock = <SizeBox>[], soldOut = <SizeBox>[];
    for (final p in av.products) {
      for (final s in p.sizes) {
        final has = p.availableEggs >= s.unitSize;
        final q = st.qty(p.productId, s.saleUnit);
        final box = EggBox(
          p.localName(context.isHindi),
          s,
          imageUrl: p.imageUrl,
          soldOut: !has && q == 0,
          onTap: () => _details(context, p, s),
          action: has || q > 0 ? QtyStepper(p, s) : null,
        );
        (has ? inStock : soldOut).add((size: s, box: box));
      }
    }
    final sections = eggSections(context, [...inStock, ...soldOut]);
    return ListView(
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 140),
      children: [
        ShopHeader(av),
        if (sections.isEmpty) EmptyView(text: context.tr('shop.noStock')),
        ...sections,
      ],
    );
  }

  /// Freshness and the exact stock, which do not fit in the box.
  void _details(BuildContext context, ProductAvailability p, ProductSize s) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(p.localName(context.isHindi), style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            InfoRow(context.tr('size.${s.saleUnit}'), money(s.price), bold: true),
            Text(
              p.availableEggs < s.unitSize
                  ? context.tr('shop.outOfStock')
                  : p.availableEggs <= (p.baseUnit == 'EGG' ? 30 : 4 * s.unitSize)
                  ? context.tr('shop.onlyEggsLeft', {'n': qtyText(context, p.availableEggs, p.baseUnit)})
                  : context.tr('shop.inStock'),
              style: TextStyle(color: p.availableEggs < s.unitSize ? SoftColors.bad : SoftColors.good),
            ),
            if (p.collectionDate != null && p.bestBeforeDate != null) ...[
              const Divider(height: 24),
              ..._freshness(context, p.baseUnit == 'EGG' ? p.collectionDate! : null, p.bestBeforeDate!),
            ],
          ],
        ),
      ),
    ),
  );
}

/// When the eggs were collected (only for eggs), until when to use them and how many days are left.
List<Widget> _freshness(BuildContext context, DateTime? collected, DateTime bestBefore) {
  final age = collected == null ? 0 : -daysLeft(collected), left = daysLeft(bestBefore);
  String days(int n) => context.tr(n == 1 ? 'shop.day' : 'shop.days', {'n': n});
  final ago = age <= 0 ? context.tr('shop.today') : context.tr('shop.ago', {'days': days(age)});
  return [
    if (collected != null) InfoRow(context.tr('shop.collectedOn'), '${dateText(collected)} ($ago)'),
    InfoRow(context.tr('shop.useBefore'), dateText(bestBefore), bold: true),
    InfoRow(context.tr('shop.daysLeft'), left <= 0 ? context.tr('shop.lastDay') : days(left), bold: true),
  ];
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

/// - 2 + buttons, limited by the eggs left after everything of this variety in the cart.
class QtyStepper extends StatelessWidget {
  const QtyStepper(this.p, this.size, {super.key});
  final ProductAvailability p;
  final ProductSize size;

  @override
  Widget build(BuildContext context) {
    final st = CustomerScope.of(context);
    final q = st.qty(p.productId, size.saleUnit);
    void set(int n) => st.setQty(p.productId, size.saleUnit, n);
    final canAdd = q < 500 && p.availableEggs - st.eggs(p.productId) >= size.unitSize;
    if (q == 0) {
      return Align(
        alignment: Alignment.centerRight,
        child: Semantics(
          button: true,
          label: context.tr('cart.add'),
          child: AspectRatio(
            aspectRatio: 1,
            child: Material(
              color: canAdd ? SoftColors.goldFill : SoftColors.sunken,
              shape: const CircleBorder(),
              elevation: 2,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: canAdd ? () => set(1) : null,
                child: Icon(Icons.add, size: 22, color: canAdd ? Colors.white : SoftColors.muted),
              ),
            ),
          ),
        ),
      );
    }
    Widget button(IconData icon, String label, VoidCallback? onTap) => Expanded(
      child: Semantics(
        button: true,
        label: label,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: SizedBox.expand(child: Icon(icon, size: 19, color: onTap == null ? Colors.white54 : Colors.white)),
        ),
      ),
    );
    return Material(
      color: SoftColors.goldFill,
      borderRadius: BorderRadius.circular(18),
      elevation: 2,
      child: Row(
        children: [
          button(Icons.remove, context.tr('cart.less'), () => set(q - 1)),
          Text(
            '$q',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Colors.white),
          ),
          button(Icons.add, context.tr('cart.more'), canAdd ? () => set(q + 1) : null),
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
