import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../common/business_notifications.dart';
import '../common/plan_gate.dart';
import 'admin_screens.dart';
import 'dispatch_screen.dart';
import 'products_screen.dart';
import 'retailers_screen.dart';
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
      final rows = (j as List).cast<Map<String, dynamic>>();
      return {
        'farm': {
          'available': rows.fold<int>(0, (s, r) => s + asInt(r['available'])),
          'inTransit': rows.fold<int>(0, (s, r) => s + asInt(r['inTransit'])),
          'blocked': rows.fold<int>(0, (s, r) => s + asInt(r['blocked'])),
        },
      };
    });
  }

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
        return ListView(
          padding: const EdgeInsets.only(bottom: 16),
          children: [
            const PlanBanner(),
            GlowCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(context.tr(today.isEmpty ? 'dash.farmAvailable' : 'dash.today')),
                  const SizedBox(height: 4),
                  Text(
                    today.isEmpty
                        ? context.tr('eggs', {'n': asInt(farm['available'])})
                        : context.tr('dash.ordersToday', {'n': asInt(today['orders'])}),
                    style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w800),
                  ),
                  if (today.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        SoftPill('${context.tr('dash.pending')} · ${asInt(today['pending'])}'),
                        SoftPill('${context.tr('dash.revenue')} · ${money(asDouble(today['revenue']))}'),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            SectionTitle(context.tr('quick.title')),
            const _QuickActions(),
            SectionTitle(context.tr('dash.stock')),
            _Tiles([
              SoftStat('${asInt(farm['available'])}', context.tr('dash.farmAvailable')),
              SoftStat('${asInt(farm['inTransit'])}', context.tr('dash.inTransit')),
              if (shops.isNotEmpty) SoftStat('${asInt(shops['available'])}', context.tr('dash.shopsAvailable')),
              if (shops.isNotEmpty) SoftStat('${asInt(shops['reserved'])}', context.tr('dash.reserved')),
              SoftStat('${asInt(farm['blocked'])}', context.tr('dash.blocked')),
            ]),
            if (today.isNotEmpty) ...[
              SectionTitle(context.tr('dash.today')),
              _Tiles([
                SoftStat('${asInt(today['orders'])}', context.tr('dash.orders')),
                SoftStat('${asInt(today['pending'])}', context.tr('dash.pending')),
                SoftStat('${asInt(today['delivered'])}', context.tr('dash.delivered')),
                SoftStat('${asInt(today['cancelled'])}', context.tr('dash.cancelled')),
                SoftStat(money(asDouble(today['revenue'])), context.tr('dash.revenue')),
                SoftStat(money(asDouble(d['onlinePaidToday'])), context.tr('dash.onlinePaid')),
                SoftStat(money(asDouble(d['codPendingAmount'])), context.tr('dash.codPending')),
              ]),
            ],
            if (week.isNotEmpty) ...[
              SectionTitle(context.tr('dash.week')),
              Card(child: _WeekBars(week.cast<Map<String, dynamic>>())),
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
    (Icons.inventory_2_outlined, 'quick.batches', (_) => const StockScreen(), false),
    (Icons.payments_outlined, 'quick.payments', (_) => const PaymentsScreen(), true),
    (Icons.bar_chart, 'quick.reports', (_) => const OwnerReportsScreen(), true),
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
    childAspectRatio: 1.15,
    children: tiles,
  );
}

/// Simple bar chart of delivered revenue for the last 7 days (no chart package).
class _WeekBars extends StatelessWidget {
  const _WeekBars(this.rows);
  final List<Map<String, dynamic>> rows;

  @override
  Widget build(BuildContext context) {
    final max = rows.map((r) => asDouble(r['revenue'])).fold<double>(1, (a, b) => b > a ? b : a);
    return Padding(
      padding: const EdgeInsets.all(12),
      child: SizedBox(
        height: 150,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final r in rows)
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    FittedBox(child: Text(money(asDouble(r['revenue'])), style: const TextStyle(fontSize: 10))),
                    Container(
                      height: 100 * asDouble(r['revenue']) / max,
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      decoration: BoxDecoration(
                        gradient: SoftColors.goldGradient,
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                    Text(
                      asDate(r['day']) == null ? '' : '${asDate(r['day'])!.day}/${asDate(r['day'])!.month}',
                      style: const TextStyle(fontSize: 11),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
