import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../common/business_notifications.dart';
import '../common/complaints_screen.dart';
import '../common/period.dart';
import '../common/plan_gate.dart';
import '../common/report_views.dart';
import '../common/shop_cash.dart';
import 'admin_screens.dart';
import 'batch_requests_screen.dart';
import 'dispatch_screen.dart';
import 'orders_screen.dart';
import 'products_screen.dart';
import 'retailers_screen.dart';
import 'shops_cash.dart';
import 'shops_stock.dart';
import 'stock_screen.dart';

/// Owner dashboard: stock, today's orders, money and near-expiry batches (FR-052).
/// Farm staff see the same farm numbers; the endpoint is owner-only, so staff get stock only.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final _view = GlobalKey<AsyncViewState<Map<String, dynamic>>>();
  final _bell = GlobalKey<NotificationBellState>();

  Future<Fetched<Map<String, dynamic>>> _load() {
    if (context.sessions.current!.isOwner) {
      return context.api.getCached('/admin/dashboard', (j) => j as Map<String, dynamic>);
    }
    // staff: farm stock only
    return context.api.getCached('/admin/inventory/farm', (j) {
      final rows = (j as List).cast<Map<String, dynamic>>().where((r) => (r['baseUnit'] ?? 'EGG') == 'EGG');
      return {
        'farm': {
          'available': rows.fold<int>(0, (s, r) => s + asInt(r['available'])),
          'inTransit': rows.fold<int>(0, (s, r) => s + asInt(r['inTransit'])),
          'blocked': rows.fold<int>(0, (s, r) => s + asInt(r['blocked'])),
        },
      };
    });
  }

  Widget _headline(String key, String value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(context.tr(key)),
      const SizedBox(height: 4),
      Text(value, style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w800)),
    ],
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: SoftHeader(
      icon: Icons.agriculture,
      title: context.sessions.current!.fullName ?? context.tr('owner.dashboard'),
      subtitle: context.tr('role.${context.sessions.current!.role}'),
      actions: [
        NotificationBell(
          key: _bell,
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const BusinessNotifications())),
        ),
      ],
    ),
    body: AsyncView<Map<String, dynamic>>(
      key: _view,
      load: _load,
      builder: (context, d) {
        final farm = (d['farm'] as Map?) ?? {};
        final shops = (d['retailers'] as Map?) ?? {};
        final today = (d['today'] as Map?) ?? {};
        final expiring = (d['nearExpiryBatches'] as List?) ?? const [];
        final week = (d['salesLast7Days'] as List?) ?? const [];
        final sales = d['salesToday'] as Map?, todo = (d['attention'] as Map?) ?? {};
        final attention = [
          (Icons.report_problem_outlined, 'dash.openProblems', asInt(todo['problems']), const ComplaintsScreen()),
          (Icons.trending_down, 'dash.lowShops', asInt(d['lowStockShops']), const ShopsStockScreen(lowOnly: true)),
          (Icons.move_to_inbox_outlined, 'dash.requests', asInt(todo['requests']), const OwnerBatchRequestsScreen()),
        ];
        Future<void> open(Widget page) async {
          await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
          _view.currentState?.reload();
        }

        return ListView(
          padding: const EdgeInsets.only(bottom: 16),
          children: [
            const PlanBanner(),
            if (sales == null)
              GlowCard(child: _headline('dash.farmAvailable', context.tr('eggs', {'n': asInt(farm['available'])})))
            else
              GestureDetector(
                onTap: () => open(ReportViewScreen('sales', range: todayRange())),
                child: GlowCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _headline('dash.salesToday', money(asDouble(sales['delivery']) + asDouble(sales['counter']))),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          SoftPill('${context.tr('dash.delivery')} · ${money(asDouble(sales['delivery']))}'),
                          SoftPill('${context.tr('counter.tab')} · ${money(asDouble(sales['counter']))}'),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            if (d['shopCash'] case final Map cash)
              CashCard(
                label: context.tr('cash.title'),
                amount: asDouble(cash['total']),
                lines: [
                  if (asInt(cash['waiting']) > 0) context.tr('cash.toCheck', {'n': asInt(cash['waiting'])}),
                ],
                onTap: () => open(const ShopsCashScreen()),
              ),
            if (attention.any((a) => a.$3 > 0)) ...[
              SectionTitle(context.tr('dash.attention')),
              for (final (icon, key, n, page) in attention)
                if (n > 0)
                  Card(
                    child: ListTile(
                      leading: Icon(icon, color: SoftColors.warn),
                      title: Text(context.tr(key, {'n': n})),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => open(page),
                    ),
                  ),
            ],
            SectionTitle(context.tr('quick.title')),
            const _QuickActions(),
            SectionTitle(context.tr('dash.stock')),
            _Tiles([
              SoftStat(
                '${asInt(farm['available'])}',
                context.tr('dash.farmAvailable'),
                icon: Icons.agriculture,
                onTap: () => open(const StockScreen()),
              ),
              if (shops.isNotEmpty)
                SoftStat(
                  '${asInt(shops['available'])}',
                  context.tr('dash.shopsAvailable'),
                  icon: Icons.storefront,
                  onTap: () => open(const ShopsStockScreen()),
                ),
              SoftStat(
                '${asInt(farm['inTransit'])}',
                context.tr('dash.inTransit'),
                icon: Icons.local_shipping_outlined,
                onTap: () => open(const DispatchesScreen(status: 'DISPATCHED')),
              ),
              if (shops.isNotEmpty)
                SoftStat(
                  '${asInt(shops['reserved'])}',
                  context.tr('dash.reserved'),
                  icon: Icons.shopping_bag_outlined,
                  onTap: () => open(const OwnerOrdersScreen(status: 'OPEN', today: false)),
                ),
              SoftStat(
                '${asInt(farm['blocked'])}',
                context.tr('dash.blocked'),
                icon: Icons.block,
                onTap: () => open(const StockScreen(tab: 1)),
              ),
            ]),
            if (today.isNotEmpty) ...[
              SectionTitle(context.tr('dash.ordersToday', {'n': asInt(today['orders'])})),
              _Tiles([
                SoftStat(
                  '${asInt(today['pending'])}',
                  context.tr('dash.pending'),
                  icon: Icons.schedule,
                  onTap: () => open(const OwnerOrdersScreen(status: 'OPEN')),
                ),
                SoftStat(
                  '${asInt(today['delivered'])}',
                  context.tr('dash.delivered'),
                  icon: Icons.check_circle_outline,
                  onTap: () => open(const OwnerOrdersScreen(status: OrderStatus.delivered)),
                ),
                SoftStat(
                  '${asInt(today['cancelled'])}',
                  context.tr('dash.cancelled'),
                  icon: Icons.cancel_outlined,
                  onTap: () => open(const OwnerOrdersScreen(status: OrderStatus.cancelled)),
                ),
                SoftStat(
                  money(asDouble(d['onlinePaidToday'])),
                  context.tr('dash.onlinePaid'),
                  icon: Icons.credit_card,
                  onTap: () => open(const PaymentsScreen(method: 'ONLINE', status: 'PAID')),
                ),
                SoftStat(
                  money(asDouble(d['codPendingAmount'])),
                  context.tr('dash.codPending'),
                  icon: Icons.payments_outlined,
                  onTap: () => open(const PaymentsScreen(method: 'COD', status: 'PENDING')),
                ),
              ]),
            ],
            if (week.isNotEmpty) ...[
              SectionTitle(context.tr('dash.week')),
              Card(
                child: DayBars([
                  for (var i = 6; i >= 0; i--)
                    if (DateTime.now().subtract(Duration(days: i)) case final day)
                      (
                        day,
                        week
                            .where((w) => (w as Map)['day'] == isoDate(day))
                            .fold<double>(0, (_, w) => asDouble((w as Map)['revenue'])),
                      ),
                ], money),
              ),
            ],
            if (expiring.isNotEmpty) ...[
              SectionTitle(context.tr('dash.expiring')),
              for (final b in expiring.cast<Map<String, dynamic>>())
                Card(
                  child: ListTile(
                    leading: Icon(Icons.warning_amber, color: Theme.of(context).colorScheme.error),
                    title: Text('${b['productName']} · ${b['batchCode']}'),
                    subtitle: Text(context.tr('dash.bestBefore', {'date': dateText(asDate(b['bestBefore']))})),
                  ),
                ),
            ],
          ],
        );
      },
    ),
  );
}

/// Shortcuts to the screens used every day.
class _QuickActions extends StatelessWidget {
  const _QuickActions();

  static final List<(IconData, String, WidgetBuilder, bool)> _items = [
    (Icons.local_shipping_outlined, 'quick.dispatch', (_) => const DispatchesScreen(), false),
    (Icons.egg_outlined, 'quick.products', (_) => const ProductsScreen(), false),
    (Icons.storefront, 'quick.shops', (_) => const RetailersScreen(), false),
    (Icons.report_problem_outlined, 'cmp.title', (_) => const ComplaintsScreen(), true),
    (Icons.payments_outlined, 'quick.payments', (_) => const PaymentsScreen(), true),
    (Icons.bar_chart, 'quick.reports', (_) => const ReportsHome(), true),
    (Icons.people_outline, 'quick.customers', (_) => const CustomersScreen(), true),
    (Icons.settings_outlined, 'quick.settings', (_) => const SettingsScreen(), true),
  ];

  @override
  Widget build(BuildContext context) {
    final owner = context.sessions.current!.isOwner;
    return GridView.count(
      crossAxisCount: 4,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      childAspectRatio: 0.82,
      children: [
        for (final (icon, key, page, ownerOnly) in _items)
          if (owner || !ownerOnly)
            SoftAction(icon, context.tr(key), onTap: () => Navigator.push(context, MaterialPageRoute(builder: page))),
      ],
    );
  }
}

class _Tiles extends StatelessWidget {
  const _Tiles(this.tiles);
  final List<SoftStat> tiles;

  @override
  Widget build(BuildContext context) => GridView.count(
    crossAxisCount: 3,
    padding: const EdgeInsets.symmetric(horizontal: 9),
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    childAspectRatio: 1,
    children: tiles,
  );
}
