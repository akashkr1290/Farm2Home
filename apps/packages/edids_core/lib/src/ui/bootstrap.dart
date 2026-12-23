import 'package:material_ui/material_ui.dart';

import '../api_client.dart';
import '../i18n/locale_controller.dart';
import '../offline_cache.dart';
import '../session.dart';
import 'app_scope.dart';
import 'soft.dart';
import 'theme.dart';
import 'theme_controller.dart';

/// Everything an app needs before the first screen: saved login, language, cache.
class AppServices {
  AppServices._(this.api, this.locale);
  final ApiClient api;
  final LocaleController locale;

  static Future<AppServices> init() async {
    WidgetsFlutterBinding.ensureInitialized();
    final sessions = SessionStore();
    final locale = LocaleController();
    final cache = await OfflineCache.open();
    await Future.wait([sessions.load(), locale.load(), ThemeController.instance.load()]);
    return AppServices._(ApiClient(sessions, cache), locale);
  }
}

/// MaterialApp wired for Hindi/English and the shared scope.
class EdidsApp extends StatelessWidget {
  const EdidsApp({
    super.key,
    required this.services,
    required this.titleKey,
    required this.home,
    this.wrap,
    this.navigatorKey,
  });

  final AppServices services;
  final String titleKey;
  final Widget home;

  /// Wraps the navigator, so app-wide scopes are visible on every pushed screen.
  final Widget Function(BuildContext context, Widget navigator)? wrap;

  /// Lets code outside widgets (push notifications) open screens.
  final GlobalKey<NavigatorState>? navigatorKey;

  @override
  Widget build(BuildContext context) => AppScope(
    api: services.api,
    locale: services.locale,
    child: ListenableBuilder(
      listenable: Listenable.merge([services.locale, ThemeController.instance]),
      builder: (context, _) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: services.locale.t(titleKey),
        navigatorKey: navigatorKey,
        theme: edidsTheme(),
        // the colours are read while building, so fading between themes would mix them
        themeAnimationDuration: Duration.zero,
        locale: services.locale.locale,
        supportedLocales: const [Locale('hi', 'IN'), Locale('en', 'IN')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: (context, navigator) => PhoneFrame(child: wrap?.call(context, navigator!) ?? navigator!),
        home: home,
      ),
    ),
  );
}
