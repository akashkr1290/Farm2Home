import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app_scope.dart';
import 'format.dart';
import 'widgets.dart';

/// Mobile + OTP login (and optional password login) for one role.
///
/// [onLoggedIn] gets `true` when the backend created a new account.
class LoginForm extends StatefulWidget {
  const LoginForm({
    super.key,
    required this.role,
    this.allowPassword = false,
    this.passwordFirst = false,
    this.onLoggedIn,
    this.onForgot,
  });

  final String role;
  final bool allowPassword;

  /// Opens with the password field; OTP stays one tap away.
  final bool passwordFirst;
  final void Function(bool newUser)? onLoggedIn;

  /// Shows "Forgot password?"; gets the mobile number typed so far.
  final void Function(String mobile)? onForgot;

  @override
  State<LoginForm> createState() => _LoginFormState();
}

class _LoginFormState extends State<LoginForm> {
  final _mobile = TextEditingController();
  final _code = TextEditingController();
  bool _otpSent = false;
  late bool _usePassword = widget.passwordFirst;
  bool _busy = false;
  int _resendIn = 0;
  Timer? _timer;

  @override
  void didUpdateWidget(LoginForm old) {
    super.didUpdateWidget(old);
    if (old.role != widget.role) _reset();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _mobile.dispose();
    _code.dispose();
    super.dispose();
  }

  void _reset() => setState(() {
    _otpSent = false;
    _code.clear();
    _timer?.cancel();
    _resendIn = 0;
  });

  void _startTimer(int seconds) {
    _timer?.cancel();
    setState(() => _resendIn = seconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || _resendIn <= 1) {
        t.cancel();
        if (mounted) setState(() => _resendIn = 0);
      } else {
        setState(() => _resendIn--);
      }
    });
  }

  Future<void> _run(Future<void> Function() f) async {
    setState(() => _busy = true);
    try {
      await f();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool get _mobileOk => mobileRegex.hasMatch(_mobile.text);

  Future<void> _sendOtp() => _run(() async {
    final r = await context.api.sendOtp(_mobile.text, widget.role);
    if (!mounted) return;
    setState(() => _otpSent = true);
    _startTimer((r['resendAfterSeconds'] as num?)?.toInt() ?? 30);
  });

  Future<void> _verify() => _run(() async {
    final isNew = await context.api.verifyOtp(_mobile.text, widget.role, _code.text);
    widget.onLoggedIn?.call(isNew);
  });

  Future<void> _password() => _run(() async {
    await context.api.passwordLogin(_mobile.text, widget.role, _code.text);
    widget.onLoggedIn?.call(false);
  });

  @override
  Widget build(BuildContext context) {
    final codeOk = _usePassword ? _code.text.isNotEmpty : RegExp(r'^[0-9]{6}$').hasMatch(_code.text);
    final showCode = _usePassword || _otpSent;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _mobile,
          enabled: !_otpSent && !_busy,
          keyboardType: TextInputType.phone,
          maxLength: 10,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          style: const TextStyle(fontSize: 20, letterSpacing: 1.5),
          decoration: InputDecoration(
            labelText: context.tr('login.mobile'),
            prefixText: '+91 ',
            errorText: _mobile.text.length == 10 && !_mobileOk ? context.tr('login.mobile.invalid') : null,
          ),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => !showCode && _mobileOk ? _sendOtp() : null,
        ),
        if (showCode) ...[
          const SizedBox(height: 8),
          if (!_usePassword) Text(context.tr('login.otp', {'mobile': _mobile.text})),
          const SizedBox(height: 8),
          TextField(
            controller: _code,
            autofocus: _otpSent,
            obscureText: _usePassword,
            keyboardType: _usePassword ? TextInputType.visiblePassword : TextInputType.number,
            maxLength: _usePassword ? 100 : 6,
            autofillHints: [_usePassword ? AutofillHints.password : AutofillHints.oneTimeCode],
            inputFormatters: _usePassword ? null : [FilteringTextInputFormatter.digitsOnly],
            style: TextStyle(fontSize: 20, letterSpacing: _usePassword ? 1 : 8),
            decoration: InputDecoration(
              labelText: context.tr(_usePassword ? 'login.password' : 'login.verify'),
              counterText: _usePassword ? '' : null,
            ),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => codeOk && _mobileOk ? (_usePassword ? _password() : _verify()) : null,
          ),
        ],
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _busy || !_mobileOk || (showCode && !codeOk)
              ? null
              : (_usePassword ? _password : (_otpSent ? _verify : _sendOtp)),
          child: _busy
              ? const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2))
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(context.tr(_usePassword ? 'login.title' : (_otpSent ? 'login.verify' : 'login.sendOtp'))),
                    const SizedBox(width: 10),
                    const Icon(Icons.arrow_forward, size: 20),
                  ],
                ),
        ),
        if (_otpSent && !_usePassword)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              TextButton(onPressed: _busy ? null : _reset, child: Text(context.tr('login.changeNumber'))),
              TextButton(
                onPressed: _busy || _resendIn > 0 ? null : _sendOtp,
                child: Text(
                  _resendIn > 0 ? context.tr('login.resendIn', {'s': _resendIn}) : context.tr('login.resend'),
                ),
              ),
            ],
          ),
        if (_usePassword && widget.onForgot != null)
          TextButton(
            onPressed: _busy ? null : () => widget.onForgot!(_mobile.text),
            child: Text(context.tr('login.forgot')),
          ),
        if (widget.allowPassword)
          TextButton(
            onPressed: _busy
                ? null
                : () => setState(() {
                    _usePassword = !_usePassword;
                    _otpSent = false;
                    _code.clear();
                  }),
            child: Text(context.tr(_usePassword ? 'login.useOtp' : 'login.usePassword')),
          ),
      ],
    );
  }
}
