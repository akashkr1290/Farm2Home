import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../screens/egg_boxes.dart';
import '../common/report_views.dart';
import 'dispatch_screen.dart';
import 'stock_screen.dart';

/// Stock of one item in one shop.
class _Row {
  _Row.fromJson(Map<String, dynamic> j)
    : shopId = asInt(j['retailerId']),
      shop = '${j['shopName']}',
      productId = asInt(j['productId']),
      name = '${j['productName']}',
      nameHi = asStr(j['nameHi']),
      imageUrl = asStr(j['imageUrl']),
      baseUnit = asStr(j['baseUnit']) ?? 'EGG',
      onHand = asInt(j['onHand']),
      reserved = asInt(j['reserved']),
      available = asInt(j['available']),
      bestBefore = asDate(j['bestBefore']),
      low = j['low'] == true;

  final int shopId;
  final String shop;
  final int productId;
  final String name;
  final String? nameHi;
  final String? imageUrl;
  final String baseUnit;
  final int onHand;
  final int reserved;
  final int available;
  final DateTime? bestBefore;
  final bool low;

  String localName(bool hindi) => hindi && (nameHi?.isNotEmpty ?? false) ? nameHi! : name;
}

/// Which shop has how much, as a page of its own.
class ShopsStockScreen extends StatelessWidget {
  const ShopsStockScreen({super.key, this.lowOnly = false});
  final bool lowOnly;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr(lowOnly ? 'sst.low' : 'sst.title'))),
    body: ShopsStock(lowOnly: lowOnly),
  );
}

/// Stock in the shops by item, by shop or by use-before date.
class ShopsStock extends StatefulWidget {
  const ShopsStock({super.key, this.lowOnly = false});
  final bool lowOnly;

  @override
  State<ShopsStock> createState() => _ShopsStockState();
}

class _ShopsStockState extends State<ShopsStock> {
  late String _by = widget.lowOnly ? 'shop' : 'item';

  @override
  Widget build(BuildContext context) => Column(
    children: [
      if (!widget.lowOnly)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: Row(
            spacing: 8,
            children: [
              for (final b in const ['item', 'shop', 'date'])
                Expanded(
                  child: ChoiceChip(
                    label: SizedBox(
                      width: double.infinity,
                      child: Text(context.tr('sst.by.$b'), textAlign: TextAlign.center),
                    ),
                    showCheckmark: false,
                    selected: _by == b,
                    onSelected: (_) => setState(() => _by = b),
                  ),
                ),
            ],
          ),
        ),
      Expanded(child: _by == 'date' ? const _ByDate() : _matrix()),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
        child: FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          icon: const Icon(Icons.local_shipping_outlined),
          label: Text(context.tr('sst.send')),
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const DispatchFormScreen())),
        ),
      ),
    ],
  );

  Widget _matrix() => AsyncView<List<_Row>>(
    load: () => context.api.getCached('/admin/inventory/retailers', (j) => asList(j, _Row.fromJson)),
    isEmpty: (l) => l.isEmpty || (widget.lowOnly && !l.any((r) => r.low)),
    emptyText: widget.lowOnly ? context.tr('sst.noLow') : null,
    builder: (context, all) {
      final rows = widget.lowOnly ? all.where((r) => r.low) : all;
      final groups = <int, List<_Row>>{};
      for (final r in rows) {
        groups.putIfAbsent(_by == 'item' ? r.productId : r.shopId, () => []).add(r);
      }
      return ListView(
        padding: const EdgeInsets.symmetric(vertical: 4),
        children: [for (final g in groups.values) _by == 'item' ? _item(g) : _shop(g)],
      );
    },
  );

  Widget _item(List<_Row> shops) {
    final p = shops.first;
    final sorted = [...shops]..sort((a, b) => b.available.compareTo(a.available));
    final most = sorted.first.available;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: SizedBox.square(
                    dimension: 48,
                    child: ItemPicture(p.name, p.imageUrl, egg: p.baseUnit == 'EGG'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(child: Text(p.localName(context.isHindi), style: Theme.of(context).textTheme.titleMedium)),
                Text(
                  qtyText(context, shops.fold(0, (n, r) => n + r.available), p.baseUnit),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ],
            ),
            for (final r in sorted) _line(r, r.shop, most),
          ],
        ),
      ),
    );
  }

  Widget _shop(List<_Row> items) {
    final eggs = items.where((r) => r.baseUnit == 'EGG').fold(0, (n, r) => n + r.available);
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ShopBatchesScreen(retailerId: items.first.shopId, shopName: items.first.shop),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              Row(
                children: [
                  Icon(Icons.storefront, color: SoftColors.goldDark),
                  const SizedBox(width: 10),
                  Expanded(child: Text(items.first.shop, style: Theme.of(context).textTheme.titleMedium)),
                  if (!widget.lowOnly)
                    Text(qtyText(context, eggs, 'EGG'), style: const TextStyle(fontWeight: FontWeight.w800)),
                  Icon(Icons.chevron_right, color: SoftColors.muted),
                ],
              ),
              for (final r in items)
                _line(
                  r,
                  r.localName(context.isHindi),
                  items.where((x) => x.baseUnit == r.baseUnit).fold(0, (m, x) => x.available > m ? x.available : m),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _line(_Row r, String label, int most) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        Row(
          children: [
            Expanded(child: Text(label)),
            Text(qtyText(context, r.available, r.baseUnit), style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
        ),
        ShareBar(most == 0 ? 0 : r.available / most, color: r.low ? SoftColors.bad : SoftColors.good),
        if (r.low || r.bestBefore != null || r.reserved > 0)
          Text(
            [
              if (r.low) context.tr('sst.isLow'),
              if (r.reserved > 0) context.tr('sst.reserved', {'n': qtyText(context, r.reserved, r.baseUnit)}),
              if (r.bestBefore != null)
                context.tr('sst.useBefore', {'date': dateText(r.bestBefore), 'n': daysLeft(r.bestBefore!)}),
            ].join(' · '),
            style: TextStyle(fontSize: 12, color: r.low ? SoftColors.bad : SoftColors.muted),
          ),
      ],
    ),
  );
}

/// What has to be sold first, whatever the shop.
class _ByDate extends StatelessWidget {
  const _ByDate();

  @override
  Widget build(BuildContext context) => AsyncView<List<Map<String, dynamic>>>(
    load: () => context.api.getCached('/admin/inventory/shop-batches', (j) => (j as List).cast<Map<String, dynamic>>()),
    isEmpty: (l) => l.isEmpty,
    builder: (context, rows) {
      final byDate = <String, List<Map<String, dynamic>>>{};
      for (final r in rows) {
        byDate.putIfAbsent('${r['bestBefore']}', () => []).add(r);
      }
      return ListView(
        children: [
          for (final e in byDate.entries)
            if (asDate(e.key) case final date?)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        context.tr('sst.useBefore', {'date': dateText(date), 'n': daysLeft(date)}),
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: daysLeft(date) <= 3 ? SoftColors.bad : null,
                        ),
                      ),
                      const SizedBox(height: 6),
                      for (final r in e.value)
                        InfoRow(
                          '${r['productName']} · ${r['shopName']}',
                          qtyText(context, asInt(r['available']), asStr(r['baseUnit']) ?? 'EGG'),
                        ),
                    ],
                  ),
                ),
              ),
        ],
      );
    },
  );
}
