import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app_scope.dart';
import 'widgets.dart';

/// Back button for a screen with a bottom menu: it returns to the tab seen before. On the first tab the app closes only
/// when back is pressed twice. Opened pages lie on top and close first.
class TabBack extends StatefulWidget {
  const TabBack({super.key, required this.index, required this.onBack, required this.child});
  final int index;
  final ValueChanged<int> onBack;
  final Widget child;

  @override
  State<TabBack> createState() => _TabBackState();
}

class _TabBackState extends State<TabBack> {
  /// Tabs seen before the present one, each only once.
  final _before = <int>[];
  int? _goingTo;
  DateTime? _asked;

  @override
  void didUpdateWidget(TabBack old) {
    super.didUpdateWidget(old);
    if (old.index == widget.index) return;
    _asked = null;
    if (_goingTo != widget.index) _before.add(old.index);
    _goingTo = null;
    _before.remove(widget.index);
  }

  void _back() {
    if (_before.isNotEmpty || widget.index != 0) {
      _goingTo = _before.isEmpty ? 0 : _before.removeLast();
      widget.onBack(_goingTo!);
      return;
    }
    final now = DateTime.now();
    if (_asked != null && now.difference(_asked!) < const Duration(seconds: 3)) {
      SystemNavigator.pop();
      return;
    }
    _asked = now;
    showSnack(context, context.tr('back.again'));
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _back();
    },
    child: widget.child,
  );
}
