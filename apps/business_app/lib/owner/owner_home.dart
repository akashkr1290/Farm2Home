import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../common/logout_tile.dart';

/// Farm owner / staff home. Sections are added feature by feature.
class OwnerHome extends StatelessWidget {
  const OwnerHome({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.sessions.current!;
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('role.${s.role}')),
        actions: [
          NotificationBell(
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const NotificationsScreen())),
          ),
        ],
      ),
      body: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.person),
            title: Text(s.fullName ?? ''),
            subtitle: Text(context.tr('role.${s.role}')),
          ),
          const Divider(),
          const SettingsTiles(),
        ],
      ),
    );
  }
}
