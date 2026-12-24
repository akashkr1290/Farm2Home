import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import 'addresses_screen.dart';
import 'orders_screen.dart';
import 'support_screen.dart';

/// Profile, addresses, language, theme, notifications and logout.
class AccountScreen extends StatelessWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.sessions.current;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('tab.account'))),
      body: ListView(
        children: [
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.person)),
            title: Text(s?.fullName ?? ''),
            subtitle: Text(context.tr('account.editProfile')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ProfileScreen())),
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.location_on_outlined),
            title: Text(context.tr('addr.title')),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AddressesScreen())),
          ),
          ListTile(
            leading: const Icon(Icons.support_agent),
            title: Text(context.tr('sup.title')),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SupportScreen())),
          ),
          ListTile(
            leading: const Icon(Icons.notifications_outlined),
            title: Text(context.tr('notifications')),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CustomerNotifications())),
          ),
          ListTile(
            leading: const Icon(Icons.translate),
            title: Text(context.tr('language')),
            trailing: SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'hi', label: Text('हिंदी')),
                ButtonSegment(value: 'en', label: Text('English')),
              ],
              selected: {context.locale.lang},
              onSelectionChanged: (v) {
                context.locale.set(v.first);
                context.api
                    .put(
                      '/customer/profile',
                      body: {'fullName': s?.fullName ?? 'Customer', 'preferredLanguage': v.first},
                    )
                    .ignore();
              },
            ),
          ),
          const ThemeTile(),
          const Divider(),
          ListTile(
            leading: Icon(Icons.logout, color: Theme.of(context).colorScheme.error),
            title: Text(context.tr('logout')),
            onTap: () async {
              if (await confirm(context, context.tr('logout.confirm')) && context.mounted) await context.api.logout();
            },
          ),
        ],
      ),
    );
  }
}

/// Notifications; they open the order or the complaint.
class CustomerNotifications extends StatelessWidget {
  const CustomerNotifications({super.key});

  @override
  Widget build(BuildContext context) => NotificationsScreen(
    onOpen: (context, n) {
      if (n.refType == 'ORDER' && n.refId != null) {
        Navigator.push(context, MaterialPageRoute(builder: (_) => OrderDetailScreen(orderId: n.refId!)));
      } else if (n.refType == 'COMPLAINT') {
        Navigator.push(context, MaterialPageRoute(builder: (_) => const SupportScreen()));
      }
    },
  );
}

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  String? _mobile;
  bool _emailVerified = false;
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final j = await guard(context, () => context.api.get('/customer/profile'));
    if (!mounted) return;
    if (j is Map<String, dynamic>) {
      _name.text = asStr(j['fullName']) ?? '';
      _email.text = asStr(j['email']) ?? '';
      _mobile = asStr(j['mobile']);
      _emailVerified = asBool(j['emailVerified']);
    }
    setState(() => _loading = false);
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    final api = context.api;
    final ok = await guard(
      context,
      () => api.put(
        '/customer/profile',
        body: {
          'fullName': _name.text.trim(),
          'email': _email.text.trim().isEmpty ? null : _email.text.trim(),
          'preferredLanguage': context.locale.lang,
        },
      ),
    );
    if (ok != null) {
      // keep the name shown in the app in step
      final s = api.sessions.current!;
      await api.sessions.save(
        Session(
          accessToken: s.accessToken,
          refreshToken: s.refreshToken,
          expiresAt: s.expiresAt,
          userId: s.userId,
          role: s.role,
          retailerId: s.retailerId,
          fullName: _name.text.trim(),
        ),
      );
    }
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok != null) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('profile'))),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : Form(
            key: _form,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_mobile != null) InfoRow(context.tr('login.mobile'), '+91 $_mobile'),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _name,
                  maxLength: 100,
                  decoration: InputDecoration(labelText: context.tr('login.name')),
                  validator: (v) => (v ?? '').trim().length < 2 ? context.tr('required') : null,
                ),
                TextFormField(
                  controller: _email,
                  // a confirmed email is used to sign in, so it stays as it is
                  readOnly: _emailVerified,
                  maxLength: 120,
                  keyboardType: TextInputType.emailAddress,
                  decoration: InputDecoration(labelText: context.tr('account.email')),
                  validator: (v) => (v ?? '').isEmpty || RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v!)
                      ? null
                      : context.tr('account.emailInvalid'),
                ),
                const SizedBox(height: 8),
                FilledButton(onPressed: _saving ? null : _save, child: Text(context.tr('save'))),
              ],
            ),
          ),
  );
}
