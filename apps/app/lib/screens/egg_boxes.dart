import 'dart:math';
import 'dart:ui';

import 'package:edids_core/edids_core.dart';
import 'package:material_ui/material_ui.dart';

/// A box and the size heading it belongs under.
typedef SizeBox = ({ProductSize size, Widget box});

/// One heading per egg size (single egg, 6, 12, 30) with the boxes of its varieties, then one for all other items.
/// Headings without boxes are left out.
List<Widget> eggSections(BuildContext context, List<SizeBox> boxes) => [
  for (final unit in [...baseUnits['EGG']!.keys, null])
    if (boxes
            .where((b) => unit == null ? baseUnitOf(b.size.saleUnit) != 'EGG' : b.size.saleUnit == unit)
            .map((b) => b.box)
            .toList()
        case final own when own.isNotEmpty)
      _Section(context.tr(unit == null ? 'shop.otherItems' : 'size.$unit'), own),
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
      final height = EggBox.height(context, width);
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

/// Square picture of one size with its button on it; variety and price are below the picture.
class EggBox extends StatelessWidget {
  const EggBox(this.name, this.size, {super.key, this.imageUrl, this.soldOut = false, this.onTap, this.action});
  final String name;
  final ProductSize size;
  final String? imageUrl;
  final bool soldOut;
  final VoidCallback? onTap;

  /// Buttons at the bottom of the picture.
  final Widget? action;

  static const _name = TextStyle(fontSize: 13, height: 1.25, fontWeight: FontWeight.w600);
  static const _price = TextStyle(fontSize: 15, height: 1.25, fontWeight: FontWeight.w800);

  /// The picture and the two lines below it, also with a large font on the phone.
  static double height(BuildContext context, double width) {
    final t = MediaQuery.textScalerOf(context);
    return width + 6 + (t.scale(13) + t.scale(15)) * 1.25 + 2;
  }

  bool get _isEgg => baseUnitOf(size.saleUnit) == 'EGG';

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(18),
    onTap: onTap,
    child: Column(
      children: [
        AspectRatio(
          aspectRatio: 1,
          child: Glass(
            radius: 18,
            blur: false,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Opacity(
                  opacity: soldOut ? 0.35 : 1,
                  child: ItemPicture(name, imageUrl, egg: _isEgg),
                ),
                if (soldOut)
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: Container(
                      width: double.infinity,
                      color: SoftColors.raised.withValues(alpha: 0.85),
                      padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 2),
                      child: Text(
                        context.tr('shop.outOfStock'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: SoftColors.bad, fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                if (action != null) Positioned(left: 5, right: 5, bottom: 5, height: 34, child: action!),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _name),
        Text.rich(
          TextSpan(
            text: money(size.price),
            children: [
              if (!_isEgg)
                TextSpan(
                  text: ' / ${context.tr('size.${size.saleUnit}')}',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: SoftColors.muted),
                ),
            ],
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _price.copyWith(color: SoftColors.goldDark),
        ),
      ],
    ),
  );
}

/// Picture chosen by the admin; a drawn egg, or a basket for other items, while there is none or it cannot be loaded.
class ItemPicture extends StatelessWidget {
  const ItemPicture(this.name, this.url, {super.key, this.egg = true});
  final String name;
  final String? url;
  final bool egg;

  @override
  Widget build(BuildContext context) {
    final drawn = ColoredBox(
      color: SoftColors.goldTint,
      child: Center(
        child: FractionallySizedBox(
          heightFactor: 0.56,
          child: egg
              ? AspectRatio(aspectRatio: 0.78, child: CustomPaint(painter: _EggPainter(eggColor(name))))
              : FittedBox(child: Icon(Icons.shopping_basket_outlined, color: SoftColors.goldDark)),
        ),
      ),
    );
    return url == null
        ? drawn
        : Image.network(
            '${AppConfig.apiBase}$url',
            fit: BoxFit.cover,
            cacheWidth: 400,
            excludeFromSemantics: true,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => drawn,
            frameBuilder: (_, child, frame, _) => frame == null ? drawn : child,
          );
  }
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
