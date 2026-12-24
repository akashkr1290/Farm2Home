import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../complaint_card.dart';
import '../../photo.dart';
import '../owner/orders_screen.dart';
import '../retailer/orders_screen.dart';
import 'form_fields.dart';
import 'report_views.dart';

String _base(BuildContext context) =>
    context.sessions.current!.isRetailer ? '/retailer/complaints' : '/admin/complaints';

/// Complaints of all shops for the owner, or of one shop for the shop. What needs an answer comes first.
class ComplaintsScreen extends StatefulWidget {
  const ComplaintsScreen({super.key});

  @override
  State<ComplaintsScreen> createState() => _ComplaintsScreenState();
}

class _ComplaintsScreenState extends State<ComplaintsScreen> {
  static const _stages = ['NEW', 'WORKING', 'DONE'];

  final _view = GlobalKey<AsyncViewState<List<Complaint>>>();
  String? _stage;
  Map<String, dynamic> _summary = const {};

  @override
  void initState() {
    super.initState();
    _loadSummary();
  }

  Future<void> _loadSummary() async {
    final f = await guard(
      context,
      () => context.api.getCached('${_base(context)}/summary', (j) => j as Map<String, dynamic>),
    );
    if (f != null && mounted) setState(() => _summary = f.data);
  }

  List<Map<String, dynamic>> _counts(String key) => ((_summary[key] as List?) ?? const []).cast();

  int _count(String? stage) =>
      _counts('stages').where((c) => stage == null || c['name'] == stage).fold(0, (n, c) => n + asInt(c['count']));

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('cmp.title'))),
    body: Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            spacing: 8,
            children: [
              for (final s in [null, ..._stages])
                ChoiceChip(
                  label: Text('${context.tr(s == null ? 'all' : 'cmp.stage.$s')} (${_count(s)})'),
                  selected: _stage == s,
                  onSelected: (_) {
                    setState(() => _stage = s);
                    _view.currentState?.reload();
                  },
                ),
            ],
          ),
        ),
        Expanded(
          child: AsyncView<List<Complaint>>(
            key: _view,
            load: () => context.api.getCached(
              _base(context),
              (j) => asList(j, Complaint.fromJson),
              query: {'size': 100, 'stage': _stage},
            ),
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
                      if (context.mounted) await _loadSummary();
                    },
                  ),
                _bars('cmp.most', _counts('problems'), (n) => context.tr('cmp.p.$n')),
                if (!context.sessions.current!.isRetailer) _bars('cmp.byShop', _counts('shops'), (n) => n),
              ],
            ),
          ),
        ),
      ],
    ),
  );

  /// Problems of the last 30 days, the most frequent first.
  Widget _bars(String title, List<Map<String, dynamic>> counts, String Function(String name) label) {
    if (counts.isEmpty) return const SizedBox.shrink();
    final most = asInt(counts.first['count']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(context.tr(title)),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              spacing: 10,
              children: [
                for (final c in counts)
                  Row(
                    children: [
                      Expanded(flex: 4, child: Text(label('${c['name']}'))),
                      Expanded(flex: 5, child: ShareBar(asInt(c['count']) / most)),
                      SizedBox(
                        width: 34,
                        child: Text(
                          '${c['count']}',
                          textAlign: TextAlign.end,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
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
                ('NEW_EGGS', context.tr('cmp.d.eggs', {'n': qtyText(context, c.eggQty, c.baseUnit)})),
                (
                  'MONEY_BACK',
                  context.tr('cmp.d.money', {
                    'n': qtyText(context, c.eggQty, c.baseUnit),
                    'amt': money(c.refundAmount),
                  }),
                ),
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
