import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../common/business_notifications.dart';
import '../common/complaints_screen.dart';
import '../common/counter_sales.dart';
import '../common/logout_tile.dart';
import '../common/report_views.dart';
import '../common/shop_cash.dart';
import 'batch_requests_screen.dart';
import 'counter_screen.dart';
import 'orders_screen.dart';
import 'receive_screen.dart';
import 'shop_screen.dart';
import 'stock_screen.dart';

/// Retailer home: Orders, Counter, My stock, Receive stock, More. Shows only this shop's data.
class RetailerHome extends StatefulWidget {
  const RetailerHome({super.key});

  @override
  State<RetailerHome> createState() => _RetailerHomeState();
}

class _RetailerHomeState extends State<RetailerHome> {
  int _tab = 0;
  final _counter = GlobalKey<CounterScreenState>();

  void _show(int tab) {
    setState(() => _tab = tab);
    if (tab == 1) _counter.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      const RetailerOrdersScreen(),
      CounterScreen(key: _counter),
      const RetailerStockScreen(),
      const ReceiveScreen(),
      const RetailerMoreScreen(),
    ];
    return TabBack(
      index: _tab,
      onBack: _show,
      child: Scaffold(
        body: IndexedStack(index: _tab, children: pages),
        bottomNavigationBar: SoftNavBar(
          index: _tab,
          onTap: _show,
          items: [
            (Icons.receipt_long_outlined, context.tr('owner.tab.orders')),
            (Icons.point_of_sale, context.tr('counter.tab')),
            (Icons.inventory_2_outlined, context.tr('rt.stock')),
            (Icons.local_shipping_outlined, context.tr('rt.receiveTab')),
            (Icons.menu, context.tr('owner.tab.more')),
          ],
        ),
      ),
    );
  }
}

/// Screens listed under More for retailers.
final List<(IconData, String, WidgetBuilder)> retailerMenu = [
  (Icons.account_balance_wallet_outlined, 'cash.mine', (_) => const ShopCashScreen()),
  (Icons.move_to_inbox_outlined, 'req.mine', (_) => const ShopBatchRequestsScreen()),
  (Icons.point_of_sale, 'counter.sales', (_) => const CounterSalesScreen()),
  (Icons.report_problem_outlined, 'cmp.title', (_) => const ComplaintsScreen()),
  (Icons.storefront, 'rt.myShop', (_) => const MyShopScreen()),
  (Icons.bar_chart, 'rep.title', (_) => const ReportsHome()),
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
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const BusinessNotifications())),
          ),
          const Divider(),
          const SettingsTiles(),
        ],
      ),
    );
  }
}
