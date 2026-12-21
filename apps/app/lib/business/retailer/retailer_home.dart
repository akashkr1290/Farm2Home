import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../common/logout_tile.dart';
import 'orders_screen.dart';
import 'receive_screen.dart';
import 'shop_screen.dart';
import 'stock_screen.dart';

/// Retailer home: Orders, My stock, Receive stock, More. Shows only this shop's data.
class RetailerHome extends StatefulWidget {
  const RetailerHome({super.key});

  @override
  State<RetailerHome> createState() => _RetailerHomeState();
}

class _RetailerHomeState extends State<RetailerHome> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      const RetailerOrdersScreen(),
      const RetailerStockScreen(),
      const ReceiveScreen(),
      const RetailerMoreScreen(),
    ];
    return Scaffold(
      body: IndexedStack(index: _tab, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: [
          NavigationDestination(icon: const Icon(Icons.receipt_long_outlined), label: context.tr('owner.tab.orders')),
          NavigationDestination(icon: const Icon(Icons.inventory_2_outlined), label: context.tr('rt.stock')),
          NavigationDestination(icon: const Icon(Icons.local_shipping_outlined), label: context.tr('rt.receive')),
          NavigationDestination(icon: const Icon(Icons.menu), label: context.tr('owner.tab.more')),
        ],
      ),
    );
  }
}

/// Screens listed under More for retailers.
final List<(IconData, String, WidgetBuilder)> retailerMenu = [
  (Icons.storefront, 'rt.myShop', (_) => const MyShopScreen()),
  (Icons.bar_chart, 'rep.title', (_) => const RetailerReportsScreen()),
];

class RetailerMoreScreen extends StatelessWidget {
  const RetailerMoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.sessions.current!;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('owner.tab.more'))),
      body: ListView(
        children: [
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.storefront)),
            title: Text(s.fullName ?? ''),
            subtitle: Text(context.tr('role.RETAILER')),
          ),
          const Divider(),
          for (final m in retailerMenu)
            ListTile(
              leading: Icon(m.$1),
              title: Text(context.tr(m.$2)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: m.$3)),
            ),
          ListTile(
            leading: const Icon(Icons.notifications_outlined),
            title: Text(context.tr('notifications')),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const NotificationsScreen())),
          ),
          const Divider(),
          const SettingsTiles(),
        ],
      ),
    );
  }
}
