import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

/// Colours of the "Amber Gold" look, in the light or the dark theme.
abstract final class SoftColors {
  /// Set by the app before it builds, see [ThemeController].
  static bool dark = false;

  static Color _pick(int light, int night) => Color(dark ? night : light);

  static Color get base => _pick(0xFFE6E9F0, 0xFF16181D);
  static Color get raised => _pick(0xFFECEEF3, 0xFF1F2229);
  static Color get sunken => _pick(0xFFDFE3EB, 0xFF2A2E37);
  static Color get line => _pick(0xFFD3D8E2, 0xFF3A3F4A);
  static Color get ink => _pick(0xFF26282E, 0xFFECEEF3);
  static Color get muted => _pick(0xFF666C78, 0xFFA3A9B6);
  static Color get gold => _pick(0xFFE3A008, 0xFFF2C654);

  /// Gold that reads as text on the background.
  static Color get goldDark => _pick(0xFF965F00, 0xFFF2C654);
  static Color get goldTint => _pick(0xFFF7E6BD, 0xFF4A3B17);

  /// The dark and the light side of raised and pressed shapes.
  static Color get shade => _pick(0xFFB4BCCB, 0xFF08090B);
  static Color get shine => _pick(0xFFFFFFFF, 0xFF2D323C);

  static Color get good => _pick(0xFF388E3C, 0xFF81C784);
  static Color get info => _pick(0xFF1976D2, 0xFF90CAF9);
  static Color get warn => _pick(0xFFEF6C00, 0xFFFFB74D);
  static Color get bad => _pick(0xFFC62828, 0xFFFF8A80);

  /// Gold behind white text, the same in both themes.
  static const goldFill = Color(0xFF965F00);
  static const goldGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFFDB9A10), Color(0xFFA66B04)],
  );
}

/// Rounded shape that paints its own light (top left) and dark (bottom right) shadow.
/// Set as the card shape in the theme, so every [Card] looks raised.
class SoftBorder extends RoundedRectangleBorder {
  const SoftBorder({this.radius = 22, this.depth = 5}) : super(borderRadius: const BorderRadius.all(Radius.zero));
  final double radius;
  final double depth;

  RRect _rrect(Rect r) => RRect.fromRectAndRadius(r, Radius.circular(radius));

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => Path()..addRRect(_rrect(rect));

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => getOuterPath(rect);

  @override
  void paintInterior(Canvas canvas, Rect rect, Paint paint, {TextDirection? textDirection}) =>
      canvas.drawRRect(_rrect(rect), paint);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    final box = _rrect(rect);
    canvas.save();
    // shadows only outside the box, because the border is painted above the content
    canvas.clipPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(rect.inflate(depth * 5))
        ..addRRect(box),
    );
    final blur = MaskFilter.blur(BlurStyle.normal, depth);
    canvas.drawRRect(
      box.shift(Offset(depth, depth)),
      Paint()
        ..color = SoftColors.shade.withValues(alpha: 0.6)
        ..maskFilter = blur,
    );
    canvas.drawRRect(
      box.shift(Offset(-depth, -depth)),
      Paint()
        ..color = SoftColors.shine.withValues(alpha: 0.85)
        ..maskFilter = blur,
    );
    canvas.restore();
    canvas.drawRRect(
      box.deflate(0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..color = SoftColors.shine.withValues(alpha: 0.7),
    );
  }

  @override
  bool operator ==(Object other) => other is SoftBorder && other.radius == radius && other.depth == depth;

  @override
  int get hashCode => Object.hash(radius, depth);
}

/// Text field that looks pressed into the page. The label stays inside the field.
class SoftInputBorder extends OutlineInputBorder {
  const SoftInputBorder({super.borderSide}) : super(borderRadius: const BorderRadius.all(Radius.circular(18)));

  @override
  bool get isOutline => false;

  @override
  SoftInputBorder copyWith({BorderSide? borderSide, BorderRadius? borderRadius, double? gapPadding}) =>
      SoftInputBorder(borderSide: borderSide ?? this.borderSide);

  @override
  SoftInputBorder scale(double t) => SoftInputBorder(borderSide: borderSide.scale(t));

  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) => a is SoftInputBorder
      ? SoftInputBorder(borderSide: BorderSide.lerp(a.borderSide, borderSide, t))
      : super.lerpFrom(a, t);

  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) => b is SoftInputBorder
      ? SoftInputBorder(borderSide: BorderSide.lerp(borderSide, b.borderSide, t))
      : super.lerpTo(b, t);

  @override
  void paint(
    Canvas canvas,
    Rect rect, {
    double? gapStart,
    double gapExtent = 0,
    double gapPercentage = 0,
    TextDirection? textDirection,
  }) {
    final box = borderRadius.toRRect(rect);
    canvas.save();
    canvas.clipRRect(box);
    void edge(Offset shift, Color color) => canvas.drawRRect(
      box.inflate(3).shift(shift),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6
        ..color = color
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    edge(const Offset(-2, -2), SoftColors.shine);
    edge(const Offset(2, 2), SoftColors.shade.withValues(alpha: 0.75));
    canvas.restore();
    if (borderSide.style != BorderStyle.none) {
      canvas.drawRRect(box.deflate(borderSide.width / 2), borderSide.toPaint());
    }
  }
}

/// Liquid glass: 75% opaque, with light from the top left and, when [blur] is set, a soft view of what lies behind.
/// Blur costs drawing time, so it is only for the few things that float above a list.
class Glass extends StatelessWidget {
  const Glass({super.key, required this.child, this.radius = 26, this.color, this.blur = true});
  final Widget child;
  final double radius;
  final Color? color;
  final bool blur;
  static const opacity = 0.75;

  @override
  Widget build(BuildContext context) {
    final box = BorderRadius.circular(radius);
    final fill = color ?? SoftColors.raised;
    final light = Colors.white.withValues(alpha: SoftColors.dark ? 0.16 : 0.7);
    final glass = DecoratedBox(
      position: DecorationPosition.background,
      decoration: BoxDecoration(
        borderRadius: box,
        color: fill.withValues(alpha: opacity),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: box,
          border: Border.all(color: light),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              light,
              light.withValues(alpha: 0),
              light.withValues(alpha: light.a * 0.35),
            ],
            stops: const [0, 0.45, 1],
          ),
        ),
        child: Material(type: MaterialType.transparency, child: child),
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: box,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: SoftColors.dark ? 0.5 : 0.18),
            blurRadius: blur ? 14 : 6,
            blurStyle: BlurStyle.outer,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: box,
        child: blur ? BackdropFilter(filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10), child: glass) : glass,
      ),
    );
  }
}

/// Glass box for one icon.
class SoftIcon extends StatelessWidget {
  const SoftIcon(this.icon, {super.key, this.color, this.size = 46});
  final IconData icon;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) => Glass(
    radius: 15,
    blur: false,
    child: SizedBox.square(
      dimension: size,
      child: Icon(icon, color: color ?? SoftColors.goldDark, size: size * 0.5),
    ),
  );
}

/// Card with golden light in the corners, for the most important thing on a screen.
class GlowCard extends StatelessWidget {
  const GlowCard({super.key, required this.child, this.margin, this.padding = const EdgeInsets.all(20)});
  final Widget child;
  final EdgeInsetsGeometry? margin;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Card(
    margin: margin,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(1.05, -0.5),
            radius: 1.1,
            colors: SoftColors.dark
                ? const [Color(0x66E0A928), Color(0x22F0CC72), Color(0x00F0CC72)]
                : const [Color(0xCCE0A928), Color(0x55F0CC72), Color(0x00F0CC72)],
            stops: const [0, 0.45, 1],
          ),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(-0.6, 1.5),
              radius: 0.9,
              colors: [Color(SoftColors.dark ? 0x22F2C654 : 0x66F2C654), const Color(0x00F2C654)],
            ),
          ),
          child: SizedBox(
            width: double.infinity,
            child: Padding(padding: padding, child: child),
          ),
        ),
      ),
    ),
  );
}

/// Small white label used inside a [GlowCard].
class SoftPill extends StatelessWidget {
  const SoftPill(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    decoration: BoxDecoration(color: SoftColors.shine.withValues(alpha: 0.88), borderRadius: BorderRadius.circular(12)),
    child: Text(text, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
  );
}

/// Raised square button with a label below. [selected] adds a gold ring.
class SoftAction extends StatelessWidget {
  const SoftAction(this.icon, this.label, {super.key, required this.onTap, this.selected = false});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            foregroundDecoration: BoxDecoration(
              border: selected ? Border.all(color: SoftColors.gold, width: 2) : null,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Glass(
              radius: 18,
              blur: false,
              color: selected ? SoftColors.goldTint : null,
              child: SizedBox.square(
                dimension: 60,
                child: Icon(icon, size: 26, color: selected ? SoftColors.goldDark : SoftColors.ink),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, height: 1.2, fontWeight: selected ? FontWeight.w700 : FontWeight.w500),
          ),
        ],
      ),
    ),
  );
}

/// Number with a label, for summary rows.
class SoftStat extends StatelessWidget {
  const SoftStat(this.value, this.label, {super.key, this.icon, this.onTap});
  final String value;
  final String label;
  final IconData? icon;

  /// Opens the details behind the number.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.all(7),
    child: InkWell(
      borderRadius: BorderRadius.circular(22),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) Icon(icon, size: 20, color: SoftColors.goldDark),
            FittedBox(
              child: Text(value, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
            ),
            const SizedBox(height: 2),
            Text.rich(
              TextSpan(
                text: label,
                children: [if (onTap != null) const TextSpan(text: ' ›')],
              ),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, height: 1.2, color: SoftColors.muted),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Top of a home screen: icon, name, one line below, and buttons on the right.
class SoftHeader extends StatelessWidget implements PreferredSizeWidget {
  const SoftHeader({super.key, required this.icon, required this.title, this.subtitle, this.actions = const []});
  final IconData icon;
  final String title;
  final String? subtitle;
  final List<Widget> actions;

  @override
  Size get preferredSize => const Size.fromHeight(72);

  @override
  Widget build(BuildContext context) => AppBar(
    toolbarHeight: 72,
    automaticallyImplyLeading: false,
    titleSpacing: 16,
    title: Row(
      children: [
        SoftIcon(icon),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 18)),
              if (subtitle != null)
                Text(
                  subtitle!,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w400, color: SoftColors.muted),
                ),
            ],
          ),
        ),
      ],
    ),
    actions: [...actions, const SizedBox(width: 12)],
  );
}

/// Floating bottom menu.
class SoftNavBar extends StatelessWidget {
  const SoftNavBar({super.key, required this.index, required this.onTap, required this.items});
  final int index;
  final ValueChanged<int> onTap;
  final List<(IconData, String)> items;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Glass(
        child: Row(
          children: [
            for (final (i, (icon, label)) in items.indexed)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: i == index,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(26),
                    onTap: () => onTap(i),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(icon, color: i == index ? SoftColors.goldDark : SoftColors.muted),
                          const SizedBox(height: 2),
                          Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: i == index ? FontWeight.w700 : FontWeight.w500,
                              color: i == index ? SoftColors.goldDark : SoftColors.muted,
                            ),
                          ),
                          const SizedBox(height: 3),
                          CircleAvatar(radius: 2.5, backgroundColor: i == index ? SoftColors.gold : Colors.transparent),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// Keeps the app phone-sized in a wide window (laptop preview). Phones are not affected.
class PhoneFrame extends StatelessWidget {
  const PhoneFrame({super.key, required this.child});
  final Widget child;
  static const width = 440.0;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final wide = mq.size.width > 600;
    return ColoredBox(
      color: SoftColors.line,
      child: Center(
        child: SizedBox(
          width: wide ? width : null,
          child: MediaQuery(
            data: wide ? mq.copyWith(size: Size(width, mq.size.height)) : mq,
            child: ClipRect(child: child),
          ),
        ),
      ),
    );
  }
}
