import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import 'shop_cash.dart';

typedef _Json = Map<String, dynamic>;

/// "5% of each sale", "₹0.25 for each egg or piece", or that nothing is set yet.
String cutText(BuildContext context, Map<String, dynamic> cut) {
  final kind = asStr(cut['kind']), rate = asDouble(cut['rate'] ?? 0);
  return switch (kind) {
    null => context.tr('cut.notSet'),
    'NONE' => context.tr('cut.kind.NONE'),
    'PERCENT' => context.tr('cut.is.PERCENT', {'x': amountInput(rate)}),
    _ => context.tr('cut.is.$kind', {'x': money(rate)}),
  };
}

/// The shop's cut of its sales: what the owner still has to pay and every entry.
class ShopCutScreen extends StatefulWidget {
  const ShopCutScreen({super.key, this.shopId, this.shopName});

  /// Null for the shop itself.
  final int? shopId;
  final String? shopName;

  @override
  State<ShopCutScreen> createState() => _ShopCutScreenState();
}

class _ShopCutScreenState extends State<ShopCutScreen> {
  static const _pageSize = 50;
  final _view = GlobalKey<AsyncViewState<(_Json, List<_Json>)>>();
  int _pages = 1;

  String get _base => widget.shopId == null ? '/retailer/cash' : '/admin/cash/shops/${widget.shopId}';

  Future<Fetched<(_Json, List<_Json>)>> _load() async {
    final api = context.api;
    final cut = api.getCached('$_base/cut', (j) => j as _Json);
    final pages = Future.wait([
      for (var p = 0; p < _pages; p++)
        api.getCached(
          '$_base/entries',
          (j) => (j as List).cast<_Json>(),
          query: {'account': 'CUT', 'page': p, 'size': _pageSize},
        ),
    ]);
    final (c, e) = await (cut, pages).wait;
    return Fetched((c.data, [for (final p in e) ...p.data]), offlineSince: c.offlineSince);
  }

  Future<void> _change(Widget dialog, Future<Object?> Function(Map<String, Object?> body) save) async {
    final body = await showDialog<Map<String, Object?>>(context: context, builder: (_) => dialog);
    if (body == null || !mounted) return;
    if (await attempt(context, () => save(body))) _view.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr(widget.shopId == null ? 'cut.mine' : 'cut.title'))),
    body: AsyncView<(_Json, List<_Json>)>(
      key: _view,
      load: _load,
      builder: (context, data) {
        final (cut, entries) = data;
        final due = asDouble(cut['due']);
        final session = context.sessions.current!, api = context.api;
        return ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            CashCard(
              label: context.tr(widget.shopId == null ? 'cut.dueMine' : 'cut.due', {'shop': widget.shopName ?? ''}),
              amount: due,
              lines: [cutText(context, cut)],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  if (session.isOwner && due > 0)
                    FilledButton(
                      onPressed: () {
                        final key = newMoneyKey();
                        _change(
                          _PayDialog(due),
                          (b) => api.post('$_base/cut/paid', headers: {'Idempotency-Key': key}, body: b),
                        );
                      },
                      child: Text(context.tr('cut.pay')),
                    ),
                  if (session.isAdmin)
                    OutlinedButton(
                      onPressed: () => _change(_RateDialog(cut), (b) => api.put('$_base/cut', body: b)),
                      child: Text(context.tr('cut.set')),
                    )
                  else if (session.isOwner && cut['kind'] == null)
                    Text(context.tr('cut.adminSets'), style: TextStyle(color: SoftColors.muted)),
                ],
              ),
            ),
            if (entries.isEmpty)
              EmptyView(text: context.tr('cash.none'))
            else ...[
              SectionTitle(context.tr('cut.entries')),
              Card(child: Column(children: [for (final e in entries) _entry(e)])),
            ],
            if (entries.length == _pages * _pageSize)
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

  Widget _entry(_Json e) {
    final type = '${e['type']}', amount = asDouble(e['amount']);
    return ListTile(
      leading: Icon(switch (type) {
        'DELIVERY' => Icons.two_wheeler,
        'COUNTER' => Icons.point_of_sale,
        'PAID' => Icons.payments_outlined,
        _ => Icons.undo,
      }, color: SoftColors.goldDark),
      title: Text(context.tr('cut.type.$type')),
      subtitle: Text([?asStr(e['refNo']), dateTimeText(asUtcTime(e['createdAt']))].join(' · ')),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            '${amount < 0 ? '−' : '+'} ${money(amount.abs())}',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: amount < 0 ? SoftColors.bad : SoftColors.good,
            ),
          ),
          Text(
            context.tr('cash.left', {'x': money(asDouble(e['left']))}),
            style: TextStyle(fontSize: 13, color: SoftColors.muted),
          ),
        ],
      ),
    );
  }
}

/// The admin chooses how the cut is counted and how much it is.
class _RateDialog extends StatefulWidget {
  const _RateDialog(this.cut);
  final _Json cut;

  @override
  State<_RateDialog> createState() => _RateDialogState();
}

class _RateDialogState extends State<_RateDialog> {
  late String _kind = asStr(widget.cut['kind']) ?? 'PERCENT';
  late final _rate = TextEditingController(
    text: asDouble(widget.cut['rate'] ?? 0) == 0 ? '' : amountInput(asDouble(widget.cut['rate'])),
  );

  @override
  void dispose() {
    _rate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final none = _kind == 'NONE', percent = _kind == 'PERCENT';
    final rate = none ? 0.0 : parseMoney(_rate.text);
    final ok = rate != null && rate <= (percent ? 100 : 999999);
    return AlertDialog(
      title: Text(context.tr('cut.set')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final k in const ['PERCENT', 'PIECE', 'TRAY', 'NONE'])
                  ChoiceChip(
                    label: Text(context.tr('cut.kind.$k')),
                    selected: _kind == k,
                    onSelected: (_) => setState(() => _kind = k),
                  ),
              ],
            ),
            if (!none)
              MoneyField(
                _rate,
                percent ? 'cut.percent' : 'cut.rupees',
                rupees: !percent,
                onChanged: () => setState(() {}),
              ),
            Text(context.tr('cut.fromNow'), style: TextStyle(color: SoftColors.muted)),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(context.tr('cancel'))),
        FilledButton(
          onPressed: ok ? () => Navigator.pop(context, <String, Object?>{'kind': _kind, 'rate': rate}) : null,
          child: Text(context.tr('save')),
        ),
      ],
    );
  }
}

class _PayDialog extends StatefulWidget {
  const _PayDialog(this.due);
  final double due;

  @override
  State<_PayDialog> createState() => _PayDialogState();
}

class _PayDialogState extends State<_PayDialog> {
  late final _amount = TextEditingController(text: amountInput(widget.due));
  String _mode = 'CASH';

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final amount = parseMoney(_amount.text);
    final ok = amount != null && amount <= widget.due + 0.001;
    return AlertDialog(
      title: Text(context.tr('cut.pay')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            MoneyField(_amount, 'cash.howMuch', onChanged: () => setState(() {})),
            Text(context.tr('cash.max', {'x': money(widget.due)}), style: TextStyle(color: SoftColors.muted)),
            MoneyModeChips(_mode, onChanged: (m) => setState(() => _mode = m)),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(context.tr('cancel'))),
        FilledButton(
          onPressed: ok ? () => Navigator.pop(context, <String, Object?>{'amount': amount, 'mode': _mode}) : null,
          child: Text(context.tr('save')),
        ),
      ],
    );
  }
}
