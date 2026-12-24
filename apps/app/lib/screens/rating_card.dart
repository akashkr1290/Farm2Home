import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

/// Stars and remarks for a delivered order; every order can be rated once.
class RatingCard extends StatefulWidget {
  const RatingCard(this.order, {super.key, required this.onRated});
  final Order order;
  final ValueChanged<Order> onRated;

  @override
  State<RatingCard> createState() => _RatingCardState();
}

class _RatingCardState extends State<RatingCard> {
  final _remarks = TextEditingController();
  int _stars = 0;
  bool _sending = false;

  @override
  void dispose() {
    _remarks.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _sending = true);
    final j = await guard(
      context,
      () => context.api.post(
        '/customer/orders/${widget.order.id}/rating',
        body: {'rating': _stars, 'remarks': _remarks.text.trim()},
      ),
    );
    if (!mounted) return;
    setState(() => _sending = false);
    if (j != null) widget.onRated(Order.fromJson(j as Map<String, dynamic>));
  }

  @override
  Widget build(BuildContext context) {
    final done = widget.order.rating;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Text(
              context.tr(done == null ? 'rate.title' : 'rate.yours'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            if (done != null) ...[
              Stars(done, size: 30),
              if (widget.order.ratingRemarks != null) Text('“${widget.order.ratingRemarks}”'),
            ] else ...[
              Stars(_stars, size: 36, onChanged: (v) => setState(() => _stars = v)),
              if (_stars > 0) ...[
                Text(
                  context.tr('rate.$_stars'),
                  style: TextStyle(color: SoftColors.goldDark, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _remarks,
                  maxLength: 300,
                  minLines: 1,
                  maxLines: 4,
                  decoration: InputDecoration(labelText: context.tr('rate.remarks'), counterText: ''),
                ),
                const SizedBox(height: 12),
                FilledButton(onPressed: _sending ? null : _send, child: Text(context.tr('rate.send'))),
              ],
              const SizedBox(height: 8),
              Text(context.tr('rate.once'), style: TextStyle(color: SoftColors.muted, fontSize: 13)),
            ],
          ],
        ),
      ),
    );
  }
}
