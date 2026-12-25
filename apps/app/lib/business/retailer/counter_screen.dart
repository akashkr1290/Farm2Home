import 'package:edids_core/edids_core.dart';
import 'package:flutter/services.dart';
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

double _total(List<_Line> lines) => lines.fold(0, (n, l) => n + l.units * l.size.price);

/// The same key is sent with every try of one sale, so that it is never saved twice.
String _newKey() => '${DateTime.now().microsecondsSinceEpoch}';

/// Saves the sale; null after an error, which is shown.
Future<CounterSale?> _sell(
  BuildContext context, {
  required String key,
  required List<_Line> lines,
  required double discount,
  required String payMode,
  String? name,
  String? mobile,
  bool bulk = false,
}) async {
  final j = await guard(
    context,
    () => context.api.post(
      '/retailer/counter-sales',
      headers: {'Idempotency-Key': key},
      body: {
        'items': [
          for (final l in lines) {'productId': l.offer.id, 'saleUnit': l.size.saleUnit, 'unitCount': l.units},
        ],
        'discount': discount,
        'expectedTotal': double.parse((_total(lines) - discount).toStringAsFixed(2)),
        'payMode': payMode,
        'buyerName': name,
        'buyerMobile': mobile,
        'bulk': bulk,
      },
    ),
  );
  return j == null ? null : CounterSale.fromJson(j as Map<String, dynamic>);
}

/// Sale at the counter: choose sizes and quantities, then take the money. The stock goes down by itself.
class CounterScreen extends StatefulWidget {
  const CounterScreen({super.key});

  @override
  State<CounterScreen> createState() => CounterScreenState();
}

class CounterScreenState extends State<CounterScreen> {
  final _view = GlobalKey<AsyncViewState<List<_Offer>>>();
  final Map<(int, String), int> _units = {};
  bool _bulk = false;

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
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: SegmentedButton<bool>(
            showSelectedIcon: false,
            expandedInsets: EdgeInsets.zero,
            segments: [
              ButtonSegment(value: false, label: Text(context.tr('counter.normal'))),
              ButtonSegment(
                value: true,
                icon: const Icon(Icons.celebration_outlined, size: 18),
                label: Text(context.tr('counter.bulk')),
              ),
            ],
            selected: {_bulk},
            onSelectionChanged: (v) => setState(() => _bulk = v.first),
          ),
        ),
        Expanded(child: _offers()),
      ],
    ),
  );

  Widget _offers() => AsyncView<List<_Offer>>(
    key: _view,
    load: () => context.api.getCached('/retailer/counter-sales/offers', (j) => asList(j, _Offer.fromJson)),
    isEmpty: (l) => l.isEmpty,
    builder: (context, offers) {
      if (_bulk) return _BulkForm(offers, onSold: reload);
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
  final _key = _newKey();
  String _mode = 'CASH';
  bool _saving = false;

  double get _items => _total(widget.lines);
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
    final sale = await _sell(
      context,
      key: _key,
      lines: widget.lines,
      discount: _off,
      payMode: _mode,
      name: trimOrNull(_name),
      mobile: trimOrNull(_mobile),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (sale == null) return;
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
            _DiscountField(_discount, _items, onChanged: () => setState(() {})),
            const SizedBox(height: 12),
            Field(_name, 'counter.buyer', maxLength: 100),
            Field(
              _mobile,
              'counter.buyerMobile',
              number: true,
              maxLength: 10,
              validator: (v) => mobileRegex.hasMatch(v) ? null : context.tr('counter.mobileInvalid'),
            ),
            _PaidBy(_mode, (m) => setState(() => _mode = m)),
            const SizedBox(height: 12),
            _ToCollect(_items - off),
            const SizedBox(height: 12),
            FilledButton(onPressed: _saving ? null : _save, child: Text(context.tr('counter.complete'))),
          ],
        ),
      ),
    );
  }
}

class _DiscountField extends StatelessWidget {
  const _DiscountField(this.controller, this.itemsTotal, {required this.onChanged});
  final TextEditingController controller;
  final double itemsTotal;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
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
      return double.parse(t) > itemsTotal ? context.tr('counter.discountTooMuch') : null;
    },
    onChanged: (_) => onChanged(),
  );
}

class _PaidBy extends StatelessWidget {
  const _PaidBy(this.mode, this.onChanged);
  final String mode;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(context.tr('counter.paidBy'), style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        children: [
          for (final m in const ['CASH', 'UPI'])
            ChoiceChip(label: Text(context.tr('counter.$m')), selected: mode == m, onSelected: (_) => onChanged(m)),
        ],
      ),
    ],
  );
}

class _ToCollect extends StatelessWidget {
  const _ToCollect(this.amount);
  final double amount;

  @override
  Widget build(BuildContext context) => GlowCard(
    margin: EdgeInsets.zero,
    child: Row(
      children: [
        Expanded(child: Text(context.tr('counter.toCollect'))),
        Text(money(amount), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
      ],
    ),
  );
}

/// One line of a bulk order; the shop types how many.
class _BulkLine {
  _BulkLine(this.offerId, this.saleUnit);
  final int offerId;
  final String saleUnit;
  final count = TextEditingController();
  final focus = FocusNode();
  int get units => int.tryParse(count.text.trim()) ?? 0;

  void dispose() {
    count.dispose();
    focus.dispose();
  }
}

/// Order for a party or function on one page: buyer, typed quantities, discount and payment.
class _BulkForm extends StatefulWidget {
  const _BulkForm(this.offers, {required this.onSold});
  final List<_Offer> offers;
  final VoidCallback onSold;

  @override
  State<_BulkForm> createState() => _BulkFormState();
}

class _BulkFormState extends State<_BulkForm> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _mobile = TextEditingController();
  final _discount = TextEditingController();
  final List<_BulkLine> _lines = [];
  String _key = _newKey();
  String _mode = 'CASH';
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_name, _mobile, _discount]) {
      c.dispose();
    }
    for (final l in _lines) {
      l.dispose();
    }
    super.dispose();
  }

  /// With the latest prices and stock; an item no longer sold is left out.
  (_Offer, ProductSize)? _find(_BulkLine l) {
    for (final o in widget.offers) {
      for (final s in o.sizes) {
        if (o.id == l.offerId && s.saleUnit == l.saleUnit) return (o, s);
      }
    }
    return null;
  }

  List<_Line> get _sale => [
    for (final l in _lines)
      if (l.units > 0 && _find(l) != null) (offer: _find(l)!.$1, size: _find(l)!.$2, units: l.units),
  ];

  /// Stock all lines of one item take together.
  int _used(int offerId) => _sale.where((l) => l.offer.id == offerId).fold(0, (n, l) => n + l.units * l.size.unitSize);

  Future<void> _add() async {
    final free = [
      for (final o in widget.offers.where((o) => o.available > 0))
        for (final s in o.sizes)
          if (!_lines.any((l) => l.offerId == o.id && l.saleUnit == s.saleUnit)) (o, s),
    ];
    if (free.isEmpty) return showSnack(context, context.tr('counter.noMore'));
    final pick = await showModalBottomSheet<(_Offer, ProductSize)>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.7),
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final (o, s) in free)
                ListTile(
                  title: Text('${o.localName(context.isHindi)} · ${context.tr('size.${s.saleUnit}')}'),
                  subtitle: Text(context.tr('counter.inStock', {'n': qtyText(context, o.available, o.baseUnit)})),
                  trailing: Text(money(s.price), style: const TextStyle(fontWeight: FontWeight.w700)),
                  onTap: () => Navigator.pop(c, (o, s)),
                ),
            ],
          ),
        ),
      ),
    );
    if (pick == null || !mounted) return;
    final line = _BulkLine(pick.$1.id, pick.$2.saleUnit);
    setState(() => _lines.add(line));
    // the closing sheet gives the focus back to the last field, so this comes after it
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) line.focus.requestFocus();
    });
  }

  void _remove(_BulkLine l) {
    setState(() => _lines.remove(l));
    WidgetsBinding.instance.addPostFrameCallback((_) => l.dispose());
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    final sale = await _sell(
      context,
      key: _key,
      lines: _sale,
      discount: double.tryParse(_discount.text.trim()) ?? 0,
      payMode: _mode,
      name: trimOrNull(_name),
      mobile: trimOrNull(_mobile),
      bulk: true,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (sale == null) return widget.onSold(); // the stock or a price may have changed
    for (final l in [..._lines]) {
      _remove(l);
    }
    setState(() {
      _key = _newKey();
      _name.clear();
      _mobile.clear();
      _discount.clear();
    });
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => _DoneScreen(sale)));
    widget.onSold();
  }

  @override
  Widget build(BuildContext context) {
    final sale = _sale, items = _total(sale);
    final off = double.tryParse(_discount.text.trim()) ?? 0;
    return Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          Field(_name, 'counter.bulkName', required: true, maxLength: 100),
          Field(
            _mobile,
            'login.mobile',
            required: true,
            number: true,
            maxLength: 10,
            validator: (v) => mobileRegex.hasMatch(v) ? null : context.tr('counter.mobileInvalid'),
          ),
          for (final l in _lines)
            if (_find(l) case (final o, final s)) _line(l, o, s),
          OutlinedButton.icon(
            onPressed: _add,
            icon: const Icon(Icons.add),
            label: Text(context.tr(_lines.isEmpty ? 'counter.addItem' : 'counter.addMore')),
          ),
          const SizedBox(height: 16),
          _DiscountField(_discount, items, onChanged: () => setState(() {})),
          const SizedBox(height: 12),
          _PaidBy(_mode, (m) => setState(() => _mode = m)),
          const SizedBox(height: 16),
          _ToCollect(off > items ? items : items - off),
          const SizedBox(height: 16),
          FilledButton(onPressed: _saving || sale.isEmpty ? null : _save, child: Text(context.tr('counter.complete'))),
        ],
      ),
    );
  }

  Widget _line(_BulkLine l, _Offer o, ProductSize s) => Card(
    margin: const EdgeInsets.only(bottom: 14),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(o.localName(context.isHindi), style: Theme.of(context).textTheme.titleMedium),
                Text('${context.tr('size.${s.saleUnit}')} · ${money(s.price)}'),
                Text(
                  context.tr('counter.inStock', {'n': qtyText(context, o.available, o.baseUnit)}),
                  style: TextStyle(color: SoftColors.muted, fontSize: 13),
                ),
                if (l.units > 0)
                  Text(
                    money(l.units * s.price),
                    style: TextStyle(color: SoftColors.goldDark, fontWeight: FontWeight.w800),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 96,
            child: TextFormField(
              controller: l.count,
              focusNode: l.focus,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(5)],
              textAlign: TextAlign.center,
              decoration: const InputDecoration(
                hintText: '0',
                errorMaxLines: 3,
                contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 14),
              ),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              validator: (_) {
                if (l.units < 1 || l.units > 10000) return context.tr('required');
                return _used(o.id) > o.available ? context.tr('counter.tooMany') : null;
              },
              onChanged: (_) => setState(() {}),
            ),
          ),
          IconButton(
            tooltip: context.tr('counter.removeItem'),
            icon: const Icon(Icons.close),
            onPressed: () => _remove(l),
          ),
        ],
      ),
    ),
  );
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
