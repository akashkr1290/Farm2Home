import 'dart:math';

import 'package:edids_core/edids_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../photo.dart';
import 'form_fields.dart';
import 'shop_cut.dart';

typedef _Json = Map<String, dynamic>;

/// The shop, its entries, the money it has given and its cut.
typedef _Account = (_Json, List<_Json>, List<_Json>, _Json);

/// The same key is sent with every try of one payment, so that it is never saved twice.
String newMoneyKey() => '${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 30)}';

/// Rupees as text for an input: "250" or "250.50".
String amountInput(double v) => v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(2);

/// Typed rupees above zero with at most two decimals, otherwise null.
double? parseMoney(String text) {
  final v = RegExp(r'^\d{1,8}(\.\d{1,2})?$').hasMatch(text.trim()) ? double.parse(text.trim()) : 0.0;
  return v > 0 ? v : null;
}

String _day(BuildContext context, DateTime d) => switch (daysLeft(d)) {
  0 => context.tr('period.today'),
  -1 => context.tr('day.yesterday'),
  _ => dateText(d),
};

/// The owner's cash with one shop and every entry. Without [shopId] it is the shop's own screen.
class ShopCashScreen extends StatefulWidget {
  const ShopCashScreen({super.key, this.shopId, this.shopName});
  final int? shopId;
  final String? shopName;

  @override
  State<ShopCashScreen> createState() => _ShopCashScreenState();
}

class _ShopCashScreenState extends State<ShopCashScreen> {
  static const _pageSize = 50;
  final _view = GlobalKey<AsyncViewState<_Account>>();
  int _pages = 1;

  bool get _own => widget.shopId == null;
  String get _base => _own ? '/retailer/cash' : '/admin/cash/shops/${widget.shopId}';

  Future<Fetched<_Account>> _load() async {
    final api = context.api;
    Future<Fetched<List<_Json>>> rows(String path, int page, int size) =>
        api.getCached('$_base/$path', (j) => (j as List).cast<_Json>(), query: {'page': page, 'size': size});
    final shop = api.getCached(_base, (j) => j as _Json);
    final given = rows('handovers', 0, 100);
    final entries = Future.wait([for (var p = 0; p < _pages; p++) rows('entries', p, _pageSize)]);
    final cut = api.getCached('$_base/cut', (j) => j as _Json);
    final (s, g, e, c) = await (shop, given, entries, cut).wait;
    return Fetched((s.data, [for (final p in e) ...p.data], g.data, c.data), offlineSince: s.offlineSince);
  }

  Future<void> _open(Widget screen) async {
    if (await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => screen)) == true) {
      _view.currentState?.reload();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.shopName ?? context.tr('cash.mine'))),
    body: AsyncView<_Account>(
      key: _view,
      load: _load,
      builder: (context, data) {
        final (shop, entries, given, cut) = data;
        final left = asDouble(shop['balance']), onTheWay = asDouble(shop['onTheWay']);
        final more = entries.length == _pages * _pageSize;
        // Money that did not arrive changes nothing in the account, but stays visible at its time.
        final oldest = more ? asUtcTime(entries.last['createdAt']) : null;
        final rows = [
          ...entries,
          for (final h in given)
            if (h['status'] == 'NOT_RECEIVED')
              if (oldest == null || asUtcTime(h['decidedAt'])!.isAfter(oldest))
                {...h, 'type': 'NOT_RECEIVED', 'note': h['ownerNote'], 'refId': h['id'], 'createdAt': h['decidedAt']},
        ]..sort((a, b) => asUtcTime(b['createdAt'])!.compareTo(asUtcTime(a['createdAt'])!));
        final days = <String, List<_Json>>{};
        for (final r in rows) {
          days.putIfAbsent(_day(context, asUtcTime(r['createdAt'])!), () => []).add(r);
        }
        return ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            CashCard(
              label: context.tr(_own ? 'cash.withYou' : 'cash.stillToGive'),
              amount: left,
              lines: [
                if (onTheWay > 0) context.tr('cash.onTheWay', {'x': money(onTheWay)}),
                if (shop['lastAt'] != null)
                  context.tr('cash.last', {
                    'date': dateTimeText(asUtcTime(shop['lastAt'])),
                    'x': money(asDouble(shop['lastAmount'])),
                  })
                else if (_own)
                  context.tr('cash.byItself'),
              ],
            ),
            if (left > onTheWay)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: FilledButton(
                  onPressed: () => _open(GiveMoneyScreen(max: left - onTheWay, shopId: widget.shopId)),
                  child: Text(context.tr(_own ? 'cash.give' : 'cash.took')),
                ),
              ),
            Card(
              child: ListTile(
                leading: Icon(Icons.percent, color: SoftColors.goldDark),
                title: Text(context.tr(_own ? 'cut.mine' : 'cut.title')),
                subtitle: Text(cutText(context, cut)),
                trailing: Text(
                  money(asDouble(cut['due'])),
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: SoftColors.ink),
                ),
                onTap: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ShopCutScreen(shopId: widget.shopId, shopName: widget.shopName),
                    ),
                  );
                  _view.currentState?.reload();
                },
              ),
            ),
            if (given.any((h) => h['status'] == 'SENT')) ...[
              SectionTitle(context.tr(_own ? 'cash.waiting' : 'cash.check')),
              for (final h in given)
                if (h['status'] == 'SENT') HandoverCard(h, onDecided: () => _view.currentState?.reload()),
            ],
            if (rows.isEmpty) EmptyView(text: context.tr('cash.none')),
            for (final d in days.entries) ...[
              SectionTitle(d.key),
              Card(child: Column(children: [for (final r in d.value) _entry(r)])),
            ],
            if (more)
              TextButton(
                onPressed: () {
                  _pages++;
                  _view.currentState?.reload();
                },
                child: Text(context.tr('cash.older')),
              ),
          ],
        );
      },
    ),
  );

  Widget _entry(_Json r) {
    final type = '${r['type']}', failed = type == 'NOT_RECEIVED';
    final amount = asDouble(r['amount']);
    final given = type == 'HANDOVER' || failed;
    final (icon, color) = switch (type) {
      'DELIVERY' => (Icons.two_wheeler, SoftColors.info),
      'COUNTER' => (Icons.point_of_sale, SoftColors.goldDark),
      'HANDOVER' => (Icons.payments_outlined, SoftColors.good),
      'NOT_RECEIVED' => (Icons.money_off, SoftColors.bad),
      _ => (Icons.undo, SoftColors.warn),
    };
    final short = type == 'HANDOVER' ? asDouble(r['sent']) + amount : 0.0;
    final no = asStr(r['refNo'] ?? r['dispatchNo']);
    return ListTile(
      leading: Icon(icon, color: color),
      title: Text(context.tr('cash.type.$type')),
      subtitle: Text(
        [
          [
            if (given) context.tr(no == null ? 'cash.mode.${r['mode']}' : 'cash.vehicle', {'no': no ?? ''}) else ?no,
            timeText(asUtcTime(r['createdAt'])),
          ].join(' · '),
          if (short > 0.004) context.tr('cash.short', {'sent': money(asDouble(r['sent'])), 'x': money(short)}),
          ?asStr(r['note']),
        ].join('\n'),
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            failed ? money(amount) : '${amount < 0 ? '−' : '+'} ${money(amount.abs())}',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              decoration: failed ? TextDecoration.lineThrough : null,
              color: failed
                  ? SoftColors.muted
                  : amount < 0
                  ? SoftColors.bad
                  : SoftColors.good,
            ),
          ),
          if (r['left'] != null)
            Text(
              context.tr('cash.left', {'x': money(asDouble(r['left']))}),
              style: TextStyle(fontSize: 13, color: SoftColors.muted),
            ),
        ],
      ),
      onTap: given && r['hasPhoto'] == true ? () => showCashPhoto(context, asInt(r['refId'])) : null,
    );
  }
}

/// Large amount on the golden card.
class CashCard extends StatelessWidget {
  const CashCard({super.key, required this.label, required this.amount, this.lines = const [], this.onTap});
  final String label;
  final double amount;
  final List<String> lines;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: onTap != null,
    child: GestureDetector(
      onTap: onTap,
      child: GlowCard(
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label),
                  Text(money(amount), style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
                  for (final l in lines) Text(l, style: const TextStyle(fontSize: 13)),
                ],
              ),
            ),
            if (onTap != null) const Icon(Icons.chevron_right),
          ],
        ),
      ),
    ),
  );
}

Future<void> showCashPhoto(BuildContext context, int id) async {
  final shop = context.sessions.current!.isRetailer;
  final bytes = await guard<Uint8List>(
    context,
    () => context.api.getBytes('/${shop ? 'retailer' : 'admin'}/cash/handovers/$id/photo'),
  );
  if (bytes == null || !context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (_) => Dialog(
      clipBehavior: Clip.antiAlias,
      child: InteractiveViewer(child: Image.memory(bytes)),
    ),
  );
}

/// Money a shop has sent. The owner answers here how much of it arrived.
class HandoverCard extends StatelessWidget {
  const HandoverCard(this.h, {super.key, required this.onDecided});
  final Map<String, dynamic> h;
  final VoidCallback onDecided;

  Future<void> _decide(BuildContext context, Map<String, Object?> body) async {
    final ok = await attempt(context, () => context.api.post('/admin/cash/handovers/${h['id']}/decide', body: body));
    if (ok) onDecided();
  }

  Future<void> _less(BuildContext context) async {
    final body = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => _LessDialog(asDouble(h['amount'])),
    );
    if (body != null && context.mounted) await _decide(context, body);
  }

  @override
  Widget build(BuildContext context) {
    final x = money(asDouble(h['amount']));
    final shop = context.sessions.current!.isRetailer;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
        child: Column(
          children: [
            ListTile(
              leading: Icon(
                h['dispatchNo'] == null ? Icons.payments_outlined : Icons.local_shipping_outlined,
                color: SoftColors.goldDark,
              ),
              title: Text(shop ? x : context.tr('cash.gave', {'shop': h['shopName'], 'x': x})),
              subtitle: Text(
                [
                  h['dispatchNo'] == null
                      ? context.tr('cash.mode.${h['mode']}')
                      : context.tr('cash.vehicle', {'no': h['dispatchNo']}),
                  if (h['reference'] != null) '${h['reference']}',
                  dateTimeText(asUtcTime(h['createdAt'])),
                  if (shop) context.tr('cash.notYet'),
                ].join(' · '),
              ),
              trailing: h['hasPhoto'] == true
                  ? IconButton(
                      tooltip: context.tr('cash.photo'),
                      icon: const Icon(Icons.image_outlined),
                      onPressed: () => showCashPhoto(context, asInt(h['id'])),
                    )
                  : null,
            ),
            if (!shop)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: [
                    FilledButton(
                      onPressed: () async {
                        if (await confirm(context, context.tr('cash.gotAll', {'x': x})) && context.mounted) {
                          await _decide(context, {'received': true});
                        }
                      },
                      child: Text(context.tr('cash.received')),
                    ),
                    Row(
                      spacing: 8,
                      children: [
                        Expanded(
                          child: OutlinedButton(onPressed: () => _less(context), child: Text(context.tr('cash.less'))),
                        ),
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () async {
                              if (await confirm(context, context.tr('cash.gotNone', {'x': x})) && context.mounted) {
                                await _decide(context, {'received': false});
                              }
                            },
                            child: Text(context.tr('cash.type.NOT_RECEIVED')),
                          ),
                        ),
                      ],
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

/// How much arrived when it was less than the shop wrote; the rest stays in the shop's account.
class _LessDialog extends StatefulWidget {
  const _LessDialog(this.sent);
  final double sent;

  @override
  State<_LessDialog> createState() => _LessDialogState();
}

class _LessDialogState extends State<_LessDialog> {
  final _amount = TextEditingController(), _note = TextEditingController();

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final got = parseMoney(_amount.text);
    final ok = got != null && got < widget.sent;
    return AlertDialog(
      title: Text(context.tr('cash.less')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Text(context.tr('cash.shopWrote', {'x': money(widget.sent)})),
            MoneyField(_amount, 'cash.howMuchGot', autofocus: true, onChanged: () => setState(() {})),
            Text(
              got == null
                  ? context.tr('cash.restStays')
                  : ok
                  ? context.tr('cash.shortNow', {'x': money(widget.sent - got)})
                  : context.tr('cash.lessThan', {'x': money(widget.sent)}),
              style: TextStyle(color: got == null ? SoftColors.muted : SoftColors.bad),
            ),
            TextField(
              controller: _note,
              maxLength: 200,
              decoration: InputDecoration(labelText: context.tr('cash.note'), counterText: ''),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(context.tr('cancel'))),
        FilledButton(
          onPressed: !ok
              ? null
              : () => Navigator.pop(context, <String, Object?>{
                  'received': true,
                  'amount': got,
                  'note': trimOrNull(_note),
                }),
          child: Text(context.tr('save')),
        ),
      ],
    );
  }
}

/// Cash, or UPI and bank.
class MoneyModeChips extends StatelessWidget {
  const MoneyModeChips(this.value, {super.key, required this.onChanged});
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    children: [
      for (final m in const ['CASH', 'UPI'])
        ChoiceChip(label: Text(context.tr('cash.mode.$m')), selected: value == m, onSelected: (_) => onChanged(m)),
    ],
  );
}

/// Rupees with paise; without [rupees] a plain number.
class MoneyField extends StatelessWidget {
  const MoneyField(
    this.controller,
    this.labelKey, {
    super.key,
    this.autofocus = false,
    this.rupees = true,
    required this.onChanged,
  });
  final TextEditingController controller;
  final String labelKey;
  final bool autofocus;
  final bool rupees;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    autofocus: autofocus,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
    decoration: InputDecoration(labelText: context.tr(labelKey), prefixText: rupees ? '₹ ' : null),
    onChanged: (_) => onChanged(),
  );
}

/// The shop gives money to the owner. With [shopId] the owner writes down what he took from that shop.
class GiveMoneyScreen extends StatefulWidget {
  const GiveMoneyScreen({super.key, required this.max, this.shopId});
  final double max;
  final int? shopId;

  @override
  State<GiveMoneyScreen> createState() => _GiveMoneyScreenState();
}

class _GiveMoneyScreenState extends State<GiveMoneyScreen> {
  late final _amount = TextEditingController(text: amountInput(widget.max));
  final _reference = TextEditingController();
  final _key = newMoneyKey();
  String _mode = 'CASH';
  Uint8List? _photo;
  bool _saving = false;

  bool get _own => widget.shopId == null;

  @override
  void dispose() {
    _amount.dispose();
    _reference.dispose();
    super.dispose();
  }

  Future<void> _save(double amount) async {
    setState(() => _saving = true);
    final api = context.api;
    final h = await guard(
      context,
      () => api.post(
        _own ? '/retailer/cash/handovers' : '/admin/cash/shops/${widget.shopId}/received',
        headers: {'Idempotency-Key': _key},
        body: {'amount': amount, 'mode': _mode, 'reference': _mode == 'UPI' ? trimOrNull(_reference) : null},
      ),
    );
    final photo = _photo;
    if (h != null && photo != null && mounted) {
      // The money is written down already; without the photo the shop can still go on.
      await attempt(context, () => api.upload('/retailer/cash/handovers/${(h as Map)['id']}/photo', photo));
    }
    if (!mounted) return;
    setState(() => _saving = false);
    if (h == null) return;
    showSnack(context, context.tr(_own ? 'cash.sentNow' : 'cash.saved'));
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final amount = parseMoney(_amount.text);
    final tooMuch = amount != null && amount > widget.max + 0.001;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr(_own ? 'cash.give' : 'cash.took'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          CashCard(label: context.tr(_own ? 'cash.withYou' : 'cash.stillToGive'), amount: widget.max),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 14,
                children: [
                  MoneyField(_amount, 'cash.howMuch', onChanged: () => setState(() {})),
                  if (tooMuch)
                    Text(context.tr('cash.max', {'x': money(widget.max)}), style: TextStyle(color: SoftColors.bad)),
                  MoneyModeChips(_mode, onChanged: (m) => setState(() => _mode = m)),
                  if (_mode == 'UPI')
                    TextField(
                      controller: _reference,
                      maxLength: 60,
                      decoration: InputDecoration(labelText: context.tr('cash.reference'), counterText: ''),
                    ),
                  if (_own)
                    PhotoBox(
                      bytes: _photo,
                      label: context.tr('cash.addPhoto'),
                      height: 110,
                      onTap: () async {
                        final p = await takePhoto(context);
                        if (p != null && mounted) setState(() => _photo = p);
                      },
                    ),
                ],
              ),
            ),
          ),
          if (_own)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Text(context.tr('cash.goesDown'), style: TextStyle(color: SoftColors.muted)),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: FilledButton(
              onPressed: _saving || amount == null || tooMuch ? null : () => _save(amount),
              child: Text(context.tr(_own ? 'cash.send' : 'save')),
            ),
          ),
        ],
      ),
    );
  }
}
