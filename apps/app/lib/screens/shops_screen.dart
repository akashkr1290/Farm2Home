import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../customer_state.dart';

String _short(BuildContext context, double km, String eta, double charge) => [
  context.tr('shop.km', {'km': km.toStringAsFixed(1)}),
  eta,
  if (charge > 0) context.tr('shop.charge', {'amt': money(charge)}) else context.tr('shop.freeDelivery'),
].join(' · ');

/// The shop that delivers, in one line. A tap opens its details; the button lets the customer take another shop.
class ShopStrip extends StatelessWidget {
  const ShopStrip(this.av, {super.key, this.onChanged});
  final Availability av;

  /// After the customer went to the list of shops and came back.
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) => GlowCard(
    margin: const EdgeInsets.fromLTRB(16, 4, 16, 6),
    padding: EdgeInsets.zero,
    child: Material(
      type: MaterialType.transparency,
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => ShopDetailsScreen(av.retailerId!, name: av.shopName ?? '')),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
            child: Row(
              children: [
                Icon(Icons.storefront, color: SoftColors.goldDark),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${av.shopName ?? ''} ›',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                      ),
                      Text(
                        _short(context, av.distanceKm ?? 0, av.expectedDelivery ?? '', av.deliveryCharge ?? 0),
                        style: TextStyle(fontSize: 12.5, color: SoftColors.muted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  style: TextButton.styleFrom(
                    backgroundColor: SoftColors.shine.withValues(alpha: 0.88),
                    foregroundColor: SoftColors.goldDark,
                    minimumSize: const Size(0, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                  onPressed: () async {
                    await Navigator.push(context, MaterialPageRoute(builder: (_) => ChooseShopScreen(av.retailerId)));
                    onChanged?.call();
                  },
                  child: Text(context.tr('shop.change'), style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// Tells the customer when the chosen shop cannot deliver now and the nearest one is shown instead.
class OtherShopNote extends StatelessWidget {
  const OtherShopNote(this.av, {super.key});
  final Availability av;

  @override
  Widget build(BuildContext context) {
    final chosen = CustomerScope.of(context).shopId;
    if (chosen == null || chosen == av.retailerId) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: SoftColors.goldTint, borderRadius: BorderRadius.circular(16)),
      child: Text(context.tr('shop.notNow', {'shop': av.shopName ?? ''})),
    );
  }
}

Future<Fetched<List<Shop>>> _loadShops(BuildContext context) => context.api.getCached(
  '/customer/shops',
  (j) => asList(j, Shop.fromJson),
  query: {'addressId': CustomerScope.read(context).selected!.id},
);

/// Shops that deliver to the chosen address, nearest first.
class ChooseShopScreen extends StatelessWidget {
  const ChooseShopScreen(this.currentId, {super.key});
  final int? currentId;

  @override
  Widget build(BuildContext context) {
    final st = CustomerScope.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('shop.choose'))),
      body: AsyncView<List<Shop>>(
        load: () => _loadShops(context),
        isEmpty: (l) => l.isEmpty,
        emptyText: context.tr('shop.notServiceable'),
        builder: (context, shops) => ListView(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 24),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: Text(
                context.tr('shop.chooseHint', {'place': st.selected!.shortName}),
                style: TextStyle(color: SoftColors.muted),
              ),
            ),
            for (final (i, s) in shops.indexed) _tile(context, s, nearest: i == 0),
          ],
        ),
      ),
    );
  }

  Widget _tile(BuildContext context, Shop s, {required bool nearest}) {
    final chosen = s.id == currentId;
    return Card(
      color: chosen ? SoftColors.goldTint : null,
      child: ListTile(
        enabled: s.open,
        leading: Icon(Icons.storefront, color: s.open ? SoftColors.goldDark : SoftColors.muted, size: 28),
        title: Text.rich(
          TextSpan(
            text: s.name,
            style: const TextStyle(fontWeight: FontWeight.w700),
            children: [
              if (nearest)
                TextSpan(
                  text: '  ${context.tr('shop.nearest')}',
                  style: TextStyle(fontSize: 12, color: SoftColors.good),
                ),
            ],
          ),
        ),
        subtitle: Text(
          [
            [
              if (s.rating != null) '★ ${s.rating!.toStringAsFixed(1)}',
              _short(context, s.distanceKm, s.expectedDelivery, s.deliveryCharge),
            ].join(' · '),
            if (!s.open)
              context.tr('shop.closedNow', {'time': clockText(s.openingTime)})
            else if (!s.inStock)
              context.tr('shop.outOfStock'),
          ].join('\n'),
        ),
        trailing: chosen ? Icon(Icons.check_circle, color: SoftColors.good) : const Icon(Icons.chevron_right),
        onTap: () {
          // the nearest shop is the normal choice, so the app may pick another one when it is empty or closed
          CustomerScope.read(context).chooseShop(nearest ? null : s.id);
          Navigator.pop(context);
        },
      ),
    );
  }
}

/// Everything about one shop, with a call for bulk orders.
class ShopDetailsScreen extends StatelessWidget {
  const ShopDetailsScreen(this.id, {super.key, required this.name});
  final int id;
  final String name;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('shop.details'))),
    body: AsyncView<List<Shop>>(
      load: () async {
        final f = await _loadShops(context);
        return Fetched(f.data.where((s) => s.id == id).toList(), offlineSince: f.offlineSince);
      },
      isEmpty: (l) => l.isEmpty,
      emptyText: context.tr('shop.notServiceable'),
      builder: (context, l) => _details(context, l.first),
    ),
  );

  Widget _details(BuildContext context, Shop s) {
    void call() => launchUrl(Uri(scheme: 'tel', path: s.mobile));
    String big(String t) => t.isEmpty ? t : t[0].toUpperCase() + t.substring(1);
    Widget row(IconData icon, String title, String text) => ListTile(
      leading: SoftIcon(icon, size: 42),
      title: Text(big(title), style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(big(text)),
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 24),
      children: [
        GlowCard(
          child: Row(
            children: [
              const SoftIcon(Icons.storefront, size: 56),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.name, style: Theme.of(context).textTheme.titleLarge),
                    Text.rich(
                      TextSpan(
                        text: s.open
                            ? context.tr('shop.openNow')
                            : context.tr('shop.closedNow', {'time': clockText(s.openingTime)}),
                        style: TextStyle(color: s.open ? SoftColors.good : SoftColors.bad, fontWeight: FontWeight.w700),
                        children: [
                          if (s.rating != null)
                            TextSpan(
                              text: '  ★ ${s.rating!.toStringAsFixed(1)}',
                              style: TextStyle(color: SoftColors.ink),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Card(
          child: Column(
            children: [
              row(
                Icons.two_wheeler,
                context.tr('shop.distance', {'km': s.distanceKm.toStringAsFixed(1)}),
                context.tr('shop.comesIn', {'eta': s.expectedDelivery}),
              ),
              row(
                Icons.payments_outlined,
                s.deliveryCharge > 0
                    ? context.tr('shop.charge', {'amt': money(s.deliveryCharge)})
                    : context.tr('shop.freeDelivery'),
                [
                  if (s.deliveryCharge > 0 && s.freeDeliveryAbove > 0)
                    context.tr('shop.freeAbove', {'amt': money(s.freeDeliveryAbove)}),
                  if (s.minOrderValue > 0) context.tr('shop.minOrder', {'amt': money(s.minOrderValue)}),
                ].join(' · '),
              ),
              row(
                Icons.schedule,
                context.tr('shop.hours'),
                '${clockText(s.openingTime)} – ${clockText(s.closingTime)}',
              ),
              row(Icons.place_outlined, context.tr('track.address'), s.address),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: call,
                  icon: const Icon(Icons.call),
                  label: Text(context.tr('shop.call')),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => launchUrl(s.routeUrl, mode: LaunchMode.externalApplication),
                  icon: const Icon(Icons.directions),
                  label: Text(context.tr('shop.route')),
                ),
              ),
            ],
          ),
        ),
        Card(
          color: SoftColors.goldTint,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const SoftIcon(Icons.celebration_outlined, size: 42),
                    const SizedBox(width: 12),
                    Expanded(child: Text(context.tr('shop.bulk'), style: Theme.of(context).textTheme.titleMedium)),
                  ],
                ),
                const SizedBox(height: 10),
                Text(context.tr('shop.bulkHint')),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: call,
                  icon: const Icon(Icons.call),
                  label: Text(context.tr('shop.bulkCall')),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
