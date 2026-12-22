import 'package:edids_core/edids_core.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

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
  const AddressFormScreen({super.key, this.address});
  final Address? address;

  @override
  State<AddressFormScreen> createState() => _AddressFormScreenState();
}

class _AddressFormScreenState extends State<AddressFormScreen> {
  final _form = GlobalKey<FormState>();
  late final _label = TextEditingController(text: widget.address?.label ?? '');
  late final _line1 = TextEditingController(text: widget.address?.addressLine1 ?? '');
  late final _line2 = TextEditingController(text: widget.address?.addressLine2 ?? '');
  late final _landmark = TextEditingController(text: widget.address?.landmark ?? '');
  late final _locality = TextEditingController(text: widget.address?.locality ?? '');
  late final _city = TextEditingController(text: widget.address?.city ?? '');
  late final _pincode = TextEditingController(text: widget.address?.pincode ?? '');
  late LatLng? _point = widget.address == null ? null : LatLng(widget.address!.latitude, widget.address!.longitude);
  late bool _default = widget.address?.isDefault ?? false;
  bool _saving = false;

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final point = _point;
    if (point == null) return showSnack(context, context.tr('loc.need'));
    setState(() => _saving = true);
    final near = await confirmNearPincode(context, _pincode.text.trim(), point);
    if (!mounted) return;
    if (!near) return setState(() => _saving = false);
    String? opt(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    final a = Address(
      id: widget.address?.id,
      label: opt(_label),
      addressLine1: _line1.text.trim(),
      addressLine2: opt(_line2),
      landmark: opt(_landmark),
      locality: opt(_locality),
      city: _city.text.trim(),
      pincode: _pincode.text.trim(),
      latitude: double.parse(point.latitude.toStringAsFixed(7)),
      longitude: double.parse(point.longitude.toStringAsFixed(7)),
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

  String? _req(String? v) => v == null || v.trim().isEmpty ? context.tr('required') : null;

  @override
  Widget build(BuildContext context) {
    Widget field(
      TextEditingController c,
      String label, {
      String? Function(String?)? validator,
      int max = 200,
      TextInputType? type,
      List<TextInputFormatter>? fmt,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: c,
        maxLength: max,
        keyboardType: type,
        inputFormatters: fmt,
        validator: validator,
        decoration: InputDecoration(labelText: context.tr(label), counterText: ''),
      ),
    );
    return Scaffold(
      appBar: AppBar(title: Text(context.tr(widget.address == null ? 'addr.add' : 'addr.edit'))),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            field(_line1, 'addr.line1', validator: _req),
            field(_line2, 'addr.line2'),
            field(_landmark, 'addr.landmark', max: 100),
            field(_locality, 'addr.locality', max: 100),
            field(_city, 'addr.city', validator: _req, max: 60),
            field(
              _pincode,
              'addr.pincode',
              max: 6,
              type: TextInputType.number,
              fmt: [FilteringTextInputFormatter.digitsOnly],
              validator: (v) => pincodeRegex.hasMatch(v ?? '') ? null : context.tr('addr.pincodeInvalid'),
            ),
            LocationField(
              value: _point,
              pincode: _pincode,
              gpsLabel: context.tr('addr.useGps'),
              onChanged: (p) => setState(() => _point = p),
            ),
            field(_label, 'addr.label', max: 30),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _default,
              onChanged: (v) => setState(() => _default = v),
              title: Text(context.tr('addr.default')),
            ),
            const SizedBox(height: 8),
            FilledButton(onPressed: _saving ? null : _save, child: Text(context.tr('save'))),
          ],
        ),
      ),
    );
  }
}
