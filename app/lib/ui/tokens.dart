// Design tokens and shared components: the "2026 glass" system.
//
// Near-white canvas with a soft blush / lilac / peach mesh across the top of
// each screen, one geometric grotesk (Plus Jakarta Sans, bundled), black pill
// actions, white 28 dp cards and 3D illustrations at emotional anchors.
//
// Honesty rules carried over: recorded bleeding is solid magenta; anything
// estimated is a softer or dashed version of the same hue; the fertile window
// is always drawn as an estimate; there are no "safe days".
//
// Every text colour below was checked with the WCAG 2 formula against the
// surfaces it sits on, including the brightest part of the top gradient.

import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Brand palette. Ratios in comments are WCAG contrast ratios.
class Palette {
  // ── Light ──────────────────────────────────────────────────────────────
  static const ivory = Color(0xFFF7F6F8); // canvas
  static const paper = Color(0xFFF1EDF2); // sunk surface, chips, day pills
  static const card = Color(0xFFFFFFFF); // raised card
  static const ink = Color(0xFF141116); // 17.6:1 on canvas, 12.8:1 on blush
  static const inkSoft = Color(0xFF5A5360); // 6.9:1 canvas, ≥5.0:1 on every gradient stop
  static const line = Color(0xFFE6E1E8);

  /// Recorded period: solid magenta. White text on it is 5.7:1, and it is
  /// 5.2:1 as text on the canvas.
  static const period = Color(0xFFC2255C);

  /// Brighter magenta for large graphics only (the hero ring).
  static const periodVivid = Color(0xFFE5457E);
  static const periodSoft = Color(0xFFFBD9E5);

  /// Estimated period window: dashed ring / soft hatch, never solid.
  static const predicted = Color(0xFFE0679A);

  /// Estimated fertile window: purple, always drawn as an estimate.
  static const fertile = Color(0xFF7E43C4); // 5.9:1 on canvas
  static const fertileVivid = Color(0xFFA35BE6); // graphics only
  static const fertileSoft = Color(0xFFEBDDFA);

  /// The "rest of the cycle" track: warm beige.
  static const rest = Color(0xFFEFE3D8);

  /// Privacy accents.
  static const plum = Color(0xFF4B2E5C);
  static const plumSoft = Color(0xFFEDE3F3);

  // The top mesh.
  static const blush = Color(0xFFF9C9D6);
  static const lilac = Color(0xFFE6CCF6);
  static const peach = Color(0xFFFCD8C6);

  // Pastel tile backgrounds (ink text on all of them is ≥ 12:1).
  static const tileBlush = Color(0xFFFCE4EC);
  static const tileLilac = Color(0xFFF0E6FB);
  static const tilePeach = Color(0xFFFFEADF);
  static const tileMint = Color(0xFFE3F3EC);

  // Kept for older call sites: glows now feed the mesh.
  static const apricot = peach;
  static const sageMist = lilac;
  static const sand = blush;

  // ── Dark: deep plum-black with the same mesh at low alpha ──────────────
  static const night = Color(0xFF151017);
  static const nightCard = Color(0xFF211A24);
  static const nightRaised = Color(0xFF2B2330);
  static const nightInk = Color(0xFFF6F0F5); // 16.7:1
  static const nightInkSoft = Color(0xFFC4B8C6); // 9.9:1
  static const nightLine = Color(0xFF3A3040);
  static const periodNight = Color(0xFFF0709B); // 6.7:1; dark text on it 6.7:1
  static const periodSoftNight = Color(0xFF4A2333);
  static const predictedNight = Color(0xFFE88AAE);
  static const fertileNight = Color(0xFFC39BF0); // 8.3:1
  static const fertileSoftNight = Color(0xFF33264A);
  static const restNight = Color(0xFF51434D); // the ring and bar track, lifted off the card

  /// Graphics-only pair for charts and the ring in dark mode. Chosen with a
  /// colour-vision check (worst pair ΔE 16.6), because the text tints above
  /// are too close to each other to tell apart as fills.
  static const periodVividNight = Color(0xFFE4527F);
  static const fertileVividNight = Color(0xFF9A7BEA);
  static const plumNight = Color(0xFFD7B4E6);
  static const plumSoftNight = Color(0xFF35263E);
  static const glowPlum = Color(0xFF5A2A4A);
  static const glowSage = Color(0xFF3E2A5C);
  static const glowClay = Color(0xFF5A3A30);
  static const tileBlushNight = Color(0xFF34202A);
  static const tileLilacNight = Color(0xFF2B2238);
  static const tilePeachNight = Color(0xFF342520);
  static const tileMintNight = Color(0xFF1E2C27);
}

/// 4-point spacing scale.
class Space {
  static const xs = 4.0, sm = 8.0, md = 12.0, lg = 16.0, xl = 24.0, xxl = 32.0, xxxl = 48.0;
}

/// Soft geometry: 28 dp cards, pill actions, circular keys and nav.
class Radii {
  static const xs = 8.0, sm = 12.0, md = 20.0, lg = 28.0, xl = 36.0, pill = 999.0;
}

/// Room the floating navigation needs at the bottom of every tab.
const navClearance = 112.0;

/// Motion tokens. Everything collapses to zero when the system asks for
/// reduced motion.
class Motion {
  static const short = Duration(milliseconds: 160);
  static const medium = Duration(milliseconds: 320);
  static const long = Duration(milliseconds: 900);
  static const enter = Curves.easeOutCubic;
  static const spring = Curves.easeOutBack;
  static bool reduced(BuildContext c) => MediaQuery.maybeDisableAnimationsOf(c) ?? false;
  static Duration of(BuildContext c, Duration d) => reduced(c) ? Duration.zero : d;
}

/// Colours that depend on brightness, read through `context.tone`.
class Tone {
  final Brightness brightness;
  const Tone(this.brightness);
  bool get dark => brightness == Brightness.dark;
  Color get bg => dark ? Palette.night : Palette.ivory;
  Color get card => dark ? Palette.nightCard : Palette.card;
  Color get raised => dark ? Palette.nightRaised : Palette.paper;
  Color get ink => dark ? Palette.nightInk : Palette.ink;
  Color get inkSoft => dark ? Palette.nightInkSoft : Palette.inkSoft;
  Color get line => dark ? Palette.nightLine : Palette.line;
  Color get period => dark ? Palette.periodNight : Palette.period;
  Color get periodVivid => dark ? Palette.periodVividNight : Palette.periodVivid;
  Color get onPeriod => dark ? Palette.night : Colors.white;
  Color get periodSoft => dark ? Palette.periodSoftNight : Palette.periodSoft;
  Color get predicted => dark ? Palette.predictedNight : Palette.predicted;
  Color get fertile => dark ? Palette.fertileNight : Palette.fertile;
  Color get fertileVivid => dark ? Palette.fertileVividNight : Palette.fertileVivid;
  Color get fertileSoft => dark ? Palette.fertileSoftNight : Palette.fertileSoft;
  Color get rest => dark ? Palette.restNight : Palette.rest;
  Color get plum => dark ? Palette.plumNight : Palette.plum;
  Color get plumSoft => dark ? Palette.plumSoftNight : Palette.plumSoft;

  /// The primary action: black pill in light mode, white pill in dark.
  Color get action => dark ? Palette.nightInk : Palette.ink;
  Color get onAction => dark ? Palette.night : Colors.white;

  /// Mesh stops: blush, lilac, peach.
  List<Color> get glows => const [Palette.blush, Palette.lilac, Palette.peach];
  List<Color> get tiles => dark
      ? const [Palette.tileBlushNight, Palette.tileLilacNight, Palette.tilePeachNight, Palette.tileMintNight]
      : const [Palette.tileBlush, Palette.tileLilac, Palette.tilePeach, Palette.tileMint];
  List<BoxShadow> get shadow => dark
      ? const []
      : [BoxShadow(color: const Color(0xFF3A1E3A).withValues(alpha: .06), blurRadius: 30, offset: const Offset(0, 12))];
  List<BoxShadow> get softShadow => dark
      ? const []
      : [BoxShadow(color: const Color(0xFF3A1E3A).withValues(alpha: .08), blurRadius: 14, offset: const Offset(0, 4))];
}

extension ToneX on BuildContext {
  Tone get tone => Tone(Theme.of(this).brightness);
  TextTheme get type => Theme.of(this).textTheme;
}

/// The one typeface, bundled (SIL OFL). No runtime font fetching.
const sans = 'PlusJakartaSans';

/// Kept so older call sites compile: display styles now use the same grotesk.
const serif = sans;

ThemeData buildTheme(Brightness b) {
  final t = Tone(b);
  final scheme = ColorScheme.fromSeed(seedColor: Palette.period, brightness: b).copyWith(
    primary: t.action,
    onPrimary: t.onAction,
    primaryContainer: t.periodSoft,
    onPrimaryContainer: t.ink,
    secondary: t.fertile,
    secondaryContainer: t.fertileSoft,
    onSecondaryContainer: t.ink,
    tertiary: t.period,
    surface: t.bg,
    onSurface: t.ink,
    onSurfaceVariant: t.inkSoft,
    outline: t.line,
    outlineVariant: t.line,
    surfaceContainerLowest: t.card,
    surfaceContainerLow: t.card,
    surfaceContainer: t.raised,
    surfaceContainerHigh: t.raised,
    surfaceContainerHighest: t.raised,
    error: b == Brightness.light ? const Color(0xFFB3261E) : const Color(0xFFFFB4A8),
  );
  TextStyle s(double size, {FontWeight w = FontWeight.w400, double? h, Color? c, double ls = 0}) =>
      TextStyle(fontFamily: sans, fontSize: size, fontWeight: w, height: h, color: c ?? t.ink, letterSpacing: ls);
  final text = TextTheme(
    displayLarge: s(64, w: FontWeight.w700, h: 1.0, ls: -2.4),
    displayMedium: s(44, w: FontWeight.w700, h: 1.05, ls: -1.4),
    displaySmall: s(34, w: FontWeight.w700, h: 1.1, ls: -.8),
    headlineLarge: s(28, w: FontWeight.w600, h: 1.18, ls: -.6),
    headlineMedium: s(23, w: FontWeight.w600, h: 1.22, ls: -.4),
    headlineSmall: s(19, w: FontWeight.w600, h: 1.28, ls: -.2),
    titleLarge: s(19, w: FontWeight.w600, h: 1.28, ls: -.2),
    titleMedium: s(15.5, w: FontWeight.w600, h: 1.32),
    titleSmall: s(14, w: FontWeight.w600, h: 1.32),
    bodyLarge: s(15.5, h: 1.5),
    bodyMedium: s(14, h: 1.5),
    bodySmall: s(13, h: 1.45, c: t.inkSoft),
    labelLarge: s(15, w: FontWeight.w600),
    labelMedium: s(12.5, w: FontWeight.w600, c: t.inkSoft, ls: .2),
    labelSmall: s(12, w: FontWeight.w600, c: t.inkSoft, ls: .2),
  );
  final pill = RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.pill));
  return ThemeData(
    useMaterial3: true,
    brightness: b,
    colorScheme: scheme,
    fontFamily: sans,
    scaffoldBackgroundColor: t.bg,
    canvasColor: t.bg,
    textTheme: text,
    splashFactory: InkSparkle.splashFactory,
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
    }),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      foregroundColor: t.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: text.titleLarge,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: t.action,
        foregroundColor: t.onAction,
        disabledBackgroundColor: t.raised,
        disabledForegroundColor: t.inkSoft,
        minimumSize: const Size(64, 54),
        padding: const EdgeInsets.symmetric(horizontal: Space.xl, vertical: Space.md),
        shape: pill,
        textStyle: s(15, w: FontWeight.w600),
        elevation: 0,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 52),
        padding: const EdgeInsets.symmetric(horizontal: Space.xl, vertical: Space.md),
        shape: pill,
        foregroundColor: t.ink,
        backgroundColor: t.card,
        side: BorderSide(color: t.line, width: 1.2),
        textStyle: s(15, w: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: t.ink,
        shape: pill,
        textStyle: s(14.5, w: FontWeight.w600),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(minimumSize: const Size(48, 48), foregroundColor: t.ink)),
    chipTheme: ChipThemeData(
      backgroundColor: t.card,
      selectedColor: t.action,
      disabledColor: t.raised,
      side: WidgetStateBorderSide.resolveWith(
        (st) => BorderSide(color: st.contains(WidgetState.selected) ? t.action : t.line, width: 1.2),
      ),
      labelStyle: TextStyle(
        fontFamily: sans,
        fontSize: 14,
        fontWeight: FontWeight.w500,
        color: WidgetStateColor.resolveWith((st) => st.contains(WidgetState.selected) ? t.onAction : t.ink),
      ),
      padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: Space.sm),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.pill)),
      // Selection is a black fill with white text. A tick would widen the chip
      // and make the whole row jump on every tap.
      showCheckmark: false,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: t.raised,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.md), borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Radii.md),
        borderSide: BorderSide(color: t.ink, width: 1.6),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: t.card,
      surfaceTintColor: Colors.transparent,
      indicatorColor: t.periodSoft,
      indicatorShape: const StadiumBorder(),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: t.bg,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: t.inkSoft.withValues(alpha: .4),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.xl))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: t.card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.lg)),
      titleTextStyle: text.headlineSmall,
      contentTextStyle: text.bodyMedium,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((st) => st.contains(WidgetState.selected) ? t.onAction : t.inkSoft),
      trackColor: WidgetStateProperty.resolveWith((st) => st.contains(WidgetState.selected) ? t.action : t.card),
      trackOutlineColor: WidgetStateProperty.resolveWith((st) => st.contains(WidgetState.selected) ? Colors.transparent : t.inkSoft),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith((st) => st.contains(WidgetState.selected) ? t.action : t.card),
        foregroundColor: WidgetStateProperty.resolveWith((st) => st.contains(WidgetState.selected) ? t.onAction : t.ink),
        iconColor: WidgetStateProperty.resolveWith((st) => st.contains(WidgetState.selected) ? t.onAction : t.ink),
        side: WidgetStatePropertyAll(BorderSide(color: t.line, width: 1.2)),
        textStyle: WidgetStatePropertyAll(s(14.5, w: FontWeight.w600)),
        minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
      ),
    ),
    dividerTheme: DividerThemeData(color: t.line, space: 1, thickness: 1),
    listTileTheme: ListTileThemeData(
      contentPadding: const EdgeInsets.symmetric(horizontal: Space.xl),
      minVerticalPadding: Space.md,
      iconColor: t.ink,
      titleTextStyle: text.bodyLarge?.copyWith(fontWeight: FontWeight.w500),
      subtitleTextStyle: text.bodySmall,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: t.action,
      actionTextColor: t.dark ? Palette.period : Palette.periodNight,
      contentTextStyle: TextStyle(fontFamily: sans, color: t.onAction, fontSize: 14.5, fontWeight: FontWeight.w500),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md)),
      insetPadding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, Space.lg),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: t.period, linearTrackColor: t.raised),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(color: t.action, borderRadius: BorderRadius.circular(Radii.sm)),
      textStyle: TextStyle(fontFamily: sans, color: t.onAction, fontSize: 13, fontWeight: FontWeight.w500),
    ),
    datePickerTheme: DatePickerThemeData(
      backgroundColor: t.card,
      surfaceTintColor: Colors.transparent,
      headerBackgroundColor: t.bg,
      headerForegroundColor: t.ink,
      todayBorder: BorderSide(color: t.ink),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.lg)),
    ),
  );
}

/// Background moods. [bloom] has a taller, stronger mesh (welcome, lock).
enum Mood { calm, bloom, night }

/// The canvas behind every screen: near-white (or deep plum-black) with a
/// soft blush / lilac / peach mesh across the top 35–45 %, fading to the
/// canvas. Layered radial gradients in one cached CustomPainter: no blur, no
/// BackdropFilter, so it costs one raster per size.
class Atmosphere extends StatelessWidget {
  final Widget child;
  final Mood mood;
  const Atmosphere({super.key, required this.child, this.mood = Mood.calm});
  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      Positioned.fill(
        child: RepaintBoundary(
          child: IgnorePointer(child: CustomPaint(painter: MeshPainter(context.tone, mood))),
        ),
      ),
      child,
    ],
  );
}

class MeshPainter extends CustomPainter {
  final Tone t;
  final Mood mood;
  MeshPainter(this.t, this.mood);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = t.bg);
    final w = size.width;
    // The mesh lives in a band at the top; its height tracks the width so it
    // keeps the same shape on short and tall phones.
    final band = (mood == Mood.calm ? .42 : .58) * size.height.clamp(0, w * 2.2);
    final a = t.dark ? .22 : 1.0;
    void glow(Offset c, double rx, double ry, Color color, double alpha) {
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.scale(1, ry / rx);
      canvas.drawCircle(
        Offset.zero,
        rx,
        Paint()
          ..shader = ui.Gradient.radial(
            Offset.zero,
            rx,
            [color.withValues(alpha: alpha * a), color.withValues(alpha: alpha * a * .55), color.withValues(alpha: 0)],
            const [0, .45, 1],
          ),
      );
      canvas.restore();
    }

    // Peach on the left, blush in the middle, lilac on the right: the
    // arrangement in the reference, re-drawn.
    glow(Offset(w * .05, band * .38), w * .7, band * .75, Palette.peach, .95);
    glow(Offset(w * .55, band * .05), w * .75, band * .7, Palette.blush, .9);
    glow(Offset(w * 1.02, band * .45), w * .62, band * .8, Palette.lilac, 1);
    if (mood != Mood.calm) glow(Offset(w * .8, band * .7), w * .45, band * .45, const Color(0xFFF3B6E8), .55);
    // Fade the band's lower edge into the canvas so cards never sit on a
    // hard seam.
    canvas.drawRect(
      Rect.fromLTWH(0, band * .55, w, band * .6),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, band * .55),
          Offset(0, band * 1.15),
          [t.bg.withValues(alpha: 0), t.bg],
        ),
    );
    canvas.drawRect(Rect.fromLTWH(0, band * 1.15, w, size.height), Paint()..color = t.bg);
  }

  @override
  bool shouldRepaint(MeshPainter old) => old.t.brightness != t.brightness || old.mood != mood;
}

/// A raised card: white, 28 dp radius, hairline edge, soft shadow.
class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;
  final String? semanticLabel;
  final double radius;
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(Space.xl),
    this.onTap,
    this.color,
    this.semanticLabel,
    this.radius = Radii.lg,
  });
  @override
  Widget build(BuildContext context) {
    final t = context.tone;
    final r = BorderRadius.circular(radius);
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: r, boxShadow: t.shadow),
      child: Material(
        color: color ?? t.card,
        shape: RoundedRectangleBorder(borderRadius: r, side: BorderSide(color: t.line.withValues(alpha: t.dark ? .9 : .6))),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// Rows that belong together, on one card with hairlines between them.
class PanelGroup extends StatelessWidget {
  final List<Widget> children;
  const PanelGroup({super.key, required this.children});
  @override
  Widget build(BuildContext context) => Panel(
    padding: const EdgeInsets.symmetric(vertical: Space.xs),
    child: ListTileTheme.merge(
      contentPadding: const EdgeInsets.symmetric(horizontal: Space.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const Divider(indent: Space.lg, endIndent: Space.lg),
            children[i],
          ],
        ],
      ),
    ),
  );
}

/// The frame every pushed page shares: the gradient canvas, a back button and
/// a large title that scrolls with the content.
class PageFrame extends StatelessWidget {
  final String title;
  final String? intro;
  final List<Widget> children;

  /// Stays in view below the scrolling content.
  final Widget? footer;
  const PageFrame({super.key, required this.title, this.intro, required this.children, this.footer});
  @override
  Widget build(BuildContext context) => Scaffold(
    body: Atmosphere(
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Align(
              alignment: AlignmentDirectional.centerStart,
              child: Padding(padding: EdgeInsets.fromLTRB(Space.sm, Space.xs, Space.sm, 0), child: BackButton()),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(Space.lg + 4, Space.sm, Space.lg + 4, Space.xxl),
                children: [
                  Semantics(header: true, child: Text(title, style: context.type.headlineLarge)),
                  if (intro != null) ...[
                    const SizedBox(height: Space.sm),
                    Text(intro!, style: context.type.bodyLarge?.copyWith(color: context.tone.inkSoft)),
                  ],
                  const SizedBox(height: Space.lg),
                  ...children,
                ],
              ),
            ),
            if (footer != null) Padding(padding: const EdgeInsets.fromLTRB(Space.lg + 4, Space.sm, Space.lg + 4, Space.lg), child: footer),
          ],
        ),
      ),
    ),
  );
}

/// A titled card on a pushed page.
class PageSection extends StatelessWidget {
  final String title;
  final String? intro;
  final List<Widget> children;
  const PageSection({super.key, required this.title, this.intro, required this.children});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Space.lg),
    child: Panel(
      padding: const EdgeInsets.all(Space.lg + 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(header: true, child: Text(title, style: context.type.titleLarge)),
          if (intro != null) ...[
            const SizedBox(height: Space.xs),
            Text(intro!, style: context.type.bodyMedium?.copyWith(color: context.tone.inkSoft)),
          ],
          const SizedBox(height: Space.md),
          ...children,
        ],
      ),
    ),
  );
}

/// A short message inside a page: neutral, success or problem. The icon and
/// words carry the meaning, not the colour alone.
enum NoticeKind { info, success, problem }

class Notice extends StatelessWidget {
  final String text;
  final NoticeKind kind;
  const Notice(this.text, {super.key, this.kind = NoticeKind.info});
  @override
  Widget build(BuildContext context) {
    final t = context.tone;
    final (icon, fill) = switch (kind) {
      NoticeKind.info => (Icons.info_outline, t.raised),
      NoticeKind.success => (Icons.check_circle_outline, t.tiles[3]),
      NoticeKind.problem => (Icons.error_outline, t.periodSoft),
    };
    return Semantics(
      liveRegion: kind != NoticeKind.info,
      child: Container(
        padding: const EdgeInsets.all(Space.md + 2),
        decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(Radii.md)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 20, color: t.ink),
            const SizedBox(width: Space.md),
            Expanded(child: Text(text, style: context.type.bodyMedium)),
          ],
        ),
      ),
    );
  }
}

/// Weeks start on the same day everywhere (week strip, Calendar, Add past
/// periods and the system date picker, which all read this one setting).
int blanksBefore(BuildContext context, DateTime firstOfMonth) =>
    (firstOfMonth.weekday - MaterialLocalizations.of(context).firstDayOfWeekIndex + 7) % 7;

/// The one-letter weekday header, starting on the first day of the week.
class WeekdayRow extends StatelessWidget {
  const WeekdayRow({super.key});
  @override
  Widget build(BuildContext context) {
    final l = MaterialLocalizations.of(context);
    return ExcludeSemantics(
      child: Row(
        children: [
          for (var i = 0; i < 7; i++)
            Expanded(child: Center(child: Text(l.narrowWeekdays[(l.firstDayOfWeekIndex + i) % 7], style: context.type.labelSmall))),
        ],
      ),
    );
  }
}

/// Section label: a quiet, sentence-case heading.
class SectionLabel extends StatelessWidget {
  final String text;
  final EdgeInsetsGeometry padding;
  const SectionLabel(this.text, {super.key, this.padding = const EdgeInsets.fromLTRB(Space.xl, Space.xl, Space.xl, Space.md)});
  @override
  Widget build(BuildContext context) => Padding(
    padding: padding,
    child: Semantics(header: true, child: Text(text, style: context.type.titleMedium?.copyWith(fontSize: 16.5))),
  );
}

/// "Estimate" pill used wherever a value is calculated rather than recorded.
class EstimateTag extends StatelessWidget {
  final String label;
  final IconData? icon;
  const EstimateTag({super.key, this.label = 'Estimate', this.icon});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: Space.sm + 2, vertical: 4),
    decoration: BoxDecoration(
      color: context.tone.raised,
      borderRadius: BorderRadius.circular(Radii.pill),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[Icon(icon, size: 14, color: context.tone.inkSoft), const SizedBox(width: Space.xs)],
        Flexible(child: Text(label, style: context.type.bodySmall?.copyWith(fontSize: 12.5, fontWeight: FontWeight.w500))),
      ],
    ),
  );
}

/// Empty / informational state with an optional illustration and action.
class Hint extends StatelessWidget {
  final IconData icon;
  final String title, body;
  final String? action;
  final VoidCallback? onAction;
  final Widget? art;
  const Hint({super.key, required this.icon, required this.title, required this.body, this.action, this.onAction, this.art});
  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (art != null) Center(child: art) else Icon(icon, color: context.tone.inkSoft),
        const SizedBox(height: Space.lg),
        Text(title, style: context.type.headlineMedium),
        const SizedBox(height: Space.xs),
        Text(body, style: context.type.bodyMedium?.copyWith(color: context.tone.inkSoft)),
        if (action != null) ...[
          const SizedBox(height: Space.lg),
          SizedBox(width: double.infinity, child: FilledButton(onPressed: onAction, child: Text(action!))),
        ],
      ],
    ),
  );
}

/// Round icon badge used in lists and cards.
class IconBadge extends StatelessWidget {
  final IconData icon;
  final Color? color, background;
  final double size;
  const IconBadge(this.icon, {super.key, this.color, this.background, this.size = 40});
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: background ?? context.tone.raised, shape: BoxShape.circle),
    child: Icon(icon, size: size * .5, color: color ?? context.tone.ink),
  );
}

/// A small coloured dot with a label, for legends.
class LegendDot extends StatelessWidget {
  final Color color;
  final String label;

  /// Estimates: two separate blocks, like the ring they explain.
  final bool hollow;
  const LegendDot({super.key, required this.color, required this.label, this.hollow = false});
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (hollow)
        for (var i = 0; i < 2; i++)
          Container(
            width: 6,
            height: 10,
            margin: EdgeInsets.only(right: i == 0 ? 2 : 0),
            decoration: BoxDecoration(color: color.withValues(alpha: .6), borderRadius: BorderRadius.circular(2)),
          )
      else
        Container(width: 14, height: 10, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
      const SizedBox(width: 6),
      Flexible(child: Text(label, style: context.type.bodySmall?.copyWith(color: context.tone.ink, fontWeight: FontWeight.w500))),
    ],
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
