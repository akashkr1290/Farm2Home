import 'package:edids_core/edids_core.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../location/location_field.dart';
import '../../location/place.dart';
import '../common/form_fields.dart';
import '../common/shop_cash.dart';
import '../common/new_password.dart';

/// Retail shops: add, edit, activate/deactivate and logins (FR-001..FR-004).
class RetailersScreen extends StatefulWidget {
  const RetailersScreen({super.key});

  @override
  State<RetailersScreen> createState() => _RetailersScreenState();
}

class _RetailersScreenState extends State<RetailersScreen> {
  final _view = GlobalKey<AsyncViewState<List<Retailer>>>();

  Future<void> _push(Widget w) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => w));
    _view.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) {
    final owner = context.sessions.current!.isOwner;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('ret.title'))),
      floatingActionButton: owner
          ? FloatingActionButton.extended(
              onPressed: () => _push(const RetailerFormScreen()),
              icon: const Icon(Icons.add_business),
              label: Text(context.tr('ret.add')),
            )
          : null,
      body: AsyncView<List<Retailer>>(
        key: _view,
        load: () => context.api.getCached('/admin/retailers', (j) => asList(j, Retailer.fromJson)),
        isEmpty: (l) => l.isEmpty,
        builder: (context, list) => ListView(
          padding: const EdgeInsets.only(bottom: 88),
          children: [
            for (final r in list)
              Card(
                child: ListTile(
                  title: Text('${r.shopName} (${r.code})'),
                  subtitle: Text(
                    '${r.contactPerson} · ${r.contactMobile}\n${r.openingTime.substring(0, 5)}-${r.closingTime.substring(0, 5)}',
                  ),
                  isThreeLine: true,
                  trailing: StatusChip(r.status, prefix: 'rstatus'),
                  onTap: () => _push(RetailerDetailScreen(retailerId: r.id)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class RetailerDetailScreen extends StatefulWidget {
  const RetailerDetailScreen({super.key, required this.retailerId});
  final int retailerId;

  @override
  State<RetailerDetailScreen> createState() => _RetailerDetailScreenState();
}

class _RetailerDetailScreenState extends State<RetailerDetailScreen> {
  final _view = GlobalKey<AsyncViewState<Retailer>>();
  int get id => widget.retailerId;

  @override
  Widget build(BuildContext context) {
    final owner = context.sessions.current!.isOwner;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('ret.detail'))),
      body: AsyncView<Retailer>(
        key: _view,
        load: () => context.api.getCached('/admin/retailers/$id', (j) => Retailer.fromJson(j as Map<String, dynamic>)),
        builder: (context, r) => ListView(
          padding: const EdgeInsets.all(12),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    InfoRow(context.tr('ret.shopName'), '${r.shopName} (${r.code})', bold: true),
                    InfoRow(context.tr('batch.status'), context.tr('rstatus.${r.status}')),
                    InfoRow(context.tr('ret.person'), r.contactPerson),
                    InfoRow(context.tr('login.mobile'), r.contactMobile),
                    InfoRow(context.tr('ret.address'), r.address),
                    InfoRow(
                      context.tr('ret.hours'),
                      '${r.openingTime.substring(0, 5)} - ${r.closingTime.substring(0, 5)}',
                    ),
                    InfoRow(context.tr('ret.radius'), '${r.serviceRadiusKm} km'),
                    InfoRow(context.tr('ret.autoAccept'), context.tr(r.autoAccept ? 'yes' : 'no')),
                  ],
                ),
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.call),
                  label: Text(context.tr('call')),
                  onPressed: () => launchUrl(Uri(scheme: 'tel', path: r.contactMobile)),
                ),
                if (owner)
                  OutlinedButton.icon(
                    icon: const Icon(Icons.account_balance_wallet_outlined),
                    label: Text(context.tr('cash.andCut')),
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ShopCashScreen(shopId: r.id, shopName: r.shopName),
                      ),
                    ),
                  ),
                if (owner)
                  OutlinedButton.icon(
                    icon: const Icon(Icons.edit),
                    label: Text(context.tr('ret.edit')),
                    onPressed: () async {
                      await Navigator.push(context, MaterialPageRoute(builder: (_) => RetailerFormScreen(retailer: r)));
                      _view.currentState?.reload();
                    },
                  ),
              ],
            ),
            if (owner) ...[_ShopUsers(retailerId: r.id)],
          ],
        ),
      ),
    );
  }
}

class RetailerFormScreen extends StatefulWidget {
  const RetailerFormScreen({super.key, this.retailer});
  final Retailer? retailer;

  @override
  State<RetailerFormScreen> createState() => _RetailerFormScreenState();
}

class _RetailerFormScreenState extends State<RetailerFormScreen> {
  final _form = GlobalKey<FormState>();
  late final r = widget.retailer;
  late final _shop = TextEditingController(text: r?.shopName);
  late final _person = TextEditingController(text: r?.contactPerson);
  late final _mobile = TextEditingController(text: r?.contactMobile);
  late final _address = TextEditingController(text: r?.address);
  final _password = TextEditingController();
  late final _location = LocationController(
    r == null ? null : Spot(LatLng(r!.latitude, r!.longitude), area: r!.address, pincode: r!.pincode),
  );
  late final _radius = TextEditingController(text: (r?.serviceRadiusKm ?? 3).toString());
  late TimeOfDay _open = _parse(r?.openingTime) ?? const TimeOfDay(hour: 7, minute: 0);
  late TimeOfDay _close = _parse(r?.closingTime) ?? const TimeOfDay(hour: 21, minute: 0);
  late bool _auto = r?.autoAccept ?? false;
  late bool _active = r?.active ?? true;
  bool _saving = false;

  /// The address last filled in from the map; the owner's own text is never replaced.
  String _filled = '';

  @override
  void initState() {
    super.initState();
    _location.addListener(_fillAddress);
  }

  @override
  void dispose() {
    _location.dispose();
    for (final c in [_shop, _person, _mobile, _address, _password, _radius]) {
      c.dispose();
    }
    super.dispose();
  }

  void _fillAddress() {
    final spot = _location.value;
    if (spot == null || _address.text != _filled) return;
    final text = [
      if (!spot.area.startsWith('${spot.name},')) spot.name,
      spot.area,
    ].where((t) => t.isNotEmpty).join(', ');
    if (text.isNotEmpty) _address.text = _filled = text.length > 300 ? text.substring(0, 300) : text;
  }

  static TimeOfDay? _parse(String? s) {
    if (s == null || s.length < 5) return null;
    return TimeOfDay(hour: int.parse(s.substring(0, 2)), minute: int.parse(s.substring(3, 5)));
  }

  static String _fmt(TimeOfDay t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:00';

  Future<void> _save() async {
    if (!_location.ready(context) || !_form.currentState!.validate()) return;
    setState(() => _saving = true);
    final spot = _location.value!;
    final point = spot.point;
    final body = {
      'shopName': _shop.text.trim(),
      'contactPerson': _person.text.trim(),
      'contactMobile': _mobile.text.trim(),
      'address': _address.text.trim(),
      'pincode': spot.pincode,
      'latitude': double.parse(point.latitude.toStringAsFixed(6)),
      'longitude': double.parse(point.longitude.toStringAsFixed(6)),
      'serviceRadiusKm': double.parse(_radius.text.trim()),
      'openingTime': _fmt(_open),
      'closingTime': _fmt(_close),
      'autoAccept': _auto,
      'status': _active ? 'ACTIVE' : 'INACTIVE',
      if (r == null) 'loginPassword': _password.text,
    };
    try {
      final j = r == null
          ? await context.api.post('/admin/retailers', body: body)
          : await context.api.put('/admin/retailers/${r!.id}', body: body);
      if (!mounted) return;
      final open = j is Map ? (j['openOrdersToReassign'] as List?) ?? const [] : const [];
      if (open.isNotEmpty) {
        await showDialog<void>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(context.tr('ret.reassignTitle')),
            content: Text(context.tr('ret.reassignBody', {'orders': open.join(', ')})),
            actions: [FilledButton(onPressed: () => Navigator.pop(c), child: Text(context.tr('ok')))],
          ),
        );
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr(r == null ? 'ret.add' : 'ret.edit'))),
    body: Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          LocationField(controller: _location, radius: _radius),
          Field(_shop, 'ret.shopName', required: true, maxLength: 120),
          Field(_person, 'ret.person', required: true, maxLength: 100),
          Field(
            _mobile,
            'login.mobile',
            required: true,
            number: true,
            maxLength: 10,
            validator: (v) => mobileRegex.hasMatch(v) ? null : context.tr('login.mobile.invalid'),
          ),
          if (r == null) ...[
            Field(
              _password,
              'ret.loginPassword',
              required: true,
              maxLength: 72,
              validator: (v) => v.length < 8 ? context.tr('ret.passwordShort') : null,
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(context.tr('ret.loginHint'), style: Theme.of(context).textTheme.bodySmall),
            ),
          ],
          Field(_address, 'ret.address', required: true, maxLength: 300, maxLines: 2),
          Field(
            _radius,
            'ret.radiusKm',
            required: true,
            decimal: true,
            validator: (v) {
              final d = double.tryParse(v);
              return d == null || d < 0.5 || d > 25 ? context.tr('ret.radiusInvalid') : null;
            },
          ),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () async {
                    final t = await showTimePicker(context: context, initialTime: _open);
                    if (t != null) setState(() => _open = t);
                  },
                  child: Text('${context.tr('ret.opens')} ${_fmt(_open).substring(0, 5)}'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  onPressed: () async {
                    final t = await showTimePicker(context: context, initialTime: _close);
                    if (t != null) setState(() => _close = t);
                  },
                  child: Text('${context.tr('ret.closes')} ${_fmt(_close).substring(0, 5)}'),
                ),
              ),
            ],
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _auto,
            title: Text(context.tr('ret.autoAccept')),
            subtitle: Text(context.tr('ret.autoAcceptHint')),
            onChanged: (v) => setState(() => _auto = v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _active,
            title: Text(context.tr('rstatus.ACTIVE')),
            subtitle: Text(context.tr('ret.activeHint')),
            onChanged: (v) => setState(() => _active = v),
          ),
          const SizedBox(height: 8),
          FilledButton(onPressed: _saving ? null : _save, child: Text(context.tr('save'))),
        ],
      ),
    ),
  );
}

/// Logins for the shop (shopkeeper and helpers).
class _ShopUsers extends StatefulWidget {
  const _ShopUsers({required this.retailerId});
  final int retailerId;

  @override
  State<_ShopUsers> createState() => _ShopUsersState();
}

class _ShopUsersState extends State<_ShopUsers> {
  List<Map<String, dynamic>> _users = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final j = await guard(context, () => context.api.get('/admin/retailers/${widget.retailerId}/users'));
    if (j != null && mounted) setState(() => _users = (j as List).cast<Map<String, dynamic>>());
  }

  Future<void> _add() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => _AddUserDialog(retailerId: widget.retailerId),
    );
    if (ok == true) _load();
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Column(
      children: [
        ListTile(
          title: Text(context.tr('ret.users')),
          subtitle: Text(context.tr('ret.usersHint')),
          trailing: IconButton(icon: const Icon(Icons.person_add_alt), onPressed: _add),
        ),
        for (final u in _users)
          ListTile(
            dense: true,
            leading: const Icon(Icons.person_outline),
            title: Text('${u['fullName']}'),
            subtitle: Text('${u['mobile']}'),
            trailing: IconButton(
              tooltip: context.tr('ret.newPassword'),
              icon: const Icon(Icons.lock_reset),
              onPressed: () =>
                  setNewPassword(context, '/admin/retailers/${widget.retailerId}/users/${u['id']}/password'),
            ),
          ),
      ],
    ),
  );
}

class _AddUserDialog extends StatefulWidget {
  const _AddUserDialog({required this.retailerId});
  final int retailerId;

  @override
  State<_AddUserDialog> createState() => _AddUserDialogState();
}

class _AddUserDialogState extends State<_AddUserDialog> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _mobile = TextEditingController();
  final _password = TextEditingController();

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.tr('ret.addUser')),
    content: Form(
      key: _form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Field(_name, 'login.name', required: true, maxLength: 100),
          Field(
            _mobile,
            'login.mobile',
            required: true,
            number: true,
            maxLength: 10,
            validator: (v) => mobileRegex.hasMatch(v) ? null : context.tr('login.mobile.invalid'),
          ),
          Field(
            _password,
            'ret.passwordOptional',
            maxLength: 100,
            validator: (v) => v.length < 8 ? context.tr('ret.passwordShort') : null,
          ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: Text(context.tr('cancel'))),
      FilledButton(
        onPressed: () async {
          if (!_form.currentState!.validate()) return;
          final ok = await guard(
            context,
            () => context.api.post(
              '/admin/retailers/${widget.retailerId}/users',
              body: {'fullName': _name.text.trim(), 'mobile': _mobile.text.trim(), 'password': trimOrNull(_password)},
            ),
          );
          if (ok != null && context.mounted) Navigator.pop(context, true);
        },
        child: Text(context.tr('save')),
      ),
    ],
  );
}
