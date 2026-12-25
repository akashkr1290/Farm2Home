import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../common/period.dart';
import '../common/report_views.dart';
import 'feedback_screen.dart';

typedef _Json = Map<String, dynamic>;

/// Average rating of every shop, the best first. A tap opens the ratings of the shop.
class ShopRatingsScreen extends StatefulWidget {
  const ShopRatingsScreen({super.key, required this.range});
  final DateTimeRange range;

  @override
  State<ShopRatingsScreen> createState() => _ShopRatingsScreenState();
}

class _ShopRatingsScreenState extends State<ShopRatingsScreen> {
  final _view = GlobalKey<AsyncViewState<List<_Json>>>();
  late DateTimeRange _range = widget.range;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('repv.ratings'))),
    body: Column(
      children: [
        PeriodChips(
          value: _range,
          onChanged: (r) {
            setState(() => _range = r);
            _view.currentState?.reload();
          },
        ),
        Expanded(
          child: AsyncView<List<_Json>>(
            key: _view,
            load: () => context.api.getCached(
              '/admin/feedback/shops',
              (j) => (j as List).cast<_Json>(),
              query: rangeQuery(_range),
            ),
            builder: (context, shops) {
              final count = shops.fold<int>(0, (n, s) => n + asInt(s['count']));
              final sum = shops.fold<double>(0, (n, s) => n + asDouble(s['average'] ?? 0) * asInt(s['count']));
              return ListView(
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  AverageCard(
                    count == 0 ? null : sum / count,
                    '${context.tr('fb.count', {'n': count})} · ${context.tr('fb.allShops')}',
                  ),
                  SectionTitle(context.tr('fb.byShop')),
                  for (final s in shops) _shop(s),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                    child: ReportTableButton('ratings', range: _range),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    ),
  );

  Widget _shop(_Json s) {
    final average = asDoubleOrNull(s['average']), low = asInt(s['lowCount']);
    return Card(
      child: ListTile(
        leading: Icon(Icons.storefront, color: average == null ? SoftColors.muted : SoftColors.goldDark),
        title: Text('${s['shopName']}'),
        subtitle: average == null
            ? Text(context.tr('fb.noneYet'))
            : Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Stars(average.round(), size: 17),
                  Text(context.tr('fb.count', {'n': asInt(s['count'])})),
                  if (low > 0) Text(context.tr('fb.lowShort', {'n': low}), style: TextStyle(color: SoftColors.bad)),
                ],
              ),
        trailing: Text(
          average?.toStringAsFixed(1) ?? '-',
          style: TextStyle(
            fontSize: 21,
            fontWeight: FontWeight.w800,
            color: average != null && average < 3 ? SoftColors.bad : null,
          ),
        ),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ShopRatingScreen(asInt(s['retailerId']), '${s['shopName']}', range: _range),
          ),
        ),
      ),
    );
  }
}

/// One shop: how many customers gave how many stars, and what they wrote.
class ShopRatingScreen extends StatefulWidget {
  const ShopRatingScreen(this.shopId, this.shopName, {super.key, required this.range});
  final int shopId;
  final String shopName;
  final DateTimeRange range;

  @override
  State<ShopRatingScreen> createState() => _ShopRatingScreenState();
}

class _ShopRatingScreenState extends State<ShopRatingScreen> {
  final _view = GlobalKey<AsyncViewState<_Json>>();
  late DateTimeRange _range = widget.range;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.shopName)),
    body: Column(
      children: [
        PeriodChips(
          value: _range,
          onChanged: (r) {
            setState(() => _range = r);
            _view.currentState?.reload();
          },
        ),
        Expanded(
          child: AsyncView<_Json>(
            key: _view,
            load: () => context.api.getCached(
              '/admin/feedback',
              (j) => j as _Json,
              query: {...rangeQuery(_range), 'retailerId': widget.shopId, 'size': 100},
            ),
            builder: (context, m) {
              final count = asInt(m['count']);
              final stars = {for (final s in (m['stars'] as List).cast<_Json>()) asInt(s['rating']): asInt(s['count'])};
              final items = (m['items'] as List).cast<_Json>();
              return ListView(
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  AverageCard(asDoubleOrNull(m['average']), context.tr('fb.count', {'n': count})),
                  if (count > 0)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          spacing: 10,
                          children: [
                            for (var i = 5; i >= 1; i--)
                              Row(
                                children: [
                                  SizedBox(width: 36, child: Text('$i ★')),
                                  Expanded(
                                    child: ShareBar((stars[i] ?? 0) / count, color: i <= 2 ? SoftColors.bad : null),
                                  ),
                                  SizedBox(
                                    width: 40,
                                    child: Text(
                                      '${stars[i] ?? 0}',
                                      textAlign: TextAlign.end,
                                      style: const TextStyle(fontWeight: FontWeight.w700),
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ),
                    ),
                  if (items.isEmpty) EmptyView(text: context.tr('fb.none')) else SectionTitle(context.tr('fb.said')),
                  for (final f in items) FeedbackRow(f, showShop: false),
                ],
              );
            },
          ),
        ),
      ],
    ),
  );
}
