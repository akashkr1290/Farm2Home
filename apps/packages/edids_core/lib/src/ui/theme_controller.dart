import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../i18n/locale_controller.dart';
import 'app_scope.dart';
import 'soft.dart';

/// Light, dark or the same as the phone (the default); saved on the phone.
class ThemeController extends ChangeNotifier with WidgetsBindingObserver {
  ThemeController._();
  static final instance = ThemeController._();
  static const _key = 'theme';

  ThemeMode _mode = ThemeMode.system;
  ThemeMode get mode => _mode;

  Future<void> load() async {
    final saved = (await SharedPreferences.getInstance()).getString(_key);
    _mode = ThemeMode.values.where((m) => m.name == saved).firstOrNull ?? ThemeMode.system;
    WidgetsBinding.instance.addObserver(this);
    _apply();
  }

  Future<void> set(ThemeMode mode) async {
    _mode = mode;
    _apply();
    await (await SharedPreferences.getInstance()).setString(_key, mode.name);
  }

  @override
  void didChangePlatformBrightness() => _apply();

  void _apply() {
    SoftColors.dark = switch (_mode) {
      ThemeMode.system => WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.dark,
      ThemeMode.dark => true,
      ThemeMode.light => false,
    };
    // screens read SoftColors directly, so all of them are built again
    void rebuild(Element e) {
      e.markNeedsBuild();
      e.visitChildren(rebuild);
    }

    WidgetsBinding.instance.rootElement?.visitChildren(rebuild);
    notifyListeners();
  }
}

String _name(LocaleController l, ThemeMode m) => l.t('theme.${m.name}');

/// Sun or moon that switches between light and dark, for the app bar of the login screens.
class ThemeButton extends StatelessWidget {
  const ThemeButton({super.key});

  @override
  Widget build(BuildContext context) {
    final other = SoftColors.dark ? ThemeMode.light : ThemeMode.dark;
    return TextButton.icon(
      onPressed: () => ThemeController.instance.set(other),
      icon: Icon(SoftColors.dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined, size: 20),
      label: Text(_name(context.locale, other)),
    );
  }
}

/// Opens [ThemeScreen]; used in every role's menu.
class ThemeTile extends StatelessWidget {
  const ThemeTile({super.key});

  @override
  Widget build(BuildContext context) => ListTile(
    leading: const Icon(Icons.dark_mode_outlined),
    title: Text(context.tr('theme')),
    subtitle: Text(_name(context.locale, ThemeController.instance.mode)),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const ThemeScreen())),
  );
}

class ThemeScreen extends StatelessWidget {
  const ThemeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final current = ThemeController.instance.mode;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('theme'))),
      body: ListView(
        children: [
          Card(
            child: Column(
              children: [
                for (final m in ThemeMode.values)
                  ListTile(
                    leading: Icon(
                      m == current ? Icons.radio_button_checked : Icons.radio_button_off,
                      color: m == current ? SoftColors.goldDark : SoftColors.muted,
                    ),
                    title: Text(_name(context.locale, m)),
                    subtitle: Text(context.tr('theme.${m.name}Hint')),
                    selected: m == current,
                    onTap: () => ThemeController.instance.set(m),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
