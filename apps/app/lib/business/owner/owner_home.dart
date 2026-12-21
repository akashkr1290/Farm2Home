import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../common/logout_tile.dart';
import 'admin_screens.dart';
import 'dashboard_screen.dart';
import 'dispatch_screen.dart';
import 'orders_screen.dart';
import 'products_screen.dart';
import 'retailers_screen.dart';
import 'stock_screen.dart';

/// Farm owner / staff home: Dashboard, Orders, Stock, More.
class OwnerHome extends StatefulWidget {
  const OwnerHome({super.key});

  @override
  State<OwnerHome> createState() => _OwnerHomeState();
}

class _OwnerHomeState extends State<OwnerHome> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      const DashboardScreen(),
      const OwnerOrdersScreen(),
      const StockScreen(),
      const OwnerMoreScreen(),
    ];
    return Scaffold(
      body: IndexedStack(index: _tab, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: [
          NavigationDestination(icon: const Icon(Icons.dashboard_outlined), label: context.tr('owner.tab.home')),
          NavigationDestination(icon: const Icon(Icons.receipt_long_outlined), label: context.tr('owner.tab.orders')),
          NavigationDestination(icon: const Icon(Icons.inventory_2_outlined), label: context.tr('owner.tab.stock')),
          NavigationDestination(icon: const Icon(Icons.menu), label: context.tr('owner.tab.more')),
        ],
      ),
    );
  }
}

/// Entry for one screen in the More menu.
class MenuEntry {
  const MenuEntry(this.icon, this.titleKey, this.builder, {this.ownerOnly = false});
  final IconData icon;
  final String titleKey;
  final WidgetBuilder builder;
  final bool ownerOnly;
}

/// Screens listed under More. Features add their entries here.
final List<MenuEntry> ownerMenu = [
  MenuEntry(Icons.local_shipping_outlined, 'disp.title', (_) => const DispatchesScreen()),
  MenuEntry(Icons.egg_outlined, 'prod.title', (_) => const ProductsScreen()),
  MenuEntry(Icons.storefront, 'ret.title', (_) => const RetailersScreen()),
  MenuEntry(Icons.payments_outlined, 'payments.title', (_) => const PaymentsScreen(), ownerOnly: true),
  MenuEntry(Icons.bar_chart, 'rep.title', (_) => const OwnerReportsScreen(), ownerOnly: true),
  MenuEntry(Icons.people_outline, 'cust.title', (_) => const CustomersScreen(), ownerOnly: true),
  MenuEntry(Icons.settings_outlined, 'set.title', (_) => const SettingsScreen(), ownerOnly: true),
];

class OwnerMoreScreen extends StatelessWidget {
  const OwnerMoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.sessions.current!;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('owner.tab.more'))),
      body: ListView(
        children: [
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.person)),
            title: Text(s.fullName ?? ''),
            subtitle: Text(context.tr('role.${s.role}')),
          ),
          const Divider(),
          for (final m in ownerMenu.where((m) => !m.ownerOnly || s.isOwner))
            ListTile(
              leading: Icon(m.icon),
              title: Text(context.tr(m.titleKey)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: m.builder)),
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
