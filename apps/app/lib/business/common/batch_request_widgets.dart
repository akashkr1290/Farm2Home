import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

/// "20 × Tray of 30"
String unitsText(BuildContext context, int units, String saleUnit) => '$units × ${context.tr('unit.$saleUnit')}';

/// - 2 + buttons; a tap on the number opens a keypad for large quantities.
class UnitStepper extends StatelessWidget {
  const UnitStepper({
    super.key,
    required this.value,
    required this.onChanged,
    this.max = 10000,
    this.step = 1,
    this.text,
  });
  final int value;
  final ValueChanged<int> onChanged;
  final int max;

  /// More than 1 for weights, which are changed only with the buttons.
  final int step;

  /// How [value] is written.
  final String? text;

  Future<void> _type(BuildContext context) async {
    final ctl = TextEditingController(text: value == 0 ? '' : '$value');
    final v = await showDialog<int>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(context.tr('qty')),
        content: TextField(controller: ctl, autofocus: true, keyboardType: TextInputType.number, maxLength: 5),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text(context.tr('cancel'))),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(80, 48)),
            onPressed: () => Navigator.pop(c, int.tryParse(ctl.text) ?? 0),
            child: Text(context.tr('ok')),
          ),
        ],
      ),
    );
    if (v != null) onChanged(v.clamp(0, max));
  }

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(color: SoftColors.goldTint, borderRadius: BorderRadius.circular(24)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          icon: const Icon(Icons.remove),
          onPressed: value <= 0 ? null : () => onChanged(value - step < 0 ? 0 : value - step),
        ),
        InkWell(
          onTap: step > 1 ? null : () => _type(context),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 36, minHeight: 44),
            child: Center(
              widthFactor: 1,
              child: Text(text ?? '$value', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            ),
          ),
        ),
        IconButton(
          icon: const Icon(Icons.add),
          onPressed: value >= max ? null : () => onChanged(value + step > max ? max : value + step),
        ),
      ],
    ),
  );
}

/// Number, status, eggs and notes of a request.
class BatchRequestCard extends StatelessWidget {
  const BatchRequestCard(this.q, {super.key, this.showShop = false, this.onTap, this.actions = const []});
  final BatchRequest q;
  final bool showShop;
  final VoidCallback? onTap;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(color: SoftColors.muted);
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(showShop ? q.shopName : q.requestNo, style: Theme.of(context).textTheme.titleMedium),
                  ),
                  StatusChip(q.status, prefix: 'reqst'),
                ],
              ),
              Text(
                [
                  if (showShop) q.requestNo,
                  context.tr('req.neededOn', {'date': dateText(q.neededBy)}),
                ].join(' · '),
                style: muted,
              ),
              const SizedBox(height: 6),
              for (final i in q.items) _ItemLine(i),
              if (q.remarks != null) Text('“${q.remarks}”', style: muted),
              if (q.ownerNote != null) Text(context.tr('req.ownerSays', {'text': q.ownerNote})),
              if (BatchRequest.flow.contains(q.status)) _Steps(q),
              ...actions.map((w) => Padding(padding: const EdgeInsets.only(top: 10), child: w)),
            ],
          ),
        ),
      ),
    );
  }
}

class _ItemLine extends StatelessWidget {
  const _ItemLine(this.i);
  final BatchRequestItem i;

  @override
  Widget build(BuildContext context) {
    final changed = i.acceptedUnits != null && i.acceptedUnits != i.requestedUnits;
    final name = i.localName(context.isHindi);
    return Text(
      changed
          ? '$name: ${context.tr('req.changed', {'from': i.requestedUnits, 'to': unitsText(context, i.acceptedUnits!, i.saleUnit)})}'
          : '$name: ${unitsText(context, i.requestedUnits, i.saleUnit)}',
      style: TextStyle(fontWeight: FontWeight.w600, color: changed ? SoftColors.warn : null),
    );
  }
}

/// Pending - accepted - on the way - received, with the time of each step.
class _Steps extends StatelessWidget {
  const _Steps(this.q);
  final BatchRequest q;

  @override
  Widget build(BuildContext context) {
    final now = BatchRequest.flow.indexOf(q.status);
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, s) in BatchRequest.flow.indexed)
            Expanded(
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(child: _line(i > 0, i <= now)),
                      Icon(
                        i <= now ? Icons.check_circle : Icons.circle_outlined,
                        size: 20,
                        color: i <= now ? SoftColors.goldDark : SoftColors.muted,
                      ),
                      Expanded(child: _line(i < BatchRequest.flow.length - 1, i < now)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    context.tr('reqst.$s'),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, fontWeight: i == now ? FontWeight.w700 : null),
                  ),
                  if (i <= now)
                    Text(
                      dateTimeText(q.history.where((e) => e.status == s).lastOrNull?.changedAt),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 11, color: SoftColors.muted),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _line(bool shown, bool done) =>
      Container(height: 2, color: !shown ? null : (done ? SoftColors.goldDark : SoftColors.line));
}
