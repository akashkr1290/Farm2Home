import 'package:edids_core/edids_core.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import 'gps.dart';
import 'map_picker_screen.dart';

/// Shop or delivery location: chosen on the map from anywhere, or by GPS when standing there.
class LocationField extends StatefulWidget {
  const LocationField({
    super.key,
    required this.value,
    required this.pincode,
    required this.gpsLabel,
    required this.onChanged,
  });

  final LatLng? value;
  final TextEditingController pincode;
  final String gpsLabel;
  final ValueChanged<LatLng> onChanged;

  @override
  State<LocationField> createState() => _LocationFieldState();
}

class _LocationFieldState extends State<LocationField> {
  bool _locating = false;

  Future<void> _map() async {
    final p = await Navigator.push<LatLng>(
      context,
      MaterialPageRoute(
        builder: (_) => MapPickerScreen(initial: widget.value, search: widget.pincode.text.trim()),
      ),
    );
    if (p != null && mounted) widget.onChanged(p);
  }

  Future<void> _gps() async {
    setState(() => _locating = true);
    final p = await currentPosition(context);
    if (!mounted) return;
    setState(() => _locating = false);
    if (p != null) widget.onChanged(LatLng(p.latitude, p.longitude));
  }

  @override
  Widget build(BuildContext context) {
    final set = widget.value != null;
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                set ? Icons.check_circle : Icons.location_off_outlined,
                color: set ? Colors.green.shade700 : Theme.of(context).colorScheme.error,
              ),
              title: Text(context.tr(set ? 'loc.set' : 'loc.notSet')),
              subtitle: Text(context.tr('loc.hint')),
            ),
            FilledButton.icon(
              onPressed: _map,
              icon: const Icon(Icons.map_outlined),
              label: Text(context.tr(set ? 'loc.change' : 'loc.choose')),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _locating ? null : _gps,
              icon: _locating
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.my_location),
              label: Text(widget.gpsLabel),
            ),
          ],
        ),
      ),
    );
  }
}
