import 'dart:async';

import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';

/// Online payment with Razorpay Checkout (FR-031).
///
/// 1. backend creates a Razorpay order for our order (/customer/orders/{id}/payments)
/// 2. Razorpay Checkout opens on the phone (UPI, card, net banking)
/// 3. the signed result goes back to the backend (/customer/payments/verify)
///
/// The order is already confirmed before payment (business rule), so a failed or
/// cancelled payment never cancels the order; the customer can pay again or pay
/// the shop at delivery. The Razorpay webhook also marks payments, so a payment
/// that succeeds while the phone loses network is still recorded.
Future<bool> payOnline(BuildContext context, int orderId) async {
  final api = context.api;
  final Map<String, dynamic> start;
  try {
    start = await api.post('/customer/orders/$orderId/payments') as Map<String, dynamic>;
  } catch (e) {
    if (context.mounted) showError(context, e);
    return false;
  }

  final done = Completer<Object?>();
  final rzp = Razorpay()
    ..on(Razorpay.EVENT_PAYMENT_SUCCESS, (PaymentSuccessResponse r) => done.complete(r))
    ..on(Razorpay.EVENT_PAYMENT_ERROR, (PaymentFailureResponse r) => done.complete(r))
    ..on(Razorpay.EVENT_EXTERNAL_WALLET, (ExternalWalletResponse r) => done.complete(r));
  try {
    rzp.open({
      'key': start['keyId'],
      'order_id': start['gatewayOrderId'],
      'amount': start['amountPaise'],
      'currency': start['currency'] ?? 'INR',
      'name': 'Farm2Home',
      'description': start['orderNo'],
      'retry': {'enabled': true, 'max_count': 2},
    });
    final result = await done.future.timeout(const Duration(minutes: 15));
    if (!context.mounted) return false;
    if (result is PaymentSuccessResponse) {
      final v = await api.post(
        '/customer/payments/verify',
        body: {
          'razorpayOrderId': result.orderId,
          'razorpayPaymentId': result.paymentId,
          'razorpaySignature': result.signature,
        },
      ) as Map<String, dynamic>;
      final paid = v['paymentStatus'] == 'PAID';
      if (context.mounted) showSnack(context, context.tr(paid ? 'pay.success' : 'pay.processing'));
      return paid;
    }
    if (result is PaymentFailureResponse) {
      showSnack(
        context,
        result.code == Razorpay.PAYMENT_CANCELLED ? context.tr('pay.cancelled') : context.tr('pay.failed'),
      );
    }
    return false;
  } on TimeoutException {
    return false;
  } on ApiException catch (e) {
    // verify failed: the webhook will still settle it; tell the customer to check shortly
    if (context.mounted) showSnack(context, e.isNetwork ? context.tr('pay.processing') : e.displayMessage);
    return false;
  } finally {
    rzp.clear();
  }
}

/// "Pay now" card for an unpaid online order.
class PayNowCard extends StatefulWidget {
  const PayNowCard({super.key, required this.order, required this.onPaid});
  final Order order;
  final VoidCallback onPaid;

  @override
  State<PayNowCard> createState() => _PayNowCardState();
}

class _PayNowCardState extends State<PayNowCard> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) => Card(
    color: Theme.of(context).colorScheme.tertiaryContainer,
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(context.tr('pay.pending', {'amt': money(widget.order.grandTotal)})),
          const SizedBox(height: 8),
          FilledButton.icon(
            icon: const Icon(Icons.payment),
            label: Text(context.tr('pay.now')),
            onPressed: _busy
                ? null
                : () async {
                    setState(() => _busy = true);
                    await payOnline(context, widget.order.id);
                    if (!mounted) return;
                    setState(() => _busy = false);
                    widget.onPaid();
                  },
          ),
        ],
      ),
    ),
  );
}
