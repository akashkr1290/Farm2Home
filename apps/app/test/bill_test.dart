import 'package:edids_core/edids_core.dart';
import 'package:farm2home/customer_state.dart';
import 'package:flutter_test/flutter_test.dart';

/// Desi eggs in all sizes, and the number of them left in the shop.
Availability _av(int eggs) => Availability.fromJson({
  'serviceable': true,
  'minOrderValue': 50,
  'deliveryCharge': 20,
  'freeDeliveryAbove': 200,
  'products': [
    {
      'productId': 1,
      'name': 'Desi egg',
      'availableEggs': eggs,
      'sizes': [
        {'saleUnit': 'PIECE', 'unitSize': 1, 'price': 8},
        {'saleUnit': 'PACK_6', 'unitSize': 6, 'price': 42},
        {'saleUnit': 'PACK_12', 'unitSize': 12, 'price': 80},
        {'saleUnit': 'TRAY_30', 'unitSize': 30, 'price': 180},
      ],
    },
  ],
});

class _NoApi extends Fake implements ApiClient {}

Bill _bill(Map<String, int> cart, {int eggs = 100}) {
  final st = CustomerState(_NoApi());
  cart.forEach((unit, n) => st.setQty(1, unit, n));
  return Bill(st.lines(_av(eggs)), _av(eggs));
}

void main() {
  test('delivery charge, free delivery threshold and minimum order', () {
    final small = _bill({'PACK_6': 1});
    expect(small.itemsTotal, 42);
    expect(small.belowMinimum, isTrue);
    expect(small.deliveryCharge, 20);
    expect(_bill({'TRAY_30': 1}).grandTotal, 200); // 180 + 20

    final big = _bill({'TRAY_30': 1, 'PACK_6': 1});
    expect(big.itemsTotal, 222);
    expect(big.deliveryCharge, 0); // free at 200 and above, same as backend
  });

  test('all sizes of a variety share its eggs', () {
    expect(_bill({'TRAY_30': 1}, eggs: 25).stockOk, isFalse);
    expect(_bill({'PACK_12': 2, 'PIECE': 1}, eggs: 25).stockOk, isTrue);
    expect(_bill({'PACK_12': 2, 'PIECE': 2}, eggs: 25).stockOk, isFalse);
  });

  test('what the shop does not have is not part of the bill', () {
    final bill = _bill({'PACK_6': 2}, eggs: 0);
    expect(bill.lines, isEmpty);
    expect(bill.missing, hasLength(1));
    expect(bill.itemsTotal, 0);
    expect(bill.belowMinimum, isTrue);
  });
}
