import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../owner/batch_requests_screen.dart';
import '../owner/orders_screen.dart';
import '../owner/shops_cash.dart';
import '../retailer/batch_requests_screen.dart';
import '../retailer/orders_screen.dart';
import 'complaints_screen.dart';
import 'shop_cash.dart';

/// Notifications of the shop and the farm; a tap opens what the message is about.
class BusinessNotifications extends StatelessWidget {
  const BusinessNotifications({super.key});

  static Widget? _screen(AppNotification n, {required bool shop}) => switch (n.refType) {
    'ORDER' => shop ? RetailerOrderDetail(orderId: n.refId!) : OwnerOrderDetail(orderId: n.refId!),
    'BATCH_REQUEST' => shop ? const ShopBatchRequestsScreen() : OwnerBatchRequestDetail(requestId: n.refId!),
    'COMPLAINT' => ComplaintDetailScreen(n.refId!),
    'SHOP_CASH' => shop ? const ShopCashScreen() : const ShopsCashScreen(),
    _ => null,
  };

  @override
  Widget build(BuildContext context) => NotificationsScreen(
    onOpen: (context, n) {
      final screen = n.refId == null ? null : _screen(n, shop: context.sessions.current!.isRetailer);
      if (screen != null) Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    },
  );
}
