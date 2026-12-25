import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../customer_state.dart';
import 'addresses_screen.dart';

/// Quick choice of the delivery address from the location button on the home screen.
Future<void> showAddressSheet(BuildContext context) {
  final st = CustomerScope.read(context);
  void open(Widget screen) => Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) {
      Widget tile(IconData icon, String title, String text, VoidCallback onTap, {bool on = false}) => Card(
        color: on ? SoftColors.goldTint : null,
        child: ListTile(
          leading: Icon(icon, color: SoftColors.goldDark),
          title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis),
          trailing: on ? Icon(Icons.check_circle, color: SoftColors.good) : null,
          onTap: () {
            Navigator.pop(c);
            onTap();
          },
        ),
      );
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.75),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: Text(context.tr('addr.deliverTo'), style: Theme.of(context).textTheme.titleLarge),
              ),
              for (final a in st.addresses)
                tile(
                  Icons.location_on_outlined,
                  a.label?.isNotEmpty == true ? a.label! : a.city,
                  a.oneLine,
                  () => st.select(a),
                  on: a.id == st.selected?.id,
                ),
              if (st.addresses.length < 10) ...[
                tile(
                  Icons.my_location,
                  context.tr('loc.gps'),
                  context.tr('loc.gpsHint'),
                  () => open(const AddressFormScreen(useGps: true)),
                ),
                tile(
                  Icons.add_location_alt_outlined,
                  context.tr('addr.add'),
                  context.tr('addr.onMap'),
                  () => open(const AddressFormScreen()),
                ),
              ],
              if (st.addresses.isNotEmpty)
                TextButton(
                  onPressed: () {
                    Navigator.pop(c);
                    open(const AddressesScreen(pickMode: true));
                  },
                  child: Text(context.tr('addr.manage')),
                ),
            ],
          ),
        ),
      );
    },
  );
}
