import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

final _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

bool isEmail(String v) => _email.hasMatch(v);

/// Mobile number or email.
bool isLogin(String v) => mobileRegex.hasMatch(v) || isEmail(v);

/// Common frame of the sign-in, register and password screens: language, logo, title.
class AuthPage extends StatelessWidget {
  const AuthPage({super.key, required this.title, required this.subtitle, required this.children});
  final String title;
  final String subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(actions: const [ThemeButton(), LanguageButton(), SizedBox(width: 8)]),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const SoftIcon(Icons.egg_alt_outlined, size: 50),
              const SizedBox(width: 14),
              Text(
                context.tr('app.customer'),
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: SoftColors.goldDark),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Text(title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineSmall),
          Padding(
            padding: const EdgeInsets.fromLTRB(28, 6, 28, 12),
            child: Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(color: SoftColors.muted),
            ),
          ),
          ...children,
        ],
      ),
    ),
  );
}

/// Gold button that shows a spinner while [busy].
class BusyButton extends StatelessWidget {
  const BusyButton({super.key, required this.busy, required this.label, required this.onPressed});
  final bool busy;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: busy ? null : onPressed,
    child: busy ? const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2)) : Text(label),
  );
}

/// New password typed twice.
class NewPasswordFields extends StatelessWidget {
  const NewPasswordFields({super.key, required this.password, required this.repeat, this.onSubmitted});
  final TextEditingController password;
  final TextEditingController repeat;
  final VoidCallback? onSubmitted;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      SoftField(
        controller: password,
        label: context.tr('auth.newPassword'),
        hint: context.tr('auth.min8'),
        icon: Icons.lock_outline,
        password: true,
        maxLength: 72,
        autofill: AutofillHints.newPassword,
        validator: (v) => v.length < 8 ? context.tr('auth.min8') : null,
      ),
      SoftField(
        controller: repeat,
        label: context.tr('auth.repeat'),
        hint: context.tr('auth.repeatHint'),
        icon: Icons.lock_reset,
        password: true,
        maxLength: 72,
        autofill: AutofillHints.newPassword,
        validator: (v) => v != password.text ? context.tr('auth.repeatWrong') : null,
        onSubmitted: onSubmitted,
      ),
    ],
  );
}
