import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../common/form_fields.dart';
import '../common/shop_cash.dart';

const dispatchStatuses = ['DRAFT', 'DISPATCHED', 'PARTIALLY_RECEIVED', 'RECEIVED', 'CLOSED', 'CANCELLED'];

/// Stock sent from the farm to shops (FR-016..FR-020).
class DispatchesScreen extends StatefulWidget {
  const DispatchesScreen({super.key, this.status});
  final String? status;

  @override
  State<DispatchesScreen> createState() => _DispatchesScreenState();
}

class _DispatchesScreenState extends State<DispatchesScreen> {
  final _view = GlobalKey<AsyncViewState<List<Dispatch>>>();
  late String? _status = widget.status;

  Future<void> _push(Widget w) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => w));
    _view.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('disp.title'))),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: () => _push(const DispatchFormScreen()),
      icon: const Icon(Icons.local_shipping),
      label: Text(context.tr('disp.new')),
    ),
    body: Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              for (final s in [null, ...dispatchStatuses])
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(s == null ? context.tr('all') : context.tr('dstatus.$s')),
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
          child: AsyncView<List<Dispatch>>(
            key: _view,
            load: () => context.api.getCached(
              '/admin/dispatches',
              (j) => asList(j, Dispatch.fromJson),
              query: {'status': _status, 'size': 50},
            ),
            isEmpty: (l) => l.isEmpty,
            builder: (context, list) => ListView(
              padding: const EdgeInsets.only(bottom: 88),
              children: [
                for (final d in list) DispatchTile(d, onTap: () => _push(DispatchDetailScreen(dispatchId: d.id))),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

/// "300 eggs, 5 kg": the same units added together.
String dispatchTotal(BuildContext context, Dispatch d) {
  final sums = <String, int>{};
  for (final i in d.items) {
    sums[i.baseUnit] = (sums[i.baseUnit] ?? 0) + i.dispatchedQty;
  }
  return [for (final e in sums.entries) qtyText(context, e.value, e.key)].join(', ');
}

/// Row for a dispatch; shared with the retailer screens.
class DispatchTile extends StatelessWidget {
  const DispatchTile(this.d, {super.key, this.onTap});
  final Dispatch d;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      title: Text('${d.dispatchNo} · ${d.shopName}'),
      subtitle: Text('${dispatchTotal(context, d)} · ${dateTimeText(d.dispatchedAt ?? d.createdAt)}'),
      trailing: StatusChip(d.status, prefix: 'dstatus'),
      onTap: onTap,
    ),
  );
}

class DispatchDetailScreen extends StatefulWidget {
  const DispatchDetailScreen({super.key, required this.dispatchId});
  final int dispatchId;

  @override
  State<DispatchDetailScreen> createState() => _DispatchDetailScreenState();
}

class _DispatchDetailScreenState extends State<DispatchDetailScreen> {
  final _view = GlobalKey<AsyncViewState<Dispatch>>();

  Future<void> _post(String path, String confirmKey, {Object? body}) async {
    if (!await confirm(context, context.tr(confirmKey)) || !mounted) return;
    final ok = await guard(context, () => context.api.post(path, body: body));
    if (ok != null) _view.currentState?.reload();
  }

  Future<void> _resolve(Dispatch d) async {
    final choice = <int, String>{for (final i in d.items.where((i) => i.hasDiscrepancy)) i.id: 'TRANSIT_LOSS'};
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(context.tr('disp.resolve')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final i in d.items.where((i) => i.hasDiscrepancy)) ...[
                  Text(
                    '${i.productName} · ${i.batchCode}: ${context.tr('disp.missing', {'n': qtyText(context, (i.damagedQty ?? 0) + (i.shortQty ?? 0), i.baseUnit)})}',
                  ),
                  RadioGroup<String>(
                    groupValue: choice[i.id],
                    onChanged: (v) => set(() => choice[i.id] = v!),
                    child: Column(
                      children: [
                        RadioListTile(value: 'TRANSIT_LOSS', title: Text(context.tr('disp.loss'))),
                        RadioListTile(value: 'RETURNED_TO_FARM', title: Text(context.tr('disp.returned'))),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: Text(context.tr('cancel'))),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(context.tr('save'))),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final body = [
      for (final e in choice.entries) {'itemId': e.key, 'resolution': e.value},
    ];
    final r = await guard(context, () => context.api.post('/admin/dispatches/${d.id}/resolve', body: body));
    if (r != null) _view.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('disp.detail'))),
    body: AsyncView<Dispatch>(
      key: _view,
      load: () => context.api.getCached(
        '/admin/dispatches/${widget.dispatchId}',
        (j) => Dispatch.fromJson(j as Map<String, dynamic>),
      ),
      builder: (context, d) => ListView(
        padding: const EdgeInsets.all(12),
        children: [
          DispatchSummary(d),
          if (d.cash != null && context.sessions.current!.isOwner) ...[
            SectionTitle(context.tr('cash.comingBack')),
            if (d.cash!['status'] == 'SENT')
              HandoverCard(d.cash!, onDecided: () => _view.currentState?.reload())
            else
              Card(child: ListTile(title: Text(dispatchCashText(context, d.cash!)))),
          ],
          const SizedBox(height: 8),
          if (d.status == 'DRAFT')
            FilledButton.icon(
              icon: const Icon(Icons.local_shipping),
              label: Text(context.tr('disp.send')),
              onPressed: () => _post('/admin/dispatches/${d.id}/dispatch', 'disp.sendConfirm'),
            ),
          if (d.status == 'PARTIALLY_RECEIVED' && context.sessions.current!.isOwner)
            FilledButton.icon(
              icon: const Icon(Icons.rule),
              label: Text(context.tr('disp.resolve')),
              onPressed: () => _resolve(d),
            ),
          if (d.status == 'DRAFT' || d.status == 'DISPATCHED')
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton.icon(
                icon: const Icon(Icons.close),
                label: Text(context.tr('disp.cancel')),
                onPressed: () => _post('/admin/dispatches/${d.id}/cancel', 'disp.cancelConfirm'),
              ),
            ),
        ],
      ),
    ),
  );
}

/// What became of the cash that went back with the vehicle.
String dispatchCashText(BuildContext context, Map<String, dynamic> h) {
  final sent = money(asDouble(h['amount']));
  return switch (h['status']) {
    'RECEIVED' => context.tr('cash.vehicleGot', {'x': money(asDouble(h['receivedAmount'])), 'sent': sent}),
    'NOT_RECEIVED' => context.tr('cash.vehicleNone', {'sent': sent}),
    _ => context.tr('cash.vehicleSent', {'sent': sent}),
  };
}

/// Header and item lines of a dispatch; shared with retailer screens.
class DispatchSummary extends StatelessWidget {
  const DispatchSummary(this.d, {super.key});
  final Dispatch d;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(d.dispatchNo, style: Theme.of(context).textTheme.titleMedium)),
              StatusChip(d.status, prefix: 'dstatus'),
            ],
          ),
          InfoRow(context.tr('disp.shop'), d.shopName),
          InfoRow(context.tr('disp.sentAt'), dateTimeText(d.dispatchedAt)),
          if (d.receivedAt != null) InfoRow(context.tr('disp.receivedAt'), dateTimeText(d.receivedAt)),
          if (d.vehicleOrNote != null) InfoRow(context.tr('disp.vehicle'), d.vehicleOrNote!),
          if (d.remarks != null) InfoRow(context.tr('remarks'), d.remarks!),
          const Divider(),
          for (final i in d.items)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text('${i.productName} · ${i.batchCode}'),
              subtitle: Text(
                [
                  '${context.tr('batch.bestBefore')}: ${dateText(i.bestBeforeDate)}',
                  if (i.receivedQty != null)
                    '${context.tr('disp.received')}: ${qtyText(context, i.receivedQty!, i.baseUnit)}',
                  if ((i.damagedQty ?? 0) > 0)
                    '${context.tr('disp.damaged')}: ${qtyText(context, i.damagedQty!, i.baseUnit)}',
                  if ((i.shortQty ?? 0) > 0)
                    '${context.tr('disp.short')}: ${qtyText(context, i.shortQty!, i.baseUnit)}',
                  if (i.discrepancyResolution != null) context.tr('disp.res.${i.discrepancyResolution}'),
                ].join(' · '),
              ),
              trailing: Text(
                qtyText(context, i.dispatchedQty, i.baseUnit),
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          const Divider(),
          InfoRow(context.tr('total'), dispatchTotal(context, d), bold: true),
        ],
      ),
    ),
  );
}

/// Create a dispatch: pick a shop and the eggs per variety. The farm picks
/// batches first-expiry-first unless a batch is chosen.
class DispatchFormScreen extends StatefulWidget {
  const DispatchFormScreen({super.key, this.request});

  /// Fills in the shop and the accepted eggs of this request.
  final BatchRequest? request;

  @override
  State<DispatchFormScreen> createState() => _DispatchFormScreenState();
}

class _Line {
  Product? product;
  Batch? batch;
  final qty = TextEditingController();
  String get base => product?.baseUnit ?? 'EGG';
}

class _DispatchFormScreenState extends State<DispatchFormScreen> {
  final _form = GlobalKey<FormState>();
  final _vehicle = TextEditingController();
  final _remarks = TextEditingController();
  final List<_Line> _lines = [_Line()];
  List<Retailer> _shops = [];
  List<Product> _products = [];
  List<Batch> _batches = [];
  Retailer? _shop;
  bool _draft = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final api = context.api;
    Future.wait([
          api.get('/admin/retailers'),
          api.get('/admin/products'),
          api.get('/admin/batches', query: {'status': 'ACTIVE'}),
        ])
        .then((r) {
          if (!mounted) return;
          setState(() {
            _shops = asList(r[0], Retailer.fromJson).where((s) => s.active).toList();
            _products = asList(r[1], Product.fromJson).where((p) => p.active).toList();
            _batches = asList(r[2], Batch.fromJson).where((b) => b.farmAvailable > 0).toList();
            _fillFromRequest();
          });
        })
        .catchError((Object e) {
          if (mounted) showError(context, e);
        });
  }

  void _fillFromRequest() {
    final q = widget.request;
    if (q == null) return;
    _shop = _shops.where((s) => s.id == q.retailerId).firstOrNull;
    final wanted = [
      for (final i in q.items)
        if ((i.acceptedUnits ?? 0) > 0)
          _Line()
            ..product = _products.where((p) => p.id == i.productId).firstOrNull
            ..qty.text = qtyInput(i.acceptedUnits! * i.unitSize, baseUnitOf(i.saleUnit)),
    ];
    if (wanted.isEmpty) return;
    _lines
      ..clear()
      ..addAll(wanted);
  }

  int _available(Product p) => _batches.where((b) => b.productId == p.id).fold(0, (s, b) => s + b.farmAvailable);

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    final body = {
      'retailerId': _shop!.id,
      'lines': [
        for (final l in _lines)
          {
            'productId': l.batch == null ? l.product!.id : null,
            'batchId': l.batch?.id,
            'qty': parseQty(l.qty.text, l.base),
          },
      ],
      'vehicleOrNote': trimOrNull(_vehicle),
      'remarks': trimOrNull(_remarks),
      'draft': _draft,
      'requestId': widget.request?.id,
    };
    final ok = await guard(context, () => context.api.post('/admin/dispatches', body: body));
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok != null) {
      showSnack(context, context.tr(_draft ? 'disp.savedDraft' : 'disp.sent'));
      Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('disp.new'))),
    body: Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (widget.request != null)
            Card(
              child: ListTile(
                leading: const Icon(Icons.move_to_inbox_outlined),
                title: Text(context.tr('req.no', {'no': widget.request!.requestNo})),
                subtitle: Text(context.tr('req.neededOn', {'date': dateText(widget.request!.neededBy)})),
              ),
            ),
          DropdownButtonFormField<Retailer>(
            key: ValueKey(_shop?.id),
            initialValue: _shop,
            decoration: InputDecoration(labelText: context.tr('disp.shop')),
            validator: (v) => v == null ? context.tr('required') : null,
            items: [for (final s in _shops) DropdownMenuItem(value: s, child: Text('${s.shopName} (${s.code})'))],
            onChanged: widget.request == null ? (v) => setState(() => _shop = v) : null,
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < _lines.length; i++) _lineCard(i),
          TextButton.icon(
            onPressed: _lines.length >= 50 ? null : () => setState(() => _lines.add(_Line())),
            icon: const Icon(Icons.add),
            label: Text(context.tr('disp.addLine')),
          ),
          Field(_vehicle, 'disp.vehicle', maxLength: 200),
          Field(_remarks, 'remarks', maxLength: 300),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _draft,
            title: Text(context.tr('disp.draft')),
            subtitle: Text(context.tr('disp.draftHint')),
            onChanged: (v) => setState(() => _draft = v),
          ),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(context.tr(_draft ? 'disp.saveDraft' : 'disp.send')),
          ),
        ],
      ),
    ),
  );

  Widget _lineCard(int i) {
    final l = _lines[i];
    final batches = _batches.where((b) => b.productId == l.product?.id).toList()
      ..sort((a, b) => (a.bestBeforeDate ?? DateTime(2100)).compareTo(b.bestBeforeDate ?? DateTime(2100)));
    final max = l.batch?.farmAvailable ?? (l.product == null ? 0 : _available(l.product!));
    return Card(
      key: ObjectKey(l),
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<Product>(
                    initialValue: l.product,
                    decoration: InputDecoration(labelText: context.tr('batch.product')),
                    validator: (v) => v == null ? context.tr('required') : null,
                    items: [
                      for (final p in _products)
                        DropdownMenuItem(
                          value: p,
                          child: Text(
                            '${p.localName(context.isHindi)} (${qtyText(context, _available(p), p.baseUnit)})',
                          ),
                        ),
                    ],
                    onChanged: (v) => setState(() {
                      l.product = v;
                      l.batch = null;
                    }),
                  ),
                ),
                if (_lines.length > 1)
                  IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => setState(() => _lines.removeAt(i)),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<Batch?>(
              initialValue: l.batch,
              decoration: InputDecoration(labelText: context.tr('disp.batch')),
              items: [
                DropdownMenuItem<Batch?>(value: null, child: Text(context.tr('disp.fefo'))),
                for (final b in batches)
                  DropdownMenuItem<Batch?>(
                    value: b,
                    child: Text(
                      '${b.batchCode} · ${dateText(b.bestBeforeDate)} (${qtyText(context, b.farmAvailable, b.baseUnit)})',
                    ),
                  ),
              ],
              onChanged: (v) => setState(() => l.batch = v),
            ),
            const SizedBox(height: 8),
            QtyField(
              l.qty,
              l.base,
              helper: context.tr('disp.max', {'n': qtyText(context, max, l.base)}),
              validator: (v) {
                final q = parseQty(v ?? '', l.base) ?? 0;
                if (q <= 0) return context.tr('required');
                if (q > max) return context.tr('disp.tooMany', {'n': qtyText(context, max, l.base)});
                return null;
              },
            ),
          ],
        ),
      ),
    );
  }
}
