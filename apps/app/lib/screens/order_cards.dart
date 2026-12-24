import 'dart:math';

import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'egg_boxes.dart';

/// When the eggs arrive, with a bike on its way from the shop to the house.
class ArrivalCard extends StatelessWidget {
  const ArrivalCard(this.o, {super.key});
  final Order o;

  @override
  Widget build(BuildContext context) {
    final step = OrderStatus.flow.indexOf(o.status);
    final text = Theme.of(context).textTheme;
    // rounded up, so the last minute still says 1 min
    final left = o.expectedAt == null ? null : (o.expectedAt!.difference(DateTime.now()).inSeconds / 60).ceil();
    final failed = o.status == OrderStatus.failed;
    return GlowCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (failed)
            Text(context.tr('status.${o.status}'), style: text.headlineSmall)
          else if (left != null && left > 0) ...[
            Text(context.tr('track.arriving'), style: TextStyle(color: SoftColors.muted)),
            Text(
              context.tr('track.min', {'n': left}),
              style: text.headlineLarge?.copyWith(fontWeight: FontWeight.w800),
            ),
          ] else
            Text(
              context.tr(o.status == OrderStatus.out ? 'track.soon' : 'status.${o.status}'),
              style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
            ),
          if (step >= 0) ...[
            const SizedBox(height: 4),
            Text(context.tr('track.say.${o.status}')),
            const SizedBox(height: 16),
            _Road(const [0.0, 0.18, 0.4, 0.68, 1.0][step]),
          ],
        ],
      ),
    );
  }
}

/// Line from the shop to the house; the bike stands [at] 0 to 1 of the way.
class _Road extends StatelessWidget {
  const _Road(this.at);
  final double at;

  @override
  Widget build(BuildContext context) {
    Widget end(IconData icon) => CircleAvatar(
      radius: 19,
      backgroundColor: SoftColors.shine,
      child: Icon(icon, size: 20, color: SoftColors.goldDark),
    );
    return ExcludeSemantics(
      child: SizedBox(
        height: 48,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: LinearProgressIndicator(
                value: at,
                minHeight: 5,
                borderRadius: BorderRadius.circular(3),
                color: SoftColors.goldDark,
                backgroundColor: SoftColors.line,
              ),
            ),
            Align(alignment: Alignment.centerLeft, child: end(Icons.storefront)),
            Align(alignment: Alignment.centerRight, child: end(Icons.home_rounded)),
            Align(
              alignment: Alignment(at * 2 - 1, 0),
              child: const CircleAvatar(
                radius: 24,
                backgroundColor: SoftColors.goldFill,
                child: Icon(Icons.delivery_dining, color: Colors.white, size: 28),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class DeliveryCodeCard extends StatelessWidget {
  const DeliveryCodeCard(this.code, {super.key});
  final String code;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(context.tr('orders.code'), style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 2),
                Text(context.tr('orders.codeHint'), style: TextStyle(color: SoftColors.muted, fontSize: 13)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Semantics(
            label: code.split('').join(' '),
            excludeSemantics: true,
            child: Row(
              children: [
                for (final d in code.split(''))
                  Container(
                    margin: const EdgeInsets.only(left: 5),
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
                    decoration: BoxDecoration(color: SoftColors.goldTint, borderRadius: BorderRadius.circular(10)),
                    child: Text(d, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// Every step from placing to delivery with its time.
class StepsCard extends StatelessWidget {
  const StepsCard(this.o, {super.key});
  final Order o;

  static const _icons = [Icons.receipt_long, Icons.thumb_up, Icons.inventory_2, Icons.delivery_dining, Icons.home];

  @override
  Widget build(BuildContext context) {
    final now = OrderStatus.flow.indexOf(o.status);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 4),
        child: Column(children: [for (var i = 0; i < OrderStatus.flow.length; i++) _step(context, i, now)]),
      ),
    );
  }

  Widget _step(BuildContext context, int i, int now) {
    final status = OrderStatus.flow[i];
    final done = i < now, current = i == now, last = i == OrderStatus.flow.length - 1;
    final at = i > now ? null : o.timeline.where((e) => e.toStatus == status).lastOrNull?.changedAt;
    final hint = at != null
        ? timeText(at)
        : last
        ? context.tr('track.atDoor')
        : null;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Column(
            children: [
              CircleAvatar(
                radius: 19,
                backgroundColor: done
                    ? const Color(0xFF2E7D32)
                    : current
                    ? SoftColors.goldFill
                    : SoftColors.sunken,
                child: Icon(_icons[i], size: 20, color: i <= now ? Colors.white : SoftColors.muted),
              ),
              if (!last) Expanded(child: Container(width: 3, color: done ? const Color(0xFF2E7D32) : SoftColors.line)),
            ],
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.tr('track.$status'),
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: current ? FontWeight.w800 : FontWeight.w600,
                      color: i > now ? SoftColors.muted : null,
                    ),
                  ),
                  if (hint != null) Text(hint, style: TextStyle(color: SoftColors.muted, fontSize: 13)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Delivered or cancelled, when, and how long it took.
class OutcomeCard extends StatelessWidget {
  const OutcomeCard(this.o, {super.key});
  final Order o;

  @override
  Widget build(BuildContext context) {
    final delivered = o.status == OrderStatus.delivered;
    final at = delivered ? o.deliveredAt : o.timeline.lastOrNull?.changedAt;
    final took = delivered && at != null && o.confirmedAt != null ? at.difference(o.confirmedAt!) : null;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Row(
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: delivered ? const Color(0xFF2E7D32) : const Color(0xFFC62828),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(delivered ? Icons.check : Icons.close, color: Colors.white, size: 30),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(context.tr('status.${o.status}'), style: Theme.of(context).textTheme.titleLarge),
                  Text(dateTimeText(at), style: TextStyle(color: SoftColors.muted, fontSize: 13)),
                  if (!delivered && o.cancelReason != null)
                    Text('${context.tr('reason')}: ${o.cancelReason}', style: const TextStyle(fontSize: 13)),
                ],
              ),
            ),
            if (took != null && took.inHours < 3)
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(context.tr('track.arrivedIn'), style: TextStyle(color: SoftColors.muted, fontSize: 13)),
                  Text(
                    context.tr('track.min', {'n': max(1, took.inMinutes)}),
                    style: TextStyle(color: SoftColors.good, fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class ShopCard extends StatelessWidget {
  const ShopCard(this.o, {super.key});
  final Order o;

  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
      leading: Icon(Icons.storefront, color: SoftColors.goldDark, size: 28),
      title: Text(o.shopName ?? '', style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(context.tr('track.yourShop')),
      trailing: o.shopMobile == null
          ? null
          : IconButton.filledTonal(
              tooltip: context.tr('call'),
              icon: const Icon(Icons.call),
              onPressed: () => launchUrl(Uri(scheme: 'tel', path: o.shopMobile)),
            ),
    ),
  );
}

class _TitledCard extends StatelessWidget {
  const _TitledCard(this.title, this.children);
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    ),
  );
}

class ItemsCard extends StatelessWidget {
  const ItemsCard(this.o, {super.key});
  final Order o;

  @override
  Widget build(BuildContext context) => _TitledCard(context.tr('cart.items'), [
    for (final l in o.items)
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: SizedBox.square(
                dimension: 54,
                child: ItemPicture(l.productName, l.imageUrl, egg: baseUnitOf(l.saleUnit) == 'EGG'),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l.productName, style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text(
                    '${l.unitCount} × ${context.tr('size.${l.saleUnit}')}',
                    style: TextStyle(color: SoftColors.muted, fontSize: 13),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(money(l.lineTotal), style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
        ),
      ),
  ]);
}

/// Label on the left, value at the right edge.
class _Row extends StatelessWidget {
  const _Row(this.label, this.value, {this.bold = false});
  final String label;
  final String value;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final style = bold ? const TextStyle(fontSize: 16, fontWeight: FontWeight.w800) : null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: style ?? TextStyle(color: SoftColors.muted)),
          const SizedBox(width: 16),
          Expanded(
            child: Text(value, textAlign: TextAlign.end, style: style),
          ),
        ],
      ),
    );
  }
}

class BillCard extends StatelessWidget {
  const BillCard(this.o, {super.key});
  final Order o;

  @override
  Widget build(BuildContext context) => _TitledCard(context.tr('track.bill'), [
    _Row(context.tr('cart.itemsTotal'), money(o.itemsTotal)),
    _Row(
      context.tr('cart.delivery'),
      o.deliveryCharge == 0 ? context.tr('shop.freeDelivery') : money(o.deliveryCharge),
    ),
    const Divider(height: 20),
    _Row(context.tr('total'), money(o.grandTotal), bold: true),
    const SizedBox(height: 2),
    Text(
      '${context.tr('pay.${o.paymentMethod}')} · ${context.tr('payst.${o.paymentStatus}')}',
      style: TextStyle(color: SoftColors.muted, fontSize: 13),
    ),
  ]);
}

/// Number, time, address and everything that happened with the order.
class OrderFactsCard extends StatelessWidget {
  const OrderFactsCard(this.o, {super.key});
  final Order o;

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 8),
          child: Column(
            children: [
              _Row(context.tr('track.number'), o.orderNo),
              _Row(context.tr('track.placedAt'), dateTimeText(o.confirmedAt)),
              _Row(context.tr('track.address'), o.deliveryAddress ?? '-'),
            ],
          ),
        ),
        ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 18),
          shape: const Border(),
          title: Text(context.tr('orders.history'), style: const TextStyle(fontSize: 14)),
          children: [
            for (final e in o.timeline.reversed)
              ListTile(
                dense: true,
                title: Text(context.tr('status.${e.toStatus}')),
                subtitle: e.reason == null ? null : Text(e.reason!),
                trailing: Text(dateTimeText(e.changedAt)),
              ),
          ],
        ),
      ],
    ),
  );
}
