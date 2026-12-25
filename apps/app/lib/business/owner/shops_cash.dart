import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../common/shop_cash.dart';

/// How much of the owner's cash is with each shop, and the money that waits for a yes.
class ShopsCashScreen extends StatefulWidget {
  const ShopsCashScreen({super.key});

  @override
  State<ShopsCashScreen> createState() => _ShopsCashScreenState();
}

class _ShopsCashScreenState extends State<ShopsCashScreen> {
  final _view = GlobalKey<AsyncViewState<Map<String, dynamic>>>();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('cash.title'))),
    body: AsyncView<Map<String, dynamic>>(
      key: _view,
      load: () => context.api.getCached('/admin/cash', (j) => j as Map<String, dynamic>),
      builder: (context, d) {
        final shops = (d['shops'] as List).cast<Map<String, dynamic>>();
        final waiting = (d['waiting'] as List).cast<Map<String, dynamic>>();
        return ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            CashCard(
              label: context.tr('cash.total'),
              amount: asDouble(d['total']),
              lines: [
                context.tr('cash.shops', {'n': shops.where((s) => asDouble(s['balance']) > 0).length}),
              ],
            ),
            if (waiting.isNotEmpty) SectionTitle(context.tr('cash.check')),
            for (final h in waiting) HandoverCard(h, onDecided: () => _view.currentState?.reload()),
            SectionTitle(context.tr('cash.each')),
            for (final s in shops) _shop(s),
          ],
        );
      },
    ),
  );

  Widget _shop(Map<String, dynamic> s) => Card(
    child: ListTile(
      leading: Icon(Icons.storefront, color: SoftColors.goldDark),
      title: Text('${s['shopName']}'),
      subtitle: Text(
        s['lastAt'] == null
            ? context.tr('cash.never')
            : context.tr('cash.last', {
                'date': dateTimeText(asUtcTime(s['lastAt'])),
                'x': money(asDouble(s['lastAmount'])),
              }),
      ),
      trailing: Text(
        money(asDouble(s['balance'])),
        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: SoftColors.ink),
      ),
      onTap: () async {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ShopCashScreen(shopId: asInt(s['retailerId']), shopName: '${s['shopName']}'),
          ),
        );
        _view.currentState?.reload();
      },
    ),
  );
}
