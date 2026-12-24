import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import 'orders_screen.dart';

/// Average and all customer ratings, for one shop or all shops.
class FeedbackScreen extends StatefulWidget {
  const FeedbackScreen({super.key});

  @override
  State<FeedbackScreen> createState() => _FeedbackScreenState();
}

class _FeedbackScreenState extends State<FeedbackScreen> {
  final _view = GlobalKey<AsyncViewState<Map<String, dynamic>>>();
  List<Retailer> _shops = const [];
  int? _shop;
  bool _low = false;

  @override
  void initState() {
    super.initState();
    _loadShops();
  }

  Future<void> _loadShops() async {
    final f = await guard(
      context,
      () => context.api.getCached('/admin/retailers', (j) => asList(j, Retailer.fromJson)),
    );
    if (f != null && mounted) setState(() => _shops = f.data);
  }

  void _filter(VoidCallback change) {
    setState(change);
    _view.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('fb.title'))),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: DropdownButtonFormField<int?>(
            initialValue: _shop,
            isExpanded: true,
            decoration: InputDecoration(labelText: context.tr('disp.shop')),
            items: [
              DropdownMenuItem(value: null, child: Text(context.tr('all'))),
              for (final s in _shops) DropdownMenuItem(value: s.id, child: Text(s.shopName)),
            ],
            onChanged: (v) => _filter(() => _shop = v),
          ),
        ),
        Expanded(
          child: AsyncView<Map<String, dynamic>>(
            key: _view,
            load: () => context.api.getCached(
              '/admin/feedback',
              (j) => j as Map<String, dynamic>,
              query: {'retailerId': _shop, 'low': _low ? true : null, 'size': 100},
            ),
            builder: (context, m) {
              final average = asDoubleOrNull(m['average']);
              final items = (m['items'] as List).cast<Map<String, dynamic>>();
              return ListView(
                padding: const EdgeInsets.all(8),
                children: [
                  GlowCard(
                    child: Row(
                      children: [
                        Text(
                          average == null ? '-' : average.toStringAsFixed(1),
                          style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Stars((average ?? 0).round()),
                              Text(context.tr('fb.count', {'n': asInt(m['count'])})),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Wrap(
                      spacing: 8,
                      children: [
                        ChoiceChip(
                          label: Text(context.tr('all')),
                          selected: !_low,
                          onSelected: (_) => _filter(() => _low = false),
                        ),
                        ChoiceChip(
                          label: Text(context.tr('fb.low', {'n': asInt(m['lowCount'])})),
                          selected: _low,
                          onSelected: (_) => _filter(() => _low = true),
                        ),
                      ],
                    ),
                  ),
                  if (items.isEmpty) EmptyView(text: context.tr('fb.none')),
                  for (final f in items) _FeedbackRow(f),
                ],
              );
            },
          ),
        ),
      ],
    ),
  );
}

class _FeedbackRow extends StatelessWidget {
  const _FeedbackRow(this.f);
  final Map<String, dynamic> f;

  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      title: Row(
        children: [
          Expanded(
            child: Text('${f['shopName']}', style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
          Stars(asInt(f['rating']), size: 18),
        ],
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (f['remarks'] != null) Text('“${f['remarks']}”'),
          Text('${f['customerName']} · ${f['orderNo']} · ${dateTimeText(asUtcTime(f['createdAt']))}'),
        ],
      ),
      onTap: () =>
          Navigator.push(context, MaterialPageRoute(builder: (_) => OwnerOrderDetail(orderId: asInt(f['orderId'])))),
    ),
  );
}
