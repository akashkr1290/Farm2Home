import 'package:edids_core/edids_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Normal delivery charge, the extra for distance, charges by time of day, and the free delivery limit.
class DeliveryChargeScreen extends StatelessWidget {
  const DeliveryChargeScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('dc.title'))),
    body: AsyncView<Map<String, dynamic>>(
      load: () => context.api.getCached('/admin/delivery-charges', (j) => j as Map<String, dynamic>),
      builder: (context, m) => _Form(m),
    ),
  );
}

class _Slot {
  _Slot(this.start, this.end, this.charge);

  factory _Slot.fromJson(Map<String, dynamic> j) =>
      _Slot(_time('${j['startTime']}'), _time('${j['endTime']}'), asDouble(j['charge']));

  TimeOfDay start;
  TimeOfDay end;
  double charge;

  static TimeOfDay _time(String s) =>
      TimeOfDay(hour: int.parse(s.substring(0, 2)), minute: int.parse(s.substring(3, 5)));
  static String _text(TimeOfDay t) => '${'${t.hour}'.padLeft(2, '0')}:${'${t.minute}'.padLeft(2, '0')}';

  Map<String, Object> toJson() => {'startTime': _text(start), 'endTime': _text(end), 'charge': charge};
  String get label => '${clockText(_text(start))} – ${clockText(_text(end))}';
}

class _Form extends StatefulWidget {
  const _Form(this.initial);
  final Map<String, dynamic> initial;

  @override
  State<_Form> createState() => _FormState();
}

class _FormState extends State<_Form> {
  late double _normal = asDouble(widget.initial['normalCharge']);
  late double _perKm = asDouble(widget.initial['perKm']);
  late double _free = asDouble(widget.initial['freeAbove']);
  late final List<_Slot> _slots = [
    for (final s in widget.initial['slots'] as List) _Slot.fromJson(s as Map<String, dynamic>),
  ];
  bool _saving = false;

  Future<double?> _askAmount(String title, double value) {
    final ctl = TextEditingController(text: value == value.roundToDouble() ? '${value.round()}' : '$value');
    return showDialog<double>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctl,
          autofocus: true,
          maxLength: 6,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
          decoration: const InputDecoration(prefixText: '₹ ', counterText: ''),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text(context.tr('cancel'))),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(80, 48)),
            onPressed: () => Navigator.pop(c, double.tryParse(ctl.text)),
            child: Text(context.tr('ok')),
          ),
        ],
      ),
    );
  }

  Future<TimeOfDay?> _askTime(String key, TimeOfDay initial) =>
      showTimePicker(context: context, initialTime: initial, helpText: context.tr(key));

  Future<void> _add() async {
    final last = _slots.isEmpty ? const TimeOfDay(hour: 20, minute: 0) : _slots.last.end;
    final start = await _askTime('dc.from', last);
    if (start == null || !mounted) return;
    final end = await _askTime('dc.to', TimeOfDay(hour: (start.hour + 2) % 24, minute: start.minute));
    if (end == null || !mounted) return;
    final charge = await _askAmount(context.tr('dc.charge'), _normal);
    if (charge == null || !mounted) return;
    setState(() => _slots.add(_Slot(start, end, charge)));
  }

  Future<void> _editSlot(_Slot s) async {
    final charge = await _askAmount(s.label, s.charge);
    if (charge != null && mounted) setState(() => s.charge = charge);
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final ok = await attempt(
      context,
      () => context.api.put(
        '/admin/delivery-charges',
        body: {
          'normalCharge': _normal,
          'perKm': _perKm,
          'freeAbove': _free,
          'slots': [for (final s in _slots) s.toJson()],
        },
      ),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (!ok) return;
    showSnack(context, context.tr('dc.saved'));
    Navigator.pop(context);
  }

  Widget _amount(double v, VoidCallback onTap) => Material(
    color: SoftColors.goldTint,
    borderRadius: BorderRadius.circular(20),
    child: InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minWidth: 72, minHeight: 44),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Center(
          widthFactor: 1,
          child: Text(money(v), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        ),
      ),
    ),
  );

  Widget _single(String title, String hint, double value, ValueChanged<double> onChanged) => Card(
    child: ListTile(
      title: Text(context.tr(title), style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(context.tr(hint)),
      trailing: _amount(value, () async {
        final v = await _askAmount(context.tr(title), value);
        if (v != null && mounted) setState(() => onChanged(v));
      }),
    ),
  );

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(8),
    children: [
      _single('dc.normal', 'dc.normalHint', _normal, (v) => _normal = v),
      _single('dc.perKm', 'dc.perKmHint', _perKm, (v) => _perKm = v),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Text(
          [
            for (final km in [1, 2, 3, 5]) '$km km ${money(_normal + _perKm * (km - 1))}',
          ].join(' · '),
          style: TextStyle(color: SoftColors.muted, fontWeight: FontWeight.w600),
        ),
      ),
      SectionTitle(context.tr('dc.byTime')),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final s in _slots)
                Row(
                  children: [
                    Expanded(
                      child: Text(s.label, style: const TextStyle(fontWeight: FontWeight.w600)),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: _amount(s.charge, () => _editSlot(s)),
                    ),
                    IconButton(
                      tooltip: context.tr('dc.remove'),
                      icon: Icon(Icons.close, color: SoftColors.bad),
                      onPressed: () => setState(() => _slots.remove(s)),
                    ),
                  ],
                ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                icon: const Icon(Icons.add),
                label: Text(context.tr('dc.add')),
                onPressed: _slots.length >= 12 ? null : _add,
              ),
            ],
          ),
        ),
      ),
      _single('dc.free', 'dc.freeHint', _free, (v) => _free = v),
      Container(
        margin: const EdgeInsets.all(8),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: SoftColors.goldTint, borderRadius: BorderRadius.circular(16)),
        child: Text(context.tr('dc.note')),
      ),
      Padding(
        padding: const EdgeInsets.all(8),
        child: FilledButton(onPressed: _saving ? null : _save, child: Text(context.tr('save'))),
      ),
    ],
  );
}
