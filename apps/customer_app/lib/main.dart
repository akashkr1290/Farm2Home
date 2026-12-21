import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import 'customer_state.dart';
import 'screens/home_shell.dart';
import 'screens/login_screen.dart';
import 'screens/orders_screen.dart';
import 'strings.dart';

Future<void> main() async {
  final services = await AppServices.init();
  services.locale.addStrings(en: customerEn, hi: customerHi);
  final state = CustomerState(services.api);
  // forget addresses and cart when the customer logs out
  services.api.sessions.addListener(() {
    if (!services.api.sessions.loggedIn) state.reset();
  });
  services.api.beforeLogout = Push.forget;
  runApp(
    EdidsApp(
      services: services,
      titleKey: 'app.customer',
      theme: edidsTheme(const Color(0xFFF2A007)),
      home: const AuthGate(),
      navigatorKey: navigatorKey,
      wrap: (context, navigator) => CustomerScope(state: state, child: navigator),
    ),
  );
  // after the first frame, so the permission prompt appears over the app
  WidgetsBinding.instance.addPostFrameCallback((_) => _initPush(services));
}

final navigatorKey = GlobalKey<NavigatorState>();

Future<void> _initPush(AppServices services) => Push.init(
  services.api,
  onMessage: (m) {
    final ctx = navigatorKey.currentContext;
    final n = m.notification;
    if (ctx != null && n != null) showSnack(ctx, '${n.title ?? ''}\n${n.body ?? ''}'.trim());
  },
  onOpen: (data) {
    final id = int.tryParse('${data['refId'] ?? ''}');
    if (data['refType'] == 'ORDER' && id != null) {
      navigatorKey.currentState?.push(MaterialPageRoute(builder: (_) => OrderDetailScreen(orderId: id)));
    }
  },
);

/// Shows login until a customer session exists, and goes back to login on logout or expiry.
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    final sessions = context.sessions;
    return ListenableBuilder(
      listenable: sessions,
      builder: (context, _) => sessions.current?.isCustomer == true ? const HomeShell() : const LoginScreen(),
    );
  }
}
