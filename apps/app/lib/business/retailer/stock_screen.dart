import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../owner/stock_screen.dart';
import 'batch_requests_screen.dart';

/// This shop's eggs by batch: in hand, reserved for orders, sellable (FR-012, FR-015).
class RetailerStockScreen extends StatefulWidget {
  const RetailerStockScreen({super.key});

  @override
  State<RetailerStockScreen> createState() => _RetailerStockScreenState();
}

class _RetailerStockScreenState extends State<RetailerStockScreen> {
  final _view = GlobalKey<AsyncViewState<List<ShopBatch>>>();

  Future<void> _wastage(ShopBatch b) async {
    final qty = TextEditingController();
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) {
          final q = int.tryParse(qty.text) ?? 0;
          final valid = q > 0 && q <= b.available && reason.text.trim().isNotEmpty;
          return AlertDialog(
            title: Text(context.tr('rt.wastage')),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('${b.productName} · ${b.batchCode}'),
                TextField(
                  controller: qty,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: context.tr('stock.eggsQty'),
                    helperText: context.tr('disp.max', {'n': b.available}),
                  ),
                  onChanged: (_) => set(() {}),
                ),
                TextField(
                  controller: reason,
                  maxLength: 200,
                  decoration: InputDecoration(labelText: context.tr('reason'), hintText: context.tr('rt.wastageHint')),
                  onChanged: (_) => set(() {}),
                ),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c), child: Text(context.tr('cancel'))),
              FilledButton(onPressed: valid ? () => Navigator.pop(c, true) : null, child: Text(context.tr('save'))),
            ],
          );
        },
      ),
    );
    if (ok != true || !mounted) return;
    final done = await attempt(
      context,
      () => context.api.post(
        '/retailer/inventory/wastage',
        body: {'batchId': b.batchId, 'qty': int.parse(qty.text), 'reason': reason.text.trim()},
      ),
    );
    if (done && mounted) {
      showSnack(context, context.tr('saved'));
      _view.currentState?.reload();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('rt.stock'))),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ShopBatchRequestsScreen())),
      icon: const Icon(Icons.move_to_inbox_outlined),
      label: Text(context.tr('req.ask')),
    ),
    body: AsyncView<List<ShopBatch>>(
      key: _view,
      load: () => context.api.getCached('/retailer/inventory', (j) => asList(j, ShopBatch.fromJson)),
      isEmpty: (l) => l.isEmpty,
      emptyText: context.tr('rt.noStock'),
      builder: (context, list) {
        final byProduct = <String, int>{};
        for (final b in list) {
          byProduct[b.productName] = (byProduct[b.productName] ?? 0) + b.available;
        }
        return ListView(
          padding: const EdgeInsets.only(bottom: 88),
          children: [
            Card(
              color: Theme.of(context).colorScheme.primaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    for (final e in byProduct.entries) InfoRow(e.key, context.tr('eggs', {'n': e.value}), bold: true),
                  ],
                ),
              ),
            ),
            SectionTitle(context.tr('rt.byBatch')),
            for (final b in list) ShopBatchCard(b, onTap: b.available > 0 ? () => _wastage(b) : null),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(context.tr('rt.wastageTap'), style: Theme.of(context).textTheme.bodySmall),
            ),
          ],
        );
      },
    ),
  );
}
