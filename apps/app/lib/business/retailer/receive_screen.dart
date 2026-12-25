import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../common/form_fields.dart';
import '../common/business_notifications.dart';
import '../common/shop_cash.dart';
import '../owner/dispatch_screen.dart';

/// Stock sent by the farm to this shop; confirm what arrived (FR-014, FR-019).
class ReceiveScreen extends StatefulWidget {
  const ReceiveScreen({super.key});

  @override
  State<ReceiveScreen> createState() => _ReceiveScreenState();
}

class _ReceiveScreenState extends State<ReceiveScreen> {
  final _view = GlobalKey<AsyncViewState<List<Dispatch>>>();
  bool _pendingOnly = true;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(context.tr('rt.receive')),
      actions: [
        NotificationBell(
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const BusinessNotifications())),
        ),
      ],
    ),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: SegmentedButton<bool>(
            segments: [
              ButtonSegment(value: true, label: Text(context.tr('rt.toReceive'))),
              ButtonSegment(value: false, label: Text(context.tr('all'))),
            ],
            selected: {_pendingOnly},
            onSelectionChanged: (v) {
              setState(() => _pendingOnly = v.first);
              _view.currentState?.reload();
            },
          ),
        ),
        Expanded(
          child: AsyncView<List<Dispatch>>(
            key: _view,
            load: () => context.api.getCached(
              '/retailer/dispatches',
              (j) => asList(j, Dispatch.fromJson),
              query: {'status': _pendingOnly ? 'DISPATCHED' : null, 'size': 50},
            ),
            isEmpty: (l) => l.isEmpty,
            emptyText: context.tr(_pendingOnly ? 'rt.nothingToReceive' : 'empty'),
            builder: (context, list) => ListView(
              children: [
                for (final d in list)
                  DispatchTile(
                    d,
                    onTap: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => ReceiveDetailScreen(dispatchId: d.id)),
                      );
                      _view.currentState?.reload();
                    },
                  ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

/// Count what arrived. received + damaged + short must equal what was sent for every line.
class ReceiveDetailScreen extends StatefulWidget {
  const ReceiveDetailScreen({super.key, required this.dispatchId});
  final int dispatchId;

  @override
  State<ReceiveDetailScreen> createState() => _ReceiveDetailScreenState();
}

class _Count {
  _Count(this.item) : received = TextEditingController(text: qtyInput(item.dispatchedQty, item.baseUnit));
  final DispatchItem item;
  final TextEditingController received;
  final damaged = TextEditingController(text: '0');

  int get r => parseQty(received.text, item.baseUnit) ?? -1;
  int get d => parseQty(damaged.text, item.baseUnit) ?? -1;
  int get short => item.dispatchedQty - r - d;
  bool get valid => r >= 0 && d >= 0 && short >= 0;
}

class _ReceiveDetailScreenState extends State<ReceiveDetailScreen> {
  Dispatch? _d;
  List<_Count> _counts = [];
  final _remarks = TextEditingController();
  bool _saving = false;
  Object? _error;

  /// The owner's money that the shop can give now; it may go back with the vehicle.
  double _cashLeft = 0;
  bool _sendCash = false;
  final _cash = TextEditingController();

  double? get _cashAmount {
    final v = parseMoney(_cash.text);
    return v == null || v > _cashLeft + 0.001 ? null : v;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final j = await context.api.get('/retailer/dispatches/${widget.dispatchId}');
      final d = Dispatch.fromJson(j as Map<String, dynamic>);
      if (!mounted) return;
      if (d.status == 'DISPATCHED') _loadCash();
      setState(() {
        _d = d;
        _counts = d.items.map(_Count.new).toList();
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  /// Without an answer the stock can still be received, only without the cash.
  Future<void> _loadCash() async {
    try {
      final m = await context.api.get('/retailer/cash') as Map;
      if (mounted) setState(() => _cashLeft = asDouble(m['balance']) - asDouble(m['onTheWay']));
    } catch (_) {}
  }

  Future<void> _submit() async {
    final issues = [
      for (final c in _counts)
        if (c.d + c.short > 0) '${c.item.productName} ${qtyText(context, c.d + c.short, c.item.baseUnit)}',
    ];
    final text = [
      issues.isEmpty ? context.tr('rt.confirmAll') : context.tr('rt.confirmIssues', {'n': issues.join(', ')}),
      if (_sendCash) context.tr('cash.withVehicleConfirm', {'x': money(_cashAmount!)}),
    ].join('\n');
    if (!await confirm(context, text) || !mounted) return;
    setState(() => _saving = true);
    final ok = await guard(
      context,
      () => context.api.post(
        '/retailer/dispatches/${widget.dispatchId}/receive',
        body: {
          'items': [
            for (final c in _counts) {'itemId': c.item.id, 'receivedQty': c.r, 'damagedQty': c.d, 'shortQty': c.short},
          ],
          'cash': _sendCash ? _cashAmount : null,
          'remarks': _remarks.text.trim().isEmpty ? null : _remarks.text.trim(),
        },
      ),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok != null) {
      showSnack(context, context.tr('rt.received'));
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    return Scaffold(
      appBar: AppBar(title: Text(d?.dispatchNo ?? context.tr('disp.detail'))),
      body: d == null
          ? (_error == null
                ? const Center(child: CircularProgressIndicator())
                : ErrorView(error: _error!, onRetry: _load))
          : d.status != 'DISPATCHED'
          ? ListView(
              padding: const EdgeInsets.all(12),
              children: [
                DispatchSummary(d),
                if (d.cash != null) Card(child: ListTile(title: Text(dispatchCashText(context, d.cash!)))),
              ],
            )
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                Text(context.tr('rt.countHint')),
                const SizedBox(height: 8),
                for (final c in _counts) _countCard(c),
                TextField(
                  controller: _remarks,
                  maxLength: 300,
                  decoration: InputDecoration(labelText: context.tr('remarks')),
                ),
                if (_cashLeft > 0) _cashCard(),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: _saving || (_sendCash && _cashAmount == null) || !_counts.every((c) => c.valid)
                      ? null
                      : _submit,
                  child: Text(
                    _sendCash && _cashAmount != null
                        ? context.tr('cash.receiveAndSend', {'x': money(_cashAmount!)})
                        : context.tr('rt.confirmReceipt'),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _cashCard() => Card(
    child: Column(
      children: [
        SwitchListTile(
          secondary: Icon(Icons.payments_outlined, color: SoftColors.goldDark),
          title: Text(context.tr('cash.withVehicle')),
          subtitle: Text('${context.tr('cash.withYou')}: ${money(_cashLeft)}'),
          value: _sendCash,
          onChanged: (v) => setState(() => _sendCash = v),
        ),
        if (_sendCash)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                MoneyField(_cash, 'cash.howMuch', onChanged: () => setState(() {})),
                Text(
                  _cashAmount == null
                      ? context.tr('cash.max', {'x': money(_cashLeft)})
                      : context.tr('cash.leftAfter', {'x': money(_cashLeft - _cashAmount!)}),
                  style: TextStyle(color: SoftColors.muted),
                ),
              ],
            ),
          ),
      ],
    ),
  );

  Widget _countCard(_Count c) => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${c.item.productName} · ${c.item.batchCode}', style: Theme.of(context).textTheme.titleMedium),
          Text(
            '${context.tr('rt.sent')}: ${qtyText(context, c.item.dispatchedQty, c.item.baseUnit)} · ${context.tr('batch.bestBefore')}: ${dateText(c.item.bestBeforeDate)}',
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: QtyField(
                  c.received,
                  c.item.baseUnit,
                  label: context.tr('rt.goodEggs'),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: QtyField(
                  c.damaged,
                  c.item.baseUnit,
                  label: context.tr('disp.damaged'),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            c.valid
                ? '${context.tr('disp.short')}: ${qtyText(context, c.short, c.item.baseUnit)}'
                : context.tr('rt.countInvalid', {'n': qtyText(context, c.item.dispatchedQty, c.item.baseUnit)}),
            style: TextStyle(color: !c.valid || c.short > 0 ? Theme.of(context).colorScheme.error : null),
          ),
        ],
      ),
    ),
  );
}
