import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../screens/egg_boxes.dart';
import '../common/batch_request_widgets.dart';
import '../common/counter_sales.dart';
import '../common/form_fields.dart';
import 'batch_requests_screen.dart';

/// An item the shop can sell now, with its free stock.
class _Offer {
  _Offer.fromJson(Map<String, dynamic> j)
    : id = asInt(j['productId']),
      name = j['name'] as String,
      nameHi = asStr(j['nameHi']),
      imageUrl = asStr(j['imageUrl']),
      available = asInt(j['availableEggs']),
      baseUnit = asStr(j['baseUnit']) ?? 'EGG',
      sizes = asList(j['sizes'], ProductSize.fromJson);

  final int id;
  final String name;
  final String? nameHi;
  final String? imageUrl;
  final int available;
  final String baseUnit;
  final List<ProductSize> sizes;

  String localName(bool hindi) => hindi && (nameHi?.isNotEmpty ?? false) ? nameHi! : name;
}

typedef _Line = ({_Offer offer, ProductSize size, int units});

/// Sale at the counter: choose sizes and quantities, then take the money. The stock goes down by itself.
class CounterScreen extends StatefulWidget {
  const CounterScreen({super.key});

  @override
  State<CounterScreen> createState() => CounterScreenState();
}

class CounterScreenState extends State<CounterScreen> {
  final _view = GlobalKey<AsyncViewState<List<_Offer>>>();
  final Map<(int, String), int> _units = {};

  /// Fresh stock, for example when the shop opens this page again.
  void reload() => _view.currentState?.reload();

  int _used(_Offer o) => o.sizes.fold(0, (n, s) => n + (_units[(o.id, s.saleUnit)] ?? 0) * s.unitSize);

  Future<void> _next(List<_Line> lines) async {
    final sold = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => _PayScreen(lines)));
    if (sold == true) setState(_units.clear);
    reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(context.tr('counter.title')),
      actions: [
        IconButton(
          tooltip: context.tr('counter.sales'),
          icon: const Icon(Icons.receipt_long_outlined),
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CounterSalesScreen())),
        ),
      ],
    ),
    body: AsyncView<List<_Offer>>(
      key: _view,
      load: () => context.api.getCached('/retailer/counter-sales/offers', (j) => asList(j, _Offer.fromJson)),
      isEmpty: (l) => l.isEmpty,
      builder: (context, offers) {
        final lines = <_Line>[
          for (final o in offers)
            for (final s in o.sizes)
              if ((_units[(o.id, s.saleUnit)] ?? 0) > 0) (offer: o, size: s, units: _units[(o.id, s.saleUnit)]!),
        ];
        final total = lines.fold<double>(0, (n, l) => n + l.units * l.size.price);
        return Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 16),
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    child: Text(context.tr('counter.hint'), style: TextStyle(color: SoftColors.muted)),
                  ),
                  // what is in stock comes first
                  for (final o in offers.where((o) => o.available > 0)) _card(o),
                  for (final o in offers.where((o) => o.available <= 0)) _card(o),
                ],
              ),
            ),
            if (lines.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: FilledButton(
                  onPressed: () => _next(lines),
                  child: Text(context.tr('counter.next', {'amt': money(total)})),
                ),
              ),
          ],
        );
      },
    ),
  );

  Widget _card(_Offer o) {
    final used = _used(o);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: SizedBox.square(
                    dimension: 52,
                    child: ItemPicture(o.name, o.imageUrl, egg: o.baseUnit == 'EGG'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(o.localName(context.isHindi), style: Theme.of(context).textTheme.titleMedium),
                      Text(
                        o.available <= 0
                            ? context.tr('counter.noStock')
                            : context.tr('counter.inStock', {'n': qtyText(context, o.available - used, o.baseUnit)}),
                        style: TextStyle(color: o.available <= 0 ? SoftColors.bad : SoftColors.muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (o.available > 0)
              for (final s in o.sizes)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text.rich(
                          TextSpan(
                            text: '${context.tr('size.${s.saleUnit}')}\n',
                            children: [
                              TextSpan(
                                text: money(s.price),
                                style: TextStyle(color: SoftColors.goldDark, fontWeight: FontWeight.w800),
                              ),
                            ],
                          ),
                        ),
                      ),
                      UnitStepper(
                        value: _units[(o.id, s.saleUnit)] ?? 0,
                        max:
                            (_units[(o.id, s.saleUnit)] ?? 0) +
                            (o.available - used).clamp(0, o.available) ~/ s.unitSize,
                        onChanged: (v) => setState(() => _units[(o.id, s.saleUnit)] = v),
                      ),
                    ],
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

/// Discount, buyer and payment of the sale.
class _PayScreen extends StatefulWidget {
  const _PayScreen(this.lines);
  final List<_Line> lines;

  @override
  State<_PayScreen> createState() => _PayScreenState();
}

class _PayScreenState extends State<_PayScreen> {
  final _form = GlobalKey<FormState>();
  final _discount = TextEditingController();
  final _name = TextEditingController();
  final _mobile = TextEditingController();

  /// The same for every try, so that a sale is never saved twice.
  final _key = '${DateTime.now().microsecondsSinceEpoch}';
  String _mode = 'CASH';
  bool _saving = false;

  double get _items => widget.lines.fold(0, (n, l) => n + l.units * l.size.price);
  double get _off => double.tryParse(_discount.text.trim()) ?? 0;

  @override
  void dispose() {
    _discount.dispose();
    _name.dispose();
    _mobile.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    final j = await guard(
      context,
      () => context.api.post(
        '/retailer/counter-sales',
        headers: {'Idempotency-Key': _key},
        body: {
          'items': [
            for (final l in widget.lines) {'productId': l.offer.id, 'saleUnit': l.size.saleUnit, 'unitCount': l.units},
          ],
          'discount': _off,
          'expectedTotal': double.parse((_items - _off).toStringAsFixed(2)),
          'payMode': _mode,
          'buyerName': trimOrNull(_name),
          'buyerMobile': trimOrNull(_mobile),
        },
      ),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (j == null) return;
    final sale = CounterSale.fromJson(j as Map<String, dynamic>);
    Navigator.pushReplacement(context, MaterialPageRoute<bool>(builder: (_) => _DoneScreen(sale)), result: true);
  }

  @override
  Widget build(BuildContext context) {
    final off = _off > _items ? 0.0 : _off;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('counter.pay'))),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    for (final l in widget.lines)
                      InfoRow(
                        '${l.units} × ${l.offer.localName(context.isHindi)} (${context.tr('size.${l.size.saleUnit}')})',
                        money(l.units * l.size.price),
                      ),
                    const Divider(height: 24),
                    InfoRow(context.tr('counter.itemsTotal'), money(_items), bold: true),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _discount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: context.tr('counter.discountOptional'),
                prefixText: '₹ ',
                helperText: context.tr('counter.discountNote'),
              ),
              validator: (v) {
                final t = (v ?? '').trim();
                if (t.isEmpty) return null;
                if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(t)) return context.tr('prod.priceInvalid');
                return double.parse(t) > _items ? context.tr('counter.discountTooMuch') : null;
              },
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            Field(_name, 'counter.buyer', maxLength: 100),
            Field(
              _mobile,
              'counter.buyerMobile',
              number: true,
              maxLength: 10,
              validator: (v) => mobileRegex.hasMatch(v) ? null : context.tr('counter.mobileInvalid'),
            ),
            Text(context.tr('counter.paidBy'), style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final m in const ['CASH', 'UPI'])
                  ChoiceChip(
                    label: Text(context.tr('counter.$m')),
                    selected: _mode == m,
                    onSelected: (_) => setState(() => _mode = m),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            GlowCard(
              child: Row(
                children: [
                  Expanded(child: Text(context.tr('counter.toCollect'))),
                  Text(money(_items - off), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
                ],
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(onPressed: _saving ? null : _save, child: Text(context.tr('counter.complete'))),
          ],
        ),
      ),
    );
  }
}

/// The bill and what is left in the shop.
class _DoneScreen extends StatelessWidget {
  const _DoneScreen(this.s);
  final CounterSale s;

  @override
  Widget build(BuildContext context) {
    final low = s.left.any((l) => l['low'] == true);
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('counter.done'))),
      body: ListView(
        padding: const EdgeInsets.all(8),
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Icon(Icons.check_circle, size: 72, color: SoftColors.good),
          ),
          CounterBill(s),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(context.tr('counter.stockLeft'), style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 6),
                  for (final l in s.left)
                    InfoRow(
                      '${l['productName']}',
                      qtyText(context, asInt(l['available']), '${l['baseUnit']}'),
                      bold: true,
                    ),
                  if (low) Text(context.tr('counter.low'), style: TextStyle(color: SoftColors.bad)),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton(onPressed: () => Navigator.pop(context), child: Text(context.tr('counter.new'))),
                if (low) ...[
                  const SizedBox(height: 10),
                  OutlinedButton(
                    onPressed: () =>
                        Navigator.push(context, MaterialPageRoute(builder: (_) => const ShopBatchRequestsScreen())),
                    child: Text(context.tr('req.ask')),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
