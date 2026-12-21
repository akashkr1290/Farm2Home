import 'package:edids_core/edids_core.dart';
import 'package:farm2home_customer/customer_state.dart';
import 'package:flutter_test/flutter_test.dart';

Availability _av(int stock) => Availability.fromJson({
      'serviceable': true,
      'minOrderValue': 50,
      'deliveryCharge': 20,
      'freeDeliveryAbove': 200,
      'products': [
        {'productId': 1, 'name': 'Tray', 'saleUnit': 'TRAY_30', 'unitSize': 30, 'price': 180, 'availableUnits': stock},
        {'productId': 2, 'name': 'Pack 6', 'saleUnit': 'PACK_6', 'unitSize': 6, 'price': 42, 'availableUnits': 10},
      ],
    });

void main() {
  test('delivery charge, free delivery threshold and minimum order', () {
    final small = Bill([CartLine(_av(5).products[1], 1)], _av(5));
    expect(small.itemsTotal, 42);
    expect(small.belowMinimum, isTrue);
    expect(small.deliveryCharge, 20);

    final mid = Bill([CartLine(_av(5).products[0], 1)], _av(5));
    expect(mid.grandTotal, 200); // 180 + 20

    final big = Bill([CartLine(_av(5).products[0], 1), CartLine(_av(5).products[1], 1)], _av(5));
    expect(big.itemsTotal, 222);
    expect(big.deliveryCharge, 0); // free at 200 and above, same as backend
  });

  test('cart line flags more units than live stock', () {
    final av = _av(1);
    expect(Bill([CartLine(av.products[0], 2)], av).stockOk, isFalse);
    expect(Bill([CartLine(av.products[0], 1)], av).stockOk, isTrue);
  });
}
