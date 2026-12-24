import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

import 'period.dart';

/// All details of a report as a table (FR-053, FR-054). The owner sees all
/// shops (optionally one); a retailer sees only their own shop.
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key, required this.basePath, required this.types, required this.range, this.shopId});

  /// `/admin/reports` or `/retailer/reports`.
  final String basePath;
  final List<String> types;

  final DateTimeRange range;

  /// Only this shop (owner only).
  final int? shopId;

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  late String _type = widget.types.first;
  late DateTimeRange _range = widget.range;
  Future<List<Map<String, dynamic>>>? _rows;

  @override
  void initState() {
    super.initState();
    _run();
  }

  void _run() => setState(() {
    _rows = context.api
        .get('${widget.basePath}/$_type', query: {...rangeQuery(_range), 'retailerId': widget.shopId})
        .then((j) => (j as List).cast<Map<String, dynamic>>());
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('rep.$_type'))),
    body: Column(
      children: [
        PeriodChips(
          value: _range,
          onChanged: (r) {
            _range = r;
            _run();
          },
        ),
        if (widget.types.length > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Wrap(
              spacing: 8,
              children: [
                for (final t in widget.types)
                  ChoiceChip(
                    label: Text(context.tr('rep.$t')),
                    selected: _type == t,
                    onSelected: (_) {
                      _type = t;
                      _run();
                    },
                  ),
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

/// Columns with codes, and where their words are.
const _words = {'problem': 'cmp.p', 'decision': 'cmp.res', 'paidBy': 'counter', 'type': 'txn'};

/// Scrollable table with columns taken from the rows, plus totals for number columns.
class ReportTable extends StatelessWidget {
  const ReportTable(this.rows, {super.key});
  final List<Map<String, dynamic>> rows;

  @override
  Widget build(BuildContext context) {
    final cols = {for (final r in rows) ...r.keys}.toList(); // empty values are not sent
    final numeric = {for (final c in cols) c: rows.every((r) => r[c] == null || r[c] is num)};
    String cell(Object? v, [String? column]) {
      if (v == null) return '';
      if (v is double) return v.toStringAsFixed(2);
      final s = v.toString();
      if (saleUnits.containsKey(s)) return context.tr('unit.$s');
      if (_words[column] case final prefix?) {
        final word = context.tr('$prefix.$s');
        return word.startsWith('$prefix.') ? s : word;
      }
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
            for (final r in rows) DataRow(cells: [for (final c in cols) DataCell(Text(cell(r[c], c)))]),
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
