import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import 'common/login_screen.dart';
import 'owner/owner_home.dart';
import 'retailer/retailer_home.dart';
import 'strings.dart';

final navigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  final services = await AppServices.init();
  services.locale.addStrings(en: businessEn, hi: businessHi);
  services.api.beforeLogout = Push.forget;
  runApp(
    EdidsApp(
      services: services,
      titleKey: 'app.business',
      theme: edidsTheme(const Color(0xFF2E7D32)),
      navigatorKey: navigatorKey,
      home: const RoleGate(),
    ),
  );
  WidgetsBinding.instance.addPostFrameCallback(
    (_) => Push.init(
      services.api,
      onMessage: (m) {
        final ctx = navigatorKey.currentContext;
        final n = m.notification;
        if (ctx != null && n != null) showSnack(ctx, '${n.title ?? ''}\n${n.body ?? ''}'.trim());
      },
    ),
  );
}

/// One app, three roles: the login decides which screens appear (SRS v1.1).
/// Owner and farm staff get the farm screens; retailers get only their shop.
class RoleGate extends StatelessWidget {
  const RoleGate({super.key});

  @override
  Widget build(BuildContext context) {
    final sessions = context.sessions;
    return ListenableBuilder(
      listenable: sessions,
      builder: (context, _) {
        final s = sessions.current;
        if (s == null || s.isCustomer) return const BusinessLoginScreen();
        if (s.isRetailer) return const RetailerHome();
        return const OwnerHome();
      },
    );
  }
}
