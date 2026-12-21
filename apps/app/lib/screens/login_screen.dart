import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../business/common/login_screen.dart';

/// Customer login with mobile OTP (FR-001). New customers are asked for their name once.
class LoginScreen extends StatelessWidget {
  const LoginScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(actions: const [LanguageButton()]),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Icon(Icons.egg_alt, size: 80, color: Theme.of(context).colorScheme.primary),
          const SizedBox(height: 8),
          Text(
            context.tr('app.customer'),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          Text(context.tr('login.tagline'), textAlign: TextAlign.center),
          const SizedBox(height: 32),
          LoginForm(
            role: 'CUSTOMER',
            onLoggedIn: (isNew) {
              if (isNew) {
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NameScreen()));
              }
            },
          ),
          const SizedBox(height: 24),
          TextButton.icon(
            icon: const Icon(Icons.storefront),
            label: Text(context.tr('login.business')),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BusinessLoginScreen())),
          ),
        ],
      ),
    ),
  );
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
