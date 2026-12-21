import 'package:edids_core/edids_core.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';

/// Current phone location, or null with a message when GPS is off or not allowed.
Future<Position?> currentPosition(BuildContext context) async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) {
      if (context.mounted) showSnack(context, context.tr('gps.off'));
      await Geolocator.openLocationSettings();
      return null;
    }
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
    if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
      if (context.mounted) showSnack(context, context.tr('gps.denied'));
      return null;
    }
    return await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 20)),
    );
  } catch (_) {
    if (context.mounted) showSnack(context, context.tr('gps.failed'));
    return null;
  }
}
