import 'package:farm2home/location/map_view.dart';
import 'package:farm2home/location/place.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  test('reads village, area and PIN code from a long OpenStreetMap name', () {
    final s = Spot.fromLongName(const LatLng(24.8, 85.4), 'Hisua, Nawada, Bihar, 805103, India');
    expect((s.name, s.area, s.pincode), ('Hisua', 'Nawada, Bihar, India', '805103'));
    final pin = Spot.fromLongName(const LatLng(24.8, 85.4), '805110, Nawada, Bihar');
    expect((pin.name, pin.pincode), ('Nawada', '805110'));
  });

  test('zoom shows the whole delivery circle', () {
    for (final km in [0.5, 3.0, 25.0]) {
      final zoom = zoomForRadius(24.8, km, 120);
      expect(km * 1000 / metresPerPixel(24.8, zoom), closeTo(120, 0.5));
    }
  });
}
