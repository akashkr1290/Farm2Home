import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

/// Bottom navigation: Eggs, My orders, Account.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final pages = [
      EmptyView(text: context.tr('tab.shop')),
      EmptyView(text: context.tr('tab.orders')),
      EmptyView(text: context.tr('tab.account')),
    ];
    return Scaffold(
      body: SafeArea(
        child: IndexedStack(index: _tab, children: pages),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: [
          NavigationDestination(icon: const Icon(Icons.egg_outlined), label: context.tr('tab.shop')),
          NavigationDestination(icon: const Icon(Icons.receipt_long_outlined), label: context.tr('tab.orders')),
          NavigationDestination(icon: const Icon(Icons.person_outline), label: context.tr('tab.account')),
        ],
      ),
    );
  }
}
