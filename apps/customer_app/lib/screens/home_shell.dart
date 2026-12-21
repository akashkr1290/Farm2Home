import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../customer_state.dart';
import 'account_screen.dart';
import 'orders_screen.dart';
import 'shop_screen.dart';

/// Bottom navigation: Eggs, My orders, Account.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;
  final _orders = GlobalKey<OrdersScreenState>();
  @override
  void initState() {
    super.initState();
    CustomerScope.read(context).loadAddresses().catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final pages = [const ShopScreen(), OrdersScreen(key: _orders), const AccountScreen()];
    return Scaffold(
      body: SafeArea(
        child: IndexedStack(index: _tab, children: pages),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) {
          if (i == 1) _orders.currentState?.reload();
          setState(() => _tab = i);
        },
        destinations: [
          NavigationDestination(icon: const Icon(Icons.egg_outlined), label: context.tr('tab.shop')),
          NavigationDestination(icon: const Icon(Icons.receipt_long_outlined), label: context.tr('tab.orders')),
          NavigationDestination(icon: const Icon(Icons.person_outline), label: context.tr('tab.account')),
        ],
      ),
    );
  }
}
