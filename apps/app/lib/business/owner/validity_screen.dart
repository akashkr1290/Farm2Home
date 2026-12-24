import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../common/form_fields.dart';
import '../common/plan_gate.dart';

typedef _Data = ({AppPlan plan, List<Map<String, dynamic>> history});

/// Until when the owner and the shops can use the app. Admin only.
class ValidityScreen extends StatefulWidget {
  const ValidityScreen({super.key});

  @override
  State<ValidityScreen> createState() => _ValidityScreenState();
}

class _ValidityScreenState extends State<ValidityScreen> {
  final _view = GlobalKey<AsyncViewState<_Data>>();
  int? _months = 3;
  DateTime? _chosen;

  Future<Fetched<_Data>> _load() async {
    final api = context.api;
    final plan = await api.get('/admin/validity'), history = await api.get('/admin/validity/history');
    return Fetched((
      plan: AppPlan.fromJson(plan as Map<String, dynamic>),
      history: (history as List).cast<Map<String, dynamic>>(),
    ));
  }

  /// Months are added to the present last day, or to today after it.
  DateTime? _newDate(AppPlan p) {
    if (_months == null) return _chosen;
    final now = DateTime.now(), old = p.validUntil;
    final from = old == null || old.isBefore(now) ? now : old;
    final last = DateTime(from.year, from.month + _months! + 1, 0).day;
    return DateTime(from.year, from.month + _months!, from.day > last ? last : from.day);
  }

  Future<void> _save(DateTime? date) async {
    final text = date == null ? 'val.noLimitSure' : 'val.saveSure';
    if (!await confirm(context, context.tr(text, {'date': dateText(date)})) || !mounted) return;
    final body = {'validUntil': date == null ? null : isoDate(date)};
    if (await attempt(context, () => context.api.post('/admin/validity', body: body)) && mounted) {
      showSnack(context, context.tr('val.saved'));
      _view.currentState?.reload();
    }
  }

  Future<void> _stop() async {
    final password = await showDialog<String>(context: context, builder: (_) => const _StopDialog());
    if (password == null || !mounted) return;
    if (await attempt(context, () => context.api.post('/admin/validity/stop', body: {'password': password}))) {
      _view.currentState?.reload();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('val.title'))),
    body: AsyncView<_Data>(
      key: _view,
      load: _load,
      builder: (context, d) {
        final p = d.plan, date = _newDate(p);
        return ListView(
          padding: const EdgeInsets.all(8),
          children: [
            GlowCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(context.tr(p.ended ? 'val.stopped' : 'val.worksUntil')),
                  const SizedBox(height: 4),
                  Text(
                    p.validUntil == null ? context.tr('val.noLimit') : dateText(p.validUntil),
                    style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
                  ),
                  if (p.daysLeft != null && !p.ended) ...[
                    const SizedBox(height: 10),
                    SoftPill(context.tr('batch.daysLeft', {'n': p.daysLeft})),
                  ],
                ],
              ),
            ),
            SectionTitle(context.tr('val.extend')),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final m in const [1, 2, 3])
                    ChoiceChip(
                      label: Text(context.tr('val.months', {'n': m})),
                      selected: _months == m,
                      onSelected: (_) => setState(() => _months = m),
                    ),
                  ChoiceChip(
                    label: Text(context.tr('val.choose')),
                    selected: _months == null,
                    onSelected: (_) => setState(() => _months = null),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 14, 8, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_months == null)
                    DateField(
                      labelKey: 'val.newDate',
                      value: _chosen,
                      first: DateTime.now(),
                      last: DateTime.now().add(const Duration(days: 3650)),
                      onChanged: (v) => setState(() => _chosen = v),
                    )
                  else
                    InfoRow(context.tr('val.newDate'), dateText(date), bold: true),
                  const SizedBox(height: 10),
                  FilledButton(onPressed: date == null ? null : () => _save(date), child: Text(context.tr('val.save'))),
                  const SizedBox(height: 14),
                  Text(context.tr('val.what'), style: TextStyle(color: SoftColors.muted)),
                  const SizedBox(height: 14),
                  if (p.validUntil != null) ...[
                    OutlinedButton(onPressed: () => _save(null), child: Text(context.tr('val.removeLimit'))),
                    const SizedBox(height: 10),
                  ],
                  if (!p.ended)
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(foregroundColor: SoftColors.bad),
                      onPressed: _stop,
                      icon: const Icon(Icons.block),
                      label: Text(context.tr('val.stop')),
                    ),
                ],
              ),
            ),
            if (d.history.isNotEmpty) SectionTitle(context.tr('val.history')),
            for (final h in d.history)
              Card(
                child: ListTile(
                  title: Text(
                    h['action'] == 'SET'
                        ? context.tr('val.h.SET', {'date': dateText(asDate(h['validUntil']))})
                        : context.tr('val.h.${h['action']}'),
                  ),
                  subtitle: Text('${h['byName']} · ${dateTimeText(asUtcTime(h['createdAt']))}'),
                ),
              ),
          ],
        );
      },
    ),
  );
}

class _StopDialog extends StatefulWidget {
  const _StopDialog();

  @override
  State<_StopDialog> createState() => _StopDialogState();
}

class _StopDialogState extends State<_StopDialog> {
  final _password = TextEditingController();

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.tr('val.stop')),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(context.tr('val.stopText')),
        const SizedBox(height: 12),
        TextField(
          controller: _password,
          obscureText: true,
          decoration: InputDecoration(labelText: context.tr('val.password')),
        ),
      ],
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: Text(context.tr('cancel'))),
      FilledButton(
        onPressed: () => _password.text.isEmpty ? null : Navigator.pop(context, _password.text),
        child: Text(context.tr('val.stop')),
      ),
    ],
  );
}
