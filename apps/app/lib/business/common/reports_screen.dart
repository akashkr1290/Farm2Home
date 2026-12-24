import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

/// Reports as tables for a date range (FR-053, FR-054). The owner sees all
/// shops (optionally one); a retailer sees only their own shop.
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key, required this.basePath, required this.types, this.shops = const []});

  /// `/admin/reports` or `/retailer/reports`.
  final String basePath;
  final List<String> types;

  /// Shops to filter by (owner only).
  final List<Retailer> shops;

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  late String _type = widget.types.first;
  DateTimeRange _range = DateTimeRange(start: DateTime.now().subtract(const Duration(days: 6)), end: DateTime.now());
  int? _shopId;
  Future<List<Map<String, dynamic>>>? _rows;

  @override
  void initState() {
    super.initState();
    _run();
  }

  void _run() => setState(() {
    _rows = context.api
        .get(
          '${widget.basePath}/$_type',
          query: {'from': isoDate(_range.start), 'to': isoDate(_range.end), 'retailerId': _shopId},
        )
        .then((j) => (j as List).cast<Map<String, dynamic>>());
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('rep.title'))),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              DropdownButtonFormField<String>(
                initialValue: _type,
                decoration: InputDecoration(labelText: context.tr('rep.type')),
                items: [for (final t in widget.types) DropdownMenuItem(value: t, child: Text(context.tr('rep.$t')))],
                onChanged: (v) {
                  _type = v!;
                  _run();
                },
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.date_range),
                      label: Text('${dateText(_range.start)} - ${dateText(_range.end)}'),
                      onPressed: () async {
                        final r = await showDateRangePicker(
                          context: context,
                          initialDateRange: _range,
                          firstDate: DateTime.now().subtract(const Duration(days: 730)),
                          lastDate: DateTime.now(),
                        );
                        if (r != null) {
                          _range = r;
                          _run();
                        }
                      },
                    ),
                  ),
                ],
              ),
              if (widget.shops.isNotEmpty) ...[
                const SizedBox(height: 8),
                DropdownButtonFormField<int?>(
                  initialValue: _shopId,
                  decoration: InputDecoration(labelText: context.tr('disp.shop')),
                  items: [
                    DropdownMenuItem<int?>(value: null, child: Text(context.tr('all'))),
                    for (final s in widget.shops) DropdownMenuItem<int?>(value: s.id, child: Text(s.shopName)),
                  ],
                  onChanged: (v) {
                    _shopId = v;
                    _run();
                  },
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: FutureBuilder<List<Map<String, dynamic>>>(
            future: _rows,
            builder: (context, snap) {
              if (snap.hasError) return ErrorView(error: snap.error!, onRetry: _run);
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              final rows = snap.data!;
              if (rows.isEmpty) return const EmptyView();
              return ReportTable(rows);
            },
          ),
        ),
      ],
    ),
  );
}

/// Scrollable table with columns taken from the rows, plus totals for number columns.
class ReportTable extends StatelessWidget {
  const ReportTable(this.rows, {super.key});
  final List<Map<String, dynamic>> rows;

  @override
  Widget build(BuildContext context) {
    final cols = rows.first.keys.toList();
    final numeric = {for (final c in cols) c: rows.every((r) => r[c] == null || r[c] is num)};
    String cell(Object? v) {
      if (v == null) return '';
      if (v is double) return v.toStringAsFixed(2);
      final s = v.toString();
      if (saleUnits.containsKey(s)) return context.tr('unit.$s');
      final t = DateTime.tryParse(s);
      return t != null && s.length > 10 ? dateTimeText(asUtcTime(s)) : s;
    }

    final totals = {
      for (final c in cols)
        if (numeric[c]! && !c.toLowerCase().endsWith('id')) c: rows.fold<num>(0, (s, r) => s + ((r[c] as num?) ?? 0)),
    };
    return SingleChildScrollView(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          headingRowHeight: 40,
          dataRowMinHeight: 36,
          dataRowMaxHeight: 48,
          columns: [
            for (final c in cols)
              DataColumn(
                label: Text(context.tr('col.$c').startsWith('col.') ? c : context.tr('col.$c')),
                numeric: numeric[c]!,
              ),
          ],
          rows: [
            for (final r in rows) DataRow(cells: [for (final c in cols) DataCell(Text(cell(r[c])))]),
            if (totals.isNotEmpty)
              DataRow(
                color: WidgetStatePropertyAll(Theme.of(context).colorScheme.surfaceContainerHighest),
                cells: [
                  for (final c in cols)
                    DataCell(
                      Text(
                        totals.containsKey(c) ? cell(totals[c]) : (c == cols.first ? context.tr('total') : ''),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
