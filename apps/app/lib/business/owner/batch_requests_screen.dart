import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../common/batch_request_widgets.dart';
import '../common/form_fields.dart';
import 'dispatch_screen.dart';

/// Eggs the shops asked for.
class OwnerBatchRequestsScreen extends StatefulWidget {
  const OwnerBatchRequestsScreen({super.key});

  @override
  State<OwnerBatchRequestsScreen> createState() => _OwnerBatchRequestsScreenState();
}

class _OwnerBatchRequestsScreenState extends State<OwnerBatchRequestsScreen> {
  static const _filters = [null, ...BatchRequest.flow, 'REJECTED', 'WITHDRAWN'];
  final _view = GlobalKey<AsyncViewState<List<BatchRequest>>>();
  String? _status;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('req.title'))),
    body: Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              for (final s in _filters)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(context.tr(s == null ? 'all' : 'reqst.$s')),
                    selected: _status == s,
                    onSelected: (_) {
                      setState(() => _status = s);
                      _view.currentState?.reload();
                    },
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: AsyncView<List<BatchRequest>>(
            key: _view,
            load: () => context.api.getCached(
              '/admin/batch-requests',
              (j) => asList(j, BatchRequest.fromJson),
              query: {'status': _status, 'size': 50},
            ),
            isEmpty: (l) => l.isEmpty,
            builder: (context, list) => ListView(
              children: [
                for (final q in list)
                  BatchRequestCard(
                    q,
                    showShop: true,
                    onTap: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => OwnerBatchRequestDetail(requestId: q.id)),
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

/// The owner accepts, changes the quantity or rejects; then the eggs are sent as a dispatch.
class OwnerBatchRequestDetail extends StatefulWidget {
  const OwnerBatchRequestDetail({super.key, required this.requestId});
  final int requestId;

  @override
  State<OwnerBatchRequestDetail> createState() => _OwnerBatchRequestDetailState();
}

class _OwnerBatchRequestDetailState extends State<OwnerBatchRequestDetail> {
  final _view = GlobalKey<AsyncViewState<BatchRequest>>();
  final Map<int, int> _units = {};
  final _note = TextEditingController();
  bool _busy = false;
  String get _path => '/admin/batch-requests/${widget.requestId}';

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _post(String action, Object body) async {
    setState(() => _busy = true);
    await attempt(context, () => context.api.post('$_path/$action', body: body));
    if (!mounted) return;
    setState(() => _busy = false);
    _view.currentState?.reload();
  }

  Future<void> _reject() async {
    final reason = await askText(context, context.tr('req.rejectWhy'));
    if (reason != null && mounted) await _post('reject', {'reason': reason});
  }

  Future<void> _send(BatchRequest q) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => DispatchFormScreen(request: q)));
    _view.currentState?.reload();
  }

  int _unitsOf(BatchRequestItem i) => _units[i.productId] ?? i.requestedUnits;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('req.one'))),
    body: AsyncView<BatchRequest>(
      key: _view,
      load: () => context.api.getCached(_path, (j) => BatchRequest.fromJson(j as Map<String, dynamic>)),
      builder: (context, q) => ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          BatchRequestCard(q, showShop: true),
          if (q.status == 'PENDING' && context.sessions.current!.isOwner) ..._answer(q),
          if (q.status == 'ACCEPTED')
            Padding(
              padding: const EdgeInsets.all(16),
              child: q.dispatchId == null
                  ? FilledButton.icon(
                      icon: const Icon(Icons.local_shipping),
                      label: Text(context.tr('req.sendStock')),
                      onPressed: () => _send(q),
                    )
                  : OutlinedButton(
                      onPressed: () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => DispatchDetailScreen(dispatchId: q.dispatchId!)),
                        );
                        _view.currentState?.reload();
                      },
                      child: Text(context.tr('req.openDraft')),
                    ),
            ),
        ],
      ),
    ),
  );

  List<Widget> _answer(BatchRequest q) {
    final short = q.items.any((i) => _unitsOf(i) > i.farmAvailableUnits);
    return [
      SectionTitle(context.tr('req.toSend')),
      for (final i in q.items)
        Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(i.localName(context.isHindi), style: Theme.of(context).textTheme.titleMedium),
                      Text(context.tr('unit.${i.saleUnit}')),
                      Text(
                        context.tr('req.askedHas', {'asked': i.requestedUnits, 'has': i.farmAvailableUnits}),
                        style: TextStyle(
                          fontSize: 13,
                          color: _unitsOf(i) > i.farmAvailableUnits ? SoftColors.bad : SoftColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                UnitStepper(value: _unitsOf(i), onChanged: (v) => setState(() => _units[i.productId] = v)),
              ],
            ),
          ),
        ),
      Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (short)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(context.tr('req.farmShort'), style: TextStyle(color: SoftColors.warn)),
              ),
            Field(_note, 'req.note', maxLength: 300),
            FilledButton(
              onPressed: _busy || q.items.every((i) => _unitsOf(i) == 0)
                  ? null
                  : () => _post('accept', {
                      'note': trimOrNull(_note),
                      'items': [
                        for (final i in q.items) {'productId': i.productId, 'units': _unitsOf(i)},
                      ],
                    }),
              child: Text(context.tr('req.accept')),
            ),
            const SizedBox(height: 10),
            OutlinedButton(
              style: OutlinedButton.styleFrom(foregroundColor: SoftColors.bad),
              onPressed: _busy ? null : _reject,
              child: Text(context.tr('req.reject')),
            ),
          ],
        ),
      ),
    ];
  }
}
