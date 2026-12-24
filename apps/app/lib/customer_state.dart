import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

/// Customer-side state shared by tabs: the chosen delivery address and the cart.
class CustomerState extends ChangeNotifier {
  CustomerState(this.api);

  final ApiClient api;
  List<Address> addresses = [];
  Address? selected;
  DateTime? offlineSince;

  void reset() {
    addresses = [];
    selected = null;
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
    if (selected?.id != a.id) cart.clear();
    selected = a;
    notifyListeners();
  }

  // ---------------------------------------------------------------- cart

  /// productId -> number of sale units (e.g. 2 trays).
  final Map<int, int> cart = {};

  int qty(int productId) => cart[productId] ?? 0;
  int get cartUnits => cart.values.fold(0, (a, b) => a + b);

  void setQty(int productId, int units) {
    if (units <= 0) {
      cart.remove(productId);
    } else {
      cart[productId] = units;
    }
    notifyListeners();
  }

  void clearCart() {
    cart.clear();
    notifyListeners();
  }

  /// Cart lines priced from the latest availability; drops products no longer offered.
  List<CartLine> lines(Availability av) => [
    for (final p in av.products)
      if (qty(p.productId) > 0) CartLine(p, qty(p.productId)),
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
    if (selected?.id == a.id) selected = null;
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
  CartLine(this.product, this.units);
  final ProductAvailability product;
  final int units;

  double get total => product.price * units;
  int get eggs => product.unitSize * units;
  bool get enoughStock => units <= product.availableUnits;
}

/// Bill for the cart, using the shop's delivery rules from availability.
class Bill {
  Bill(this.lines, this.av);
  final List<CartLine> lines;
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
  bool get stockOk => lines.every((l) => l.enoughStock);
}
