import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../common/numbers_row.dart';
import '../common/period.dart';
import 'dispatch_screen.dart';
import 'stock_screen.dart';

typedef _Json = Map<String, dynamic>;

String _name(BuildContext context, _Json r) {
  final hi = asStr(r['nameHi']);
  return context.isHindi && (hi?.isNotEmpty ?? false) ? hi! : '${r['productName']}';
}

String _unit(_Json r) => asStr(r['baseUnit']) ?? 'EGG';

/// The sum of [value]: a plain number for eggs only, otherwise with units ("120 eggs, 5 kg").
String _sum(BuildContext context, List<_Json> rows, int Function(_Json r) value) {
  final sums = <String, int>{};
  for (final r in rows) {
    sums[_unit(r)] = (sums[_unit(r)] ?? 0) + value(r);
  }
  if (sums.isEmpty) return '0';
  if (sums.length == 1 && sums.containsKey('EGG')) return '${sums['EGG']}';
  return [for (final e in sums.entries) qtyText(context, e.value, e.key)].join('\n');
}

/// "Today", "Yesterday" or the day of the week.
String _dayName(BuildContext context, DateTime d) {
  final now = DateTime.now();
  final days = DateTime.utc(now.year, now.month, now.day).difference(DateTime.utc(d.year, d.month, d.day)).inDays;
  return switch (days) {
    0 => context.tr('period.today'),
    1 => context.tr('day.yesterday'),
    _ => context.tr('day.${d.weekday}'),
  };
}

Widget _numbers(BuildContext context, List<_Json> rows) => NumbersRow([
  (_sum(context, rows, (r) => asInt(r['collected'])), context.tr('batch.initial'), null),
  (_sum(context, rows, (r) => asInt(r['sent'])), context.tr('bd.sent'), SoftColors.goldDark),
  (_sum(context, rows, (r) => asInt(r['atFarm'])), context.tr('bd.atFarm'), SoftColors.good),
]);

/// Batches by collection day. A tap shows which shop got how much.
class BatchesTab extends StatefulWidget {
  const BatchesTab({super.key});

  @override
  State<BatchesTab> createState() => _BatchesTabState();
}

class _BatchesTabState extends State<BatchesTab> {
  final _view = GlobalKey<AsyncViewState<List<_Json>>>();

  /// ALL, WEEK or a batch status.
  String _filter = 'ALL';

  Future<void> _push(Widget screen) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    _view.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    floatingActionButton: FloatingActionButton.extended(
      onPressed: () => _push(const BatchFormScreen()),
      icon: const Icon(Icons.add),
      label: Text(context.tr('batch.add')),
    ),
    body: Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              for (final f in const ['ALL', 'WEEK', 'ACTIVE', 'BLOCKED', 'EXPIRED', 'CLOSED'])
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(
                      context.tr(switch (f) {
                        'ALL' => 'all',
                        'WEEK' => 'period.week',
                        _ => 'bstatus.$f',
                      }),
                    ),
                    selected: _filter == f,
                    onSelected: (_) {
                      setState(() => _filter = f);
                      _view.currentState?.reload();
                    },
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: AsyncView<List<_Json>>(
            key: _view,
            load: () => context.api.getCached(
              '/admin/batches/days',
              (j) => (j as List).cast<_Json>(),
              query: {
                'from': _filter == 'WEEK' ? isoDate(weekRange().start) : null,
                'status': _filter == 'ALL' || _filter == 'WEEK' ? null : _filter,
              },
            ),
            isEmpty: (l) => l.isEmpty,
            builder: (context, rows) {
              final days = <String, List<_Json>>{};
              for (final r in rows) {
                days.putIfAbsent('${r['day']}', () => []).add(r);
              }
              return ListView(
                padding: const EdgeInsets.only(bottom: 88),
                children: [for (final d in days.entries) _day(asDate(d.key)!, d.value)],
              );
            },
          ),
        ),
      ],
    ),
  );

  Widget _day(DateTime day, List<_Json> rows) => Card(
    child: InkWell(
      borderRadius: BorderRadius.circular(22),
      onTap: () => _push(BatchDayScreen(day)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            Row(
              spacing: 12,
              children: [
                _DateBox(day),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_dayName(context, day), style: Theme.of(context).textTheme.titleMedium),
                      Text(
                        [for (final r in rows) _name(context, r)].join(', '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: SoftColors.muted),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: SoftColors.goldDark),
              ],
            ),
            const Divider(height: 22),
            _numbers(context, rows),
          ],
        ),
      ),
    ),
  );
}

class _DateBox extends StatelessWidget {
  const _DateBox(this.day);
  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final parts = dateText(day).split(' ');
    return Container(
      width: 52,
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(color: SoftColors.goldTint, borderRadius: BorderRadius.circular(15)),
      child: Column(
        children: [
          Text(parts[0], style: const TextStyle(fontSize: 19, height: 1.1, fontWeight: FontWeight.w800)),
          Text(parts[1], style: TextStyle(fontSize: 13, color: SoftColors.goldDark)),
        ],
      ),
    );
  }
}

/// One collection day: the shops that got its eggs, and its batches.
class BatchDayScreen extends StatefulWidget {
  const BatchDayScreen(this.day, {super.key});
  final DateTime day;

  @override
  State<BatchDayScreen> createState() => _BatchDayScreenState();
}

class _BatchDayScreenState extends State<BatchDayScreen> {
  final _view = GlobalKey<AsyncViewState<(List<_Json>, List<Batch>)>>();

  Future<Fetched<(List<_Json>, List<Batch>)>> _load() async {
    final day = isoDate(widget.day);
    final shops = context.api.getCached('/admin/batches/days/$day/shops', (j) => (j as List).cast<_Json>());
    final batches = context.api.getCached('/admin/batches', (j) => asList(j, Batch.fromJson), query: {'day': day});
    final (s, b) = await (shops, batches).wait;
    return Fetched((s.data, b.data), offlineSince: s.offlineSince ?? b.offlineSince);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('${dateText(widget.day)} · ${_dayName(context, widget.day)}')),
    body: AsyncView<(List<_Json>, List<Batch>)>(
      key: _view,
      load: _load,
      builder: (context, data) {
        final (sent, batches) = data;
        final shops = <int, List<_Json>>{};
        for (final r in sent) {
          shops.putIfAbsent(asInt(r['retailerId']), () => []).add(r);
        }
        final rows = [
          for (final b in batches)
            <String, dynamic>{'baseUnit': b.baseUnit, 'collected': b.initialQty, 'sent': 0, 'atFarm': b.farmOnHand},
          for (final r in sent) {...r, 'collected': 0, 'atFarm': 0},
        ];
        return ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            GlowCard(child: _numbers(context, rows)),
            SectionTitle(context.tr('bd.shops')),
            if (shops.isEmpty)
              Card(
                child: Padding(padding: const EdgeInsets.all(16), child: Text(context.tr('bd.noShops'))),
              ),
            for (final s in shops.values)
              Card(
                child: ListTile(
                  leading: Icon(Icons.storefront, color: SoftColors.goldDark),
                  title: Text('${s.first['shopName']}'),
                  subtitle: Text(
                    [for (final r in s) '${_name(context, r)} ${qtyText(context, asInt(r['sent']), _unit(r))}']
                        .join(' · '),
                  ),
                  trailing: Text(
                    _sum(context, s, (r) => asInt(r['sent'])),
                    textAlign: TextAlign.end,
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: SoftColors.ink),
                  ),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => BatchDayShopScreen(
                        widget.day,
                        shopId: asInt(s.first['retailerId']),
                        shopName: '${s.first['shopName']}',
                      ),
                    ),
                  ),
                ),
              ),
            SectionTitle(context.tr('bd.batches')),
            for (final b in batches)
              Card(
                child: ListTile(
                  title: Text('${b.productName} · ${b.batchCode}'),
                  subtitle: Text(
                    '${context.tr('batch.initial')}: ${qtyText(context, b.initialQty, b.baseUnit)} · '
                    '${context.tr('bd.atFarm')}: ${qtyText(context, b.farmOnHand, b.baseUnit)}\n'
                    '${context.tr('batch.bestBefore')}: ${dateText(b.bestBeforeDate)}'
                    '${b.bestBeforeDate == null ? '' : ' (${context.tr('batch.daysLeft', {'n': daysLeft(b.bestBeforeDate!)})})'}',
                  ),
                  trailing: StatusChip(b.status, prefix: 'bstatus'),
                  onTap: () async {
                    final changed = await Navigator.push<bool>(
                      context,
                      MaterialPageRoute(builder: (_) => BatchDetailScreen(batch: b)),
                    );
                    if (changed == true) _view.currentState?.reload();
                  },
                ),
              ),
          ],
        );
      },
    ),
  );
}

/// Each delivery of the day's eggs to one shop.
class BatchDayShopScreen extends StatelessWidget {
  const BatchDayShopScreen(this.day, {super.key, required this.shopId, required this.shopName});
  final DateTime day;
  final int shopId;
  final String shopName;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(shopName)),
    body: AsyncView<List<_Json>>(
      load: () =>
          context.api.getCached('/admin/batches/days/${isoDate(day)}/shops/$shopId', (j) => (j as List).cast<_Json>()),
      isEmpty: (l) => l.isEmpty,
      builder: (context, rows) {
        final trips = <int, List<_Json>>{};
        for (final r in rows) {
          trips.putIfAbsent(asInt(r['dispatchId']), () => []).add(r);
        }
        final missing = rows.any((r) => asInt(r['missing'] ?? 0) > 0);
        return ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            GlowCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 10,
                children: [
                  Text(context.tr('bd.ofDay', {'date': dateText(day)}), style: TextStyle(color: SoftColors.muted)),
                  NumbersRow([
                    (_sum(context, rows, (r) => asInt(r['sent'])), context.tr('bd.sent'), SoftColors.goldDark),
                    (
                      _sum(context, rows, (r) => asInt(r['received'] ?? 0)),
                      context.tr('disp.received'),
                      SoftColors.good,
                    ),
                    (
                      _sum(context, rows, (r) => r['received'] == null ? asInt(r['sent']) : 0),
                      context.tr('dash.inTransit'),
                      null,
                    ),
                    (_sum(context, rows, (r) => asInt(r['damaged'] ?? 0)), context.tr('disp.damaged'), SoftColors.bad),
                    if (missing)
                      (_sum(context, rows, (r) => asInt(r['missing'] ?? 0)), context.tr('disp.short'), SoftColors.bad),
                  ]),
                ],
              ),
            ),
            SectionTitle(context.tr('bd.each')),
            for (final t in trips.values) _trip(context, t),
          ],
        );
      },
    ),
  );

  Widget _trip(BuildContext context, List<_Json> items) {
    final d = items.first;
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => DispatchDetailScreen(dispatchId: asInt(d['dispatchId']))),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Row(
                spacing: 12,
                children: [
                  Icon(Icons.local_shipping_outlined, color: SoftColors.goldDark),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          dateTimeText(asUtcTime(d['dispatchedAt'])),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text('${d['dispatchNo']}', style: TextStyle(fontSize: 13, color: SoftColors.muted)),
                      ],
                    ),
                  ),
                  StatusChip('${d['status']}', prefix: 'dstatus'),
                ],
              ),
              const Divider(height: 8),
              for (final r in items)
                Row(
                  children: [
                    Expanded(child: Text(_name(context, r))),
                    Text(
                      qtyText(context, asInt(r['sent']), _unit(r)),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
              Text(
                d['received'] == null
                    ? context.tr('bd.notYet')
                    : [
                        '${context.tr('disp.receivedAt')}: ${dateTimeText(asUtcTime(d['receivedAt']))}',
                        for (final (key, label) in const [('damaged', 'disp.damaged'), ('missing', 'disp.short')])
                          if (items.any((r) => asInt(r[key] ?? 0) > 0))
                            '${context.tr(label)}: ${_sum(context, items, (r) => asInt(r[key] ?? 0))}',
                      ].join(' · '),
                style: TextStyle(fontSize: 13, color: SoftColors.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
