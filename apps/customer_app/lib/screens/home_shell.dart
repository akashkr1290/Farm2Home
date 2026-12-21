import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../customer_state.dart';
import 'shop_screen.dart';

/// Bottom navigation: Eggs, My orders, Account.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;
  late final CustomerState _state = CustomerState(context.api);

  @override
  void initState() {
    super.initState();
    _state.loadAddresses().catchError((_) {});
  }

  @override
  void dispose() {
    _state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      const ShopScreen(),
      EmptyView(text: context.tr('tab.orders')),
      EmptyView(text: context.tr('tab.account')),
    ];
    return CustomerScope(
      state: _state,
      child: Scaffold(
        body: SafeArea(
          child: IndexedStack(index: _tab, children: pages),
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) => setState(() => _tab = i),
          destinations: [
            NavigationDestination(icon: const Icon(Icons.egg_outlined), label: context.tr('tab.shop')),
            NavigationDestination(icon: const Icon(Icons.receipt_long_outlined), label: context.tr('tab.orders')),
            NavigationDestination(icon: const Icon(Icons.person_outline), label: context.tr('tab.account')),
          ],
        ),
      ),
    );
  }
}
