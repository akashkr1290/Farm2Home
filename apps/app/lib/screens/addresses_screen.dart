import 'package:edids_core/edids_core.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../business/common/form_fields.dart';
import '../customer_state.dart';
import '../location/location_field.dart';
import '../location/place.dart';

/// Saved addresses; tap one to deliver there (FR-022).
class AddressesScreen extends StatelessWidget {
  const AddressesScreen({super.key, this.pickMode = false});

  /// When true, tapping an address selects it and closes the screen.
  final bool pickMode;

  @override
  Widget build(BuildContext context) {
    final st = CustomerScope.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('addr.title'))),
      floatingActionButton: st.addresses.length >= 10
          ? null
          : FloatingActionButton.extended(
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AddressFormScreen())),
              icon: const Icon(Icons.add_location_alt_outlined),
              label: Text(context.tr('addr.add')),
            ),
      body: RefreshIndicator(
        onRefresh: () => guard(context, st.loadAddresses),
        child: st.addresses.isEmpty
            ? ListView(
                children: [
                  SizedBox(
                    height: 300,
                    child: EmptyView(text: context.tr('addr.none'), icon: Icons.location_off_outlined),
                  ),
                ],
              )
            : ListView(
                padding: const EdgeInsets.only(bottom: 88),
                children: [
                  for (final a in st.addresses)
                    Card(
                      child: ListTile(
                        leading: Icon(
                          st.selected?.id == a.id ? Icons.radio_button_checked : Icons.radio_button_off,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        title: Text(a.label?.isNotEmpty == true ? a.label! : a.addressLine1),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(a.oneLine),
                            if (!a.serviceable)
                              Text(
                                context.tr('addr.notServiceable'),
                                style: TextStyle(color: Theme.of(context).colorScheme.error),
                              ),
                          ],
                        ),
                        isThreeLine: true,
                        onTap: () {
                          st.select(a);
                          if (pickMode) Navigator.pop(context);
                        },
                        trailing: PopupMenuButton<String>(
                          onSelected: (v) async {
                            if (v == 'edit') {
                              Navigator.push(context, MaterialPageRoute(builder: (_) => AddressFormScreen(address: a)));
                            } else if (await confirm(context, context.tr('addr.deleteConfirm')) && context.mounted) {
                              await guard(context, () => st.remove(a));
                            }
                          },
                          itemBuilder: (c) => [
                            PopupMenuItem(value: 'edit', child: Text(context.tr('addr.edit'))),
                            PopupMenuItem(value: 'delete', child: Text(context.tr('addr.delete'))),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

/// Add or edit an address. Its map location decides the nearest shop.
class AddressFormScreen extends StatefulWidget {
  const AddressFormScreen({super.key, this.address, this.useGps = false});
  final Address? address;
  final bool useGps;

  @override
  State<AddressFormScreen> createState() => _AddressFormScreenState();
}

class _AddressFormScreenState extends State<AddressFormScreen> {
  final _form = GlobalKey<FormState>();
  late final Address? _old = widget.address;
  late final _village = TextEditingController(text: _old?.city);
  late final _landmark = TextEditingController(text: _old?.landmark ?? _old?.addressLine1);
  // addresses from older versions of the app have more lines; they all go into the house field
  late final _house = TextEditingController(
    text: [
      if (_old?.landmark != null) _old?.addressLine1,
      _old?.addressLine2,
      _old?.locality,
    ].whereType<String>().where((t) => t.isNotEmpty).join(', '),
  );
  late final _label = TextEditingController(text: _old?.label);
  late final _location = LocationController(
    _old == null ? null : Spot(LatLng(_old.latitude, _old.longitude), name: _old.city, pincode: _old.pincode),
  );
  late bool _default = _old?.isDefault ?? false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _location.addListener(_fillVillage);
  }

  @override
  void dispose() {
    _location.dispose();
    for (final c in [_village, _landmark, _house, _label]) {
      c.dispose();
    }
    super.dispose();
  }

  void _fillVillage() {
    final name = _location.value?.name ?? '';
    if (name.isNotEmpty) _village.text = name.length > 60 ? name.substring(0, 60) : name;
  }

  Future<void> _save() async {
    if (!_location.ready(context) || !_form.currentState!.validate()) return;
    setState(() => _saving = true);
    final spot = _location.value!;
    final house = _house.text.trim(), landmark = _landmark.text.trim(), label = _label.text.trim();
    final a = Address(
      id: _old?.id,
      label: label.isEmpty ? null : label,
      addressLine1: house.isEmpty ? landmark : house,
      landmark: house.isEmpty ? null : landmark,
      city: _village.text.trim(),
      pincode: spot.pincode,
      latitude: double.parse(spot.point.latitude.toStringAsFixed(6)),
      longitude: double.parse(spot.point.longitude.toStringAsFixed(6)),
      isDefault: _default,
    );
    final saved = await guard(context, () => CustomerScope.of(context).save(a));
    if (!mounted) return;
    setState(() => _saving = false);
    if (saved != null) {
      if (!saved.serviceable) showSnack(context, context.tr('addr.notServiceable'));
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr(_old == null ? 'addr.add' : 'addr.edit'))),
    body: Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          LocationField(controller: _location, useGps: widget.useGps),
          Field(_village, 'addr.city', required: true, maxLength: 60),
          Field(_landmark, 'addr.landmark', required: true, maxLength: 100),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            maintainState: true,
            shape: const Border(),
            title: Text(context.tr('addr.more')),
            childrenPadding: const EdgeInsets.only(top: 8),
            children: [
              Field(_house, 'addr.house', maxLength: 200),
              Field(_label, 'addr.label', maxLength: 30),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _default,
                onChanged: (v) => setState(() => _default = v),
                title: Text(context.tr('addr.default')),
              ),
            ],
          ),
          const SizedBox(height: 8),
          FilledButton(onPressed: _saving ? null : _save, child: Text(context.tr('save'))),
        ],
      ),
    ),
  );
}
