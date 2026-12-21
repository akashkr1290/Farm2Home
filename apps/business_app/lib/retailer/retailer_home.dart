import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../common/logout_tile.dart';

/// Retailer home. Sections are added feature by feature.
class RetailerHome extends StatelessWidget {
  const RetailerHome({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.sessions.current!;
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('role.RETAILER')),
        actions: [
          NotificationBell(
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const NotificationsScreen())),
          ),
        ],
      ),
      body: ListView(
        children: [
          ListTile(leading: const Icon(Icons.storefront), title: Text(s.fullName ?? '')),
          const Divider(),
          const SettingsTiles(),
        ],
      ),
    );
  }
}
