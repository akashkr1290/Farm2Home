import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

/// Customer-side state shared by tabs: the chosen delivery address.
class CustomerState extends ChangeNotifier {
  CustomerState(this.api);

  final ApiClient api;
  List<Address> addresses = [];
  Address? selected;
  DateTime? offlineSince;

  Future<void> loadAddresses() async {
    final f = await api.getCached('/customer/addresses', (j) => asList(j, Address.fromJson));
    addresses = f.data;
    offlineSince = f.offlineSince;
    final keep = selected == null ? null : addresses.where((a) => a.id == selected!.id).firstOrNull;
    selected = keep ?? addresses.where((a) => a.isDefault).firstOrNull ?? addresses.firstOrNull;
    notifyListeners();
  }

  void select(Address a) {
    selected = a;
    notifyListeners();
  }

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
}
