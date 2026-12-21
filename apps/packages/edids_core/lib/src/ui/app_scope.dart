import 'package:material_ui/material_ui.dart';

import '../api_client.dart';
import '../i18n/locale_controller.dart';
import '../session.dart';

/// Gives every screen access to the API client, session and language.
class AppScope extends InheritedNotifier<LocaleController> {
  const AppScope({super.key, required this.api, required LocaleController locale, required super.child})
    : super(notifier: locale);

  final ApiClient api;

  static AppScope of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!;
}

extension AppContext on BuildContext {
  ApiClient get api => AppScope.of(this).api;
  SessionStore get sessions => AppScope.of(this).api.sessions;
  LocaleController get locale => AppScope.of(this).notifier!;
  bool get isHindi => locale.isHindi;
  String tr(String key, [Map<String, Object?> args = const {}]) => locale.t(key, args);
}
