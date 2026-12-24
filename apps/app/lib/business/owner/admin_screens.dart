import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../common/reports_screen.dart';
import 'orders_screen.dart';
import 'delivery_charge_screen.dart';

const ownerReportTypes = ['sales', 'cod', 'dispatch', 'wastage', 'demand', 'delivery-performance', 'batch-trace'];

/// Owner reports with the shop filter.
class OwnerReportsScreen extends StatelessWidget {
  const OwnerReportsScreen({super.key});

  @override
  Widget build(BuildContext context) => FutureBuilder<dynamic>(
    future: context.api.get('/admin/retailers'),
    builder: (context, snap) => snap.connectionState != ConnectionState.done
        ? const Scaffold(body: Center(child: CircularProgressIndicator()))
        : ReportsScreen(
            basePath: '/admin/reports',
            types: ownerReportTypes,
            shops: snap.hasData ? asList(snap.data, Retailer.fromJson) : const [],
          ),
  );
}

/// Online and cash payments; retry a failed refund (FR-046, FR-047).
class PaymentsScreen extends StatefulWidget {
  const PaymentsScreen({super.key});

  @override
  State<PaymentsScreen> createState() => _PaymentsScreenState();
}

class _PaymentsScreenState extends State<PaymentsScreen> {
  final _view = GlobalKey<AsyncViewState<List<Map<String, dynamic>>>>();
  String? _status;
  String? _method;

  Widget _chips(List<String?> values, String? current, String prefix, ValueChanged<String?> on) => Row(
    children: [
      for (final v in values)
        Padding(
          padding: const EdgeInsets.only(right: 6),
          child: ChoiceChip(
            label: Text(v == null ? context.tr('all') : context.tr('$prefix.$v')),
            selected: current == v,
            onSelected: (_) {
              on(v);
              _view.currentState?.reload();
            },
          ),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('payments.title'))),
    body: Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
          child: _chips(const [null, 'COD', 'ONLINE'], _method, 'pay', (v) => setState(() => _method = v)),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.all(8),
          child: _chips(
            const [null, 'PENDING', 'PAID', 'FAILED', 'REFUND_PENDING', 'REFUNDED'],
            _status,
            'payst',
            (v) => setState(() => _status = v),
          ),
        ),
        Expanded(
          child: AsyncView<List<Map<String, dynamic>>>(
            key: _view,
            load: () => context.api.getCached(
              '/admin/payments',
              (j) => (j as List).cast<Map<String, dynamic>>(),
              query: {'status': _status, 'method': _method, 'size': 100},
            ),
            isEmpty: (l) => l.isEmpty,
            builder: (context, rows) => ListView(
              children: [
                for (final p in rows)
                  Card(
                    child: ListTile(
                      title: Row(
                        children: [
                          Expanded(child: Text('${p['orderNo']} · ${money(asDouble(p['amount']))}')),
                          StatusChip('${p['status']}', prefix: 'payst'),
                        ],
                      ),
                      subtitle: Text(
                        [
                          context.tr('pay.${p['method']}'),
                          if (p['collectedMode'] != null) '${p['collectedMode']}',
                          if (p['gatewayPaymentId'] != null) '${p['gatewayPaymentId']}',
                          dateTimeText(asUtcTime(p['paidAt'] ?? p['createdAt'])),
                          if (p['failureReason'] != null) '${p['failureReason']}',
                        ].join(' · '),
                      ),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => OwnerOrderDetail(orderId: asInt(p['orderId']))),
                      ),
                      trailing: p['status'] == 'REFUND_PENDING'
                          ? IconButton(
                              tooltip: context.tr('payments.retryRefund'),
                              icon: const Icon(Icons.replay),
                              onPressed: () async {
                                if (await attempt(
                                  context,
                                  () => context.api.post('/admin/payments/${p['id']}/refund'),
                                )) {
                                  _view.currentState?.reload();
                                }
                              },
                            )
                          : null,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

/// Business settings such as minimum order and delivery charge (FR-055).
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  /// Edited in [DeliveryChargeScreen].
  static const _ownScreen = {'delivery_charge', 'free_delivery_above'};
  final _view = GlobalKey<AsyncViewState<Map<String, String>>>();

  Future<void> _edit(String key, String value) async {
    final ctl = TextEditingController(text: value);
    final v = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(_label(key)),
        content: TextField(controller: ctl, autofocus: true, maxLength: 500),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text(context.tr('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, ctl.text.trim()), child: Text(context.tr('save'))),
        ],
      ),
    );
    if (v == null || v.isEmpty || v == value || !mounted) return;
    final ok = await guard(context, () => context.api.put('/admin/settings', body: {key: v}));
    if (ok != null) _view.currentState?.reload();
  }

  String _label(String key) {
    final t = context.tr('set.$key');
    return t.startsWith('set.') ? key : t;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('set.title'))),
    body: AsyncView<Map<String, String>>(
      key: _view,
      load: () => context.api.getCached('/admin/settings', (j) => (j as Map).map((k, v) => MapEntry('$k', '$v'))),
      builder: (context, m) => ListView(
        children: [
          ListTile(
            title: Text(context.tr('dc.title')),
            subtitle: Text(context.tr('dc.byTime')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const DeliveryChargeScreen())),
          ),
          for (final e
              in (m.entries.where((e) => !_ownScreen.contains(e.key)).toList()..sort((a, b) => a.key.compareTo(b.key))))
            ListTile(
              title: Text(_label(e.key)),
              subtitle: Text(e.value),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () => _edit(e.key, e.value),
            ),
        ],
      ),
    ),
  );
}

/// Registered customers with their order count.
class CustomersScreen extends StatefulWidget {
  const CustomersScreen({super.key});

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  final _view = GlobalKey<AsyncViewState<List<Map<String, dynamic>>>>();
  final _q = TextEditingController();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('cust.title'))),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            controller: _q,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: context.tr('cust.search'),
              isDense: true,
            ),
            onSubmitted: (_) => _view.currentState?.reload(),
          ),
        ),
        Expanded(
          child: AsyncView<List<Map<String, dynamic>>>(
            key: _view,
            load: () => context.api.getCached(
              '/admin/customers',
              (j) => (j as List).cast<Map<String, dynamic>>(),
              query: {'q': _q.text.trim()},
            ),
            isEmpty: (l) => l.isEmpty,
            builder: (context, rows) => ListView(
              children: [
                for (final c in rows)
                  ListTile(
                    leading: const CircleAvatar(child: Icon(Icons.person_outline)),
                    title: Text('${c['fullName']}'),
                    subtitle: Text('${c['mobile']} · ${context.tr('cust.orders', {'n': asInt(c['orders'])})}'),
                    trailing: IconButton(
                      icon: const Icon(Icons.call),
                      onPressed: () => launchUrl(Uri(scheme: 'tel', path: '${c['mobile']}')),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
