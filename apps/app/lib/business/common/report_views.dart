import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../owner/shop_ratings.dart';
import 'period.dart';
import 'reports_screen.dart';

const _icons = {
  'sales': Icons.currency_rupee,
  'delivery': Icons.delivery_dining,
  'ratings': Icons.star_outline,
  'problems': Icons.report_problem_outlined,
  'stock': Icons.inventory_2_outlined,
  'wastage': Icons.delete_outline,
  'payments': Icons.payments_outlined,
  'areas': Icons.map_outlined,
};

/// Tables with all details behind each report.
const _tables = {
  'sales': ['sales', 'counter'],
  'delivery': ['delivery-performance'],
  'ratings': ['ratings'],
  'problems': ['problems'],
  'stock': ['dispatch', 'stock', 'batch-trace'],
  'wastage': ['wastage'],
  'payments': ['cod'],
  'areas': ['demand'],
};

/// Shops do not have these.
const _ownerTables = {'batch-trace', 'demand'};

/// Written as the server says: money, eggs, minutes, stars or a count. "-" without data.
String reportValue(BuildContext context, Object? value, String? kind) {
  if (value == null) return '-';
  final v = asDouble(value);
  return switch (kind) {
    'MONEY' => money(v),
    'EGGS' => qtyText(context, v.round(), 'EGG'),
    'MINUTES' => context.tr('repv.minutes', {'n': v.round()}),
    'STARS' => '${v.toStringAsFixed(1)} ★',
    _ => '${v.round()}',
  };
}

String _basePath(BuildContext context) => context.sessions.current!.isRetailer ? '/retailer/reports' : '/admin/reports';

/// One box with an icon and the main number for every report.
class ReportsHome extends StatefulWidget {
  const ReportsHome({super.key});

  @override
  State<ReportsHome> createState() => _ReportsHomeState();
}

class _ReportsHomeState extends State<ReportsHome> {
  final _view = GlobalKey<AsyncViewState<List<Map<String, dynamic>>>>();
  DateTimeRange _range = weekRange();
  List<Retailer> _shops = const [];
  int? _shop;

  @override
  void initState() {
    super.initState();
    if (!context.sessions.current!.isRetailer) _loadShops();
  }

  Future<void> _loadShops() async {
    final f = await guard(
      context,
      () => context.api.getCached('/admin/retailers', (j) => asList(j, Retailer.fromJson)),
    );
    if (f != null && mounted) setState(() => _shops = f.data);
  }

  void _set(VoidCallback change) {
    setState(change);
    _view.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('rep.title'))),
    body: Column(
      children: [
        PeriodChips(value: _range, onChanged: (r) => _set(() => _range = r)),
        if (_shops.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: DropdownButtonFormField<int?>(
              initialValue: _shop,
              isExpanded: true,
              decoration: InputDecoration(labelText: context.tr('disp.shop')),
              items: [
                DropdownMenuItem(value: null, child: Text(context.tr('all'))),
                for (final s in _shops) DropdownMenuItem(value: s.id, child: Text(s.shopName)),
              ],
              onChanged: (v) => _set(() => _shop = v),
            ),
          ),
        Expanded(
          child: AsyncView<List<Map<String, dynamic>>>(
            key: _view,
            load: () => context.api.getCached(
              '${_basePath(context)}/overview',
              (j) => (j as List).cast<Map<String, dynamic>>(),
              query: {...rangeQuery(_range), 'retailerId': _shop},
            ),
            builder: (context, list) => GridView.count(
              crossAxisCount: 2,
              padding: const EdgeInsets.all(10),
              childAspectRatio: 1.35,
              children: [for (final h in list) _box(h)],
            ),
          ),
        ),
      ],
    ),
  );

  Widget _box(Map<String, dynamic> h) {
    final topic = '${h['topic']}', tile = h['tile'] as Map;
    return Card(
      margin: const EdgeInsets.all(7),
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) {
              final shopName = _shops.where((s) => s.id == _shop).firstOrNull?.shopName;
              if (topic != 'ratings' || context.sessions.current!.isRetailer) {
                return ReportViewScreen(topic, range: _range, shopId: _shop, shopName: shopName);
              }
              return shopName == null
                  ? ShopRatingsScreen(range: _range)
                  : ShopRatingScreen(_shop!, shopName, range: _range);
            },
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                spacing: 8,
                children: [
                  Icon(_icons[topic], color: SoftColors.goldDark),
                  Expanded(
                    child: Text(
                      context.tr('repv.$topic'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  Icon(Icons.chevron_right, size: 18, color: SoftColors.muted),
                ],
              ),
              FittedBox(
                child: Text(
                  reportValue(context, tile['value'], '${tile['kind']}'),
                  style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
                ),
              ),
              Text(
                context.tr('repv.$topic.${tile['key']}'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: SoftColors.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Main numbers, a bar for every day and a row for every shop (or area).
class ReportViewScreen extends StatefulWidget {
  const ReportViewScreen(this.topic, {super.key, required this.range, this.shopId, this.shopName});
  final String topic;
  final DateTimeRange range;
  final int? shopId;
  final String? shopName;

  @override
  State<ReportViewScreen> createState() => _ReportViewScreenState();
}

class _ReportViewScreenState extends State<ReportViewScreen> {
  final _view = GlobalKey<AsyncViewState<Map<String, dynamic>>>();
  late DateTimeRange _range = widget.range;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('repv.${widget.topic}'))),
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
          child: AsyncView<Map<String, dynamic>>(
            key: _view,
            load: () => context.api.getCached(
              '${_basePath(context)}/view/${widget.topic}',
              (j) => j as Map<String, dynamic>,
              query: {...rangeQuery(_range), 'retailerId': widget.shopId},
            ),
            builder: _content,
          ),
        ),
      ],
    ),
  );

  Widget _content(BuildContext context, Map<String, dynamic> v) {
    final topic = widget.topic, kind = asStr(v['kind']);
    final shop = context.sessions.current!.isRetailer;
    final days = (v['days'] as List).cast<Map<String, dynamic>>();
    final rows = (v['rows'] as List).cast<Map<String, dynamic>>();
    final most = rows.fold<double>(0, (m, r) => asDouble(r['value']) > m ? asDouble(r['value']) : m);
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        if (widget.shopName != null) SectionTitle(widget.shopName!),
        GridView.count(
          crossAxisCount: 3,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 9),
          childAspectRatio: 1.15,
          children: [
            for (final t in (v['tiles'] as List).cast<Map<String, dynamic>>())
              SoftStat(reportValue(context, t['value'], asStr(t['kind'])), context.tr('repv.$topic.${t['key']}')),
          ],
        ),
        if (days.length > 1 && days.any((d) => asDouble(d['value']) > 0)) ...[
          SectionTitle(context.tr('repv.perDay')),
          Card(
            child: DayBars([
              for (final d in days) (asDate(d['day'])!, asDouble(d['value'])),
            ], (n) => reportValue(context, n, kind)),
          ),
        ],
        if (rows.isNotEmpty && (!shop || topic == 'areas')) ...[
          SectionTitle(context.tr(topic == 'areas' ? 'repv.byArea' : 'repv.byShop')),
          for (final r in rows)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 6,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text('${r['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                        ),
                        Text(
                          reportValue(context, r['value'], kind),
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                    ShareBar(most == 0 ? 0 : asDouble(r['value']) / most),
                    if (v['secondKey'] != null)
                      Text(
                        '${context.tr('repv.$topic.${v['secondKey']}')}: '
                        '${reportValue(context, r['second'], asStr(v['secondKind']))}',
                        style: TextStyle(fontSize: 13, color: SoftColors.muted),
                      ),
                  ],
                ),
              ),
            ),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: ReportTableButton(topic, range: _range, shopId: widget.shopId),
        ),
      ],
    );
  }
}

/// Opens the tables behind a report.
class ReportTableButton extends StatelessWidget {
  const ReportTableButton(this.topic, {super.key, required this.range, this.shopId});
  final String topic;
  final DateTimeRange range;
  final int? shopId;

  @override
  Widget build(BuildContext context) {
    final shop = context.sessions.current!.isRetailer;
    return OutlinedButton.icon(
      icon: const Icon(Icons.table_chart_outlined),
      label: Text(context.tr('repv.table')),
      onPressed: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ReportsScreen(
            basePath: _basePath(context),
            types: _tables[topic]!.where((t) => !shop || !_ownerTables.contains(t)).toList(),
            range: range,
            shopId: shopId,
          ),
        ),
      ),
    );
  }
}

/// A thin bar filled to [part] (0 to 1).
class ShareBar extends StatelessWidget {
  const ShareBar(this.part, {super.key, this.color});
  final double part;
  final Color? color;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(4),
    child: LinearProgressIndicator(
      value: part.clamp(0, 1),
      minHeight: 8,
      backgroundColor: SoftColors.sunken,
      color: color ?? SoftColors.gold,
    ),
  );
}

/// One bar per day. A tap on a bar shows its number; with few days all numbers are shown.
class DayBars extends StatelessWidget {
  const DayBars(this.days, this.text, {super.key});
  final List<(DateTime, double)> days;
  final String Function(double value) text;

  @override
  Widget build(BuildContext context) {
    final most = days.fold<double>(0, (m, d) => d.$2 > m ? d.$2 : m);
    final few = days.length <= 7, every = (days.length / 7).ceil();
    return Padding(
      padding: const EdgeInsets.all(12),
      child: SizedBox(
        height: 160,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, d) in days.indexed)
              Expanded(
                child: Tooltip(
                  message: '${dateText(d.$1)}: ${text(d.$2)}',
                  triggerMode: TooltipTriggerMode.tap,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (few && d.$2 > 0) FittedBox(child: Text(text(d.$2), style: const TextStyle(fontSize: 10))),
                      Container(
                        height: most == 0 ? 0 : 108 * d.$2 / most,
                        margin: EdgeInsets.symmetric(horizontal: few ? 5 : 1),
                        decoration: BoxDecoration(
                          gradient: SoftColors.goldGradient,
                          borderRadius: BorderRadius.vertical(top: Radius.circular(few ? 6 : 2)),
                        ),
                      ),
                      const SizedBox(height: 3),
                      SizedBox(
                        height: 16,
                        child: i % every == 0
                            ? OverflowBox(
                                maxWidth: 40,
                                child: Text(
                                  '${d.$1.day}/${d.$1.month}',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(fontSize: 11),
                                ),
                              )
                            : null,
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
