import 'dart:async';
import 'dart:typed_data';

import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import '../business/common/batch_request_widgets.dart';
import '../complaint_card.dart';
import '../photo.dart';

/// "1 h 42 min" until [end].
String timeLeft(BuildContext context, DateTime end) {
  final m = end.difference(DateTime.now()).inMinutes + 1;
  return m >= 60 ? context.tr('sup.hm', {'h': m ~/ 60, 'm': m % 60}) : context.tr('sup.m', {'m': m});
}

/// On a delivered order: report a problem while support is open, or see the complaint.
class SupportCard extends StatelessWidget {
  const SupportCard(this.order, {super.key, required this.onOpen});
  final Order order;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final sent = order.complaintId != null;
    if (!sent && !order.canComplain) return const SizedBox.shrink();
    return Card(
      child: ListTile(
        leading: Icon(Icons.support_agent, color: SoftColors.goldDark, size: 30),
        title: Text(context.tr(sent ? 'sup.sent' : 'sup.ask'), style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(
          sent ? context.tr('sup.see') : context.tr('sup.open', {'t': timeLeft(context, order.supportUntil!)}),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: onOpen,
      ),
    );
  }
}

/// Shown after 1 or 2 stars. Returns true to open app support.
class LowRatingSheet extends StatelessWidget {
  const LowRatingSheet({super.key});

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(context.tr('sup.lowTitle'), style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(context.tr('sup.lowText')),
          const SizedBox(height: 16),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(context.tr('sup.go'))),
          const SizedBox(height: 10),
          OutlinedButton(onPressed: () => Navigator.pop(context, false), child: Text(context.tr('sup.fine'))),
        ],
      ),
    ),
  );
}

/// The customer's complaints and their results.
class SupportScreen extends StatelessWidget {
  const SupportScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('sup.title'))),
    body: AsyncView<List<Complaint>>(
      load: () => context.api.getCached('/customer/complaints', (j) => asList(j, Complaint.fromJson)),
      isEmpty: (l) => l.isEmpty,
      emptyText: context.tr('sup.none'),
      builder: (context, list) => ListView(
        padding: const EdgeInsets.all(8),
        children: [for (final c in list) ComplaintCard(c, showShop: true)],
      ),
    ),
  );
}

/// What is wrong, how many eggs, and a photo.
class ComplaintFormScreen extends StatefulWidget {
  const ComplaintFormScreen(this.order, {super.key});
  final Order order;

  @override
  State<ComplaintFormScreen> createState() => _ComplaintFormScreenState();
}

class _ComplaintFormScreenState extends State<ComplaintFormScreen> {
  final _text = TextEditingController();
  late int _product = widget.order.items.first.productId;
  String _problem = Complaint.problems.first;

  /// Eggs, pieces, grams or millilitres.
  late int _eggs = _step;
  Uint8List? _photo;
  bool _sending = false;
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _clock?.cancel();
    _text.dispose();
    super.dispose();
  }

  int get _bought => widget.order.items.where((l) => l.productId == _product).fold(0, (s, l) => s + l.eggQty);

  String get _base => baseUnitOf(widget.order.items.firstWhere((l) => l.productId == _product).saleUnit);
  int get _step => _base == 'GRAM' || _base == 'ML' ? 50 : 1;

  Future<void> _takePhoto() async {
    final p = await takePhoto(context);
    if (p != null && mounted) setState(() => _photo = p);
  }

  Future<void> _send() async {
    setState(() => _sending = true);
    final api = context.api;
    final base = '/customer/orders/${widget.order.id}';
    final ok = await attempt(context, () async {
      await api.upload('$base/complaint-photo', _photo!);
      return api.post(
        '$base/complaint',
        body: {'productId': _product, 'problem': _problem, 'eggQty': _eggs, 'description': _text.text.trim()},
      );
    });
    if (!mounted) return;
    setState(() => _sending = false);
    if (!ok) return;
    showSnack(context, context.tr('sup.thanks'));
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const SupportScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final o = widget.order;
    final muted = TextStyle(color: SoftColors.muted);
    final products = {for (final l in o.items) l.productId: l.productName};
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('sup.title'))),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Card(
            child: ListTile(
              title: Text(o.orderNo, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text('${dateTimeText(o.deliveredAt)} · ${o.shopName ?? ''}'),
            ),
          ),
          SectionTitle(context.tr('sup.what')),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final p in Complaint.problems)
                  ChoiceChip(
                    label: Text(context.tr('cmp.p.$p')),
                    selected: _problem == p,
                    onSelected: (_) => setState(() => _problem = p),
                  ),
              ],
            ),
          ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (products.length > 1) ...[
                    DropdownButtonFormField<int>(
                      initialValue: _product,
                      isExpanded: true,
                      decoration: InputDecoration(labelText: context.tr('sup.which')),
                      items: [for (final p in products.entries) DropdownMenuItem(value: p.key, child: Text(p.value))],
                      onChanged: (v) => setState(() {
                        _product = v!;
                        _eggs = _step;
                      }),
                    ),
                    const SizedBox(height: 12),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(context.tr('sup.howMany'), style: Theme.of(context).textTheme.titleMedium),
                            Text(context.tr('sup.outOf', {'n': qtyText(context, _bought, _base)}), style: muted),
                          ],
                        ),
                      ),
                      UnitStepper(
                        value: _eggs,
                        max: _bought,
                        step: _step,
                        text: _step == 1 ? null : qtyText(context, _eggs, _base),
                        onChanged: (v) => setState(() => _eggs = v < _step ? _step : v),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _text,
                    maxLength: 500,
                    minLines: 1,
                    maxLines: 5,
                    decoration: InputDecoration(labelText: context.tr('sup.write'), counterText: ''),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 12),
                  PhotoBox(bytes: _photo, label: context.tr('sup.photo'), onTap: _sending ? null : _takePhoto),
                  if (_photo != null)
                    TextButton(onPressed: _sending ? null : _takePhoto, child: Text(context.tr('photo.again'))),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: _photo == null || _text.text.trim().isEmpty || _sending || !o.canComplain ? null : _send,
                    child: _sending
                        ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2))
                        : Text(context.tr('sup.send')),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(
              o.canComplain
                  ? context.tr('sup.left', {'t': timeLeft(context, o.supportUntil!)})
                  : context.tr('sup.closed'),
              textAlign: TextAlign.center,
              style: muted,
            ),
          ),
        ],
      ),
    );
  }
}
