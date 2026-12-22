import 'package:edids_core/edids_core.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// Map settings from the backend, so the map provider can change without a new APK.
class MapConfig {
  MapConfig.fromJson(Map<String, dynamic> j)
    : tileUrl = j['tileUrl'] as String,
      attribution = j['attribution'] as String,
      center = LatLng(asDouble(j['centerLatitude']), asDouble(j['centerLongitude']));

  final String tileUrl;
  final String attribution;
  final LatLng center;

  static Future<MapConfig> load(ApiClient api) async =>
      MapConfig.fromJson(await api.get('/geo/config') as Map<String, dynamic>);
}

/// Map with a pin fixed in the middle; the tip of the pin is the chosen point.
class PinMap extends StatelessWidget {
  const PinMap({
    super.key,
    required this.config,
    required this.controller,
    required this.center,
    required this.zoom,
    required this.onReady,
    this.interaction = InteractiveFlag.all & ~InteractiveFlag.rotate,
    this.onMovedByHand,
  });

  final MapConfig config;
  final MapController controller;
  final LatLng center;
  final double zoom;
  final int interaction;
  final VoidCallback onReady;
  final VoidCallback? onMovedByHand;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      FlutterMap(
        mapController: controller,
        options: MapOptions(
          initialCenter: center,
          initialZoom: zoom,
          minZoom: 5,
          maxZoom: 19,
          interactionOptions: InteractionOptions(flags: interaction),
          onMapReady: onReady,
          onPositionChanged: (_, byHand) {
            if (byHand) onMovedByHand?.call();
          },
        ),
        children: [
          TileLayer(urlTemplate: config.tileUrl, userAgentPackageName: 'com.farm2home.farm2home', maxNativeZoom: 19),
        ],
      ),
      const IgnorePointer(
        child: Center(
          child: Padding(
            padding: EdgeInsets.only(bottom: 44),
            child: Icon(Icons.location_on, size: 48, color: Color(0xFFC62828)),
          ),
        ),
      ),
      Positioned(
        right: 0,
        bottom: 0,
        child: GestureDetector(
          onTap: () =>
              launchUrl(Uri.parse('https://www.openstreetmap.org/copyright'), mode: LaunchMode.externalApplication),
          child: Container(
            color: Colors.white70,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            child: Text(
              config.attribution,
              style: const TextStyle(fontSize: 11, color: Colors.black87, decoration: TextDecoration.underline),
            ),
          ),
        ),
      ),
    ],
  );
}
