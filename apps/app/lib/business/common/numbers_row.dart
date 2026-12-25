import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

/// Two to five numbers side by side, each with its label below and an own colour if given.
class NumbersRow extends StatelessWidget {
  const NumbersRow(this.items, {super.key});
  final List<(String value, String label, Color? color)> items;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final (value, label, color) in items)
        Expanded(
          child: Column(
            children: [
              FittedBox(
                child: Text(
                  value,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: color),
                ),
              ),
              Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: SoftColors.muted),
              ),
            ],
          ),
        ),
    ],
  );
}
