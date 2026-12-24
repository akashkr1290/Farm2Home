import 'dart:math';
import 'dart:ui';

import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

/// A box and the size heading it belongs under.
typedef SizeBox = ({ProductSize size, Widget box});

/// One heading per size (single egg, 6, 12, 30) with the boxes of its varieties; sizes without varieties are left out.
List<Widget> eggSections(BuildContext context, List<SizeBox> boxes) => [
  for (final unit in saleUnits.keys)
    if (boxes.where((b) => b.size.saleUnit == unit).map((b) => b.box).toList() case final own when own.isNotEmpty)
      _Section(context.tr('size.$unit'), own),
];

/// Up to four varieties in one row, more in two rows. Rows that do not fit are swiped sideways together.
class _Section extends StatelessWidget {
  const _Section(this.title, this.boxes);
  final String title;
  final List<Widget> boxes;

  static const _side = 16.0, _gap = 10.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      // three full boxes and a part of the fourth, which shows that there is more
      final width = min(132.0, (c.maxWidth - _side - 3 * _gap - 22) / 3);
      final height = max(width, EggBox.minHeight(context));
      final columns = boxes.length <= 4 ? boxes.length : (boxes.length / 2).ceil();
      final overflow = 2 * _side + columns * width + (columns - 1) * _gap > c.maxWidth;
      Widget row(Iterable<Widget> items) => Row(
        children: [
          for (final (i, b) in items.indexed)
            Padding(
              padding: EdgeInsets.only(left: i == 0 ? 0 : _gap),
              child: SizedBox(width: width, height: height, child: b),
            ),
        ],
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(_side + 2, 14, _side, 0),
            child: Row(
              children: [
                Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
                if (overflow)
                  Text(
                    '${context.tr('shop.swipe')} ›',
                    style: TextStyle(color: SoftColors.goldDark, fontSize: 13, fontWeight: FontWeight.w700),
                  ),
              ],
            ),
          ),
          ScrollConfiguration(
            // on the website the boxes can also be dragged with the mouse
            behavior: ScrollConfiguration.of(context)
                .copyWith(dragDevices: PointerDeviceKind.values.toSet(), scrollbars: false),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(_side, 8, _side, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  row(boxes.take(columns)),
                  if (boxes.length > columns) ...[const SizedBox(height: _gap), row(boxes.skip(columns))],
                ],
              ),
            ),
          ),
        ],
      );
    },
  );
}

/// Square box with the egg, variety and price of one size, and an optional button below.
class EggBox extends StatelessWidget {
  const EggBox(this.name, this.size, {super.key, required this.enabled, this.onTap, this.action});
  final String name;
  final ProductSize size;
  final bool enabled;
  final VoidCallback? onTap;
  final Widget? action;

  static const _name = TextStyle(fontSize: 13, height: 1.25, fontWeight: FontWeight.w600);
  static const _price = TextStyle(fontSize: 14, height: 1.25, fontWeight: FontWeight.w800);
  static const _actionHeight = 32.0, _egg = 24.0;

  /// Room for everything in the box, also with a large font on the phone.
  static double minHeight(BuildContext context) {
    final t = MediaQuery.textScalerOf(context);
    return 2 + 14 + _egg + 2 + (t.scale(13) + t.scale(14)) * 1.25 + 4 + _actionHeight;
  }

  @override
  Widget build(BuildContext context) => Glass(
    radius: 18,
    blur: false,
    child: InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(7),
        child: Column(
          children: [
            Expanded(
              child: Opacity(
                opacity: enabled ? 1 : 0.45,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    CustomPaint(size: const Size(_egg * 0.78, _egg), painter: _EggPainter(eggColor(name))),
                    const SizedBox(height: 2),
                    Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _name),
                    Text(money(size.price), maxLines: 1, style: _price.copyWith(color: SoftColors.goldDark)),
                  ],
                ),
              ),
            ),
            if (action != null)
              SizedBox(
                height: _actionHeight,
                child: Center(child: action),
              ),
          ],
        ),
      ),
    ),
  );
}

/// Brown shell for the varieties known for it, else white.
Color eggColor(String name) {
  final n = name.toLowerCase();
  if (n.contains('kadaknath') || n.contains('कड़कनाथ')) return const Color(0xFF8A6650);
  if (n.contains('brown') || n.contains('ब्राउन') || n.contains('भूरा')) return const Color(0xFFC68A5C);
  if (n.contains('desi') || n.contains('देसी') || n.contains('देशी')) return const Color(0xFFDDAA7C);
  return const Color(0xFFF6EFE2);
}

class _EggPainter extends CustomPainter {
  const _EggPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final egg = Path()
      ..moveTo(w / 2, 0)
      ..cubicTo(w * 0.85, 0, w, h * 0.38, w, h * 0.62)
      ..cubicTo(w, h * 0.87, w * 0.78, h, w / 2, h)
      ..cubicTo(w * 0.22, h, 0, h * 0.87, 0, h * 0.62)
      ..cubicTo(0, h * 0.38, w * 0.15, 0, w / 2, 0);
    canvas.drawPath(egg, Paint()..color = color);
    canvas.drawPath(
      egg,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = Color.lerp(color, Colors.black, 0.25)!,
    );
    canvas.drawOval(
      Rect.fromLTWH(w * 0.24, h * 0.24, w * 0.18, h * 0.24),
      Paint()..color = Colors.white.withValues(alpha: 0.6),
    );
  }

  @override
  bool shouldRepaint(_EggPainter old) => old.color != color;
}
