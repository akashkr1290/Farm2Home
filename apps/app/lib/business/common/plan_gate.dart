import 'dart:async';

import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../retailer/orders_screen.dart';

/// Until when the admin has allowed the app for the owner and the shops.
class AppPlan {
  AppPlan(this.validUntil, this.daysLeft, this.ended, this.adminMobile);
  final DateTime? validUntil;

  /// 0 on the last day; null without a limit.
  final int? daysLeft;
  final bool ended;
  final String? adminMobile;

  factory AppPlan.fromJson(Map<String, dynamic> j) =>
      AppPlan(asDate(j['validUntil']), asIntOrNull(j['daysLeft']), j['ended'] == true, asStr(j['adminMobile']));

  void callAdmin() => launchUrl(Uri(scheme: 'tel', path: adminMobile));
}

/// Shows [child] while the app plan runs and a lock screen after its end. Never locks the admin.
class PlanGate extends StatefulWidget {
  const PlanGate({super.key, required this.child});
  final Widget child;

  static AppPlan? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<_PlanScope>()?.plan;

  @override
  State<PlanGate> createState() => _PlanGateState();
}

class _PlanGateState extends State<PlanGate> with WidgetsBindingObserver {
  AppPlan? _plan;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (context.sessions.current!.isAdmin) return;
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(minutes: 10), (_) => _check());
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    try {
      final j = await context.api.get('/me/app-status');
      if (mounted) setState(() => _plan = AppPlan.fromJson(j as Map<String, dynamic>));
    } catch (_) {
      // offline: the server refuses the calls itself when the plan has ended
    }
  }

  @override
  Widget build(BuildContext context) => _PlanScope(
    plan: _plan,
    child: _plan?.ended == true ? _PlanEnded(_plan!, onRetry: _check) : widget.child,
  );
}

class _PlanScope extends InheritedWidget {
  const _PlanScope({required this.plan, required super.child});
  final AppPlan? plan;

  @override
  bool updateShouldNotify(_PlanScope old) => old.plan != plan;
}

class _PlanEnded extends StatelessWidget {
  const _PlanEnded(this.plan, {required this.onRetry});
  final AppPlan plan;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(Icons.lock_clock_outlined, size: 72, color: SoftColors.goldDark),
              const SizedBox(height: 16),
              Text(
                context.tr('plan.ended'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              Text(
                context.tr('plan.endedText'),
                textAlign: TextAlign.center,
                style: TextStyle(color: SoftColors.muted),
              ),
              const SizedBox(height: 24),
              if (plan.adminMobile != null)
                FilledButton.icon(
                  onPressed: plan.callAdmin,
                  icon: const Icon(Icons.call),
                  label: Text(context.tr('plan.call')),
                ),
              const SizedBox(height: 12),
              if (context.sessions.current!.isRetailer) ...[
                OutlinedButton(
                  onPressed: () =>
                      Navigator.push(context, MaterialPageRoute(builder: (_) => const RetailerOrdersScreen())),
                  child: Text(context.tr('plan.finishOrders')),
                ),
                const SizedBox(height: 12),
              ],
              OutlinedButton(onPressed: onRetry, child: Text(context.tr('plan.check'))),
              const SizedBox(height: 12),
              TextButton(onPressed: () => context.api.logout(), child: Text(context.tr('logout'))),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Tells the owner in the last 15 days that the plan ends soon.
class PlanBanner extends StatelessWidget {
  const PlanBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final plan = PlanGate.of(context), left = plan?.daysLeft;
    if (left == null || left > 15) return const SizedBox.shrink();
    return Card(
      child: ListTile(
        leading: Icon(Icons.schedule, color: left <= 3 ? SoftColors.bad : SoftColors.warn),
        title: Text(left == 0 ? context.tr('plan.lastDay') : context.tr('plan.endsIn', {'n': left})),
        subtitle: Text(context.tr('plan.renew', {'date': dateText(plan!.validUntil)})),
        trailing: plan.adminMobile == null
            ? null
            : IconButton(tooltip: context.tr('plan.call'), icon: const Icon(Icons.call), onPressed: plan.callAdmin),
      ),
    );
  }
}
