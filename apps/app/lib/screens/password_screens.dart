import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import 'auth_widgets.dart';

/// Step 1 of a forgotten password: which account.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key, required this.role, this.login = ''});
  final String role;
  final String login;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _form = GlobalKey<FormState>();
  late final _login = TextEditingController(text: widget.login);
  bool _busy = false;

  @override
  void dispose() {
    _login.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_busy || !_form.currentState!.validate()) return;
    final login = _login.text.trim();
    setState(() => _busy = true);
    final ok = await attempt(context, () => context.api.forgotPassword(login, widget.role));
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => ResetPasswordScreen(role: widget.role, login: login),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => AuthPage(
    title: context.tr('login.forgot'),
    subtitle: context.tr('auth.forgotSub'),
    children: [
      Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
          child: Form(
            key: _form,
            child: Column(
              children: [
                SoftField(
                  controller: _login,
                  label: context.tr('auth.login'),
                  hint: context.tr('auth.loginHint'),
                  icon: Icons.person_outline,
                  keyboard: TextInputType.emailAddress,
                  autofill: AutofillHints.username,
                  validator: (v) => isLogin(v) ? null : context.tr('auth.loginInvalid'),
                  onSubmitted: _send,
                ),
                BusyButton(busy: _busy, label: context.tr('login.sendOtp'), onPressed: _send),
              ],
            ),
          ),
        ),
      ),
    ],
  );
}

/// Step 2: the code and the new password.
class ResetPasswordScreen extends StatefulWidget {
  const ResetPasswordScreen({super.key, required this.role, required this.login});
  final String role;
  final String login;

  @override
  State<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends State<ResetPasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _repeat = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _code.dispose();
    _password.dispose();
    _repeat.dispose();
    super.dispose();
  }

  Future<void> _reset() async {
    if (_busy || _code.text.length != 6 || !_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final ok = await attempt(
      context,
      () => context.api.resetPassword(widget.login, widget.role, _code.text, _password.text),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      showSnack(context, context.tr('auth.resetDone'));
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) => AuthPage(
    title: context.tr('auth.setPassword'),
    subtitle: context.tr('auth.resetSent', {'login': widget.login}),
    children: [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Form(
            key: _form,
            child: Column(
              children: [
                CodeInput(
                  controller: _code,
                  onResend: () => attempt(context, () => context.api.forgotPassword(widget.login, widget.role)),
                  onChanged: () => setState(() {}),
                ),
                const SizedBox(height: 8),
                NewPasswordFields(password: _password, repeat: _repeat, onSubmitted: _reset),
                BusyButton(busy: _busy, label: context.tr('save'), onPressed: _code.text.length == 6 ? _reset : null),
              ],
            ),
          ),
        ),
      ),
    ],
  );
}
