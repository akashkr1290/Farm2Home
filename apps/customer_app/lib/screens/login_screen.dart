import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

/// Placeholder until OTP login is added.
class LoginScreen extends StatelessWidget {
  const LoginScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(context.tr('app.customer')), actions: const [LanguageButton()]),
        body: EmptyView(text: context.tr('login.title')),
      );
}
