import 'package:latlong2/latlong.dart';

final _patterns = [
  RegExp(r'!3d(-?\d+\.\d+)!4d(-?\d+\.\d+)'), // the pin of a Google Maps place link
  RegExp(r'[?&](?:q|query|ll|destination)=(-?\d+\.\d+)(?:,|%2C)\s*\+?(-?\d+\.\d+)', caseSensitive: false),
  RegExp(r'@(-?\d+\.\d+),(-?\d+\.\d+)'), // the middle of a Google Maps view
  RegExp(r'^\s*\(?(-?\d+\.\d+)\s*,\s*(-?\d+\.\d+)\)?\s*$'), // copied coordinates
];

/// Reads "24.8867, 85.5436" or a full Google Maps link; null for anything else.
LatLng? parseLocation(String text) {
  for (final p in _patterns) {
    final m = p.firstMatch(text);
    if (m == null) continue;
    final lat = double.parse(m.group(1)!), lng = double.parse(m.group(2)!);
    if (lat.abs() <= 90 && lng.abs() <= 180) return LatLng(lat, lng);
  }
  return null;
}
