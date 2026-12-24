import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

/// Number, status, problem and answer of a complaint, for every role.
class ComplaintCard extends StatelessWidget {
  const ComplaintCard(this.c, {super.key, this.showShop = false, this.onTap});
  final Complaint c;
  final bool showShop;
  final VoidCallback? onTap;

  /// "2 new eggs" or "₹12 back".
  static String result(BuildContext context, Complaint c) => switch (c.decision) {
    'NEW_EGGS' => context.tr('cmp.getEggs', {'n': qtyText(context, c.eggQty, c.baseUnit)}),
    'MONEY_BACK' => context.tr('cmp.getMoney', {'amt': money(c.refundAmount)}),
    _ => '',
  };

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(color: SoftColors.muted);
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      context.tr('cmp.no', {'no': c.complaintNo}),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  StatusChip(c.toHandOver ? 'WORKING' : c.status, prefix: 'cmpst'),
                ],
              ),
              Text(
                '${context.tr('cmp.p.${c.problem}')} · ${qtyText(context, c.eggQty, c.baseUnit)} · ${c.productName}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              Text([c.orderNo, if (showShop) c.shopName, dateTimeText(c.createdAt)].join(' · '), style: muted),
              if (c.customerOrders != null)
                Text(
                  context.tr('cmp.customer', {
                    'name': c.customerName,
                    'orders': c.customerOrders,
                    'n': c.customerComplaints,
                  }),
                  style: muted,
                ),
              const SizedBox(height: 4),
              Text('“${c.description}”'),
              if (c.decision != null) ...[
                const SizedBox(height: 4),
                Text(
                  '${result(context, c)} · ${context.tr(c.settledAt == null ? 'cmp.waiting' : 'cmp.given')}',
                  style: TextStyle(color: SoftColors.good, fontWeight: FontWeight.w700),
                ),
              ],
              if (c.ownerNote != null) Text(context.tr('cmp.ownerSays', {'text': c.ownerNote})),
            ],
          ),
        ),
      ),
    );
  }
}
