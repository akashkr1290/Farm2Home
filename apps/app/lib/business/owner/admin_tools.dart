import 'dart:convert';

import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../common/form_fields.dart';
import '../common/new_password.dart';

/// Logins of the owner, farm staff and shops: add, stop, allow, new password. Admin only.
class AccountsScreen extends StatefulWidget {
  const AccountsScreen({super.key});

  @override
  State<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends State<AccountsScreen> {
  final _view = GlobalKey<AsyncViewState<List<Map<String, dynamic>>>>();

  Future<void> _add() async {
    final ok = await Navigator.push(context, MaterialPageRoute<bool>(builder: (_) => const AccountFormScreen()));
    if (ok == true) _view.currentState?.reload();
  }

  Future<void> _switch(Map<String, dynamic> a, bool on) async {
    if (!on && !await confirm(context, context.tr('admin.disableConfirm', {'name': a['fullName']}))) return;
    if (!mounted) return;
    final ok = await attempt(
      context,
      () => context.api.post('/admin/accounts/${a['id']}/${on ? 'enable' : 'disable'}'),
    );
    if (ok) _view.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('admin.accounts'))),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: _add,
      icon: const Icon(Icons.person_add_alt),
      label: Text(context.tr('admin.addAccount')),
    ),
    body: AsyncView<List<Map<String, dynamic>>>(
      key: _view,
      load: () => context.api.getCached('/admin/accounts', (j) => (j as List).cast<Map<String, dynamic>>()),
      isEmpty: (l) => l.isEmpty,
      builder: (context, list) => ListView(
        padding: const EdgeInsets.only(bottom: 88),
        children: [
          for (final a in list)
            Card(
              child: ListTile(
                title: Text('${a['fullName']}'),
                subtitle: Text(
                  [
                    '${context.tr('role.${a['role']}')} · ${a['mobile']}',
                    if (a['shopName'] != null) '${a['shopName']}',
                    if (a['email'] != null) '${a['email']}',
                    if (a['status'] != 'ACTIVE') context.tr('rstatus.INACTIVE'),
                  ].join('\n'),
                  style: a['status'] == 'ACTIVE' ? null : TextStyle(color: SoftColors.bad),
                ),
                trailing: PopupMenuButton<String>(
                  onSelected: (v) => switch (v) {
                    'password' => setNewPassword(context, '/admin/accounts/${a['id']}/password'),
                    _ => _switch(a, v == 'enable'),
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(value: 'password', child: Text(context.tr('ret.newPassword'))),
                    if (a['status'] == 'ACTIVE')
                      PopupMenuItem(value: 'disable', child: Text(context.tr('admin.disable')))
                    else
                      PopupMenuItem(value: 'enable', child: Text(context.tr('admin.enable'))),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

/// New owner or farm staff login. Shop logins are made with the shop.
class AccountFormScreen extends StatefulWidget {
  const AccountFormScreen({super.key});

  @override
  State<AccountFormScreen> createState() => _AccountFormScreenState();
}

class _AccountFormScreenState extends State<AccountFormScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _mobile = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  String _role = 'OWNER';
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_name, _mobile, _email, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    final ok = await attempt(
      context,
      () => context.api.post(
        '/admin/accounts',
        body: {
          'role': _role,
          'fullName': _name.text.trim(),
          'mobile': _mobile.text.trim(),
          'email': trimOrNull(_email),
          'password': _password.text,
        },
      ),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('admin.addAccount'))),
    body: Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SegmentedButton<String>(
            segments: [
              for (final r in const ['OWNER', 'FARM_STAFF'])
                ButtonSegment(value: r, label: Text(context.tr('role.$r'))),
            ],
            selected: {_role},
            onSelectionChanged: (v) => setState(() => _role = v.first),
          ),
          const SizedBox(height: 16),
          Field(_name, 'login.name', required: true, maxLength: 100),
          Field(
            _mobile,
            'login.mobile',
            required: true,
            number: true,
            maxLength: 10,
            validator: (v) => mobileRegex.hasMatch(v) ? null : context.tr('login.mobile.invalid'),
          ),
          Field(_email, 'admin.emailOptional', maxLength: 120),
          Field(
            _password,
            'login.password',
            required: true,
            maxLength: 72,
            validator: (v) => v.length < 8 ? context.tr('ret.passwordShort') : null,
          ),
          const SizedBox(height: 8),
          FilledButton(onPressed: _saving ? null : _save, child: Text(context.tr('save'))),
        ],
      ),
    ),
  );
}

/// Which outside services are set up on the server. Admin only.
class SystemScreen extends StatelessWidget {
  const SystemScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('admin.system'))),
    body: AsyncView<Map<String, dynamic>>(
      load: () => context.api.getCached('/admin/system', (j) => j as Map<String, dynamic>),
      builder: (context, m) => ListView(
        children: [
          for (final e in m.entries)
            Card(
              child: ListTile(
                leading: Icon(
                  e.value == true ? Icons.check_circle : Icons.remove_circle_outline,
                  color: e.value == true ? SoftColors.good : SoftColors.muted,
                ),
                title: Text(context.tr('sys.${e.key}')),
                subtitle: Text(context.tr(e.value == true ? 'sys.on' : 'sys.off')),
              ),
            ),
          Padding(padding: const EdgeInsets.all(20), child: Text(context.tr('sys.hint'))),
        ],
      ),
    ),
  );
}

/// Who changed what, newest first. Admin only.
class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  /// "₹170 to ₹180" for a price or a setting; other changes have no short text.
  static String _change(Map<String, dynamic> a) {
    String? one(Object? json) {
      final m = json is String ? jsonDecode(json) : json;
      return m is Map && m.length == 1 ? '${m.values.first}' : null;
    }

    final from = one(a['oldValue']), to = one(a['newValue']);
    return [if (from != null && to != null) '$from → $to' else ?to].join();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('admin.history'))),
    body: AsyncView<List<Map<String, dynamic>>>(
      load: () => context.api.getCached('/admin/audit-logs', (j) => (j as List).cast<Map<String, dynamic>>()),
      isEmpty: (l) => l.isEmpty,
      builder: (context, list) => ListView(
        children: [
          for (final a in list)
            ListTile(
              leading: const Icon(Icons.history),
              title: Text(_title(context, a)),
              subtitle: Text(
                [
                  _change(a),
                  '${a['userName'] ?? context.tr('role.SYSTEM')} · ${dateTimeText(asUtcTime(a['createdAt']))}',
                ].where((t) => t.isNotEmpty).join('\n'),
              ),
            ),
        ],
      ),
    ),
  );

  static String _title(BuildContext context, Map<String, dynamic> a) {
    final action = context.tr('act.${a['action']}');
    if (a['action'] != 'SETTING_UPDATE') return action.startsWith('act.') ? '${a['action']}' : action;
    final setting = context.tr('set.${a['entity']}');
    return '$action: ${setting.startsWith('set.') ? a['entity'] : setting}';
  }
}
