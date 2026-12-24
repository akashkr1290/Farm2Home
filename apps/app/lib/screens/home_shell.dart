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
  final _shop = GlobalKey<ShopScreenState>();
  final _orders = GlobalKey<OrdersScreenState>();
  @override
  void initState() {
    super.initState();
    CustomerScope.read(context).loadAddresses().catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final pages = [ShopScreen(key: _shop), OrdersScreen(key: _orders), const AccountScreen()];
    return Scaffold(
      body: SafeArea(
        child: IndexedStack(index: _tab, children: pages),
      ),
      bottomNavigationBar: SoftNavBar(
        index: _tab,
        onTap: (i) {
          if (i == 0) _shop.currentState?.reload();
          if (i == 1) _orders.currentState?.reload();
          setState(() => _tab = i);
        },
        items: [
          (Icons.egg_outlined, context.tr('tab.shop')),
          (Icons.receipt_long_outlined, context.tr('tab.orders')),
          (Icons.person_outline, context.tr('tab.account')),
        ],
      ),
    );
  }
}
