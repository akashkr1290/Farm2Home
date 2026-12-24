import 'dart:async';

import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import 'orders_screen.dart';

/// Slim strip with the status of the newest open order; takes no space when there is none.
class ActiveOrders extends StatefulWidget {
  const ActiveOrders({super.key, required this.onShowAll});

  /// Opens the list when more than one order is open.
  final VoidCallback onShowAll;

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
  Widget build(BuildContext context) => AnimatedSize(
    duration: const Duration(milliseconds: 250),
    curve: Curves.easeOut,
    alignment: Alignment.bottomCenter,
    child: _open.isEmpty
        ? const SizedBox(width: double.infinity)
        : Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: _Strip(
              _open.first,
              more: _open.length - 1,
              onTap: _open.length > 1 ? widget.onShowAll : () => _openOrder(_open.first),
            ),
          ),
  );
}

class _Strip extends StatelessWidget {
  const _Strip(this.o, {required this.more, required this.onTap});
  final OrderSummary o;
  final int more;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final step = OrderStatus.flow.indexOf(o.status);
    return Glass(
      radius: 18,
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 44,
              child: Row(
                children: [
                  const SizedBox(width: 14),
                  Icon(Icons.delivery_dining, size: 22, color: SoftColors.goldDark),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      o.summary ?? o.orderNo,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(width: 8),
                  StatusChip(o.status),
                  if (more > 0)
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: Text('+$more', style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  const Icon(Icons.chevron_right, size: 20),
                  const SizedBox(width: 8),
                ],
              ),
            ),
            if (step >= 0)
              LinearProgressIndicator(
                value: (step + 1) / OrderStatus.flow.length,
                minHeight: 3,
                color: SoftColors.gold,
                backgroundColor: SoftColors.line,
              ),
          ],
        ),
      ),
    );
  }
}
