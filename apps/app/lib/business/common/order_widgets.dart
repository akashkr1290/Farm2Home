import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../photo.dart';

/// Order row for owner and retailer lists.
class OrderRow extends StatelessWidget {
  const OrderRow(this.o, {super.key, this.onTap, this.showShop = false});
  final OrderSummary o;
  final VoidCallback? onTap;
  final bool showShop;

  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      onTap: onTap,
      title: Row(
        children: [
          Expanded(
            child: Text(o.orderNo, style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
          StatusChip(o.status),
        ],
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (o.summary != null) Text(o.summary!, maxLines: 2, overflow: TextOverflow.ellipsis),
          Text(
            [
              money(o.grandTotal),
              context.tr('pay.${o.paymentMethod}'),
              context.tr('payst.${o.paymentStatus}'),
              if (showShop && o.shopName != null) o.shopName!,
              timeText(o.confirmedAt),
            ].join(' · '),
          ),
        ],
      ),
      isThreeLine: true,
    ),
  );
}

/// Customer, items, bill and history of an order.
class OrderInfo extends StatelessWidget {
  const OrderInfo(this.o, {super.key});
  final Order o;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text(o.orderNo, style: Theme.of(context).textTheme.titleMedium)),
                  StatusChip(o.status),
                ],
              ),
              const SizedBox(height: 8),
              InfoRow(context.tr('ord.customer'), o.customerName ?? '-'),
              if (o.deliveryAddress != null) InfoRow(context.tr('addr.deliverTo'), o.deliveryAddress!),
              InfoRow(context.tr('disp.shop'), o.shopName ?? '-'),
              InfoRow(context.tr('ord.placedAt'), dateTimeText(o.confirmedAt)),
              if (o.deliveredAt != null) InfoRow(context.tr('status.DELIVERED'), dateTimeText(o.deliveredAt)),
              if (o.cancelReason != null) InfoRow(context.tr('reason'), o.cancelReason!),
              if (o.rating != null)
                InfoRow(context.tr('ord.rating'), ['${o.rating} / 5', ?o.ratingRemarks].join(' · ')),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (o.routeUrl != null)
                    OutlinedButton.icon(
                      icon: const Icon(Icons.directions),
                      label: Text(context.tr('ord.route')),
                      onPressed: () =>
                          attempt(context, () => launchUrl(o.routeUrl!, mode: LaunchMode.externalApplication)),
                    ),
                  if (o.customerMobile != null && !o.customerMobile!.contains('*'))
                    OutlinedButton.icon(
                      icon: const Icon(Icons.call),
                      label: Text('${context.tr('call')} ${o.customerMobile}'),
                      onPressed: () => launchUrl(Uri(scheme: 'tel', path: o.customerMobile)),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              for (final l in o.items)
                InfoRow(
                  '${l.text(context.tr)} · ${qtyText(context, l.eggQty, baseUnitOf(l.saleUnit))}',
                  money(l.lineTotal),
                ),
              const Divider(),
              InfoRow(context.tr('ord.delivery'), money(o.deliveryCharge)),
              InfoRow(context.tr('total'), money(o.grandTotal), bold: true),
              InfoRow(
                context.tr('ord.payment'),
                '${context.tr('pay.${o.paymentMethod}')} · ${context.tr('payst.${o.paymentStatus}')}',
              ),
            ],
          ),
        ),
      ),
      if (o.deliveryPhotoId != null)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: ServerPhoto(o.deliveryPhotoId!, label: context.tr('photo.delivery')),
          ),
        ),
      Card(
        child: ExpansionTile(
          title: Text(context.tr('ord.history')),
          children: [
            for (final e in o.timeline.reversed)
              ListTile(
                dense: true,
                title: Text(context.tr('status.${e.toStatus}')),
                subtitle: Text(
                  [
                    if (e.changedByRole != null) context.tr('role.${e.changedByRole}'),
                    if (e.reason != null) e.reason!,
                  ].join(' · '),
                ),
                trailing: Text(dateTimeText(e.changedAt)),
              ),
          ],
        ),
      ),
    ],
  );
}
