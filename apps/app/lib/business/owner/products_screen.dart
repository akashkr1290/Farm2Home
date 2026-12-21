import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../common/form_fields.dart';

/// Egg varieties and prices (FR-005..FR-007). Only the owner can change them.
class ProductsScreen extends StatefulWidget {
  const ProductsScreen({super.key});

  @override
  State<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends State<ProductsScreen> {
  final _view = GlobalKey<AsyncViewState<List<Product>>>();

  Future<void> _open([Product? p]) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => ProductFormScreen(product: p)),
    );
    if (changed == true) _view.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) {
    final owner = context.sessions.current!.isOwner;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('prod.title'))),
      floatingActionButton: owner
          ? FloatingActionButton.extended(
              onPressed: _open,
              icon: const Icon(Icons.add),
              label: Text(context.tr('prod.add')),
            )
          : null,
      body: AsyncView<List<Product>>(
        key: _view,
        load: () => context.api.getCached('/admin/products', (j) => asList(j, Product.fromJson)),
        isEmpty: (l) => l.isEmpty,
        builder: (context, list) => ListView(
          padding: const EdgeInsets.only(bottom: 88),
          children: [
            for (final p in list)
              Card(
                child: ListTile(
                  title: Text(p.localName(context.isHindi)),
                  subtitle: Text('${context.tr('unit.${p.saleUnit}')} · ${money(p.currentPrice)}'),
                  trailing: StatusChip(p.status, prefix: 'pstatus'),
                  onTap: owner ? () => _open(p) : null,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class ProductFormScreen extends StatefulWidget {
  const ProductFormScreen({super.key, this.product});
  final Product? product;

  @override
  State<ProductFormScreen> createState() => _ProductFormScreenState();
}

class _ProductFormScreenState extends State<ProductFormScreen> {
  final _form = GlobalKey<FormState>();
  late final p = widget.product;
  late final _name = TextEditingController(text: p?.name);
  late final _nameHi = TextEditingController(text: p?.nameHi);
  late final _desc = TextEditingController(text: p?.description);
  late final _price = TextEditingController(text: p?.currentPrice.toStringAsFixed(2));
  late final _low = TextEditingController(text: '${p?.lowStockThreshold ?? 60}');
  late final _expiry = TextEditingController(text: '${p?.nearExpiryDays ?? 3}');
  late String _unit = p?.saleUnit ?? 'TRAY_30';
  late bool _active = p?.active ?? true;
  bool _saving = false;

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    final body = {
      'name': _name.text.trim(),
      'nameHi': trimOrNull(_nameHi),
      'description': trimOrNull(_desc),
      'saleUnit': _unit,
      'price': double.parse(_price.text.trim()),
      'imageUrl': p?.imageUrl,
      'lowStockThreshold': int.parse(_low.text.trim()),
      'nearExpiryDays': int.parse(_expiry.text.trim()),
      'status': _active ? 'ACTIVE' : 'INACTIVE',
    };
    final ok = await guard(
      context,
      () => p == null
          ? context.api.post('/admin/products', body: body)
          : context.api.put('/admin/products/${p!.id}', body: body),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok != null) Navigator.pop(context, true);
  }

  String? _priceCheck(String v) {
    final d = double.tryParse(v);
    return d == null || d <= 0 || d > 99999.99 || !RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(v)
        ? context.tr('prod.priceInvalid')
        : null;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr(p == null ? 'prod.add' : 'prod.edit'))),
    body: Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Field(
            _name,
            'prod.name',
            required: true,
            maxLength: 60,
            validator: (v) => v.length < 2 ? context.tr('required') : null,
          ),
          Field(_nameHi, 'prod.nameHi', maxLength: 60),
          DropdownButtonFormField<String>(
            initialValue: _unit,
            decoration: InputDecoration(labelText: context.tr('prod.unit')),
            items: [for (final u in saleUnits.keys) DropdownMenuItem(value: u, child: Text(context.tr('unit.$u')))],
            onChanged: (v) => setState(() => _unit = v!),
          ),
          const SizedBox(height: 12),
          Field(_price, 'prod.price', required: true, decimal: true, validator: _priceCheck),
          if (p != null) Text(context.tr('prod.priceNote'), style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 8),
          Field(_low, 'prod.lowStock', required: true, number: true),
          Field(
            _expiry,
            'prod.nearExpiry',
            required: true,
            number: true,
            validator: (v) => int.parse(v) > 60 ? context.tr('prod.nearExpiryMax') : null,
          ),
          Field(_desc, 'prod.desc', maxLength: 500, maxLines: 3),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _active,
            title: Text(context.tr('prod.active')),
            subtitle: Text(context.tr('prod.activeHint')),
            onChanged: (v) => setState(() => _active = v),
          ),
          if (p != null) _PriceHistory(p!.id),
          const SizedBox(height: 12),
          FilledButton(onPressed: _saving ? null : _save, child: Text(context.tr('save'))),
        ],
      ),
    ),
  );
}

class _PriceHistory extends StatelessWidget {
  const _PriceHistory(this.productId);
  final int productId;

  @override
  Widget build(BuildContext context) => ExpansionTile(
    tilePadding: EdgeInsets.zero,
    title: Text(context.tr('prod.history')),
    children: [
      FutureBuilder<dynamic>(
        future: context.api.get('/admin/products/$productId/prices'),
        builder: (context, snap) {
          if (!snap.hasData) return const Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator());
          final rows = (snap.data as List).cast<Map<String, dynamic>>();
          return Column(
            children: [
              for (final r in rows) InfoRow(dateTimeText(asUtcTime(r['effectiveFrom'])), money(asDouble(r['price']))),
            ],
          );
        },
      ),
    ],
  );
}
