import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../common/form_fields.dart';
import 'shops_stock.dart';

/// Farm stock, batches and shop stock (FR-008..FR-013).
class StockScreen extends StatelessWidget {
  const StockScreen({super.key, this.tab = 0});

  /// 0 farm, 1 batches, 2 shops.
  final int tab;

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 3,
    initialIndex: tab,
    child: Scaffold(
      appBar: AppBar(
        title: Text(context.tr('owner.tab.stock')),
        actions: [
          IconButton(
            tooltip: context.tr('stock.ledger'),
            icon: const Icon(Icons.history),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LedgerScreen())),
          ),
        ],
        bottom: TabBar(
          tabs: [
            Tab(text: context.tr('stock.farm')),
            Tab(text: context.tr('stock.batches')),
            Tab(text: context.tr('stock.shops')),
          ],
        ),
      ),
      body: const TabBarView(children: [_FarmTab(), BatchesTab(), ShopsStock()]),
    ),
  );
}

class _FarmTab extends StatelessWidget {
  const _FarmTab();

  @override
  Widget build(BuildContext context) => AsyncView<List<Map<String, dynamic>>>(
    load: () => context.api.getCached('/admin/inventory/farm', (j) => (j as List).cast<Map<String, dynamic>>()),
    isEmpty: (l) => l.isEmpty,
    builder: (context, rows) => ListView(
      children: [
        for (final r in rows)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${r['productName']}', style: Theme.of(context).textTheme.titleMedium),
                  InfoRow(
                    context.tr('stock.available'),
                    qtyText(context, asInt(r['available']), '${r['baseUnit'] ?? 'EGG'}'),
                    bold: true,
                  ),
                  InfoRow(
                    context.tr('stock.onHand'),
                    qtyText(context, asInt(r['onHand']), '${r['baseUnit'] ?? 'EGG'}'),
                  ),
                  InfoRow(
                    context.tr('dash.blocked'),
                    qtyText(context, asInt(r['blocked']), '${r['baseUnit'] ?? 'EGG'}'),
                  ),
                  InfoRow(
                    context.tr('dash.inTransit'),
                    qtyText(context, asInt(r['inTransit']), '${r['baseUnit'] ?? 'EGG'}'),
                  ),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}

/// Batches with collection and best-before dates; tap for actions.
class BatchesTab extends StatefulWidget {
  const BatchesTab({super.key});

  @override
  State<BatchesTab> createState() => _BatchesTabState();
}

class _BatchesTabState extends State<BatchesTab> {
  final _view = GlobalKey<AsyncViewState<List<Batch>>>();
  String? _status = 'ACTIVE';

  Future<void> _push(Widget screen) async {
    final changed = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => screen));
    if (changed == true) _view.currentState?.reload();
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
              for (final s in const [null, 'ACTIVE', 'BLOCKED', 'EXPIRED', 'CLOSED'])
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(s == null ? context.tr('all') : context.tr('bstatus.$s')),
                    selected: _status == s,
                    onSelected: (_) {
                      setState(() => _status = s);
                      _view.currentState?.reload();
                    },
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: AsyncView<List<Batch>>(
            key: _view,
            load: () =>
                context.api.getCached('/admin/batches', (j) => asList(j, Batch.fromJson), query: {'status': _status}),
            isEmpty: (l) => l.isEmpty,
            builder: (context, list) => ListView(
              padding: const EdgeInsets.only(bottom: 88),
              children: [
                for (final b in list)
                  Card(
                    child: ListTile(
                      title: Text('${b.productName} · ${b.batchCode}'),
                      subtitle: Text(
                        '${context.tr('batch.collected')}: ${dateText(b.collectionDate)}\n'
                        '${context.tr('batch.bestBefore')}: ${dateText(b.bestBeforeDate)}'
                        '${b.bestBeforeDate == null ? '' : ' (${context.tr('batch.daysLeft', {'n': daysLeft(b.bestBeforeDate!)})})'}\n'
                        '${context.tr('stock.available')}: ${qtyText(context, b.farmAvailable, b.baseUnit)} · ${context.tr('dash.inTransit')}: ${qtyText(context, b.farmInTransit, b.baseUnit)}',
                      ),
                      isThreeLine: true,
                      trailing: StatusChip(b.status, prefix: 'bstatus'),
                      onTap: () => _push(BatchDetailScreen(batch: b)),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

/// Record eggs collected at the farm as a new batch (FR-008).
class BatchFormScreen extends StatefulWidget {
  const BatchFormScreen({super.key});

  @override
  State<BatchFormScreen> createState() => _BatchFormScreenState();
}

class _BatchFormScreenState extends State<BatchFormScreen> {
  final _form = GlobalKey<FormState>();
  final _qty = TextEditingController();
  final _remarks = TextEditingController();
  List<Product> _products = [];
  Product? _product;
  String get _base => _product?.baseUnit ?? 'EGG';
  DateTime _collected = DateTime.now();
  DateTime? _packed;
  DateTime? _bestBefore;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    context.api
        .get('/admin/products')
        .then((j) {
          if (mounted) setState(() => _products = asList(j, Product.fromJson).where((p) => p.active).toList());
        })
        .catchError((Object e) {
          if (mounted) showError(context, e);
        });
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate() || _product == null) return;
    if (_bestBefore == null || !_bestBefore!.isAfter(_collected)) {
      showSnack(context, context.tr('batch.bestBeforeInvalid'));
      return;
    }
    setState(() => _saving = true);
    final ok = await guard(
      context,
      () => context.api.post(
        '/admin/batches',
        body: {
          'productId': _product!.id,
          'quantity': parseQty(_qty.text, _base),
          'collectionDate': isoDate(_collected),
          'packingDate': _packed == null ? null : isoDate(_packed!),
          'bestBeforeDate': isoDate(_bestBefore!),
          'remarks': trimOrNull(_remarks),
        },
      ),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok != null) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('batch.add'))),
    body: Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          DropdownButtonFormField<Product>(
            initialValue: _product,
            decoration: InputDecoration(labelText: context.tr('batch.product')),
            validator: (v) => v == null ? context.tr('required') : null,
            items: [for (final p in _products) DropdownMenuItem(value: p, child: Text(p.localName(context.isHindi)))],
            onChanged: (p) => setState(() => _product = p),
          ),
          const SizedBox(height: 12),
          QtyField(_qty, _base, validator: (v) => (parseQty(v ?? '', _base) ?? 0) <= 0 ? context.tr('required') : null),
          const SizedBox(height: 12),
          DateField(
            labelKey: 'batch.collected',
            value: _collected,
            last: DateTime.now(),
            onChanged: (d) => setState(() => _collected = d),
          ),
          DateField(labelKey: 'batch.packed', value: _packed, onChanged: (d) => setState(() => _packed = d)),
          DateField(
            labelKey: 'batch.bestBefore',
            value: _bestBefore,
            first: DateTime.now(),
            onChanged: (d) => setState(() => _bestBefore = d),
          ),
          Field(_remarks, 'remarks', maxLength: 300),
          FilledButton(onPressed: _saving ? null : _save, child: Text(context.tr('save'))),
        ],
      ),
    ),
  );
}

/// Batch details and owner actions: block, unblock, write off, count correction.
class BatchDetailScreen extends StatefulWidget {
  const BatchDetailScreen({super.key, required this.batch});
  final Batch batch;

  @override
  State<BatchDetailScreen> createState() => _BatchDetailScreenState();
}

class _BatchDetailScreenState extends State<BatchDetailScreen> {
  late Batch b = widget.batch;
  bool _changed = false;

  Future<void> _reload() async {
    final j = await guard(context, () => context.api.get('/admin/batches/${b.id}'));
    if (j != null && mounted) setState(() => b = Batch.fromJson(j as Map<String, dynamic>));
  }

  /// Asks quantity and reason, then calls [path]. Adjust allows negative numbers.
  Future<void> _action(String path, String titleKey, {bool signed = false}) async {
    final r = await showDialog<(int, String)>(
      context: context,
      builder: (_) => _QtyReasonDialog(titleKey: titleKey, signed: signed, baseUnit: b.baseUnit),
    );
    if (r == null || !mounted) return;
    final body = <String, dynamic>{'locationType': 'FARM', 'batchId': b.id, 'reason': r.$2};
    body[signed ? 'delta' : 'qty'] = r.$1;
    final ok = await attempt(context, () => context.api.post(path, body: body));
    if (!ok || !mounted) return;
    _changed = true;
    await _reload();
    if (mounted) showSnack(context, context.tr('saved'));
  }

  @override
  Widget build(BuildContext context) {
    final owner = context.sessions.current!.isOwner;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _changed);
      },
      child: Scaffold(
        appBar: AppBar(title: Text(b.batchCode)),
        body: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    InfoRow(context.tr('batch.product'), b.productName, bold: true),
                    InfoRow(context.tr('batch.status'), context.tr('bstatus.${b.status}')),
                    InfoRow(context.tr('batch.collected'), dateText(b.collectionDate)),
                    InfoRow(context.tr('batch.packed'), dateText(b.packingDate)),
                    InfoRow(context.tr('batch.bestBefore'), dateText(b.bestBeforeDate)),
                    InfoRow(context.tr('batch.initial'), qtyText(context, b.initialQty, b.baseUnit)),
                    const Divider(),
                    InfoRow(context.tr('stock.onHand'), qtyText(context, b.farmOnHand, b.baseUnit)),
                    InfoRow(context.tr('dash.blocked'), qtyText(context, b.farmBlocked, b.baseUnit)),
                    InfoRow(context.tr('stock.available'), qtyText(context, b.farmAvailable, b.baseUnit), bold: true),
                    InfoRow(context.tr('dash.inTransit'), qtyText(context, b.farmInTransit, b.baseUnit)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.block),
                  label: Text(context.tr('batch.block')),
                  onPressed: () => _action('/admin/inventory/block', 'batch.block'),
                ),
                if (owner) ...[
                  OutlinedButton.icon(
                    icon: const Icon(Icons.lock_open),
                    label: Text(context.tr('batch.unblock')),
                    onPressed: () => _action('/admin/inventory/unblock', 'batch.unblock'),
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.delete_outline),
                    label: Text(context.tr('batch.writeOff')),
                    onPressed: () => _action('/admin/inventory/write-off', 'batch.writeOff'),
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.tune),
                    label: Text(context.tr('batch.adjust')),
                    onPressed: () => _action('/admin/inventory/adjust', 'batch.adjust', signed: true),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            Text(context.tr('batch.actionsHint'), style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

class _QtyReasonDialog extends StatefulWidget {
  const _QtyReasonDialog({required this.titleKey, required this.signed, required this.baseUnit});
  final String titleKey;
  final bool signed;
  final String baseUnit;

  @override
  State<_QtyReasonDialog> createState() => _QtyReasonDialogState();
}

class _QtyReasonDialogState extends State<_QtyReasonDialog> {
  final _qty = TextEditingController();
  final _reason = TextEditingController();

  int? get _value {
    final v = parseQty(_qty.text, widget.baseUnit);
    if (v == null || v == 0 || (!widget.signed && v < 0)) return null;
    return v;
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.tr(widget.titleKey)),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        QtyField(
          _qty,
          widget.baseUnit,
          autofocus: true,
          signed: widget.signed,
          helper: widget.signed ? context.tr('batch.adjustHint') : null,
          onChanged: (_) => setState(() {}),
        ),
        TextField(
          controller: _reason,
          maxLength: 200,
          decoration: InputDecoration(labelText: context.tr('reason')),
          onChanged: (_) => setState(() {}),
        ),
      ],
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: Text(context.tr('cancel'))),
      FilledButton(
        onPressed: _value == null || _reason.text.trim().isEmpty
            ? null
            : () => Navigator.pop(context, (_value!, _reason.text.trim())),
        child: Text(context.tr('ok')),
      ),
    ],
  );
}

/// One shop's stock by batch (owner view).
class ShopBatchesScreen extends StatelessWidget {
  const ShopBatchesScreen({super.key, required this.retailerId, required this.shopName});
  final int retailerId;
  final String shopName;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(shopName)),
    body: AsyncView<List<ShopBatch>>(
      load: () => context.api.getCached('/admin/inventory/retailers/$retailerId', (j) => asList(j, ShopBatch.fromJson)),
      isEmpty: (l) => l.isEmpty,
      builder: (context, list) => ListView(children: [for (final b in list) ShopBatchCard(b)]),
    ),
  );
}

/// Card for one batch at a shop; used by owner and retailer screens.
class ShopBatchCard extends StatelessWidget {
  const ShopBatchCard(this.b, {super.key, this.onTap});
  final ShopBatch b;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final left = b.bestBeforeDate == null ? null : daysLeft(b.bestBeforeDate!);
    return Card(
      child: ListTile(
        onTap: onTap,
        title: Text('${b.productName} · ${b.batchCode}'),
        subtitle: Text(
          '${context.tr('batch.bestBefore')}: ${dateText(b.bestBeforeDate)}'
          '${left == null ? '' : ' (${context.tr('batch.daysLeft', {'n': left})})'}\n'
          '${context.tr('stock.onHand')} ${qtyText(context, b.onHand, b.baseUnit)} · ${context.tr('dash.reserved')} ${qtyText(context, b.reserved, b.baseUnit)}'
          '${b.blocked == 0 ? '' : ' · ${context.tr('dash.blocked')} ${qtyText(context, b.blocked, b.baseUnit)}'}',
          style: left != null && left <= 1 ? TextStyle(color: Theme.of(context).colorScheme.error) : null,
        ),
        isThreeLine: true,
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              b.baseUnit == 'EGG' ? '${b.available}' : qtyText(context, b.available, b.baseUnit),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            Text(context.tr('stock.available'), style: Theme.of(context).textTheme.labelSmall),
          ],
        ),
      ),
    );
  }
}

/// Every stock movement, newest first (BR-12 audit trail).
class LedgerScreen extends StatelessWidget {
  const LedgerScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('stock.ledger'))),
    body: AsyncView<List<Map<String, dynamic>>>(
      load: () => context.api.getCached(
        '/admin/stock-transactions',
        (j) => (j as List).cast<Map<String, dynamic>>(),
        query: {'size': 100},
      ),
      isEmpty: (l) => l.isEmpty,
      builder: (context, rows) => ListView.separated(
        itemCount: rows.length,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (context, i) {
          final r = rows[i];
          final t = '${r['type']}', base = '${r['baseUnit'] ?? 'EGG'}';
          final label = context.tr('txn.$t');
          return ListTile(
            dense: true,
            title: Text('${label.startsWith('txn.') ? t : label} · ${qtyText(context, asInt(r['qty']), base)}'),
            subtitle: Text(
              '${r['productName'] ?? ''} · ${r['location']}${r['retailerId'] == null ? '' : ' #${r['retailerId']}'} · '
              '${context.tr('stock.onHand')} ${qtyText(context, asInt(r['onHandAfter']), base)}${r['reason'] == null ? '' : '\n${r['reason']}'}',
            ),
            trailing: Text(dateTimeText(asUtcTime(r['createdAt'])), style: const TextStyle(fontSize: 11)),
          );
        },
      ),
    ),
  );
}
