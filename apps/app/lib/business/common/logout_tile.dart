import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

/// Language, theme and logout, used in both role menus.
class SettingsTiles extends StatelessWidget {
  const SettingsTiles({super.key});

  @override
  Widget build(BuildContext context) => Column(
    children: [
      ListTile(
        leading: const Icon(Icons.translate),
        title: Text(context.tr('language')),
        trailing: SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'hi', label: Text('हिंदी')),
            ButtonSegment(value: 'en', label: Text('English')),
          ],
          selected: {context.locale.lang},
          onSelectionChanged: (v) => context.locale.set(v.first),
        ),
      ),
      const ThemeTile(),
      ListTile(
        leading: Icon(Icons.logout, color: Theme.of(context).colorScheme.error),
        title: Text(context.tr('logout')),
        onTap: () async {
          if (await confirm(context, context.tr('logout.confirm')) && context.mounted) await context.api.logout();
        },
      ),
    ],
  );
}
