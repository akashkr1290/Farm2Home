import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../common/order_widgets.dart';

/// All orders across shops with filters (FR-041); reassign or cancel (FR-042, FR-043).
class OwnerOrdersScreen extends StatefulWidget {
  const OwnerOrdersScreen({super.key, this.status, this.today = true});
  final String? status;
  final bool today;

  @override
  State<OwnerOrdersScreen> createState() => _OwnerOrdersScreenState();
}

class _OwnerOrdersScreenState extends State<OwnerOrdersScreen> {
  final _view = GlobalKey<AsyncViewState<List<OrderSummary>>>();
  final _q = TextEditingController();
  late String? _status = widget.status;
  late bool _today = widget.today;

  void _reload() => _view.currentState?.reload();

  @override
  Widget build(BuildContext context) {
    final today = isoDate(DateTime.now());
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('owner.tab.orders'))),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: TextField(
              controller: _q,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: context.tr('ord.searchHint'),
                isDense: true,
              ),
              onSubmitted: (_) => _reload(),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                FilterChip(
                  label: Text(context.tr('dash.today')),
                  selected: _today,
                  onSelected: (v) {
                    setState(() => _today = v);
                    _reload();
                  },
                ),
                const SizedBox(width: 6),
                for (final s in const [null, 'OPEN', ...OrderStatus.flow, OrderStatus.failed, OrderStatus.cancelled])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(s == null ? context.tr('all') : context.tr('status.$s')),
                      selected: _status == s,
                      onSelected: (_) {
                        setState(() => _status = s);
                        _reload();
                      },
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: AsyncView<List<OrderSummary>>(
              key: _view,
              load: () => context.api.getCached(
                '/admin/orders',
                (j) => asList(j, OrderSummary.fromJson),
                query: {
                  'status': _status,
                  'q': _q.text.trim(),
                  'from': _today ? today : null,
                  'to': _today ? today : null,
                  'size': 100,
                },
              ),
              isEmpty: (l) => l.isEmpty,
              builder: (context, list) => ListView(
                children: [
                  for (final o in list)
                    OrderRow(
                      o,
                      showShop: true,
                      onTap: () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => OwnerOrderDetail(orderId: o.id)),
                        );
                        _reload();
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
}

class OwnerOrderDetail extends StatefulWidget {
  const OwnerOrderDetail({super.key, required this.orderId});
  final int orderId;

  @override
  State<OwnerOrderDetail> createState() => _OwnerOrderDetailState();
}

class _OwnerOrderDetailState extends State<OwnerOrderDetail> {
  final _view = GlobalKey<AsyncViewState<Order>>();

  Future<void> _reassign(Order o) async {
    final api = context.api;
    final rows = await guard(context, () => api.get('/admin/orders/${o.id}/eligible-retailers'));
    if (rows == null || !mounted) return;
    final options = (rows as List)
        .cast<Map<String, dynamic>>()
        .where((r) => asInt(r['retailerId']) != o.retailerId)
        .toList();
    if (options.isEmpty) {
      showSnack(context, context.tr('ord.noOtherShop'));
      return;
    }
    final pick = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      builder: (c) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(title: Text(context.tr('ord.reassignTo'), style: Theme.of(context).textTheme.titleMedium)),
            for (final r in options)
              ListTile(
                leading: Icon(
                  asBool(r['hasStock']) ? Icons.check_circle : Icons.remove_circle_outline,
                  color: asBool(r['hasStock']) ? SoftColors.good : Theme.of(context).colorScheme.error,
                ),
                title: Text('${r['shopName']}'),
                subtitle: Text(
                  '${asDouble(r['distanceKm'])} km · ${context.tr(asBool(r['hasStock']) ? 'ord.hasStock' : 'ord.noStock')}',
                ),
                enabled: asBool(r['hasStock']),
                onTap: () => Navigator.pop(c, r),
              ),
          ],
        ),
      ),
    );
    if (pick == null || !mounted) return;
    final reason = await askText(context, context.tr('reason'));
    if (reason == null || !mounted) return;
    final ok = await guard(
      context,
      () =>
          api.post('/admin/orders/${o.id}/reassign', body: {'retailerId': asInt(pick['retailerId']), 'reason': reason}),
    );
    if (ok != null) _view.currentState?.reload();
  }

  Future<void> _cancel(Order o) async {
    final reason = await askText(context, context.tr('ord.cancelWhy'));
    if (reason == null || !mounted) return;
    final ok = await guard(context, () => context.api.post('/admin/orders/${o.id}/cancel', body: {'reason': reason}));
    if (ok != null) _view.currentState?.reload();
  }

  /// Closes a delivered order when the customer cannot give the OTP.
  Future<void> _complete(Order o) async {
    final reason = await askText(context, context.tr('ord.completeWhy'), maxLength: 180);
    if (reason == null || !mounted) return;
    final ok = await guard(context, () => context.api.post('/admin/orders/${o.id}/complete', body: {'reason': reason}));
    if (ok != null) _view.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) {
    final owner = context.sessions.current!.isOwner;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('ord.detail'))),
      body: AsyncView<Order>(
        key: _view,
        load: () =>
            context.api.getCached('/admin/orders/${widget.orderId}', (j) => Order.fromJson(j as Map<String, dynamic>)),
        builder: (context, o) => ListView(
          padding: const EdgeInsets.all(8),
          children: [
            OrderInfo(o),
            if (owner && o.isOpen)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if ({OrderStatus.confirmed, OrderStatus.accepted, OrderStatus.preparing}.contains(o.status))
                      OutlinedButton.icon(
                        icon: const Icon(Icons.swap_horiz),
                        label: Text(context.tr('ord.reassign')),
                        onPressed: () => _reassign(o),
                      ),
                    if (o.status == OrderStatus.out)
                      OutlinedButton.icon(
                        icon: const Icon(Icons.done_all),
                        label: Text(context.tr('ord.complete')),
                        onPressed: () => _complete(o),
                      ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.close),
                      label: Text(context.tr('ord.cancel')),
                      onPressed: () => _cancel(o),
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
