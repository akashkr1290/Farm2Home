import 'package:material_ui/material_ui.dart';

import 'soft.dart';

/// "Amber Gold" look: soft raised cards on light grey, gold buttons and accents.
/// Large text and touch targets for first-time smartphone users (SRS UI requirements).
///
/// Reads [SoftColors], so build it again when the theme changes.
/// Cards, fields and buttons get the look from here, so screens need no styling of their own.
ThemeData edidsTheme() {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: SoftColors.gold,
        brightness: SoftColors.dark ? Brightness.dark : Brightness.light,
      ).copyWith(
        primary: SoftColors.goldDark,
        onPrimary: SoftColors.dark ? const Color(0xFF26282E) : Colors.white,
        primaryContainer: SoftColors.goldTint,
        onPrimaryContainer: SoftColors.ink,
        secondaryContainer: SoftColors.goldTint,
        onSecondaryContainer: SoftColors.ink,
        surface: SoftColors.base,
        onSurface: SoftColors.ink,
        onSurfaceVariant: SoftColors.muted,
        outline: SoftColors.muted,
        outlineVariant: SoftColors.line,
        error: SoftColors.bad,
      );
  final radius = BorderRadius.circular(18);
  const bold = TextStyle(fontSize: 17, fontWeight: FontWeight.w700);
  SoftInputBorder field([Color? ring]) =>
      SoftInputBorder(borderSide: ring == null ? BorderSide.none : BorderSide(color: ring, width: 1.6));
  final base = Typography.material2021().black.apply(
    fontSizeFactor: 1.05,
    bodyColor: SoftColors.ink,
    displayColor: SoftColors.ink,
  );
  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    scaffoldBackgroundColor: SoftColors.base,
    visualDensity: VisualDensity.standard,
    textTheme: base.copyWith(
      titleMedium: base.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      titleLarge: base.titleLarge?.copyWith(fontWeight: FontWeight.w800),
      headlineSmall: base.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: SoftColors.base,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: SoftColors.ink),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: SoftColors.sunken,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      border: field(),
      enabledBorder: field(),
      disabledBorder: field(),
      focusedBorder: field(SoftColors.gold),
      errorBorder: field(scheme.error),
      focusedErrorBorder: field(scheme.error),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size.fromHeight(54)),
        textStyle: const WidgetStatePropertyAll(bold),
        backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.disabled) ? SoftColors.muted : Colors.white,
        ),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: radius)),
        backgroundBuilder: (context, states, child) => DecoratedBox(
          decoration: states.contains(WidgetState.disabled)
              ? BoxDecoration(color: SoftColors.line, borderRadius: radius)
              : BoxDecoration(gradient: SoftColors.goldGradient, borderRadius: radius),
          child: child,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        backgroundColor: SoftColors.raised,
        side: BorderSide(color: SoftColors.dark ? SoftColors.line : Colors.white),
        shape: RoundedRectangleBorder(borderRadius: radius),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        backgroundColor: SoftColors.sunken,
        selectedBackgroundColor: SoftColors.goldTint,
        selectedForegroundColor: SoftColors.ink,
        side: BorderSide(color: SoftColors.dark ? SoftColors.line : Colors.white),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: SoftColors.goldFill,
      foregroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: radius),
    ),
    cardTheme: CardThemeData(
      color: SoftColors.raised,
      elevation: 0,
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      shape: const SoftBorder(),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: SoftColors.raised,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: SoftColors.raised,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: radius),
    ),
    dividerTheme: DividerThemeData(color: SoftColors.line),
  );
}
