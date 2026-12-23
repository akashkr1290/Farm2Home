import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../screens/password_screens.dart';

/// Opened from the customer login. Login for retailer, owner, farm staff and admin. Everyone starts with a password;
/// OTP is one tap away.
class BusinessLoginScreen extends StatefulWidget {
  const BusinessLoginScreen({super.key});

  @override
  State<BusinessLoginScreen> createState() => _BusinessLoginScreenState();
}

class _BusinessLoginScreenState extends State<BusinessLoginScreen> {
  String _role = 'RETAILER';

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('login.business')), actions: const [LanguageButton(), SizedBox(width: 8)]),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          SectionTitle(context.tr('login.role')),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (role, icon) in _roles)
                  Expanded(
                    child: SoftAction(
                      icon,
                      context.tr('role.$role'),
                      selected: _role == role,
                      onTap: () => setState(() => _role = role),
                    ),
                  ),
              ],
            ),
          ),
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 20, 18, 10),
              child: LoginForm(
                key: ValueKey(_role),
                role: _role,
                allowPassword: true,
                passwordFirst: true,
                // shops and farm staff ask the owner or the admin for a new password
                onForgot: _role != 'OWNER' && _role != 'ADMIN'
                    ? null
                    : (mobile) => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => ForgotPasswordScreen(role: _role, login: mobile),
                        ),
                      ),
                // the app's home switches to this role's screens under this page
                onLoggedIn: (_) => Navigator.of(context).maybePop(),
              ),
            ),
          ),
          Center(
            child: TextButton(
              onPressed: () => setState(() => _role = _role == 'ADMIN' ? 'RETAILER' : 'ADMIN'),
              child: Text(context.tr(_role == 'ADMIN' ? 'login.business' : 'login.admin')),
            ),
          ),
        ],
      ),
    ),
  );

  static const _roles = [
    ('RETAILER', Icons.storefront),
    ('OWNER', Icons.agriculture),
    ('FARM_STAFF', Icons.badge_outlined),
  ];
}
