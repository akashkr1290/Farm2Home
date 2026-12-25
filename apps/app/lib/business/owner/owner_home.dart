import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../common/business_notifications.dart';
import '../common/complaints_screen.dart';
import '../common/logout_tile.dart';
import '../common/counter_sales.dart';
import '../common/report_views.dart';
import 'admin_screens.dart';
import 'admin_tools.dart';
import 'batch_requests_screen.dart';
import 'dashboard_screen.dart';
import 'delivery_charge_screen.dart';
import 'dispatch_screen.dart';
import 'feedback_screen.dart';
import 'item_pictures_screen.dart';
import 'orders_screen.dart';
import 'products_screen.dart';
import 'retailers_screen.dart';
import 'shops_cash.dart';
import 'stock_screen.dart';
import 'validity_screen.dart';

/// Farm owner / staff / admin home: Dashboard, Orders, Stock, More.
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
    return TabBack(
      index: _tab,
      onBack: (i) => setState(() => _tab = i),
      child: Scaffold(
        body: IndexedStack(index: _tab, children: pages),
        bottomNavigationBar: SoftNavBar(
          index: _tab,
          onTap: (i) => setState(() => _tab = i),
          items: [
            (Icons.dashboard_outlined, context.tr('owner.tab.home')),
            (Icons.receipt_long_outlined, context.tr('owner.tab.orders')),
            (Icons.inventory_2_outlined, context.tr('owner.tab.stock')),
            (Icons.menu, context.tr('owner.tab.more')),
          ],
        ),
      ),
    );
  }
}

/// Entry for one screen in the More menu.
class MenuEntry {
  const MenuEntry(this.icon, this.titleKey, this.builder, {this.ownerOnly = false, this.adminOnly = false});
  final IconData icon;
  final String titleKey;
  final WidgetBuilder builder;
  final bool ownerOnly;
  final bool adminOnly;
}

/// Screens listed under More. Features add their entries here.
final List<MenuEntry> ownerMenu = [
  MenuEntry(Icons.local_shipping_outlined, 'disp.title', (_) => const DispatchesScreen()),
  MenuEntry(Icons.move_to_inbox_outlined, 'req.title', (_) => const OwnerBatchRequestsScreen()),
  MenuEntry(Icons.egg_outlined, 'prod.title', (_) => const ProductsScreen()),
  MenuEntry(Icons.storefront, 'ret.title', (_) => const RetailersScreen()),
  MenuEntry(Icons.account_balance_wallet_outlined, 'cash.title', (_) => const ShopsCashScreen(), ownerOnly: true),
  MenuEntry(Icons.payments_outlined, 'payments.title', (_) => const PaymentsScreen(), ownerOnly: true),
  MenuEntry(Icons.bar_chart, 'rep.title', (_) => const ReportsHome(), ownerOnly: true),
  MenuEntry(Icons.point_of_sale, 'counter.sales', (_) => const CounterSalesScreen(), ownerOnly: true),
  MenuEntry(Icons.report_problem_outlined, 'cmp.title', (_) => const ComplaintsScreen(), ownerOnly: true),
  MenuEntry(Icons.star_outline, 'fb.title', (_) => const FeedbackScreen(), ownerOnly: true),
  MenuEntry(Icons.people_outline, 'cust.title', (_) => const CustomersScreen(), ownerOnly: true),
  MenuEntry(Icons.schedule, 'dc.title', (_) => const DeliveryChargeScreen(), ownerOnly: true),
  MenuEntry(Icons.settings_outlined, 'set.title', (_) => const SettingsScreen(), ownerOnly: true),
  MenuEntry(Icons.event_available_outlined, 'val.title', (_) => const ValidityScreen(), adminOnly: true),
  MenuEntry(Icons.photo_library_outlined, 'pic.title', (_) => const ItemPicturesScreen(), adminOnly: true),
  MenuEntry(Icons.manage_accounts_outlined, 'admin.accounts', (_) => const AccountsScreen(), adminOnly: true),
  MenuEntry(Icons.hub_outlined, 'admin.system', (_) => const SystemScreen(), adminOnly: true),
  MenuEntry(Icons.history, 'admin.history', (_) => const HistoryScreen(), adminOnly: true),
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
          for (final m in ownerMenu.where((m) => (!m.ownerOnly || s.isOwner) && (!m.adminOnly || s.isAdmin)))
            ListTile(
              leading: Icon(m.icon),
              title: Text(context.tr(m.titleKey)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: m.builder)),
            ),
          ListTile(
            leading: const Icon(Icons.notifications_outlined),
            title: Text(context.tr('notifications')),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const BusinessNotifications())),
          ),
          const Divider(),
          const SettingsTiles(),
        ],
      ),
    );
  }
}
