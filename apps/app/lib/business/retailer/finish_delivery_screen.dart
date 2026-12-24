import 'package:edids_core/edids_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../photo.dart';

/// Last step of an order: a photo of the eggs and the OTP from the customer's app.
class FinishDeliveryScreen extends StatefulWidget {
  const FinishDeliveryScreen(this.order, {super.key});
  final Order order;

  @override
  State<FinishDeliveryScreen> createState() => _FinishDeliveryScreenState();
}

class _FinishDeliveryScreenState extends State<FinishDeliveryScreen> {
  final _otp = TextEditingController();
  late bool _hasPhoto = widget.order.deliveryPhotoId != null;
  Uint8List? _photo;
  bool _sending = false;
  bool _finishing = false;

  @override
  void dispose() {
    _otp.dispose();
    super.dispose();
  }

  String get _base => '/retailer/orders/${widget.order.id}';

  Future<void> _takePhoto() async {
    final photo = await takePhoto(context);
    if (photo == null || !mounted) return;
    setState(() => _sending = true);
    final ok = await attempt(context, () => context.api.upload('$_base/delivery-photo', photo));
    if (!mounted) return;
    setState(() {
      _sending = false;
      if (!ok) return;
      _photo = photo;
      _hasPhoto = true;
    });
  }

  Future<void> _finish() async {
    setState(() => _finishing = true);
    final ok = await attempt(
      context,
      () => context.api.post('$_base/status', body: {'status': OrderStatus.delivered, 'deliveryCode': _otp.text}),
    );
    if (!mounted) return;
    if (ok) return Navigator.pop(context);
    setState(() => _finishing = false);
    _otp.clear();
  }

  @override
  Widget build(BuildContext context) {
    final o = widget.order;
    final muted = TextStyle(color: SoftColors.muted);
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('fin.title'))),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(o.orderNo, style: Theme.of(context).textTheme.titleMedium)),
                      StatusChip(o.status),
                    ],
                  ),
                  for (final l in o.items) Text('${l.unitCount} × ${l.productName}', style: muted),
                  Text('${money(o.grandTotal)} · ${context.tr('payst.${o.paymentStatus}')}', style: muted),
                ],
              ),
            ),
          ),
          Container(
            margin: const EdgeInsets.all(8),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: SoftColors.goldTint, borderRadius: BorderRadius.circular(16)),
            child: Text(context.tr('fin.check')),
          ),
          SectionTitle(context.tr('fin.photo')),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  if (_photo == null && _hasPhoto && !_sending)
                    ServerPhoto(o.deliveryPhotoId!, label: context.tr('fin.photoAdded'))
                  else
                    PhotoBox(bytes: _photo, label: context.tr('fin.take'), busy: _sending, onTap: _takePhoto),
                  if (_hasPhoto) ...[
                    const SizedBox(height: 12),
                    OutlinedButton(onPressed: _sending ? null : _takePhoto, child: Text(context.tr('photo.again'))),
                  ],
                ],
              ),
            ),
          ),
          SectionTitle(context.tr('fin.otp')),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  TextField(
                    controller: _otp,
                    maxLength: 4,
                    textAlign: TextAlign.center,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    style: const TextStyle(fontSize: 26, letterSpacing: 14, fontWeight: FontWeight.w800),
                    decoration: const InputDecoration(
                      hintText: '••••',
                      counterText: '',
                      contentPadding: EdgeInsets.symmetric(vertical: 16),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(context.tr('fin.otpHint'), style: muted, textAlign: TextAlign.center),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: ListenableBuilder(
              listenable: _otp,
              builder: (context, _) => FilledButton(
                onPressed: _hasPhoto && !_sending && !_finishing && _otp.text.length == 4 ? _finish : null,
                child: Text(context.tr('fin.finish')),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(context.tr('fin.noOtp'), style: muted, textAlign: TextAlign.center),
          ),
        ],
      ),
    );
  }
}
