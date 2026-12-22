import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../business/common/login_screen.dart';

/// Customer login with mobile OTP (FR-001). New customers are asked for their name once.
class LoginScreen extends StatelessWidget {
  const LoginScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: SoftHeader(
      icon: Icons.egg_alt_outlined,
      title: context.tr('app.customer'),
      subtitle: context.tr('login.tagline'),
      actions: const [LanguageButton()],
    ),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          GlowCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(context.tr('login.hero1'), style: _hero),
                Text(context.tr('login.hero2'), style: _hero),
                Text(context.tr('login.hero3'), style: _hero.copyWith(color: SoftColors.goldDark)),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [SoftPill(context.tr('login.point1')), SoftPill(context.tr('login.point2'))],
                ),
              ],
            ),
          ),
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(context.tr('login.title'), style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 14),
                  LoginForm(
                    role: 'CUSTOMER',
                    onLoggedIn: (isNew) {
                      if (isNew) {
                        Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NameScreen()));
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.storefront, color: SoftColors.goldDark),
              title: Text(context.tr('login.business'), style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(context.tr('login.businessHint')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BusinessLoginScreen())),
            ),
          ),
        ],
      ),
    ),
  );

  static const _hero = TextStyle(fontSize: 27, height: 1.2, fontWeight: FontWeight.w800);
}

/// Asks a new customer for their name and saves it to the profile.
class NameScreen extends StatefulWidget {
  const NameScreen({super.key});

  @override
  State<NameScreen> createState() => _NameScreenState();
}

class _NameScreenState extends State<NameScreen> {
  final _name = TextEditingController();
  bool _busy = false;

  Future<void> _save() async {
    setState(() => _busy = true);
    final body = {'fullName': _name.text.trim(), 'preferredLanguage': context.locale.lang};
    final ok = await guard(context, () => context.api.put('/customer/profile', body: body));
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok != null) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(automaticallyImplyLeading: false),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(context.tr('login.welcome'), style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 16),
        TextField(
          controller: _name,
          autofocus: true,
          maxLength: 100,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(labelText: context.tr('login.name')),
          onChanged: (_) => setState(() {}),
        ),
        FilledButton(onPressed: _busy || _name.text.trim().length < 2 ? null : _save, child: Text(context.tr('save'))),
      ],
    ),
  );
}
