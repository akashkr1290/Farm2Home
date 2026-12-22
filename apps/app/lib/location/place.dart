import 'package:edids_core/edids_core.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

/// A PIN code, village or town found by the backend.
class Place {
  Place.fromJson(Map<String, dynamic> j)
    : name = j['name'] as String,
      point = LatLng(asDouble(j['latitude']), asDouble(j['longitude']));

  final String name;
  final LatLng point;
}

Future<List<Place>> searchPlaces(ApiClient api, String text) async =>
    asList(await api.get('/geo/search', query: {'q': text}), Place.fromJson);

/// A PIN code area is rarely wider than this, so a point farther away is probably a mistake.
const _farKm = 40.0;

/// Warns when [point] is far from [pincode], such as when the owner adds a shop from another city.
/// Returns true to go on saving. A PIN code that cannot be found never blocks saving.
Future<bool> confirmNearPincode(BuildContext context, String pincode, LatLng point) async {
  final List<Place> places;
  try {
    places = await searchPlaces(context.api, pincode);
  } catch (_) {
    return true;
  }
  if (places.isEmpty || !context.mounted) return true;
  final km = places
      .map((p) => const Distance().as(LengthUnit.Kilometer, p.point, point))
      .reduce((a, b) => a < b ? a : b);
  if (km <= _farKm) return true;
  return confirmLocation(context, context.tr('loc.farBody', {'km': km.round().toString(), 'pin': pincode}));
}

/// Asks about a location that may be wrong. Returns true to save it as it is.
Future<bool> confirmLocation(BuildContext context, String question) async {
  final go = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(context.tr('loc.farTitle')),
      content: Text(question),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, true), child: Text(context.tr('loc.saveAnyway'))),
        FilledButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('loc.fix'))),
      ],
    ),
  );
  return go ?? false;
}
