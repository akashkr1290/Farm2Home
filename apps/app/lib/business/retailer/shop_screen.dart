import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../common/reports_screen.dart';

/// The shop's own details and delivery PIN codes (read-only; the owner edits them).
class MyShopScreen extends StatelessWidget {
  const MyShopScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('rt.myShop'))),
    body: AsyncView<Map<String, dynamic>>(
      load: () => context.api.getCached('/retailer/me', (j) => j as Map<String, dynamic>),
      builder: (context, m) {
        final r = Retailer.fromJson(m['shop'] as Map<String, dynamic>);
        final areas = ((m['serviceAreas'] as List?) ?? const []).cast<Map<String, dynamic>>();
        return ListView(
          padding: const EdgeInsets.all(12),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    InfoRow(context.tr('ret.shopName'), '${r.shopName} (${r.code})', bold: true),
                    InfoRow(context.tr('ret.person'), r.contactPerson),
                    InfoRow(context.tr('login.mobile'), r.contactMobile),
                    InfoRow(context.tr('ret.address'), '${r.address}, ${r.pincode}'),
                    InfoRow(
                      context.tr('ret.hours'),
                      '${r.openingTime.substring(0, 5)} - ${r.closingTime.substring(0, 5)}',
                    ),
                    InfoRow(context.tr('ret.radius'), '${r.serviceRadiusKm} km'),
                    InfoRow(context.tr('ret.autoAccept'), context.tr(r.autoAccept ? 'yes' : 'no')),
                  ],
                ),
              ),
            ),
            SectionTitle(context.tr('ret.areas')),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Wrap(
                spacing: 6,
                children: [
                  for (final a in areas.where((a) => asBool(a['active'] ?? true)))
                    Chip(label: Text('${a['pincode']}${a['locality'] == null ? '' : ' · ${a['locality']}'}')),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(context.tr('rt.shopEditHint'), style: Theme.of(context).textTheme.bodySmall),
            ),
          ],
        );
      },
    ),
  );
}

/// Reports limited to this shop.
class RetailerReportsScreen extends StatelessWidget {
  const RetailerReportsScreen({super.key});

  @override
  Widget build(BuildContext context) => const ReportsScreen(
    basePath: '/retailer/reports',
    types: ['sales', 'cod', 'dispatch', 'wastage', 'delivery-performance'],
  );
}
