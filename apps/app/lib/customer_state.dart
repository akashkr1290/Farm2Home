import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

/// Customer-side state shared by tabs: the chosen delivery address and the cart.
class CustomerState extends ChangeNotifier {
  CustomerState(this.api);

  final ApiClient api;
  List<Address> addresses = [];
  Address? selected;

  /// The shop the customer chose instead of the nearest one; null for the nearest.
  int? shopId;
  DateTime? offlineSince;

  void reset() {
    addresses = [];
    selected = null;
    shopId = null;
    cart.clear();
    notifyListeners();
  }

  Future<void> loadAddresses() async {
    final f = await api.getCached('/customer/addresses', (j) => asList(j, Address.fromJson));
    addresses = f.data;
    offlineSince = f.offlineSince;
    final keep = selected == null ? null : addresses.where((a) => a.id == selected!.id).firstOrNull;
    selected = keep ?? addresses.where((a) => a.isDefault).firstOrNull ?? addresses.firstOrNull;
    notifyListeners();
  }

  void select(Address a) {
    // a different address can mean a different shop, so the cart starts again
    if (selected?.id != a.id) {
      cart.clear();
      shopId = null;
    }
    selected = a;
    notifyListeners();
  }

  /// The cart stays; what the new shop does not have is left out of the bill.
  void chooseShop(int? id) {
    shopId = id;
    notifyListeners();
  }

  /// Which stock to ask the server for.
  Map<String, Object> get stockQuery => {'addressId': selected!.id!, 'retailerId': ?shopId};

  // ---------------------------------------------------------------- cart

  /// Product and size -> how many of it (e.g. 2 trays).
  final Map<(int productId, String saleUnit), int> cart = {};

  int qty(int productId, String saleUnit) => cart[(productId, saleUnit)] ?? 0;

  /// Eggs of one variety in the cart, all sizes together.
  int eggs(int productId) =>
      cart.entries.where((e) => e.key.$1 == productId).fold(0, (n, e) => n + saleUnits[e.key.$2]! * e.value);
  int get cartUnits => cart.values.fold(0, (a, b) => a + b);

  void setQty(int productId, String saleUnit, int units) {
    if (units <= 0) {
      cart.remove((productId, saleUnit));
    } else {
      cart[(productId, saleUnit)] = units;
    }
    notifyListeners();
  }

  void clearCart() {
    cart.clear();
    notifyListeners();
  }

  /// Cart lines priced from the latest availability; drops products and sizes no longer offered.
  List<CartLine> lines(Availability av) => [
    for (final p in av.products)
      for (final s in p.sizes)
        if (qty(p.productId, s.saleUnit) > 0) CartLine(p, s, qty(p.productId, s.saleUnit)),
  ];

  Future<Address> save(Address a) async {
    final j = a.id == null
        ? await api.post('/customer/addresses', body: a.toJson())
        : await api.put('/customer/addresses/${a.id}', body: a.toJson());
    final saved = Address.fromJson(j as Map<String, dynamic>);
    await loadAddresses();
    select(addresses.firstWhere((x) => x.id == saved.id, orElse: () => saved));
    return saved;
  }

  Future<void> remove(Address a) async {
    await api.delete('/customer/addresses/${a.id}');
    if (selected?.id == a.id) {
      selected = null;
      shopId = null;
    }
    await loadAddresses();
  }
}

/// Makes [CustomerState] available below the home screen.
class CustomerScope extends InheritedNotifier<CustomerState> {
  const CustomerScope({super.key, required CustomerState state, required super.child}) : super(notifier: state);

  static CustomerState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CustomerScope>()!.notifier!;

  /// Without a rebuild dependency; safe in initState.
  static CustomerState read(BuildContext context) => context.getInheritedWidgetOfExactType<CustomerScope>()!.notifier!;
}

class CartLine {
  CartLine(this.product, this.size, this.units);
  final ProductAvailability product;
  final ProductSize size;
  final int units;

  double get total => size.price * units;
  int get eggs => size.unitSize * units;
}

/// Bill for the cart, using the shop's delivery rules from availability.
class Bill {
  Bill(List<CartLine> cart, this.av)
    : lines = [
        for (final l in cart)
          if (l.product.availableEggs > 0) l,
      ],
      missing = [
        for (final l in cart)
          if (l.product.availableEggs <= 0) l,
      ];
  final List<CartLine> lines;

  /// Not in this shop at all, so not part of the order.
  final List<CartLine> missing;
  final Availability av;

  double get itemsTotal => lines.fold(0.0, (s, l) => s + l.total);
  double get deliveryCharge {
    // same rule as the backend: free when items total reaches the threshold; 0 means never free
    final free = av.freeDeliveryAbove ?? 0;
    if (free > 0 && itemsTotal >= free) return 0;
    return av.deliveryCharge ?? 0;
  }

  /// How much more to buy for free delivery; 0 when that is not offered or already reached.
  double get shortOfFree =>
      deliveryCharge == 0 || (av.freeDeliveryAbove ?? 0) <= itemsTotal ? 0 : av.freeDeliveryAbove! - itemsTotal;

  double get grandTotal => itemsTotal + deliveryCharge;
  double get shortOfMinimum => (av.minOrderValue ?? 0) - itemsTotal;
  bool get belowMinimum => shortOfMinimum > 0;

  /// Whether the shop has the eggs for all sizes of this variety in the cart.
  bool enough(ProductAvailability p) =>
      lines.where((l) => l.product.productId == p.productId).fold(0, (n, l) => n + l.eggs) <= p.availableEggs;
  bool get stockOk => lines.every((l) => enough(l.product));
}
