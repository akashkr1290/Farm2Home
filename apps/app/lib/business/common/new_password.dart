import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

/// Asks for a new password for someone else's login and saves it at [path].
Future<void> setNewPassword(BuildContext context, String path) async {
  final password = await askText(
    context,
    context.tr('ret.newPassword'),
    hint: context.tr('ret.passwordShort'),
    maxLength: 72,
  );
  if (password == null || !context.mounted) return;
  if (password.length < 8) return showSnack(context, context.tr('ret.passwordShort'));
  final ok = await attempt(context, () => context.api.post(path, body: {'password': password}));
  if (ok && context.mounted) showSnack(context, context.tr('ret.passwordSaved'));
}
