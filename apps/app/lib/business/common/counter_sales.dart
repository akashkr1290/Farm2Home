import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import 'period.dart';

/// Sale at a shop's counter.
class CounterSale {
  CounterSale.fromJson(Map<String, dynamic> j)
    : id = asInt(j['id']),
      saleNo = j['saleNo'] as String,
      shopName = j['shopName'] as String,
      buyerName = asStr(j['buyerName']),
      buyerMobile = asStr(j['buyerMobile']),
      itemsTotal = asDouble(j['itemsTotal']),
      discount = asDouble(j['discount']),
      grandTotal = asDouble(j['grandTotal']),
      payMode = j['payMode'] as String,
      bulk = asBool(j['bulk']),
      status = j['status'] as String,
      cancelReason = asStr(j['cancelReason']),
      createdAt = asUtcTime(j['createdAt']),
      canCancel = j['canCancel'] == true,
      items = asList(j['items'], OrderLine.fromJson),
      left = ((j['left'] as List?) ?? const []).cast<Map<String, dynamic>>();

  final int id;
  final String saleNo;
  final String shopName;
  final String? buyerName;
  final String? buyerMobile;
  final double itemsTotal;
  final double discount;
  final double grandTotal;

  /// CASH or UPI.
  final String payMode;

  /// For a party or function.
  final bool bulk;
  final String status;
  final String? cancelReason;
  final DateTime? createdAt;
  final bool canCancel;
  final List<OrderLine> items;

  /// Stock of the sold items after the sale; only for a single sale.
  final List<Map<String, dynamic>> left;

  bool get cancelled => status == 'CANCELLED';
}

String _base(BuildContext context) =>
    context.sessions.current!.isRetailer ? '/retailer/counter-sales' : '/admin/counter-sales';

/// Counter sales of one shop, or of all shops for the owner.
class CounterSalesScreen extends StatefulWidget {
  const CounterSalesScreen({super.key});

  @override
  State<CounterSalesScreen> createState() => _CounterSalesScreenState();
}

class _CounterSalesScreenState extends State<CounterSalesScreen> {
  final _view = GlobalKey<AsyncViewState<List<CounterSale>>>();
  DateTimeRange _range = todayRange();

  @override
  Widget build(BuildContext context) {
    final owner = !context.sessions.current!.isRetailer;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('counter.sales'))),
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
            child: AsyncView<List<CounterSale>>(
              key: _view,
              load: () => context.api.getCached(
                _base(context),
                (j) => asList(j, CounterSale.fromJson),
                query: {...rangeQuery(_range), 'size': 100},
              ),
              isEmpty: (l) => l.isEmpty,
              emptyText: context.tr('counter.none'),
              builder: (context, list) {
                final done = list.where((s) => !s.cancelled);
                final discount = done.fold<double>(0, (n, s) => n + s.discount);
                return ListView(
                  padding: const EdgeInsets.all(8),
                  children: [
                    GlowCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(context.tr('counter.count', {'n': done.length})),
                          Text(
                            money(done.fold<double>(0, (n, s) => n + s.grandTotal)),
                            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
                          ),
                          if (discount > 0) ...[
                            const SizedBox(height: 8),
                            SoftPill('${context.tr('counter.discount')} · ${money(discount)}'),
                          ],
                        ],
                      ),
                    ),
                    for (final s in list)
                      Card(
                        child: ListTile(
                          title: Row(
                            children: [
                              Expanded(child: Text(owner ? s.shopName : (s.buyerName ?? s.saleNo))),
                              Text(
                                money(s.grandTotal),
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  decoration: s.cancelled ? TextDecoration.lineThrough : null,
                                ),
                              ),
                            ],
                          ),
                          subtitle: Text(
                            [
                              [
                                if (owner || s.buyerName != null) s.saleNo,
                                dateTimeText(s.createdAt),
                                context.tr('counter.${s.payMode}'),
                              ].join(' · '),
                              s.items.map((i) => i.text(context.tr)).join(', '),
                              if (s.bulk) context.tr('counter.bulk'),
                              if (s.cancelled) context.tr('counter.cancelled'),
                              if (s.discount > 0) '${context.tr('counter.discount')} ${money(s.discount)}',
                            ].join('\n'),
                          ),
                          onTap: () async {
                            await Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => CounterSaleDetailScreen(s.id)),
                            );
                            _view.currentState?.reload();
                          },
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Bill of one counter sale. The shop can cancel a wrong entry on the same day.
class CounterSaleDetailScreen extends StatefulWidget {
  const CounterSaleDetailScreen(this.id, {super.key});
  final int id;

  @override
  State<CounterSaleDetailScreen> createState() => _CounterSaleDetailScreenState();
}

class _CounterSaleDetailScreenState extends State<CounterSaleDetailScreen> {
  final _view = GlobalKey<AsyncViewState<CounterSale>>();

  String get _path => '${_base(context)}/${widget.id}';

  Future<void> _cancel() async {
    final reason = await askText(context, context.tr('counter.cancelWhy'));
    if (reason == null || !mounted) return;
    if (await attempt(context, () => context.api.post('$_path/cancel', body: {'reason': reason}))) {
      _view.currentState?.reload();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('counter.bill'))),
    body: AsyncView<CounterSale>(
      key: _view,
      load: () => context.api.getCached(_path, (j) => CounterSale.fromJson(j as Map<String, dynamic>)),
      builder: (context, s) => ListView(
        padding: const EdgeInsets.all(8),
        children: [
          CounterBill(s),
          if (s.canCancel && context.sessions.current!.isRetailer)
            Padding(
              padding: const EdgeInsets.all(8),
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(foregroundColor: SoftColors.bad),
                onPressed: _cancel,
                child: Text(context.tr('counter.cancel')),
              ),
            ),
        ],
      ),
    ),
  );
}

/// Items, discount and total of a counter sale.
class CounterBill extends StatelessWidget {
  const CounterBill(this.s, {super.key});
  final CounterSale s;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            s.bulk ? '${s.saleNo} · ${context.tr('counter.bulk')}' : s.saleNo,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text('${s.shopName} · ${dateTimeText(s.createdAt)}', style: TextStyle(color: SoftColors.muted)),
          if (s.buyerName != null || s.buyerMobile != null) Text([?s.buyerName, ?s.buyerMobile].join(' · ')),
          if (s.cancelled)
            Text(
              '${context.tr('counter.cancelled')}: ${s.cancelReason ?? ''}',
              style: TextStyle(color: SoftColors.bad, fontWeight: FontWeight.w700),
            ),
          const Divider(height: 24),
          for (final i in s.items) InfoRow(i.text(context.tr), money(i.lineTotal)),
          const Divider(height: 24),
          if (s.discount > 0) ...[
            InfoRow(context.tr('counter.itemsTotal'), money(s.itemsTotal)),
            InfoRow(context.tr('counter.discount'), '- ${money(s.discount)}'),
          ],
          InfoRow('${context.tr('total')} (${context.tr('counter.${s.payMode}')})', money(s.grandTotal), bold: true),
        ],
      ),
    ),
  );
}
