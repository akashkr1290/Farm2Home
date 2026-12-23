import 'dart:math' as math;

import 'package:edids_core/edids_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_map/flutter_map.dart' as osm;
import 'package:google_maps_flutter/google_maps_flutter.dart' as g;
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'google_script.dart' if (dart.library.js_interop) 'google_script_web.dart';

/// True when the APK was built with the Google key for Android (scripts/build-apk.sh).
const _androidHasGoogle = bool.fromEnvironment('GOOGLE_MAPS');

/// Map settings from the backend, so the map provider can change without a new APK.
class MapConfig {
  MapConfig.fromJson(Map<String, dynamic> j)
    : tileUrl = j['tileUrl'] as String,
      attribution = j['attribution'] as String,
      center = LatLng(asDouble(j['centerLatitude']), asDouble(j['centerLongitude'])),
      googleWebKey = asStr(j['googleWebKey']);

  final String tileUrl;
  final String attribution;
  final LatLng center;
  final String? googleWebKey;

  /// Google map with Google's place search; otherwise OpenStreetMap for both.
  bool get google => googleWebKey != null && (kIsWeb || _androidHasGoogle);

  static Future<MapConfig> load(ApiClient api) async {
    final c = MapConfig.fromJson(await api.get('/geo/config') as Map<String, dynamic>);
    if (c.google) await loadGoogleMaps(c.googleWebKey!);
    return c;
  }
}

const _minZoom = 5.0, _maxZoom = 19.0;
double _limit(double zoom) => zoom.clamp(_minZoom, _maxZoom).toDouble();

/// Metres in one pixel of a web map.
double metresPerPixel(double latitude, double zoom) =>
    156543.03392 * math.cos(latitude * math.pi / 180) / math.pow(2, zoom);

/// The zoom at which a circle of [radiusKm] is [pixels] wide on each side of the pin.
double zoomForRadius(double latitude, double radiusKm, double pixels) =>
    _limit(math.log(metresPerPixel(latitude, 0) * pixels / (radiusKm * 1000)) / math.ln2);

/// Moves the map from outside.
class PinMapController {
  _PinMapState? _map;

  void move(LatLng to, {double? zoom}) => _map?._go(to, zoom ?? _map!._view.value.$2);
  void zoomBy(double by) => _map?._go(_map!._view.value.$1, _map!._view.value.$2 + by);
}

/// Map with a pin fixed in the middle; the tip of the pin is the chosen point.
class PinMap extends StatefulWidget {
  const PinMap({
    super.key,
    required this.config,
    required this.controller,
    required this.center,
    required this.zoom,
    required this.onMoved,
    this.radiusKm,
  });

  final MapConfig config;
  final PinMapController controller;
  final LatLng center;
  final double zoom;

  /// Called when the user has moved the map by hand and it stands still.
  final ValueChanged<LatLng> onMoved;

  /// Draws the delivery area of a shop around the pin.
  final double? radiusKm;

  @override
  State<PinMap> createState() => _PinMapState();
}

class _PinMapState extends State<PinMap> {
  late final _view = ValueNotifier((widget.center, widget.zoom));
  final _osm = osm.MapController();
  bool _osmReady = false;
  g.GoogleMapController? _google;

  /// The last point that was set or reported; standing still there is not a move by hand.
  late LatLng _known = widget.center;
  double _startZoom = 0;

  @override
  void initState() {
    super.initState();
    widget.controller._map = this;
  }

  @override
  void dispose() {
    if (widget.controller._map == this) widget.controller._map = null;
    _osm.dispose();
    _view.dispose();
    super.dispose();
  }

  void _go(LatLng to, double zoom) {
    zoom = _limit(zoom);
    _known = to;
    _view.value = (to, zoom);
    if (_osmReady) _osm.move(to, zoom);
    _google?.animateCamera(g.CameraUpdate.newLatLngZoom(g.LatLng(to.latitude, to.longitude), zoom));
  }

  void _stoppedAt(LatLng p) {
    if (const Distance().as(LengthUnit.Meter, p, _known) < 2) return;
    _known = p;
    widget.onMoved(p);
  }

  void _drag(ScaleUpdateDetails d) {
    final cam = _osm.camera;
    final middle = cam.nonRotatedSize.center(Offset.zero);
    final center = cam.screenOffsetToLatLng(middle - d.focalPointDelta);
    final zoom = _limit(_startZoom + math.log(d.scale) / math.ln2);
    _osm.move(center, zoom);
    _view.value = (center, zoom);
  }

  Widget _googleMap() => g.GoogleMap(
    initialCameraPosition: g.CameraPosition(
      target: g.LatLng(_view.value.$1.latitude, _view.value.$1.longitude),
      zoom: _view.value.$2,
    ),
    style: SoftColors.dark ? _darkStyle : null,
    minMaxZoomPreference: const g.MinMaxZoomPreference(_minZoom, _maxZoom),
    // the map takes every touch on it, so the form around it does not scroll
    gestureRecognizers: const {Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new)},
    webGestureHandling: g.WebGestureHandling.greedy,
    rotateGesturesEnabled: false,
    tiltGesturesEnabled: false,
    zoomControlsEnabled: false,
    webCameraControlEnabled: false,
    mapToolbarEnabled: false,
    myLocationButtonEnabled: false,
    onMapCreated: (c) {
      _google = c;
      // the place may have been chosen while the map was loading
      final (p, zoom) = _view.value;
      c.moveCamera(g.CameraUpdate.newLatLngZoom(g.LatLng(p.latitude, p.longitude), zoom));
    },
    onCameraMove: (c) => _view.value = (LatLng(c.target.latitude, c.target.longitude), c.zoom),
    onCameraIdle: () => _stoppedAt(_view.value.$1),
  );

  Widget _osmMap() => RawGestureDetector(
    gestures: {
      _MapDrag: GestureRecognizerFactoryWithHandlers<_MapDrag>(
        _MapDrag.new,
        (r) => r
          ..onStart = ((_) => _startZoom = _osm.camera.zoom)
          ..onUpdate = _drag
          ..onEnd = ((_) => _stoppedAt(_view.value.$1)),
      ),
    },
    child: osm.FlutterMap(
      mapController: _osm,
      options: osm.MapOptions(
        initialCenter: _view.value.$1,
        initialZoom: _view.value.$2,
        minZoom: _minZoom,
        maxZoom: _maxZoom,
        backgroundColor: SoftColors.sunken,
        // drags are handled above, so that they move the map and not the form
        interactionOptions: const osm.InteractionOptions(flags: osm.InteractiveFlag.none),
        onMapReady: () => _osmReady = true,
      ),
      children: [
        osm.TileLayer(
          urlTemplate: widget.config.tileUrl,
          userAgentPackageName: 'com.farm2home.farm2home',
          maxNativeZoom: 19,
          tileBuilder: SoftColors.dark ? osm.darkModeTileBuilder : null,
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(child: widget.config.google ? _googleMap() : _osmMap()),
      if (widget.radiusKm != null)
        Positioned.fill(
          child: IgnorePointer(child: CustomPaint(painter: _RadiusPainter(_view, widget.radiusKm!, SoftColors.gold))),
        ),
      const IgnorePointer(
        child: Center(
          child: Padding(
            padding: EdgeInsets.only(bottom: 44),
            child: Icon(Icons.location_on, size: 48, color: Color(0xFFE53935)),
          ),
        ),
      ),
      if (!widget.config.google)
        Positioned(
          right: 0,
          bottom: 0,
          child: GestureDetector(
            onTap: () =>
                launchUrl(Uri.parse('https://www.openstreetmap.org/copyright'), mode: LaunchMode.externalApplication),
            child: Container(
              color: SoftColors.raised.withValues(alpha: 0.8),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: Text(
                widget.config.attribution,
                style: TextStyle(fontSize: 11, color: SoftColors.ink, decoration: TextDecoration.underline),
              ),
            ),
          ),
        ),
    ],
  );
}

class _RadiusPainter extends CustomPainter {
  _RadiusPainter(this.view, this.radiusKm, this.color) : super(repaint: view);

  final ValueNotifier<(LatLng, double)> view;
  final double radiusKm;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final (center, zoom) = view.value;
    final r = radiusKm * 1000 / metresPerPixel(center.latitude, zoom);
    final middle = size.center(Offset.zero);
    canvas.clipRect(Offset.zero & size);
    canvas.drawCircle(middle, r, Paint()..color = color.withValues(alpha: 0.18));
    canvas.drawCircle(
      middle,
      r,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_RadiusPainter old) => old.radiusKm != radiusKm || old.color != color;
}

/// Takes the drag at once, so the form around the map does not scroll.
class _MapDrag extends ScaleGestureRecognizer {
  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}

const _darkStyle = '''
[{"elementType":"geometry","stylers":[{"color":"#22262f"}]},
{"elementType":"labels.text.fill","stylers":[{"color":"#a3a9b6"}]},
{"elementType":"labels.text.stroke","stylers":[{"color":"#16181d"}]},
{"featureType":"administrative.locality","elementType":"labels.text.fill","stylers":[{"color":"#eceef3"}]},
{"featureType":"poi.park","elementType":"geometry","stylers":[{"color":"#1f3327"}]},
{"featureType":"road","elementType":"geometry","stylers":[{"color":"#3a3f4a"}]},
{"featureType":"road.highway","elementType":"geometry","stylers":[{"color":"#7a5a14"}]},
{"featureType":"transit","elementType":"geometry","stylers":[{"color":"#2f3440"}]},
{"featureType":"water","elementType":"geometry","stylers":[{"color":"#12384f"}]}]''';
