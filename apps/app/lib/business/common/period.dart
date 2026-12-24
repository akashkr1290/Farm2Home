import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

DateTime get _today {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day);
}

DateTimeRange todayRange() => DateTimeRange(start: _today, end: _today);
DateTimeRange weekRange() => DateTimeRange(start: DateTime(_today.year, _today.month, _today.day - 6), end: _today);
DateTimeRange monthRange() => DateTimeRange(start: DateTime(_today.year, _today.month), end: _today);

Map<String, Object?> rangeQuery(DateTimeRange r) => {'from': isoDate(r.start), 'to': isoDate(r.end)};

String rangeText(DateTimeRange r) => r.start == r.end ? dateText(r.start) : '${dateText(r.start)} - ${dateText(r.end)}';

/// Today, last 7 days, this month or chosen dates.
class PeriodChips extends StatelessWidget {
  const PeriodChips({super.key, required this.value, required this.onChanged});
  final DateTimeRange value;
  final ValueChanged<DateTimeRange> onChanged;

  @override
  Widget build(BuildContext context) {
    final fixed = {'today': todayRange(), 'week': weekRange(), 'month': monthRange()};
    // on the first of a month "today" and "this month" are the same days
    final chosen = fixed.entries.where((e) => e.value == value).firstOrNull?.key;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        spacing: 8,
        children: [
          for (final e in fixed.entries)
            ChoiceChip(
              label: Text(context.tr('period.${e.key}')),
              selected: chosen == e.key,
              onSelected: (_) => onChanged(e.value),
            ),
          ChoiceChip(
            avatar: const Icon(Icons.date_range, size: 18),
            label: Text(chosen == null ? rangeText(value) : context.tr('period.choose')),
            selected: chosen == null,
            onSelected: (_) async {
              final r = await showDateRangePicker(
                context: context,
                initialDateRange: value,
                firstDate: DateTime.now().subtract(const Duration(days: 730)),
                lastDate: DateTime.now(),
              );
              if (r != null) onChanged(r);
            },
          ),
        ],
      ),
    );
  }
}
