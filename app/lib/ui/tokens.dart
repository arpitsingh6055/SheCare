// Design tokens and shared components. Every screen takes colour, type,
// spacing and shape from here so the app reads as one product.

import 'package:flutter/material.dart';

/// Brand palette. Warm, low-saturation, never alarm red.
class Palette {
  static const ivory = Color(0xFFFAF6EF);
  static const paper = Color(0xFFF3ECE2); // raised surface on ivory
  static const ink = Color(0xFF2B2024); // body text, 14:1 on ivory
  static const inkSoft = Color(0xFF5E5157); // secondary text, 6.6:1 on ivory
  static const line = Color(0xFFE2D8CC);

  /// Recorded period. Solid fill on the calendar.
  static const period = Color(0xFFA14E3B); // 5.3:1 on ivory
  static const periodSoft = Color(0xFFF1D9D1);

  /// Estimated period start range. Dashed ring, never filled.
  static const predicted = Color(0xFFC07A66);

  /// Estimated fertile window: sage tint. Estimated ovulation: sage ring.
  static const fertile = Color(0xFF557256); // 5.2:1 on ivory
  static const fertileSoft = Color(0xFFDDE7D9);

  static const plum = Color(0xFF5B3A55);

  // Dark theme counterparts.
  static const night = Color(0xFF1E1A1C);
  static const nightRaised = Color(0xFF2A2427);
  static const nightInk = Color(0xFFF2EAE4);
  static const nightInkSoft = Color(0xFFC4B8B4);
  static const nightLine = Color(0xFF3D3539);
  static const periodNight = Color(0xFFE08B74);
  static const periodSoftNight = Color(0xFF4A2C26);
  static const fertileNight = Color(0xFF9DBB98);
  static const fertileSoftNight = Color(0xFF2C3A2B);
}

/// 4-point spacing scale.
class Space {
  static const xs = 4.0, sm = 8.0, md = 12.0, lg = 16.0, xl = 24.0, xxl = 32.0, xxxl = 48.0;
}

class Radii {
  static const sm = 10.0, md = 16.0, lg = 24.0, pill = 999.0;
}

/// Colours that depend on brightness, read through `context.tone`.
class Tone {
  final Brightness brightness;
  const Tone(this.brightness);
  bool get dark => brightness == Brightness.dark;
  Color get bg => dark ? Palette.night : Palette.ivory;
  Color get raised => dark ? Palette.nightRaised : Palette.paper;
  Color get ink => dark ? Palette.nightInk : Palette.ink;
  Color get inkSoft => dark ? Palette.nightInkSoft : Palette.inkSoft;
  Color get line => dark ? Palette.nightLine : Palette.line;
  Color get period => dark ? Palette.periodNight : Palette.period;
  Color get periodSoft => dark ? Palette.periodSoftNight : Palette.periodSoft;
  Color get predicted => dark ? Palette.periodNight : Palette.predicted;
  Color get fertile => dark ? Palette.fertileNight : Palette.fertile;
  Color get fertileSoft => dark ? Palette.fertileSoftNight : Palette.fertileSoft;
}

extension ToneX on BuildContext {
  Tone get tone => Tone(Theme.of(this).brightness);
  TextTheme get type => Theme.of(this).textTheme;
}

ThemeData buildTheme(Brightness b) {
  final t = Tone(b);
  final scheme = ColorScheme.fromSeed(
    seedColor: Palette.period,
    brightness: b,
  ).copyWith(
    primary: t.period,
    onPrimary: b == Brightness.light ? Colors.white : Palette.night,
    surface: t.bg,
    onSurface: t.ink,
    onSurfaceVariant: t.inkSoft,
    outline: t.line,
    outlineVariant: t.line,
    secondary: t.fertile,
    surfaceContainerLow: t.raised,
    surfaceContainer: t.raised,
    surfaceContainerHigh: t.raised,
  );
  const serif = 'serif';
  final text = TextTheme(
    // Display: the big numbers on Today.
    displayLarge: TextStyle(fontFamily: serif, fontSize: 72, height: 1.0, color: t.ink, letterSpacing: -1),
    headlineLarge: TextStyle(fontFamily: serif, fontSize: 30, height: 1.2, color: t.ink),
    headlineMedium: TextStyle(fontFamily: serif, fontSize: 24, height: 1.25, color: t.ink),
    titleLarge: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: t.ink),
    titleMedium: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: t.ink),
    bodyLarge: TextStyle(fontSize: 16, height: 1.45, color: t.ink),
    bodyMedium: TextStyle(fontSize: 15, height: 1.45, color: t.ink),
    bodySmall: TextStyle(fontSize: 13, height: 1.4, color: t.inkSoft),
    labelLarge: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
    labelMedium: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: t.inkSoft, letterSpacing: .4),
  );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md));
  return ThemeData(
    useMaterial3: true,
    brightness: b,
    colorScheme: scheme,
    scaffoldBackgroundColor: t.bg,
    textTheme: text,
    splashFactory: InkSparkle.splashFactory,
    appBarTheme: AppBarTheme(
      backgroundColor: t.bg,
      surfaceTintColor: Colors.transparent,
      foregroundColor: t.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: text.titleLarge,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 56),
        shape: shape,
        textStyle: text.labelLarge,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 52),
        shape: shape,
        foregroundColor: t.ink,
        side: BorderSide(color: t.line, width: 1.5),
        textStyle: text.labelLarge,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: t.period,
        textStyle: text.labelLarge,
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: t.bg,
      selectedColor: t.periodSoft,
      side: BorderSide(color: t.line, width: 1.5),
      labelStyle: TextStyle(fontSize: 15, color: t.ink),
      padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.sm),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.pill)),
      showCheckmark: true,
      checkmarkColor: t.ink,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: t.raised,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Radii.md),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Radii.md),
        borderSide: BorderSide(color: t.period, width: 2),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: t.bg,
      surfaceTintColor: Colors.transparent,
      indicatorColor: t.periodSoft,
      height: 72,
      labelTextStyle: WidgetStatePropertyAll(TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: t.ink)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: t.bg,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.lg)),
      ),
    ),
    dialogTheme: DialogThemeData(backgroundColor: t.bg, surfaceTintColor: Colors.transparent),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : null),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? t.period : null),
    ),
    dividerTheme: DividerThemeData(color: t.line, space: 1, thickness: 1),
    listTileTheme: ListTileThemeData(
      contentPadding: const EdgeInsets.symmetric(horizontal: Space.xl),
      minVerticalPadding: Space.md,
      iconColor: t.inkSoft,
      titleTextStyle: text.bodyLarge,
      subtitleTextStyle: text.bodySmall,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: t.ink,
      contentTextStyle: TextStyle(color: t.bg, fontSize: 15),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md)),
    ),
  );
}

/// A quiet raised surface. Used sparingly.
class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  const Panel({super.key, required this.child, this.padding = const EdgeInsets.all(Space.xl), this.onTap});
  @override
  Widget build(BuildContext context) => Material(
    color: context.tone.raised,
    borderRadius: BorderRadius.circular(Radii.lg),
    child: InkWell(
      borderRadius: BorderRadius.circular(Radii.lg),
      onTap: onTap,
      child: Padding(padding: padding, child: child),
    ),
  );
}

/// Small uppercase section label.
class SectionLabel extends StatelessWidget {
  final String text;
  const SectionLabel(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Space.xl, Space.xl, Space.xl, Space.sm),
    child: Semantics(header: true, child: Text(text.toUpperCase(), style: context.type.labelMedium)),
  );
}

/// "Estimate" pill used wherever a value is calculated rather than recorded.
class EstimateTag extends StatelessWidget {
  final String label;
  const EstimateTag({super.key, this.label = 'Estimate'});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: 2),
    decoration: BoxDecoration(
      border: Border.all(color: context.tone.inkSoft.withValues(alpha: .5)),
      borderRadius: BorderRadius.circular(Radii.pill),
    ),
    child: Text(label, style: context.type.bodySmall?.copyWith(fontSize: 12)),
  );
}

/// Empty / informational state with an optional action.
class Hint extends StatelessWidget {
  final IconData icon;
  final String title, body;
  final String? action;
  final VoidCallback? onAction;
  const Hint({super.key, required this.icon, required this.title, required this.body, this.action, this.onAction});
  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: context.tone.inkSoft),
        const SizedBox(height: Space.md),
        Text(title, style: context.type.titleMedium),
        const SizedBox(height: Space.xs),
        Text(body, style: context.type.bodyMedium?.copyWith(color: context.tone.inkSoft)),
        if (action != null) ...[
          const SizedBox(height: Space.sm),
          TextButton(onPressed: onAction, style: TextButton.styleFrom(padding: EdgeInsets.zero), child: Text(action!)),
        ],
      ],
    ),
  );
}

void toast(BuildContext context, String message, {String? undo, VoidCallback? onUndo}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        // Undo stays available for a few seconds, then gets out of the way.
        persist: false,
        duration: const Duration(seconds: 6),
        action: undo == null ? null : SnackBarAction(label: undo, onPressed: onUndo ?? () {}),
      ),
    );
}
