import 'package:edids_core/src/i18n/strings.dart' as core;
import 'package:farm2home_customer/strings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every Customer App text has a Hindi version', () {
    final missing = customerEn.keys.where((k) => !customerHi.containsKey(k) && !core.hi.containsKey(k)).toList();
    expect(missing, isEmpty);
  });
}
