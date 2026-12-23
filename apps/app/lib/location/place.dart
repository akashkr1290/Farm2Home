import 'package:edids_core/edids_core.dart';
import 'package:latlong2/latlong.dart';

/// One line of the search list.
class Place {
  Place.fromJson(Map<String, dynamic> j)
    : id = asStr(j['id']),
      name = j['name'] as String,
      area = asStr(j['area']) ?? '',
      point = j['latitude'] == null ? null : LatLng(asDouble(j['latitude']), asDouble(j['longitude'])),
      rough = j['rough'] == true;

  /// Google's id; the point then comes from [placeSpot].
  final String? id;
  final String name;
  final String area;
  final LatLng? point;

  /// The point is only somewhere near the village; the user has to bring the pin to the right place.
  final bool rough;
}

/// A chosen point with the address found for it.
class Spot {
  const Spot(this.point, {this.name = '', this.area = '', this.pincode = ''});

  Spot.fromJson(Map<String, dynamic> j)
    : point = LatLng(asDouble(j['latitude']), asDouble(j['longitude'])),
      name = asStr(j['name']) ?? '',
      area = asStr(j['area']) ?? '',
      pincode = asStr(j['pincode']) ?? '';

  /// OpenStreetMap gives one long name, such as "Hisua, Nawada, Bihar, 805103, India".
  factory Spot.fromLongName(LatLng point, String text) {
    final parts = text.split(',').map((p) => p.trim()).where((p) => p.isNotEmpty).toList();
    final pin = parts.where(pincodeRegex.hasMatch).firstOrNull ?? '';
    final names = parts.where((p) => !pincodeRegex.hasMatch(p));
    return Spot(point, name: names.firstOrNull ?? '', area: names.skip(1).join(', '), pincode: pin);
  }

  final LatLng point;

  /// Village or town.
  final String name;
  final String area;
  final String pincode;
}

Future<List<Place>> searchPlaces(
  ApiClient api,
  String text, {
  required bool google,
  required String session,
  required String lang,
}) async => asList(
  await api.get('/geo/search', query: {'q': text, 'google': '$google', 'session': session, 'lang': lang}),
  Place.fromJson,
);

/// Our own list of villages: free, so it is asked on every letter.
Future<List<Place>> searchVillages(ApiClient api, String text) async =>
    asList(await api.get('/geo/villages', query: {'q': text}), Place.fromJson);

Future<Spot> placeSpot(ApiClient api, String id, {required String session, required String lang}) async =>
    Spot.fromJson(await api.get('/geo/places/$id', query: {'session': session, 'lang': lang}) as Map<String, dynamic>);

/// Village and PIN code of a point (only with Google).
Future<Spot> addressAt(ApiClient api, LatLng p, {required String lang}) async => Spot.fromJson(
  await api.get('/geo/address', query: {'lat': '${p.latitude}', 'lng': '${p.longitude}', 'lang': lang})
      as Map<String, dynamic>,
);

/// Whether any shop delivers to this point.
Future<bool> hasService(ApiClient api, LatLng p) async => asBool(
  (await api.get('/geo/service', query: {'lat': '${p.latitude}', 'lng': '${p.longitude}'}) as Map)['available'],
);
