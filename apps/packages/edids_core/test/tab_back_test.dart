import 'package:edids_core/edids_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _NoApi extends Fake implements ApiClient {}

class _Shell extends StatefulWidget {
  const _Shell();
  @override
  State<_Shell> createState() => _ShellState();
}

class _ShellState extends State<_Shell> {
  int tab = 0;
  @override
  Widget build(BuildContext context) => TabBack(
    index: tab,
    onBack: (i) => setState(() => tab = i),
    child: Scaffold(
      body: Column(
        children: [
          Text('tab $tab'),
          for (var i = 0; i < 3; i++) TextButton(onPressed: () => setState(() => tab = i), child: Text('go $i')),
        ],
      ),
    ),
  );
}

void main() {
  testWidgets('back goes one tab back and closes the app only when pressed twice', (t) async {
    var closed = 0;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (c) async {
      if (c.method == 'SystemNavigator.pop') closed++;
      return null;
    });
    await t.pumpWidget(
      AppScope(
        api: _NoApi(),
        locale: LocaleController(),
        child: const MaterialApp(home: _Shell()),
      ),
    );
    Future<void> back() async {
      await t.binding.handlePopRoute();
      await t.pump();
    }

    for (final i in [2, 1, 2]) {
      await t.tap(find.text('go $i'));
      await t.pump();
    }
    await back();
    expect(find.text('tab 1'), findsOneWidget);
    await back();
    expect(find.text('tab 0'), findsOneWidget);
    await back();
    expect(closed, 0);
    await back();
    expect(closed, 1);
    await t.pumpAndSettle(const Duration(seconds: 5));
  });
}
