import 'package:material_ui/material_ui.dart';

import '../api_client.dart';
import '../api_exception.dart';
import '../models/order.dart';
import 'app_scope.dart';
import 'soft.dart';
import 'format.dart';

/// Friendly text for an error.
String errorText(BuildContext context, Object e) {
  if (e is ApiException) {
    if (e.isNetwork) return context.tr('error.network');
    return e.displayMessage;
  }
  return context.tr('error.generic');
}

void showSnack(BuildContext context, String text) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

void showError(BuildContext context, Object e) => showSnack(context, errorText(context, e));

/// "30 eggs", "4 pieces", "1.5 kg" or "750 ml".
String qtyText(BuildContext context, int n, String baseUnit) => switch (baseUnit) {
  'PIECE' => context.tr('pieces', {'n': n}),
  'GRAM' || 'ML' => context.tr('${n != 0 && n.abs() < 1000 ? 'small' : 'large'}.$baseUnit', {
    'n': n != 0 && n.abs() < 1000 ? n : bigQty(n),
  }),
  _ => context.tr('eggs', {'n': n}),
};

/// Grams as kilograms or millilitres as litres, without zeros at the end.
String bigQty(int n) => (n / 1000).toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');

/// Runs [action], shows a snackbar on error, returns null on failure.
Future<T?> guard<T>(BuildContext context, Future<T> Function() action) async {
  try {
    return await action();
  } catch (e) {
    if (context.mounted) showError(context, e);
    return null;
  }
}

/// Like [guard] for calls whose success has no body (HTTP 204). Returns true on success.
Future<bool> attempt(BuildContext context, Future<Object?> Function() action) async {
  try {
    await action();
    return true;
  } catch (e) {
    if (context.mounted) showError(context, e);
    return false;
  }
}

Future<bool> confirm(BuildContext context, String text) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        content: Text(text),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('no'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(context.tr('yes'))),
        ],
      ),
    ) ??
    false;

/// Asks for a short text such as a cancel reason. Returns null when cancelled.
Future<String?> askText(BuildContext context, String title, {String? hint, int maxLength = 200}) {
  final ctl = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: ctl,
        autofocus: true,
        maxLength: maxLength,
        decoration: InputDecoration(hintText: hint),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: Text(context.tr('cancel'))),
        FilledButton(
          onPressed: () => ctl.text.trim().isEmpty ? null : Navigator.pop(c, ctl.text.trim()),
          child: Text(context.tr('ok')),
        ),
      ],
    ),
  );
}

class EmptyView extends StatelessWidget {
  const EmptyView({super.key, this.text, this.icon = Icons.inbox_outlined});
  final String? text;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 56, color: Theme.of(context).colorScheme.outline),
          const SizedBox(height: 12),
          Text(text ?? context.tr('empty'), textAlign: TextAlign.center),
        ],
      ),
    ),
  );
}

class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.error, required this.onRetry});
  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            error is ApiException && (error as ApiException).isNetwork ? Icons.wifi_off : Icons.error_outline,
            size: 56,
          ),
          const SizedBox(height: 12),
          Text(errorText(context, error), textAlign: TextAlign.center),
          const SizedBox(height: 16),
          OutlinedButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh), label: Text(context.tr('retry'))),
        ],
      ),
    ),
  );
}

class OfflineBanner extends StatelessWidget {
  const OfflineBanner(this.since, {super.key});
  final DateTime since;

  @override
  Widget build(BuildContext context) => MaterialBanner(
    backgroundColor: Theme.of(context).colorScheme.tertiaryContainer,
    content: Text(context.tr('offline.banner', {'time': dateTimeText(since)})),
    actions: const [SizedBox.shrink()],
  );
}

/// Loads data with [load], shows loading / error / offline states, pull-to-refresh,
/// and builds the content with [builder]. Call [AsyncViewState.reload] to refresh.
class AsyncView<T> extends StatefulWidget {
  const AsyncView({super.key, required this.load, required this.builder, this.isEmpty, this.emptyText});

  final Future<Fetched<T>> Function() load;
  final Widget Function(BuildContext context, T data) builder;
  final bool Function(T data)? isEmpty;
  final String? emptyText;

  @override
  State<AsyncView<T>> createState() => AsyncViewState<T>();
}

class AsyncViewState<T> extends State<AsyncView<T>> {
  Fetched<T>? _data;
  Object? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    setState(() => _loading = _data == null);
    try {
      final d = await widget.load();
      if (!mounted) return;
      setState(() {
        _data = d;
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_data == null) return ErrorView(error: _error ?? 'error', onRetry: reload);
    final d = _data!;
    final empty = widget.isEmpty?.call(d.data) ?? false;
    return RefreshIndicator(
      onRefresh: reload,
      child: Column(
        children: [
          if (d.isOffline) OfflineBanner(d.offlineSince!),
          Expanded(
            child: empty
                ? ListView(
                    children: [SizedBox(height: 300, child: EmptyView(text: widget.emptyText))],
                  )
                : widget.builder(context, d.data),
          ),
        ],
      ),
    );
  }
}

/// Coloured label for an order status.
class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key, this.prefix = 'status'});
  final String status;
  final String prefix;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color = switch (status) {
      OrderStatus.delivered || 'PAID' || 'RECEIVED' || 'ACTIVE' || 'SOLVED' => SoftColors.good,
      OrderStatus.cancelled || OrderStatus.failed || 'FAILED' || 'INACTIVE' || 'EXPIRED' || 'REJECTED' => cs.error,
      OrderStatus.out || 'DISPATCHED' || 'IN_TRANSIT' => SoftColors.info,
      _ => SoftColors.warn,
    };
    final label = context.tr('$prefix.$status');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
      child: Text(
        label.startsWith('$prefix.') ? status : label,
        style: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: 12),
      ),
    );
  }
}

/// Rating as stars; with [onChanged] the customer can tap one.
class Stars extends StatelessWidget {
  const Stars(this.value, {super.key, this.size = 20, this.onChanged});
  final int value;
  final double size;
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) => Semantics(
    label: '$value / 5',
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 1; i <= 5; i++)
          if (onChanged == null)
            _star(i)
          else
            IconButton(
              tooltip: '$i / 5',
              padding: const EdgeInsets.all(4),
              icon: _star(i),
              onPressed: () => onChanged!(i),
            ),
      ],
    ),
  );

  Widget _star(int i) => Icon(Icons.star_rounded, size: size, color: i <= value ? SoftColors.gold : SoftColors.line);
}

/// Hindi / English switch for app bars and settings.
class LanguageButton extends StatelessWidget {
  const LanguageButton({super.key});

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () => context.locale.set(context.isHindi ? 'en' : 'hi'),
    child: Text(context.isHindi ? 'English' : 'हिंदी'),
  );
}

/// Label/value row used on detail screens.
class InfoRow extends StatelessWidget {
  const InfoRow(this.label, this.value, {super.key, this.bold = false});
  final String label;
  final String value;
  final bool bold;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 2,
          child: Text(label, style: TextStyle(color: Theme.of(context).colorScheme.outline)),
        ),
        Expanded(
          flex: 3,
          child: Text(value, style: bold ? const TextStyle(fontWeight: FontWeight.bold) : null),
        ),
      ],
    ),
  );
}

/// Section title inside lists and forms.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );
}
