import 'package:edids_core/edids_core.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'gps.dart';
import 'map_link.dart';
import 'place.dart';

/// Search a PIN code or village, move the map under the pin, and return that point.
class MapPickerScreen extends StatefulWidget {
  const MapPickerScreen({super.key, this.initial, this.search = ''});

  final LatLng? initial;

  /// Searched at once when there is no [initial] point, normally the PIN code from the form.
  final String search;

  @override
  State<MapPickerScreen> createState() => _MapPickerScreenState();
}

class _MapPickerScreenState extends State<MapPickerScreen> {
  final _map = MapController();
  late final _query = TextEditingController(text: widget.search);
  Map<String, dynamic>? _config;
  Object? _error;
  List<Place> _places = const [];
  bool _searching = false;

  /// True once the map shows a real place and not only the default town.
  late bool _placed = widget.initial != null;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _query.dispose();
    _map.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final c = await context.api.get('/geo/config') as Map<String, dynamic>;
      if (mounted) setState(() => _config = c);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _go(LatLng p, double zoom) {
    _map.move(p, zoom);
    setState(() {
      _placed = true;
      _places = const [];
    });
  }

  Future<void> _search() async {
    final text = _query.text.trim();
    if (text.length < 3 || _searching) return;
    FocusScope.of(context).unfocus();
    final pasted = parseLocation(text);
    if (pasted != null) return _go(pasted, 17);
    setState(() => _searching = true);
    final found = await guard(context, () => searchPlaces(context.api, text));
    if (!mounted) return;
    setState(() => _searching = false);
    if (found == null) return;
    if (found.isEmpty) return showSnack(context, context.tr('loc.notFound'));
    _go(found.first.point, 14);
    if (found.length > 1) setState(() => _places = found);
  }

  Future<void> _gps() async {
    final p = await currentPosition(context);
    if (p != null && mounted) _go(LatLng(p.latitude, p.longitude), 17);
  }

  Future<void> _openGoogle() => attempt(context, () {
    final text = _query.text.trim();
    return launchUrl(
      Uri.https('www.google.com', '/maps/search/', {'api': '1', 'query': text.isEmpty ? 'Nawada, Bihar' : text}),
      mode: LaunchMode.externalApplication,
    );
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('loc.title'))),
    body: _config == null
        ? Center(
            child: _error == null
                ? const CircularProgressIndicator()
                : FilledButton(onPressed: _load, child: Text(context.tr('retry'))),
          )
        : Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: TextField(
                  controller: _query,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _search(),
                  decoration: InputDecoration(
                    labelText: context.tr('loc.search'),
                    suffixIcon: _searching
                        ? const Padding(
                            padding: EdgeInsets.all(14),
                            child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                          )
                        : IconButton(
                            tooltip: context.tr('loc.searchButton'),
                            onPressed: _search,
                            icon: const Icon(Icons.search),
                          ),
                  ),
                ),
              ),
              if (_places.isNotEmpty)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 170),
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final p in _places)
                        ListTile(
                          dense: true,
                          leading: const Icon(Icons.place_outlined),
                          title: Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis),
                          onTap: () => _go(p.point, 15),
                        ),
                    ],
                  ),
                ),
              Expanded(child: _mapView(_config!)),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(context.tr('loc.moveHint'), textAlign: TextAlign.center),
                      const SizedBox(height: 8),
                      FilledButton.icon(
                        onPressed: _placed ? () => Navigator.pop(context, _map.camera.center) : null,
                        icon: const Icon(Icons.check),
                        label: Text(context.tr('loc.use')),
                      ),
                      TextButton.icon(
                        onPressed: _openGoogle,
                        icon: const Icon(Icons.open_in_new, size: 18),
                        label: Text(context.tr('loc.google')),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
  );

  Widget _mapView(Map<String, dynamic> c) => Stack(
    children: [
      FlutterMap(
        mapController: _map,
        options: MapOptions(
          initialCenter: widget.initial ?? LatLng(asDouble(c['centerLatitude']), asDouble(c['centerLongitude'])),
          initialZoom: widget.initial == null ? 11 : 16,
          minZoom: 5,
          maxZoom: 19,
          interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
          onMapReady: () {
            if (widget.initial == null && widget.search.isNotEmpty) _search();
          },
          onPositionChanged: (_, byHand) {
            if (byHand && !_placed) setState(() => _placed = true);
          },
        ),
        children: [
          TileLayer(
            urlTemplate: c['tileUrl'] as String,
            userAgentPackageName: 'com.farm2home.farm2home',
            maxNativeZoom: 19,
          ),
        ],
      ),
      // the tip of the pin is the chosen point
      const IgnorePointer(
        child: Center(
          child: Padding(
            padding: EdgeInsets.only(bottom: 44),
            child: Icon(Icons.location_on, size: 48, color: Color(0xFFC62828)),
          ),
        ),
      ),
      Positioned(
        right: 12,
        top: 12,
        child: FloatingActionButton.small(
          tooltip: context.tr('loc.gps'),
          onPressed: _gps,
          child: const Icon(Icons.my_location),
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
              c['attribution'] as String,
              style: const TextStyle(fontSize: 11, color: Colors.black87, decoration: TextDecoration.underline),
            ),
          ),
        ),
      ),
    ],
  );
}
