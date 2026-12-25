import 'dart:async';
import 'dart:math';

import 'package:edids_core/edids_core.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pointer_interceptor/pointer_interceptor.dart';

import 'gps.dart';
import 'map_link.dart';
import 'map_view.dart';
import 'place.dart';

/// The place chosen in a [LocationField]; tells the form when it changes.
class LocationController extends ValueNotifier<Spot?> {
  LocationController([super.value]);

  /// Checks that a place was chosen before saving.
  bool ready(BuildContext context) {
    if (value != null) return true;
    showSnack(context, context.tr('loc.need'));
    return false;
  }
}

/// Shop or delivery location at the top of a form: search a village, use GPS, or move the map under the pin.
class LocationField extends StatefulWidget {
  const LocationField({super.key, required this.controller, this.radius, this.useGps = false});

  final LocationController controller;

  /// For a shop: its delivery radius in km, drawn on the map. Without it the field shows
  /// whether any shop delivers to the place.
  final TextEditingController? radius;

  /// Asks GPS at once.
  final bool useGps;

  @override
  State<LocationField> createState() => _LocationFieldState();
}

class _LocationFieldState extends State<LocationField> with AutomaticKeepAliveClientMixin {
  static const _mapHeight = 300.0;

  final _map = PinMapController();
  final _query = TextEditingController();
  final _focus = FocusNode();
  MapConfig? _config;
  Object? _error;

  /// The search list is open.
  bool _listOpen = false;
  List<Place> _places = const [];
  bool _nothingFound = false;

  /// A chosen village whose exact place is not known, until the pin is moved.
  String? _rough;
  bool _busy = false;
  bool? _service;

  Timer? _typing;
  Timer? _settle;

  /// Newer searches and moves make the answers of older ones useless.
  int _searchNo = 0, _pointNo = 0;

  /// Google bills the letters of one search together when they carry the same id.
  String _session = _newSession();
  static String _newSession() => List.generate(24, (_) => Random.secure().nextInt(16).toRadixString(16)).join();

  LocationController get _value => widget.controller;
  bool get _google => _config?.google ?? false;
  double? get _radiusKm {
    final km = double.tryParse(widget.radius?.text.trim() ?? '');
    return km == null || km < 0.5 || km > 25 ? null : km;
  }

  // keeps the map when the form scrolls
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    widget.radius?.addListener(_radiusChanged);
    _load();
    if (_value.value != null) _checkService();
    if (widget.useGps) WidgetsBinding.instance.addPostFrameCallback((_) => _gps());
  }

  @override
  void dispose() {
    widget.radius?.removeListener(_radiusChanged);
    _typing?.cancel();
    _settle?.cancel();
    _query.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final c = await MapConfig.load(context.api);
      if (mounted) setState(() => _config = c);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  double _zoomAt(LatLng p, {double otherwise = 16}) =>
      _radiusKm == null ? otherwise : zoomForRadius(p.latitude, _radiusKm!, _mapHeight * 0.4);

  void _radiusChanged() {
    final p = _value.value?.point;
    if (p != null && _radiusKm != null) _map.move(p, zoom: _zoomAt(p));
    setState(() {});
  }

  void _typed(String text) {
    _typing?.cancel();
    _searchNo++;
    setState(() {
      _listOpen = true;
      _places = const [];
      _nothingFound = false;
    });
    final length = text.trim().length;
    if (_google) {
      if (length >= 3) _typing = Timer(const Duration(milliseconds: 350), _search);
    } else if (length >= 2) {
      // OpenStreetMap allows searching only after the user asks for it; our own village list is always open
      _typing = Timer(const Duration(milliseconds: 250), _suggestVillages);
    }
  }

  Future<void> _suggestVillages() async {
    final no = ++_searchNo;
    try {
      final found = await searchVillages(context.api, _query.text.trim());
      if (mounted && no == _searchNo) setState(() => _places = found);
    } catch (_) {
      // the search button still works and tells what is wrong
    }
  }

  Future<void> _search() async {
    _typing?.cancel();
    final text = _query.text.trim();
    if (text.length < 3) return;
    final pasted = parseLocation(text);
    if (pasted != null) return _choosePoint(pasted);
    final no = ++_searchNo;
    setState(() => _busy = true);
    final found = await guard(
      context,
      () => searchPlaces(context.api, text, google: _google, session: _session, lang: context.locale.lang),
    );
    if (!mounted || no != _searchNo) return;
    setState(() {
      _busy = false;
      _places = found ?? const [];
      _nothingFound = found != null && found.isEmpty;
    });
  }

  void _closeList(String text) {
    _typing?.cancel();
    _searchNo++;
    _focus.unfocus();
    _query.text = text;
    setState(() {
      _listOpen = false;
      _busy = false;
      _places = const [];
      _nothingFound = false;
    });
  }

  Future<void> _choosePlace(Place p) async {
    _closeList(p.name.split(',').first);
    if (p.rough) {
      _pointNo++;
      setState(() {
        _rough = p.name;
        _service = null;
        _value.value = null;
      });
      return _map.move(p.point!, zoom: 13);
    }
    final Spot spot;
    if (p.point != null) {
      spot = p.area.isEmpty ? Spot.fromLongName(p.point!, p.name) : Spot(p.point!, name: p.name, area: p.area);
    } else {
      final no = ++_pointNo;
      setState(() => _busy = true);
      final found = await guard(
        context,
        () => placeSpot(context.api, p.id!, session: _session, lang: context.locale.lang),
      );
      _session = _newSession();
      if (!mounted || no != _pointNo) return;
      setState(() => _busy = false);
      if (found == null) return;
      // the name the user tapped, with the address Google has for it
      spot = Spot(found.point, name: p.name, area: found.area, pincode: found.pincode);
    }
    _set(spot);
    _map.move(spot.point, zoom: _zoomAt(spot.point));
    _checkService();
  }

  Future<void> _gps() async {
    setState(() => _busy = true);
    final p = await currentPosition(context);
    if (!mounted) return;
    setState(() => _busy = false);
    if (p != null) _choosePoint(LatLng(p.latitude, p.longitude));
  }

  void _choosePoint(LatLng p) {
    _closeList('');
    _map.move(p, zoom: _zoomAt(p, otherwise: 17));
    _movedTo(p);
  }

  /// A point without a name: from GPS, a pasted link or moving the map.
  void _movedTo(LatLng p) {
    // the old village stays until the new address arrives; a wrong PIN code is worse than none
    _set(Spot(p, name: _rough ?? _value.value?.name ?? '', area: _google ? '' : _value.value?.area ?? ''));
    _settle?.cancel();
    _settle = Timer(const Duration(milliseconds: 700), () {
      _checkService();
      if (_google) _findAddress(p);
    });
  }

  void _set(Spot s) {
    _pointNo++;
    setState(() {
      _rough = null;
      _service = null;
      _value.value = s;
    });
  }

  Future<void> _findAddress(LatLng p) async {
    final no = _pointNo;
    try {
      final spot = await addressAt(context.api, p, lang: context.locale.lang);
      if (!mounted || no != _pointNo) return;
      setState(() => _value.value = Spot(p, name: spot.name, area: spot.area, pincode: spot.pincode));
    } catch (_) {
      // the user can still write the village
    }
  }

  Future<void> _checkService() async {
    if (widget.radius != null) return;
    final no = _pointNo;
    try {
      final yes = await hasService(context.api, _value.value!.point);
      if (mounted && no == _pointNo) setState(() => _service = yes);
    } catch (_) {
      // shown again when the address is saved
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final spot = _value.value;
    final c = _config;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _query,
            focusNode: _focus,
            textInputAction: TextInputAction.search,
            onTap: () => setState(() => _listOpen = true),
            onChanged: _typed,
            onSubmitted: (_) => _search(),
            decoration: InputDecoration(
              hintText: context.tr('loc.search'),
              prefixIcon: IconButton(
                tooltip: context.tr('loc.searchButton'),
                onPressed: _search,
                icon: const Icon(Icons.search),
              ),
              suffixIcon: _busy
                  ? const Padding(
                      padding: EdgeInsets.all(14),
                      child: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                    )
                  : _listOpen
                  ? IconButton(
                      tooltip: context.tr('cancel'),
                      onPressed: () => _closeList(''),
                      icon: const Icon(Icons.close),
                    )
                  : null,
            ),
          ),
          if (_listOpen) _list(context),
          const SizedBox(height: 12),
          if (c != null)
            ClipRRect(
              // the same map stays when the list above it opens and closes
              key: const ValueKey('map'),
              borderRadius: BorderRadius.circular(20),
              child: SizedBox(
                height: _mapHeight,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: PinMap(
                        config: c,
                        controller: _map,
                        center: spot?.point ?? c.center,
                        zoom: spot == null ? 11 : _zoomAt(spot.point),
                        radiusKm: spot == null ? null : _radiusKm,
                        onMoved: _movedTo,
                      ),
                    ),
                    Positioned(right: 12, bottom: 30, child: _buttons(context)),
                  ],
                ),
              ),
            )
          else
            SizedBox(
              height: _mapHeight,
              child: _error == null
                  ? const Center(child: CircularProgressIndicator())
                  : ErrorView(error: _error!, onRetry: _load),
            ),
          const SizedBox(height: 12),
          _status(context, spot),
        ],
      ),
    );
  }

  Widget _list(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Material(
      color: SoftColors.raised,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            leading: Icon(Icons.my_location, color: SoftColors.goldDark),
            title: Text(
              context.tr('loc.gps'),
              style: TextStyle(color: SoftColors.goldDark, fontWeight: FontWeight.w700),
            ),
            subtitle: Text(context.tr('loc.gpsHint')),
            onTap: _busy ? null : _gps,
          ),
          for (final p in _places)
            ListTile(
              leading: const Icon(Icons.place_outlined),
              title: Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: p.area.isEmpty ? null : Text(p.area, maxLines: 1, overflow: TextOverflow.ellipsis),
              onTap: () => _choosePlace(p),
            ),
          if (_places.isNotEmpty && !_google) ListTile(dense: true, title: Text(context.tr('loc.more'))),
          if (_places.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                _google ? 'Google Maps' : 'GeoNames, OpenStreetMap',
                textAlign: TextAlign.end,
                style: TextStyle(color: SoftColors.muted, fontSize: 12),
              ),
            ),
          if (_nothingFound)
            ListTile(title: Text(context.tr('loc.notFound')), subtitle: Text(context.tr('loc.notFoundHint'))),
        ],
      ),
    ),
  );

  // on the web the Google map lies under the app and would take these taps
  Widget _buttons(BuildContext context) => PointerInterceptor(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final (icon, key, by) in [(Icons.add, 'loc.zoomIn', 1.0), (Icons.remove, 'loc.zoomOut', -1.0)])
          IconButton(
            tooltip: context.tr(key),
            style: IconButton.styleFrom(backgroundColor: SoftColors.raised, foregroundColor: SoftColors.ink),
            onPressed: () => _map.zoomBy(by),
            icon: Icon(icon),
          ),
        const SizedBox(height: 4),
        Material(
          color: SoftColors.raised,
          borderRadius: BorderRadius.circular(22),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: _busy ? null : _gps,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.my_location, color: SoftColors.goldDark),
                  const SizedBox(width: 8),
                  Text(
                    'GPS',
                    style: TextStyle(color: SoftColors.goldDark, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _status(BuildContext context, Spot? spot) {
    if (_rough != null) {
      return Text(
        context.tr('loc.rough', {'place': _rough!}),
        style: TextStyle(color: SoftColors.bad, fontWeight: FontWeight.w600),
      );
    }
    if (spot == null) return Text(context.tr('loc.start'));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (spot.name.isNotEmpty) Text(spot.name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        if (spot.area.isNotEmpty) Text(spot.area, style: TextStyle(color: SoftColors.muted)),
        const SizedBox(height: 4),
        Text(context.tr(widget.radius == null ? 'loc.moveHint' : 'loc.moveHintShop')),
        if (_service == true)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                Icon(Icons.check_circle, size: 20, color: SoftColors.good),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    context.tr('loc.service'),
                    style: TextStyle(color: SoftColors.good, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        if (_service == false) const Padding(padding: EdgeInsets.only(top: 10), child: NoServiceBox()),
      ],
    );
  }
}

/// Says that no shop delivers to the place, like in other delivery apps.
class NoServiceBox extends StatelessWidget {
  const NoServiceBox({super.key});

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: SoftColors.bad.withValues(alpha: SoftColors.dark ? 0.18 : 0.10),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.error, size: 20, color: SoftColors.bad),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                context.tr('addr.notServiceable'),
                style: TextStyle(color: SoftColors.bad, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(context.tr('loc.noServiceHint')),
      ],
    ),
  );
}
