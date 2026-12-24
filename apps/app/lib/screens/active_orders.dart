import 'dart:async';

import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import 'orders_screen.dart';

/// Status of the customer's open orders on the first screen; takes no space when there are none.
class ActiveOrders extends StatefulWidget {
  const ActiveOrders({super.key});

  @override
  State<ActiveOrders> createState() => ActiveOrdersState();
}

class ActiveOrdersState extends State<ActiveOrders> {
  List<OrderSummary> _open = const [];
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    reload();
    _poll = Timer.periodic(const Duration(seconds: 30), (_) => reload());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> reload() async {
    try {
      final f = await context.api.getCached(
        '/customer/orders',
        (j) => asList(j, OrderSummary.fromJson),
        query: {'size': 20},
      );
      if (mounted) setState(() => _open = f.data.where((o) => OrderStatus.open.contains(o.status)).toList());
    } on ApiException {
      // keep the last known status; the next round tries again
    }
  }

  Future<void> _openOrder(OrderSummary o) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => OrderDetailScreen(orderId: o.id)));
    await reload();
  }

  @override
  Widget build(BuildContext context) =>
      Column(children: [for (final o in _open.take(2)) _ActiveOrder(o, onTap: () => _openOrder(o))]);
}

class _ActiveOrder extends StatelessWidget {
  const _ActiveOrder(this.o, {required this.onTap});
  final OrderSummary o;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final step = OrderStatus.flow.indexOf(o.status);
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
          child: Row(
            children: [
              Icon(Icons.delivery_dining, size: 30, color: SoftColors.goldDark),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            o.summary ?? o.orderNo,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        const SizedBox(width: 8),
                        StatusChip(o.status),
                      ],
                    ),
                    if (step >= 0) ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          for (var i = 0; i < OrderStatus.flow.length; i++)
                            Expanded(
                              child: Container(
                                height: 5,
                                margin: const EdgeInsets.only(right: 4),
                                decoration: BoxDecoration(
                                  color: i <= step ? SoftColors.gold : SoftColors.line,
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}
