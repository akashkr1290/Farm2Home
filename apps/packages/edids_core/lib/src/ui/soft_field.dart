import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app_scope.dart';
import 'soft.dart';

/// Form field with its label above, an icon, and an eye button for passwords.
class SoftField extends StatefulWidget {
  const SoftField({
    super.key,
    required this.controller,
    required this.label,
    required this.icon,
    this.hint,
    this.helper,
    this.prefix,
    this.password = false,
    this.digits = false,
    this.maxLength = 120,
    this.keyboard,
    this.autofill,
    this.validator,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String label;
  final IconData icon;
  final String? hint;
  final String? helper;
  final String? prefix;
  final bool password;
  final bool digits;
  final int maxLength;
  final TextInputType? keyboard;
  final String? autofill;
  final String? Function(String value)? validator;

  /// Set on the last field, so Enter sends the form.
  final VoidCallback? onSubmitted;

  @override
  State<SoftField> createState() => _SoftFieldState();
}

class _SoftFieldState extends State<SoftField> {
  late bool _hidden = widget.password;

  @override
  Widget build(BuildContext context) {
    final w = widget;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 8),
              child: Text(w.label, style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
          ),
          Semantics(
            label: w.label,
            child: TextFormField(
              controller: w.controller,
              obscureText: _hidden,
              maxLength: w.maxLength,
              keyboardType: w.keyboard ?? (w.password ? TextInputType.visiblePassword : null),
              inputFormatters: w.digits ? [FilteringTextInputFormatter.digitsOnly] : null,
              autofillHints: w.autofill == null ? null : [w.autofill!],
              textInputAction: w.onSubmitted == null ? TextInputAction.next : TextInputAction.done,
              onFieldSubmitted: w.onSubmitted == null ? null : (_) => w.onSubmitted!(),
              validator: (v) => w.validator?.call(w.password ? v ?? '' : (v ?? '').trim()),
              decoration: InputDecoration(
                hintText: w.hint,
                helperText: w.helper,
                helperMaxLines: 2,
                errorMaxLines: 2,
                counterText: '',
                prefixText: w.prefix,
                contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
                prefixIcon: Icon(w.icon, color: SoftColors.goldDark),
                suffixIcon: w.password
                    ? IconButton(
                        tooltip: context.tr(_hidden ? 'password.show' : 'password.hide'),
                        icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                        onPressed: () => setState(() => _hidden = !_hidden),
                      )
                    : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Six-digit code with a resend button that waits [resendAfter] seconds.
class CodeInput extends StatefulWidget {
  const CodeInput({super.key, required this.controller, required this.onResend, this.resendAfter = 30, this.onChanged});
  final TextEditingController controller;

  /// Sends a new code; returns true when it was sent.
  final Future<bool> Function() onResend;
  final int resendAfter;
  final VoidCallback? onChanged;

  @override
  State<CodeInput> createState() => _CodeInputState();
}

class _CodeInputState extends State<CodeInput> {
  late DateTime _readyAt = DateTime.now().add(Duration(seconds: widget.resendAfter));
  bool _sending = false;

  Future<void> _resend() async {
    setState(() => _sending = true);
    final ok = await widget.onResend();
    if (!mounted) return;
    setState(() {
      _sending = false;
      if (ok) _readyAt = DateTime.now().add(Duration(seconds: widget.resendAfter));
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      TextField(
        controller: widget.controller,
        autofocus: true,
        maxLength: 6,
        textAlign: TextAlign.center,
        keyboardType: TextInputType.number,
        autofillHints: const [AutofillHints.oneTimeCode],
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        style: const TextStyle(fontSize: 26, letterSpacing: 10, fontWeight: FontWeight.w800),
        decoration: const InputDecoration(
          hintText: '••••••',
          counterText: '',
          contentPadding: EdgeInsets.symmetric(vertical: 16),
        ),
        onChanged: (_) => widget.onChanged?.call(),
      ),
      StreamBuilder<int>(
        stream: Stream.periodic(const Duration(seconds: 1), (i) => i),
        builder: (context, _) {
          final left = _readyAt.difference(DateTime.now()).inSeconds;
          return TextButton(
            onPressed: left > 0 || _sending ? null : _resend,
            child: Text(left > 0 ? context.tr('login.resendIn', {'s': left}) : context.tr('login.resend')),
          );
        },
      ),
    ],
  );
}
