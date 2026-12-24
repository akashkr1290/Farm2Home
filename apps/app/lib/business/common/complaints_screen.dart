import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../complaint_card.dart';
import '../../photo.dart';
import '../owner/orders_screen.dart';
import '../retailer/orders_screen.dart';
import 'form_fields.dart';

String _base(BuildContext context) =>
    context.sessions.current!.isRetailer ? '/retailer/complaints' : '/admin/complaints';

/// Complaints of all shops for the owner, or of one shop for the shop. What needs an answer comes first.
class ComplaintsScreen extends StatefulWidget {
  const ComplaintsScreen({super.key});

  @override
  State<ComplaintsScreen> createState() => _ComplaintsScreenState();
}

class _ComplaintsScreenState extends State<ComplaintsScreen> {
  final _view = GlobalKey<AsyncViewState<List<Complaint>>>();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('cmp.title'))),
    body: AsyncView<List<Complaint>>(
      key: _view,
      load: () => context.api.getCached(_base(context), (j) => asList(j, Complaint.fromJson), query: {'size': 100}),
      isEmpty: (l) => l.isEmpty,
      emptyText: context.tr('cmp.none'),
      builder: (context, list) => ListView(
        padding: const EdgeInsets.all(8),
        children: [
          for (final c in list)
            ComplaintCard(
              c,
              showShop: !context.sessions.current!.isRetailer,
              onTap: () async {
                await Navigator.push(context, MaterialPageRoute(builder: (_) => ComplaintDetailScreen(c.id)));
                _view.currentState?.reload();
              },
            ),
        ],
      ),
    ),
  );
}

/// Both photos and the shop's reply. The owner decides; the shop replies and hands over what was decided.
class ComplaintDetailScreen extends StatefulWidget {
  const ComplaintDetailScreen(this.id, {super.key});
  final int id;

  @override
  State<ComplaintDetailScreen> createState() => _ComplaintDetailScreenState();
}

class _ComplaintDetailScreenState extends State<ComplaintDetailScreen> {
  final _view = GlobalKey<AsyncViewState<Complaint>>();
  final _note = TextEditingController();
  String _decision = 'NEW_EGGS';
  bool _busy = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  String get _path => '${_base(context)}/${widget.id}';

  Future<void> _post(String action, [Object? body]) async {
    setState(() => _busy = true);
    await attempt(context, () => context.api.post('$_path/$action', body: body));
    if (!mounted) return;
    setState(() => _busy = false);
    _view.currentState?.reload();
  }

  Future<void> _reply() async {
    final text = await askText(context, context.tr('cmp.reply'), maxLength: 300);
    if (text != null && mounted) await _post('reply', {'text': text});
  }

  Future<void> _settle(Complaint c) async {
    final what = ComplaintCard.result(context, c);
    if (await confirm(context, context.tr('cmp.giveSure', {'what': what})) && mounted) await _post('settle');
  }

  @override
  Widget build(BuildContext context) {
    final shop = context.sessions.current!.isRetailer;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('cmp.one'))),
      body: AsyncView<Complaint>(
        key: _view,
        load: () => context.api.getCached(_path, (j) => Complaint.fromJson(j as Map<String, dynamic>)),
        builder: (context, c) => ListView(
          padding: const EdgeInsets.all(8),
          children: [
            ComplaintCard(c, showShop: !shop),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: _photo(c.deliveryPhotoId, 'cmp.photoShop')),
                  const SizedBox(width: 12),
                  Expanded(child: _photo(c.photoId, 'cmp.photoCustomer')),
                ],
              ),
            ),
            Card(
              child: ListTile(
                title: Text(context.tr('cmp.shopSays'), style: TextStyle(fontSize: 13, color: SoftColors.muted)),
                subtitle: Text(c.shopReply ?? context.tr('cmp.noReply')),
              ),
            ),
            if (!shop && c.isOpen) ..._decide(c),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (shop && c.toHandOver) ...[
                    FilledButton.icon(
                      icon: const Icon(Icons.done_all),
                      label: Text(context.tr('cmp.give', {'what': ComplaintCard.result(context, c)})),
                      onPressed: _busy ? null : () => _settle(c),
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (shop && c.isOpen) ...[
                    FilledButton(onPressed: _busy ? null : _reply, child: Text(context.tr('cmp.reply'))),
                    const SizedBox(height: 10),
                  ],
                  OutlinedButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) =>
                            shop ? RetailerOrderDetail(orderId: c.orderId) : OwnerOrderDetail(orderId: c.orderId),
                      ),
                    ),
                    child: Text(context.tr('cmp.openOrder')),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _photo(int? id, String label) => id == null
      ? PhotoBox(label: context.tr('photo.gone'), height: 130)
      : ServerPhoto(id, label: context.tr(label), height: 130);

  List<Widget> _decide(Complaint c) {
    final reject = _decision == 'REJECT';
    return [
      SectionTitle(context.tr('cmp.decide')),
      Card(
        child: RadioGroup<String>(
          groupValue: _decision,
          onChanged: (v) => setState(() => _decision = v ?? _decision),
          child: Column(
            children: [
              for (final (value, label) in [
                ('NEW_EGGS', context.tr('cmp.d.eggs', {'n': c.eggQty})),
                ('MONEY_BACK', context.tr('cmp.d.money', {'n': c.eggQty, 'amt': money(c.refundAmount)})),
                ('REJECT', context.tr('cmp.d.reject')),
              ])
                RadioListTile<String>(value: value, title: Text(label)),
            ],
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Field(_note, reject ? 'cmp.whyReject' : 'cmp.note', maxLength: 300),
            ListenableBuilder(
              listenable: _note,
              builder: (context, _) => FilledButton(
                onPressed: _busy || (reject && trimOrNull(_note) == null)
                    ? null
                    : () => _post('decide', {'decision': _decision, 'note': trimOrNull(_note)}),
                child: Text(context.tr('cmp.save')),
              ),
            ),
          ],
        ),
      ),
    ];
  }
}
