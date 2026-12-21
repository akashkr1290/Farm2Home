import 'package:edids_core/edids_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Hindi by default, placeholders, app strings and English fallback', () async {
    SharedPreferences.setMockInitialValues({});
    final l = LocaleController();
    await l.load();
    expect(l.isHindi, isTrue);
    expect(l.t('eggs', {'n': 30}), '30 अंडे');

    l.addStrings(en: {'only.en': 'Only English'}, hi: {});
    expect(l.t('only.en'), 'Only English');
    expect(l.t('missing.key'), 'missing.key');

    await l.set('en');
    expect(l.t('eggs', {'n': 6}), '6 eggs');
    expect((await SharedPreferences.getInstance()).getString('lang'), 'en');
  });
}
