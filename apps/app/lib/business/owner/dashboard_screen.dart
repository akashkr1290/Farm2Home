import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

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
    appBar: AppBar(
      title: Text(context.tr('owner.dashboard')),
      actions: [
        NotificationBell(
          key: _bell,
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const NotificationsScreen())),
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
          padding: const EdgeInsets.all(8),
          children: [
            SectionTitle(context.tr('dash.stock')),
            _Tiles([
              _Tile(context.tr('dash.farmAvailable'), '${asInt(farm['available'])}', Icons.agriculture),
              _Tile(context.tr('dash.inTransit'), '${asInt(farm['inTransit'])}', Icons.local_shipping_outlined),
              if (shops.isNotEmpty)
                _Tile(context.tr('dash.shopsAvailable'), '${asInt(shops['available'])}', Icons.storefront),
              if (shops.isNotEmpty) _Tile(context.tr('dash.reserved'), '${asInt(shops['reserved'])}', Icons.lock_clock),
              _Tile(context.tr('dash.blocked'), '${asInt(farm['blocked'])}', Icons.block),
            ]),
            if (today.isNotEmpty) ...[
              SectionTitle(context.tr('dash.today')),
              _Tiles([
                _Tile(context.tr('dash.orders'), '${asInt(today['orders'])}', Icons.receipt_long),
                _Tile(context.tr('dash.pending'), '${asInt(today['pending'])}', Icons.pending_actions),
                _Tile(context.tr('dash.delivered'), '${asInt(today['delivered'])}', Icons.check_circle_outline),
                _Tile(context.tr('dash.cancelled'), '${asInt(today['cancelled'])}', Icons.cancel_outlined),
                _Tile(context.tr('dash.revenue'), money(asDouble(today['revenue'])), Icons.currency_rupee),
                _Tile(context.tr('dash.onlinePaid'), money(asDouble(d['onlinePaidToday'])), Icons.payment),
                _Tile(context.tr('dash.codPending'), money(asDouble(d['codPendingAmount'])), Icons.payments_outlined),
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

class _Tiles extends StatelessWidget {
  const _Tiles(this.tiles);
  final List<_Tile> tiles;

  @override
  Widget build(BuildContext context) => GridView.count(
    crossAxisCount: 2,
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    childAspectRatio: 2.1,
    children: tiles,
  );
}

class _Tile extends StatelessWidget {
  const _Tile(this.label, this.value, this.icon);
  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.all(4),
    child: Padding(
      padding: const EdgeInsets.all(10),
      child: Row(
        children: [
          Icon(icon, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                FittedBox(child: Text(value, style: Theme.of(context).textTheme.titleLarge)),
                Text(label, style: Theme.of(context).textTheme.bodySmall, maxLines: 2, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
        ],
      ),
    ),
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
                      color: Theme.of(context).colorScheme.primary,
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
