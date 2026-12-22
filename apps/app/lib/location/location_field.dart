import 'dart:math' as math;

import 'package:edids_core/edids_core.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'gps.dart';
import 'map_link.dart';
import 'map_view.dart';
import 'place.dart';

/// Shop or delivery location inside a form: search any place, as in a map app, or type the PIN code
/// in the form. The map goes there, and moving it under the pin sets the exact place.
class LocationField extends StatefulWidget {
  const LocationField({super.key, required this.controller, required this.pincode});

  final LocationController controller;
  final TextEditingController pincode;

  @override
  State<LocationField> createState() => _LocationFieldState();
}

/// The chosen point of a [LocationField].
class LocationController {
  LocationController([this.point]) : exact = point != null;

  LatLng? point;

  /// False while the point is only the middle of the PIN code area.
  bool exact;

  /// Checks the point before saving: it must be set, and the user confirms one that looks wrong.
  Future<bool> confirm(BuildContext context, String pincode) async {
    final p = point;
    if (p == null) {
      showSnack(context, context.tr('loc.need'));
      return false;
    }
    if (!exact) return confirmLocation(context, context.tr('loc.approxBody'));
    return confirmNearPincode(context, pincode, p);
  }
}

class _LocationFieldState extends State<LocationField> with AutomaticKeepAliveClientMixin {
  final _map = MapController();
  final _query = TextEditingController();
  MapConfig? _config;
  List<Place> _places = const [];
  String _searched = '';

  /// True after a place search, which is closer than the PIN code area.
  bool _placeFound = false;
  bool _busy = false;
  bool _ready = false;
  String? _message;
  double _startZoom = 0;

  LocationController get _value => widget.controller;

  // keeps the map when the form scrolls
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _searched = _value.point == null ? '' : widget.pincode.text.trim();
    widget.pincode.addListener(_pincodeChanged);
    _show(_value.point, exact: _value.exact);
    // the PIN code may have been typed before this part of the form was on the screen
    if (_value.point == null) _pincodeChanged();
  }

  @override
  void dispose() {
    widget.pincode.removeListener(_pincodeChanged);
    _map.dispose();
    _query.dispose();
    super.dispose();
  }

  void _pincodeChanged() {
    final pin = widget.pincode.text.trim();
    // a place the user already chose is not moved by the PIN code
    if (_value.exact || _placeFound || pin == _searched || !pincodeRegex.hasMatch(pin)) return;
    _searched = pin;
    _findPincode(pin);
  }

  Future<void> _findPincode(String pin) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    List<Place> found = const [];
    try {
      found = await searchPlaces(context.api, pin);
    } catch (_) {
      // the user can still move the map by hand
    }
    if (!mounted || pin != _searched) return;
    if (found.isEmpty) _message = context.tr('loc.pinNotFound');
    await _show(found.isEmpty ? null : found.first.point, exact: false);
  }

  Future<void> _search() async {
    final text = _query.text.trim();
    if (text.length < 3 || _busy) return;
    FocusScope.of(context).unfocus();
    final pasted = parseLocation(text);
    if (pasted != null) return _show(pasted, exact: true);
    setState(() {
      _busy = true;
      _message = null;
      _places = const [];
    });
    final found = await guard(context, () => searchPlaces(context.api, text));
    if (!mounted) return;
    setState(() => _busy = false);
    if (found == null) return;
    if (found.isEmpty) return setState(() => _message = context.tr('loc.notFound'));
    _placeFound = true;
    await _show(found.first.point, exact: false);
    if (mounted && found.length > 1) setState(() => _places = found);
  }

  Future<void> _openGoogle() => attempt(context, () {
    final text = _query.text.trim();
    return launchUrl(
      Uri.https('www.google.com', '/maps/search/', {'api': '1', 'query': text.isEmpty ? 'Nawada, Bihar' : text}),
      mode: LaunchMode.externalApplication,
    );
  });

  /// Opens the map at [p]; null keeps the present view, or shows the default town.
  Future<void> _show(LatLng? p, {required bool exact}) async {
    try {
      _config ??= await MapConfig.load(context.api);
    } catch (e) {
      if (!mounted) return;
      _searched = '';
      setState(() {
        _busy = false;
        _message = errorText(context, e);
      });
      return;
    }
    if (!mounted) return;
    if (p != null && _ready) _map.move(p, exact ? 16 : 14);
    setState(() {
      _busy = false;
      _places = const [];
      if (p != null) {
        _value.point = p;
        _value.exact = exact;
      }
    });
  }

  void _moveTo(LatLng center, double zoom) {
    _map.move(center, zoom.clamp(5, 19).toDouble());
    setState(() {
      _value.point = _map.camera.center;
      _value.exact = true;
    });
  }

  void _drag(ScaleUpdateDetails d) {
    final cam = _map.camera;
    final middle = cam.nonRotatedSize.center(Offset.zero);
    _moveTo(cam.screenOffsetToLatLng(middle - d.focalPointDelta), _startZoom + math.log(d.scale) / math.ln2);
  }

  void _zoom(double by) => _map.move(_map.camera.center, (_map.camera.zoom + by).clamp(5, 19).toDouble());

  Future<void> _gps() async {
    setState(() => _busy = true);
    final p = await currentPosition(context);
    if (!mounted) return;
    setState(() => _busy = false);
    if (p != null) await _show(LatLng(p.latitude, p.longitude), exact: true);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final c = _config;
    final hint =
        _message ?? context.tr(_value.exact ? 'loc.set' : (_value.point == null ? 'loc.typePin' : 'loc.moveHint'));
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _query,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _search(),
            decoration: InputDecoration(
              labelText: context.tr('loc.search'),
              suffixIcon: IconButton(
                tooltip: context.tr('loc.searchButton'),
                onPressed: _search,
                icon: const Icon(Icons.search),
              ),
            ),
          ),
          for (final p in _places)
            ListTile(
              dense: true,
              leading: const Icon(Icons.place_outlined),
              title: Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis),
              onTap: () => _show(p.point, exact: false),
            ),
          Row(
            children: [
              if (_busy)
                const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              else
                Icon(
                  _value.exact ? Icons.check_circle : Icons.location_on,
                  size: 20,
                  color: _value.exact ? Colors.green.shade700 : Theme.of(context).colorScheme.primary,
                ),
              const SizedBox(width: 8),
              Expanded(child: Text(hint)),
              IconButton(
                tooltip: context.tr('loc.gps'),
                onPressed: _busy ? null : _gps,
                icon: const Icon(Icons.my_location),
              ),
            ],
          ),
          if (c != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: SizedBox(
                height: 280,
                child: RawGestureDetector(
                  gestures: {
                    _MapDrag: GestureRecognizerFactoryWithHandlers<_MapDrag>(
                      _MapDrag.new,
                      (r) => r
                        ..onStart = ((_) => _startZoom = _map.camera.zoom)
                        ..onUpdate = _drag,
                    ),
                  },
                  child: PinMap(
                    config: c,
                    controller: _map,
                    center: _value.point ?? c.center,
                    zoom: _value.point == null ? 11 : (_value.exact ? 16 : 14),
                    // drags are handled above, so that they move the map and not the form
                    interaction: InteractiveFlag.none,
                    onReady: () => _ready = true,
                  ),
                ),
              ),
            ),
          if (c != null)
            Row(
              children: [
                IconButton(
                  tooltip: context.tr('loc.zoomOut'),
                  onPressed: () => _zoom(-1),
                  icon: const Icon(Icons.remove),
                ),
                IconButton(tooltip: context.tr('loc.zoomIn'), onPressed: () => _zoom(1), icon: const Icon(Icons.add)),
                const Spacer(),
                TextButton.icon(
                  onPressed: _openGoogle,
                  icon: const Icon(Icons.open_in_new, size: 18),
                  label: Text(context.tr('loc.google')),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Takes the drag at once, so the form around the map does not scroll.
class _MapDrag extends ScaleGestureRecognizer {
  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}
