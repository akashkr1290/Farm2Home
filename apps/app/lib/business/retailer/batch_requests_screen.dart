import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../common/batch_request_widgets.dart';
import '../common/form_fields.dart';
import 'receive_screen.dart';

/// Eggs this shop asked the farm for, newest first.
class ShopBatchRequestsScreen extends StatefulWidget {
  const ShopBatchRequestsScreen({super.key});

  @override
  State<ShopBatchRequestsScreen> createState() => _ShopBatchRequestsScreenState();
}

class _ShopBatchRequestsScreenState extends State<ShopBatchRequestsScreen> {
  final _view = GlobalKey<AsyncViewState<List<BatchRequest>>>();

  Future<void> _open(Widget w) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => w));
    _view.currentState?.reload();
  }

  Future<void> _withdraw(BatchRequest q) async {
    if (!await confirm(context, context.tr('req.withdrawConfirm')) || !mounted) return;
    await attempt(context, () => context.api.post('/retailer/batch-requests/${q.id}/withdraw'));
    _view.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('req.mine'))),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: () => _open(const BatchRequestForm()),
      icon: const Icon(Icons.add),
      label: Text(context.tr('req.ask')),
    ),
    body: AsyncView<List<BatchRequest>>(
      key: _view,
      load: () => context.api.getCached(
        '/retailer/batch-requests',
        (j) => asList(j, BatchRequest.fromJson),
        query: {'size': 50},
      ),
      isEmpty: (l) => l.isEmpty,
      emptyText: context.tr('req.none'),
      builder: (context, list) => ListView(
        padding: const EdgeInsets.only(bottom: 88),
        children: [
          for (final q in list)
            BatchRequestCard(
              q,
              actions: [
                if (q.status == 'PENDING')
                  OutlinedButton(onPressed: () => _withdraw(q), child: Text(context.tr('req.withdraw'))),
                if (q.status == 'DISPATCHED' && q.dispatchId != null)
                  FilledButton(
                    onPressed: () => _open(ReceiveDetailScreen(dispatchId: q.dispatchId!)),
                    child: Text(context.tr('rt.receive')),
                  ),
              ],
            ),
        ],
      ),
    ),
  );
}

/// How many trays or packs of each variety, by when, and a note.
class BatchRequestForm extends StatefulWidget {
  const BatchRequestForm({super.key});

  @override
  State<BatchRequestForm> createState() => _BatchRequestFormState();
}

class _BatchRequestFormState extends State<BatchRequestForm> {
  final Map<int, int> _units = {};
  final _remarks = TextEditingController();
  DateTime? _neededBy = DateTime.now().add(const Duration(days: 1));
  List<Product>? _products;
  Map<int, int> _stock = {};
  Object? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _remarks.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final api = context.api;
    setState(() => _error = null);
    try {
      final r = await Future.wait([api.get('/public/products'), api.get('/retailer/inventory')]);
      final stock = <int, int>{};
      for (final b in asList(r[1], ShopBatch.fromJson)) {
        stock[b.productId] = (stock[b.productId] ?? 0) + b.available;
      }
      if (!mounted) return;
      setState(() {
        _products = asList(r[0], Product.fromJson);
        _stock = stock;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _send() async {
    setState(() => _saving = true);
    final ok = await attempt(
      context,
      () => context.api.post(
        '/retailer/batch-requests',
        body: {
          'neededBy': isoDate(_neededBy!),
          'remarks': trimOrNull(_remarks),
          'items': [
            for (final e in _units.entries)
              if (e.value > 0) {'productId': e.key, 'units': e.value},
          ],
        },
      ),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) {
      showSnack(context, context.tr('req.sent'));
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final products = _products;
    final any = _units.values.any((v) => v > 0);
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('req.ask'))),
      body: products == null
          ? (_error == null
                ? const Center(child: CircularProgressIndicator())
                : ErrorView(error: _error!, onRetry: _load))
          : ListView(
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: [
                SectionTitle(context.tr('req.howMany')),
                for (final p in products) _productCard(p),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      DateField(
                        labelKey: 'req.neededBy',
                        value: _neededBy,
                        first: DateTime.now(),
                        onChanged: (d) => setState(() => _neededBy = d),
                      ),
                      Field(_remarks, 'remarks', maxLength: 300),
                      FilledButton(onPressed: any && !_saving ? _send : null, child: Text(context.tr('req.send'))),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  Widget _productCard(Product p) {
    final eggs = _stock[p.id] ?? 0;
    final low = eggs < p.lowStockThreshold;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(p.localName(context.isHindi), style: Theme.of(context).textTheme.titleMedium),
                  Text(context.tr('unit.${p.saleUnit}')),
                  Text(
                    context.tr('req.shopStock', {'n': qtyText(context, eggs, p.baseUnit)}),
                    style: TextStyle(fontSize: 13, color: low ? SoftColors.bad : SoftColors.muted),
                  ),
                ],
              ),
            ),
            UnitStepper(value: _units[p.id] ?? 0, onChanged: (v) => setState(() => _units[p.id] = v)),
          ],
        ),
      ),
    );
  }
}
