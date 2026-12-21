import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'strings.dart' as s;

/// Current language (Hindi or English), saved on the phone. Hindi is the default (SRS v1.1).
class LocaleController extends ChangeNotifier {
  static const _key = 'lang';
  String _lang = 'hi';
  final Map<String, Map<String, String>> _extra = {'en': {}, 'hi': {}};

  String get lang => _lang;
  bool get isHindi => _lang == 'hi';
  Locale get locale => Locale(_lang, 'IN');

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    _lang = p.getString(_key) ?? 'hi';
    notifyListeners();
  }

  Future<void> set(String lang) async {
    if (lang == _lang) return;
    _lang = lang;
    await (await SharedPreferences.getInstance()).setString(_key, lang);
    notifyListeners();
  }

  /// Lets an app add its own text on top of the shared text.
  void addStrings({required Map<String, String> en, required Map<String, String> hi}) {
    _extra['en']!.addAll(en);
    _extra['hi']!.addAll(hi);
  }

  /// Text for [key] with `{name}` placeholders filled from [args].
  String t(String key, [Map<String, Object?> args = const {}]) {
    var text = (isHindi ? (_extra['hi']![key] ?? s.hi[key]) : null) ?? _extra['en']![key] ?? s.en[key] ?? key;
    args.forEach((k, v) => text = text.replaceAll('{$k}', '$v'));
    return text;
  }
}
