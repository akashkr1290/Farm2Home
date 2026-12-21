import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

/// Opened from the customer login. Login for owner, farm staff and retailer. Owner and staff use a password
/// (OTP also works); retailers usually use OTP.
class BusinessLoginScreen extends StatefulWidget {
  const BusinessLoginScreen({super.key});

  @override
  State<BusinessLoginScreen> createState() => _BusinessLoginScreenState();
}

class _BusinessLoginScreenState extends State<BusinessLoginScreen> {
  String _role = 'RETAILER';

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(actions: const [LanguageButton()]),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Icon(Icons.agriculture, size: 72, color: Theme.of(context).colorScheme.primary),
          const SizedBox(height: 8),
          Text(
            context.tr('app.business'),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 24),
          Text(context.tr('login.role')),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: [
              ButtonSegment(
                value: 'RETAILER',
                label: Text(context.tr('role.RETAILER')),
                icon: const Icon(Icons.storefront),
              ),
              ButtonSegment(value: 'OWNER', label: Text(context.tr('role.OWNER')), icon: const Icon(Icons.agriculture)),
              ButtonSegment(
                value: 'FARM_STAFF',
                label: Text(context.tr('role.FARM_STAFF')),
                icon: const Icon(Icons.badge_outlined),
              ),
            ],
            selected: {_role},
            showSelectedIcon: false,
            onSelectionChanged: (v) => setState(() => _role = v.first),
          ),
          const SizedBox(height: 24),
          LoginForm(
            key: ValueKey(_role),
            role: _role,
            allowPassword: true,
            // the app's home switches to this role's screens under this page
            onLoggedIn: (_) => Navigator.of(context).maybePop(),
          ),
        ],
      ),
    ),
  );
}
