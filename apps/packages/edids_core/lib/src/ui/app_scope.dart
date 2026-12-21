import 'package:material_ui/material_ui.dart';

import '../api_client.dart';
import '../i18n/locale_controller.dart';
import '../session.dart';

/// Gives every screen access to the API client, session and language.
class AppScope extends InheritedNotifier<LocaleController> {
  const AppScope({super.key, required this.api, required LocaleController locale, required super.child})
    : super(notifier: locale);

  final ApiClient api;

  /// Rebuilds the caller when the language changes.
  static AppScope of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!;

  /// No rebuild dependency; safe in initState and callbacks.
  static AppScope read(BuildContext context) => context.getInheritedWidgetOfExactType<AppScope>()!;
}

extension AppContext on BuildContext {
  ApiClient get api => AppScope.read(this).api;
  SessionStore get sessions => AppScope.read(this).api.sessions;
  LocaleController get locale => AppScope.read(this).notifier!;
  bool get isHindi => AppScope.of(this).notifier!.isHindi;
  String tr(String key, [Map<String, Object?> args = const {}]) => AppScope.of(this).notifier!.t(key, args);
}
