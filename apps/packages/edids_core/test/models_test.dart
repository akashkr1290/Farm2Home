import 'package:edids_core/edids_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('order parses backend JSON, money as numbers and UTC times', () {
    final o = Order.fromJson({
      'id': 7,
      'orderNo': 'ORD-20261221-0007',
      'customerId': 3,
      'retailerId': 2,
      'status': 'OUT_FOR_DELIVERY',
      'paymentMethod': 'ONLINE',
      'paymentStatus': 'PENDING',
      'itemsTotal': 180,
      'deliveryCharge': 20.0,
      'grandTotal': 200,
      'deliveryCode': '4821',
      'confirmedAt': '2026-12-21T10:00:00',
      'items': [
        {'productId': 1, 'productName': 'Tray 30', 'unitCount': 1, 'eggQty': 30, 'unitPrice': 180, 'lineTotal': 180},
      ],
      'timeline': [
        {'toStatus': 'CONFIRMED', 'changedAt': '2026-12-21T10:00:00'},
      ],
    });
    expect(o.grandTotal, 200.0);
    expect(o.items.single.eggQty, 30);
    expect(o.isOpen, isTrue);
    expect(o.needsOnlinePayment, isTrue);
    expect(o.confirmedAt!.toUtc(), DateTime.utc(2026, 12, 21, 10));
  });

  test('retailer next status follows the backend transitions', () {
    expect(OrderStatus.retailerNext(OrderStatus.confirmed), OrderStatus.accepted);
    expect(OrderStatus.retailerNext(OrderStatus.out), OrderStatus.delivered);
    expect(OrderStatus.retailerNext(OrderStatus.failed), OrderStatus.out);
    expect(OrderStatus.retailerNext(OrderStatus.delivered), isNull);
  });

  test('availability with products', () {
    final a = Availability.fromJson({
      'serviceable': true,
      'retailerId': 2,
      'shopName': 'Ram Eggs',
      'distanceKm': 1.2,
      'minOrderValue': 50,
      'deliveryCharge': 20,
      'freeDeliveryAbove': 200,
      'products': [
        {
          'productId': 1,
          'name': 'Tray',
          'nameHi': 'ट्रे',
          'availableEggs': 25,
          'sizes': [
            {'saleUnit': 'TRAY_30', 'unitSize': 30, 'price': 180},
          ],
        },
      ],
    });
    expect(a.products.single.localName(true), 'ट्रे');
    expect(a.products.single.availableEggs, 25);
    expect(a.products.single.sizes.single.price, 180);
  });

  test('dispatch totals and discrepancy', () {
    final d = Dispatch.fromJson({
      'id': 1,
      'dispatchNo': 'DSP-1',
      'retailerId': 2,
      'shopName': 'Ram Eggs',
      'status': 'PARTIALLY_RECEIVED',
      'items': [
        {
          'id': 1,
          'batchId': 1,
          'batchCode': 'B1',
          'productId': 1,
          'productName': 'Tray',
          'dispatchedQty': 300,
          'receivedQty': 290,
          'damagedQty': 10,
          'shortQty': 0,
        },
        {'id': 2, 'batchId': 2, 'batchCode': 'B2', 'productId': 1, 'productName': 'Tray', 'dispatchedQty': 60},
      ],
    });
    expect(d.totalQty, 360);
    expect(d.items.first.hasDiscrepancy, isTrue);
    expect(d.items.last.hasDiscrepancy, isFalse);
  });

  test('api error keeps first field error', () {
    final e = ApiException.fromBody(400, {
      'code': 'VALIDATION_FAILED',
      'message': 'Invalid input',
      'details': [
        {'field': 'mobile', 'message': 'must be a valid 10-digit mobile'},
      ],
    });
    expect(e.displayMessage, 'mobile: must be a valid 10-digit mobile');
    expect(ApiException.network().isNetwork, isTrue);
  });

  test('formatting', () {
    expect(money(180), '₹180');
    expect(money(180.5), '₹180.50');
    expect(isoDate(DateTime(2026, 1, 5)), '2026-01-05');
    expect(mobileRegex.hasMatch('9876543210'), isTrue);
    expect(mobileRegex.hasMatch('5876543210'), isFalse);
  });

  test('order address gives a clean text and a Google Maps route', () {
    Order order(Object? address) => Order.fromJson({
      'id': 1,
      'orderNo': 'A1',
      'retailerId': 2,
      'status': 'CONFIRMED',
      'paymentMethod': 'COD',
      'paymentStatus': 'PENDING',
      'itemsTotal': 1,
      'deliveryCharge': 0,
      'grandTotal': 1,
      'deliveryAddress': address,
    });
    final o = order('House 1, Town, 800001 [25.6100000,85.1400000]');
    expect(o.deliveryAddress, 'House 1, Town, 800001');
    expect(o.routeUrl.toString(), 'https://www.google.com/maps/dir/?api=1&destination=25.61%2C85.14');
    final hidden = order('(hidden)');
    expect(hidden.deliveryAddress, '(hidden)');
    expect(hidden.routeUrl, isNull);
  });
}
