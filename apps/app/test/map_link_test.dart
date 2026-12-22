import 'package:farm2home/location/map_link.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reads coordinates and Google Maps links', () {
    for (final text in [
      '24.8867, 85.5436',
      '(24.8867,85.5436)',
      'https://www.google.com/maps?q=24.8867,85.5436',
      'https://www.google.com/maps/search/?api=1&query=24.8867%2C85.5436',
      'https://www.google.com/maps/@24.8867,85.5436,15z',
      'https://www.google.com/maps/place/Shop/@24.1,85.1,15z/data=!3d24.8867!4d85.5436',
    ]) {
      final p = parseLocation(text);
      expect((p?.latitude, p?.longitude), (24.8867, 85.5436), reason: text);
    }
    for (final text in ['805110', 'Hisua, Nawada', '124.5, 85.1', 'https://maps.app.goo.gl/abc']) {
      expect(parseLocation(text), isNull, reason: text);
    }
  });
}
