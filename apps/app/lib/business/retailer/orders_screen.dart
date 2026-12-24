import 'dart:async';

import 'package:edids_core/edids_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../common/business_notifications.dart';
import '../common/order_widgets.dart';

/// Orders assigned to this shop (FR-036..FR-040).
class RetailerOrdersScreen extends StatefulWidget {
  const RetailerOrdersScreen({super.key});

  @override
  State<RetailerOrdersScreen> createState() => _RetailerOrdersScreenState();
}

class _RetailerOrdersScreenState extends State<RetailerOrdersScreen> {
  final _view = GlobalKey<AsyncViewState<List<OrderSummary>>>();
  bool _active = true;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    // new orders also arrive as push notifications; this keeps the list fresh without them
    _poll = Timer.periodic(const Duration(seconds: 45), (_) => _view.currentState?.reload());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<Fetched<List<OrderSummary>>> _load() async {
    final today = isoDate(DateTime.now());
    final f = await context.api.getCached(
      '/retailer/orders',
      (j) => asList(j, OrderSummary.fromJson),
      query: {'size': 100, 'from': _active ? null : today, 'to': _active ? null : today},
    );
    if (!_active) return f;
    // oldest open order first, so it is handled first
    final open = f.data.where((o) => OrderStatus.open.contains(o.status)).toList()
      ..sort((a, b) => (a.confirmedAt ?? DateTime(0)).compareTo(b.confirmedAt ?? DateTime(0)));
    return Fetched(open, offlineSince: f.offlineSince);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: SoftHeader(
      icon: Icons.storefront,
      title: context.sessions.current!.fullName ?? context.tr('role.RETAILER'),
      subtitle: context.tr('role.RETAILER'),
      actions: [
        NotificationBell(
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const BusinessNotifications())),
        ),
      ],
    ),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: SegmentedButton<bool>(
            segments: [
              ButtonSegment(value: true, label: Text(context.tr('rt.active'))),
              ButtonSegment(value: false, label: Text(context.tr('dash.today'))),
            ],
            selected: {_active},
            onSelectionChanged: (v) {
              setState(() => _active = v.first);
              _view.currentState?.reload();
            },
          ),
        ),
        Expanded(
          child: AsyncView<List<OrderSummary>>(
            key: _view,
            load: _load,
            isEmpty: (l) => l.isEmpty,
            emptyText: context.tr(_active ? 'rt.noActive' : 'empty'),
            builder: (context, list) => ListView(
              children: [
                for (final o in list)
                  OrderRow(
                    o,
                    onTap: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => RetailerOrderDetail(orderId: o.id)),
                      );
                      _view.currentState?.reload();
                    },
                  ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

/// One order with the next step as a big button.
class RetailerOrderDetail extends StatefulWidget {
  const RetailerOrderDetail({super.key, required this.orderId});
  final int orderId;

  @override
  State<RetailerOrderDetail> createState() => _RetailerOrderDetailState();
}

class _RetailerOrderDetailState extends State<RetailerOrderDetail> {
  final _view = GlobalKey<AsyncViewState<Order>>();
  bool _busy = false;
  String get _base => '/retailer/orders/${widget.orderId}';

  Future<void> _run(Future<Object?> Function() call) async {
    setState(() => _busy = true);
    final ok = await attempt(context, call);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) _view.currentState?.reload();
  }

  Future<void> _status(String status, {String? failureReason, String? remarks, String? code}) => _run(
    () => context.api.post(
      '$_base/status',
      body: {'status': status, 'failureReason': ?failureReason, 'remarks': ?remarks, 'deliveryCode': ?code},
    ),
  );

  Future<void> _deliver(Order o) async {
    final code = await showDialog<String>(context: context, builder: (_) => const _CodeDialog());
    if (code == null || !mounted) return;
    await _status(OrderStatus.delivered, code: code.isEmpty ? null : code);
  }

  Future<void> _failed() async {
    final r = await showDialog<(String, String?)>(context: context, builder: (_) => const _FailDialog());
    if (r == null || !mounted) return;
    await _status(OrderStatus.failed, failureReason: r.$1, remarks: r.$2);
  }

  Future<void> _cannot() async {
    final reason = await askText(context, context.tr('rt.cannotWhy'));
    if (reason == null || !mounted) return;
    await _run(() => context.api.post('$_base/cannot-fulfil', body: {'reason': reason}));
    if (mounted) Navigator.pop(context);
  }

  Future<void> _cancel() async {
    final r = await showModalBottomSheet<(String, String?)>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _CancelSheet(),
    );
    if (r == null || !mounted) return;
    await _run(() => context.api.post('$_base/cancel', body: {'reason': r.$1, 'note': r.$2}));
  }

  Future<void> _collect(Order o) async {
    final mode = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text(context.tr('rt.collect', {'amt': money(o.grandTotal)})),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(c, 'CASH'),
            child: ListTile(leading: const Icon(Icons.payments), title: Text(context.tr('rt.cash'))),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(c, 'UPI_SHOP'),
            child: ListTile(leading: const Icon(Icons.qr_code), title: Text(context.tr('rt.upiShop'))),
          ),
        ],
      ),
    );
    if (mode == null || !mounted) return;
    await _run(() => context.api.post('$_base/cod-collection', body: {'amount': o.grandTotal, 'mode': mode}));
  }

  List<Widget> _actions(Order o) {
    Widget big(String key, IconData icon, VoidCallback on) =>
        FilledButton.icon(onPressed: _busy ? null : on, icon: Icon(icon), label: Text(context.tr(key)));
    Widget small(String key, IconData icon, VoidCallback on) =>
        OutlinedButton.icon(onPressed: _busy ? null : on, icon: Icon(icon), label: Text(context.tr(key)));
    final canCollect = !o.isPaid && (o.status == OrderStatus.out || o.status == OrderStatus.delivered);
    return [
      switch (o.status) {
        OrderStatus.confirmed => big('rt.accept', Icons.check, () => _run(() => context.api.post('$_base/accept'))),
        OrderStatus.accepted => big('rt.prepare', Icons.inventory, () => _status(OrderStatus.preparing)),
        OrderStatus.preparing => big('rt.out', Icons.delivery_dining, () => _status(OrderStatus.out)),
        OrderStatus.out => big('rt.delivered', Icons.done_all, () => _deliver(o)),
        OrderStatus.failed => big('rt.retry', Icons.replay, () => _status(OrderStatus.out)),
        _ => const SizedBox.shrink(),
      },
      if (canCollect) big('rt.collectBtn', Icons.currency_rupee, () => _collect(o)),
      if (o.status == OrderStatus.out) small('rt.failed', Icons.report_problem_outlined, _failed),
      if ({OrderStatus.confirmed, OrderStatus.accepted, OrderStatus.preparing}.contains(o.status)) ...[
        small('rt.cannot', Icons.undo, _cannot),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(foregroundColor: SoftColors.bad),
          onPressed: _busy ? null : _cancel,
          icon: const Icon(Icons.close),
          label: Text(context.tr('ord.cancel')),
        ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('ord.detail'))),
    body: AsyncView<Order>(
      key: _view,
      load: () => context.api.getCached(_base, (j) => Order.fromJson(j as Map<String, dynamic>)),
      builder: (context, o) => ListView(
        padding: const EdgeInsets.all(8),
        children: [
          if (o.paymentMethod == 'COD' && !o.isPaid && o.isOpen)
            Card(
              color: Theme.of(context).colorScheme.tertiaryContainer,
              child: ListTile(
                leading: const Icon(Icons.payments_outlined),
                title: Text(context.tr('rt.collect', {'amt': money(o.grandTotal)})),
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [for (final w in _actions(o)) Padding(padding: const EdgeInsets.only(bottom: 8), child: w)],
            ),
          ),
          OrderInfo(o),
        ],
      ),
    ),
  );
}

/// Asks the 4-digit code the customer sees in their app. Empty means "no code".
class _CodeDialog extends StatefulWidget {
  const _CodeDialog();

  @override
  State<_CodeDialog> createState() => _CodeDialogState();
}

class _CodeDialogState extends State<_CodeDialog> {
  final _code = TextEditingController();

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.tr('rt.delivered')),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(context.tr('rt.codeAsk')),
        TextField(
          controller: _code,
          autofocus: true,
          maxLength: 4,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          style: const TextStyle(fontSize: 28, letterSpacing: 10),
          textAlign: TextAlign.center,
          onChanged: (_) => setState(() {}),
        ),
      ],
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: Text(context.tr('cancel'))),
      TextButton(onPressed: () => Navigator.pop(context, ''), child: Text(context.tr('rt.noCode'))),
      FilledButton(
        onPressed: _code.text.length == 4 ? () => Navigator.pop(context, _code.text) : null,
        child: Text(context.tr('ok')),
      ),
    ],
  );
}

class _FailDialog extends StatefulWidget {
  const _FailDialog();

  @override
  State<_FailDialog> createState() => _FailDialogState();
}

class _FailDialogState extends State<_FailDialog> {
  static const reasons = ['CUSTOMER_UNAVAILABLE', 'WRONG_ADDRESS', 'REFUSED', 'DAMAGED', 'OTHER'];
  String _reason = reasons.first;
  final _remarks = TextEditingController();

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.tr('rt.failed')),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          RadioGroup<String>(
            groupValue: _reason,
            onChanged: (v) => setState(() => _reason = v!),
            child: Column(
              children: [
                for (final r in reasons)
                  RadioListTile<String>(value: r, title: Text(context.tr('fail.$r')), dense: true),
              ],
            ),
          ),
          TextField(
            controller: _remarks,
            maxLength: 300,
            decoration: InputDecoration(labelText: context.tr('remarks')),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: Text(context.tr('cancel'))),
      FilledButton(
        onPressed: () => Navigator.pop(context, (_reason, _remarks.text.trim().isEmpty ? null : _remarks.text.trim())),
        child: Text(context.tr('save')),
      ),
    ],
  );
}

/// Why the shop cancels: a ready reason, or its own words for "other".
class _CancelSheet extends StatefulWidget {
  const _CancelSheet();

  @override
  State<_CancelSheet> createState() => _CancelSheetState();
}

class _CancelSheetState extends State<_CancelSheet> {
  static const reasons = ['EGGS_FINISHED', 'EGGS_BROKEN', 'CUSTOMER_ASKED', 'SHOP_CLOSING', 'OTHER'];
  String? _reason;
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final note = _note.text.trim();
    final ready = _reason != null && (_reason != 'OTHER' || note.isNotEmpty);
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(context.tr('rt.cancelWhy'), style: Theme.of(context).textTheme.titleLarge),
            RadioGroup<String>(
              groupValue: _reason,
              onChanged: (v) => setState(() => _reason = v),
              child: Column(
                children: [
                  for (final r in reasons)
                    RadioListTile<String>(
                      contentPadding: EdgeInsets.zero,
                      value: r,
                      title: Text(context.tr('cancel.$r')),
                    ),
                ],
              ),
            ),
            if (_reason == 'OTHER')
              TextField(
                controller: _note,
                autofocus: true,
                maxLength: 160,
                decoration: InputDecoration(labelText: context.tr('reason')),
                onChanged: (_) => setState(() {}),
              ),
            if (_reason == 'EGGS_FINISHED' || _reason == 'EGGS_BROKEN')
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(context.tr('rt.cancelBlocks'), style: TextStyle(color: SoftColors.warn)),
              ),
            Text(context.tr('rt.cancelInfo'), style: TextStyle(color: SoftColors.muted)),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: ready ? () => Navigator.pop(context, (_reason!, note.isEmpty ? null : note)) : null,
              child: Text(context.tr('ord.cancel')),
            ),
            const SizedBox(height: 8),
            OutlinedButton(onPressed: () => Navigator.pop(context), child: Text(context.tr('goBack'))),
          ],
        ),
      ),
    );
  }
}
