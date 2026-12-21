import 'package:edids_core/src/i18n/strings.dart' as core;
import 'package:farm2home_business/strings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every Business App text has a Hindi version', () {
    final missing = businessEn.keys.where((k) => !businessHi.containsKey(k) && !core.hi.containsKey(k)).toList();
    expect(missing, isEmpty);
  });

  test('shared texts are translated', () {
    expect(core.en.keys.where((k) => !core.hi.containsKey(k)), isEmpty);
  });
}
