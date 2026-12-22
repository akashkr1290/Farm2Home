import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../business/common/login_screen.dart';
import 'auth_widgets.dart';
import 'password_screens.dart';
import 'register_screen.dart';

/// Customer sign-in with mobile number or email and password (FR-021).
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _login = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _login.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() => _busy = true);
    // on success the app's home switches to the customer screens
    await attempt(context, () => context.api.passwordLogin(_login.text.trim(), 'CUSTOMER', _password.text));
    if (mounted) setState(() => _busy = false);
  }

  void _open(Widget page) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));

  @override
  Widget build(BuildContext context) => AuthPage(
    title: context.tr('auth.welcome'),
    subtitle: context.tr('auth.welcomeSub'),
    children: [
      Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
          child: Form(
            key: _form,
            child: AutofillGroup(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SoftField(
                    controller: _login,
                    label: context.tr('auth.login'),
                    hint: context.tr('auth.loginHint'),
                    icon: Icons.person_outline,
                    keyboard: TextInputType.emailAddress,
                    autofill: AutofillHints.username,
                    validator: (v) => isLogin(v) ? null : context.tr('auth.loginInvalid'),
                  ),
                  SoftField(
                    controller: _password,
                    label: context.tr('login.password'),
                    hint: context.tr('auth.passwordHint'),
                    icon: Icons.lock_outline,
                    password: true,
                    maxLength: 72,
                    autofill: AutofillHints.password,
                    validator: (v) => v.isEmpty ? context.tr('required') : null,
                    onSubmitted: _signIn,
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () => _open(ForgotPasswordScreen(role: 'CUSTOMER', login: _login.text.trim())),
                      child: Text(context.tr('login.forgot')),
                    ),
                  ),
                  const SizedBox(height: 4),
                  BusyButton(busy: _busy, label: context.tr('auth.signIn'), onPressed: _signIn),
                ],
              ),
            ),
          ),
        ),
      ),
      Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(context.tr('auth.noAccount')),
          TextButton(onPressed: () => _open(const RegisterScreen()), child: Text(context.tr('auth.register'))),
        ],
      ),
      Card(
        child: ListTile(
          leading: const Icon(Icons.storefront, color: SoftColors.goldDark),
          title: Text(context.tr('login.business'), style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(context.tr('login.businessHint')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _open(const BusinessLoginScreen()),
        ),
      ),
    ],
  );
}
