import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import 'auth_widgets.dart';

/// New customer account; a code sent by email (or SMS, when the server offers it) confirms it (FR-021).
class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _mobile = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _repeat = TextEditingController();
  bool _smsOffered = false;
  bool _bySms = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    context.api.smsCodesOffered().then((v) {
      if (mounted) setState(() => _smsOffered = v);
    }).ignore();
  }

  @override
  void dispose() {
    for (final c in [_name, _mobile, _email, _password, _repeat]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _create() async {
    if (_busy || !_form.currentState!.validate()) return;
    final api = context.api;
    final body = {
      'fullName': _name.text.trim(),
      'mobile': _mobile.text,
      'email': _email.text.trim().isEmpty ? null : _email.text.trim(),
      'password': _password.text,
      'channel': _bySms ? 'SMS' : 'EMAIL',
      'language': context.locale.lang,
    };
    setState(() => _busy = true);
    final ok = await attempt(context, () => api.register(body));
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ConfirmAccountScreen(
          destination: _bySms ? _mobile.text : _email.text.trim(),
          resend: () => api.register(body),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AuthPage(
    title: context.tr('auth.create'),
    subtitle: context.tr('auth.createSub'),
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
                    controller: _name,
                    label: context.tr('login.name'),
                    hint: context.tr('auth.nameHint'),
                    icon: Icons.badge_outlined,
                    maxLength: 100,
                    keyboard: TextInputType.name,
                    autofill: AutofillHints.name,
                    validator: (v) => v.length < 2 ? context.tr('required') : null,
                  ),
                  SoftField(
                    controller: _mobile,
                    label: context.tr('login.mobile'),
                    hint: context.tr('auth.mobileHint'),
                    helper: context.tr('auth.mobileHelp'),
                    icon: Icons.phone_android,
                    prefix: '+91 ',
                    digits: true,
                    maxLength: 10,
                    keyboard: TextInputType.phone,
                    autofill: AutofillHints.telephoneNumberNational,
                    validator: (v) => mobileRegex.hasMatch(v) ? null : context.tr('login.mobile.invalid'),
                  ),
                  if (_smsOffered) ...[
                    Text(context.tr('auth.codeBy'), style: const TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    SegmentedButton<bool>(
                      segments: [
                        ButtonSegment(value: false, label: Text(context.tr('auth.byEmail'))),
                        ButtonSegment(value: true, label: Text(context.tr('auth.bySms'))),
                      ],
                      selected: {_bySms},
                      onSelectionChanged: (v) => setState(() => _bySms = v.first),
                    ),
                    const SizedBox(height: 16),
                  ],
                  SoftField(
                    controller: _email,
                    label: context.tr(_bySms ? 'account.email' : 'auth.email'),
                    hint: 'name@gmail.com',
                    helper: _bySms ? null : context.tr('auth.emailHelp'),
                    icon: Icons.alternate_email,
                    keyboard: TextInputType.emailAddress,
                    autofill: AutofillHints.email,
                    validator: (v) => isEmail(v) || (_bySms && v.isEmpty) ? null : context.tr('account.emailInvalid'),
                  ),
                  NewPasswordFields(password: _password, repeat: _repeat, onSubmitted: _create),
                  const SizedBox(height: 4),
                  BusyButton(busy: _busy, label: context.tr('auth.createButton'), onPressed: _create),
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
          Text(context.tr('auth.haveAccount')),
          TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(context.tr('auth.signIn'))),
        ],
      ),
    ],
  );
}

/// Asks for the code that was sent to [destination]; the right code creates the account and logs in.
class ConfirmAccountScreen extends StatefulWidget {
  const ConfirmAccountScreen({super.key, required this.destination, required this.resend});
  final String destination;
  final Future<void> Function() resend;

  @override
  State<ConfirmAccountScreen> createState() => _ConfirmAccountScreenState();
}

class _ConfirmAccountScreenState extends State<ConfirmAccountScreen> {
  final _code = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    setState(() => _busy = true);
    final ok = await attempt(context, () => context.api.confirmRegistration(widget.destination, _code.text));
    if (!mounted) return;
    setState(() => _busy = false);
    // now logged in: the app's home already shows the customer screens
    if (ok) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  @override
  Widget build(BuildContext context) => AuthPage(
    title: context.tr('auth.enterCode'),
    subtitle: context.tr(widget.destination.contains('@') ? 'auth.codeSentEmail' : 'auth.codeSent', {
      'to': widget.destination,
    }),
    children: [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            children: [
              CodeInput(
                controller: _code,
                onResend: () => attempt(context, widget.resend),
                onChanged: () => setState(() {}),
              ),
              const SizedBox(height: 4),
              BusyButton(
                busy: _busy,
                label: context.tr('login.verify'),
                onPressed: _code.text.length == 6 ? _confirm : null,
              ),
            ],
          ),
        ),
      ),
    ],
  );
}
