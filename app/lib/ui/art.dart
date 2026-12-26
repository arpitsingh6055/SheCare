// Illustrations and brand marks.
//
// Illustrations are Microsoft Fluent Emoji 3D (MIT licence, see
// THIRD_PARTY_NOTICES.md), shipped as WebP at 1x / 2x / 3x of an 84 dp base
// and decoded at the size they are drawn (cacheWidth/cacheHeight) so a 3D
// image never costs more memory than its pixels on screen. They appear at
// emotional anchors only (welcome, ring centre, empty states, insight tiles,
// lock, late-period reassurance) and are excluded from semantics.

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'tokens.dart';

/// The bundled 3D illustrations.
enum Emoji {
  dropOfBlood('drop_of_blood'),
  pinkHeart('pink_heart'),
  sparklingHeart('sparkling_heart'),
  sparkles('sparkles'),
  calendar('spiral_calendar'),
  cherryBlossom('cherry_blossom'),
  tulip('tulip'),
  hibiscus('hibiscus'),
  hotBeverage('hot_beverage'),
  teacup('teacup_without_handle'),
  droplet('droplet'),
  pill('pill'),
  moon('crescent_moon'),
  sun('sun'),
  sleeping('sleeping_face'),
  relieved('relieved_face'),
  seedling('seedling'),
  pottedPlant('potted_plant'),
  locked('locked'),
  shield('shield'),
  barChart('bar_chart'),
  thermometer('thermometer'),
  bell('bell'),
  key('key'),
  lotus('lotus'),
  memo('memo');

  final String file;
  const Emoji(this.file);
  String get asset => 'assets/emoji/$file.webp';
}

/// Decodes the illustrations shown on the first screens before they are
/// needed, so they never pop in.
Future<void> precacheIllustrations(BuildContext context, {Iterable<Emoji> which = Emoji.values}) async {
  final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 3;
  for (final e in which) {
    await precacheImage(_provider(e, 120, dpr), context);
  }
}

ImageProvider _provider(Emoji e, double size, double dpr) {
  // Sources top out at 252 px; never ask the decoder for more.
  final px = math.min(252, (size * dpr).round());
  return ResizeImage(AssetImage(e.asset), width: px, height: px, allowUpscaling: false);
}

/// One 3D illustration at [size] dp. Decorative.
class EmojiArt extends StatelessWidget {
  final Emoji emoji;
  final double size;
  const EmojiArt(this.emoji, {super.key, this.size = 84});
  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 3;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: Image(
          image: _provider(emoji, size, dpr),
          width: size,
          height: size,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.medium,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
      ),
    );
  }
}

/// A 3D illustration resting on a soft gradient disc with a gentle floor
/// shadow: the hero treatment used in the ring centre and empty states.
class EmojiDisc extends StatelessWidget {
  final Emoji emoji;
  final double size;
  final List<Color>? colors;
  const EmojiDisc(this.emoji, {super.key, this.size = 120, this.colors});
  @override
  Widget build(BuildContext context) {
    final t = context.tone;
    final c = colors ?? (t.dark ? [const Color(0xFF3A2234), const Color(0xFF2A1F33)] : [const Color(0xFFFFE6EE), const Color(0xFFF6E6FB)]);
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(center: const Alignment(-.3, -.4), radius: .95, colors: c),
          ),
          child: Center(child: EmojiArt(emoji, size: size * .62)),
        ),
      ),
    );
  }
}

/// Older call sites name scenes; each maps to one illustration.
enum Art { welcome, emptyCycle, recall, calm, privacy, growth }

class Illustration extends StatelessWidget {
  final Art art;
  final double size;
  const Illustration(this.art, {super.key, this.size = 160});
  static Emoji emojiFor(Art a) => switch (a) {
    Art.welcome => Emoji.sparklingHeart,
    Art.emptyCycle => Emoji.calendar,
    Art.recall => Emoji.calendar,
    Art.calm => Emoji.teacup,
    Art.privacy => Emoji.locked,
    Art.growth => Emoji.seedling,
  };
  @override
  Widget build(BuildContext context) => EmojiDisc(emojiFor(art), size: size);
}

// ── Brand ────────────────────────────────────────────────────────────────

/// The "s." mark gradient (top-left peach → pink → lilac).
const markGradient = [Color(0xFFFFC9B5), Color(0xFFF47FA8), Color(0xFFB57BEA)];

/// The wordmark's dot gradient.
const dotGradient = [Color(0xFFFF9A7A), Color(0xFFE8457F), Color(0xFF9B5DE5)];

/// Lowercase "s" from Plus Jakarta Sans 800, outlined, on the 108-unit
/// adaptive-icon canvas (the same path as the Android launcher icon).
const _sPath =
    'M48.644,73.672Q43.604,73.672 39.880,71.292Q36.156,68.912 34.812,64.880L40.972,61.968Q42.148,64.432 44.164,65.832'
    'Q46.180,67.232 48.644,67.232Q50.436,67.232 51.388,66.504Q52.340,65.776 52.340,64.488Q52.340,63.816 52.004,63.340'
    'Q51.668,62.864 50.996,62.472Q50.324,62.080 49.316,61.800L44.108,60.344Q40.356,59.280 38.340,56.900Q36.324,54.520 36.324,51.272'
    'Q36.324,48.416 37.780,46.288Q39.236,44.160 41.868,42.956Q44.500,41.752 47.916,41.752Q52.396,41.752 55.784,43.852'
    'Q59.172,45.952 60.572,49.760L54.356,52.672Q53.684,50.768 51.920,49.620Q50.156,48.472 47.916,48.472Q46.292,48.472 45.368,49.144'
    'Q44.444,49.816 44.444,50.992Q44.444,51.608 44.780,52.112Q45.116,52.616 45.872,53.008Q46.628,53.400 47.748,53.736'
    'L52.620,55.192Q56.428,56.312 58.444,58.580Q60.460,60.848 60.460,64.152Q60.460,67.008 58.976,69.136Q57.492,71.264 54.860,72.468'
    'Q52.228,73.672 48.644,73.672Z';

Path _parse(String d) {
  final p = Path();
  final re = RegExp(r'([MQLZ])([^MQLZ]*)');
  for (final m in re.allMatches(d)) {
    final n = RegExp(r'-?\d+(?:\.\d+)?').allMatches(m.group(2)!).map((x) => double.parse(x.group(0)!)).toList();
    switch (m.group(1)) {
      case 'M':
        p.moveTo(n[0], n[1]);
      case 'L':
        p.lineTo(n[0], n[1]);
      case 'Q':
        p.quadraticBezierTo(n[0], n[1], n[2], n[3]);
      case 'Z':
        p.close();
    }
  }
  return p;
}

final _s = _parse(_sPath);

/// The app mark: white "s." on the brand gradient, in a circle or squircle.
class BrandMark extends StatelessWidget {
  final double size;
  final bool circle;
  const BrandMark({super.key, this.size = 44, this.circle = true});
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(child: CustomPaint(size: Size.square(size), painter: _MarkPainter(circle))),
  );
}

class _MarkPainter extends CustomPainter {
  final bool circle;
  _MarkPainter(this.circle);
  @override
  void paint(Canvas canvas, Size size) {
    // Show the launcher's visible 72x72 window of the 108 canvas.
    final k = size.width / 72;
    canvas.scale(k);
    canvas.translate(-18, -18);
    final r = const Rect.fromLTWH(18, 18, 72, 72);
    final clip = circle ? (Path()..addOval(r)) : (Path()..addRRect(RRect.fromRectAndRadius(r, const Radius.circular(18))));
    canvas.clipPath(clip);
    canvas.drawRect(r, Paint()..shader = ui.Gradient.linear(r.topLeft, r.bottomRight, markGradient, const [0, .5, 1]));
    canvas.drawRect(
      r,
      Paint()
        ..shader = ui.Gradient.radial(const Offset(18 + 72 * .3, 18 + 72 * .25), 40, [
          Colors.white.withValues(alpha: .45),
          Colors.white.withValues(alpha: 0),
        ]),
    );
    final white = Paint()..color = Colors.white;
    canvas.drawPath(_s, white);
    canvas.drawCircle(const Offset(69, 68), 5.8, white);
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.circle != circle;
}

/// "shecare." in Plus Jakarta Sans Bold with the gradient period.
class Wordmark extends StatelessWidget {
  final double size;
  const Wordmark({super.key, this.size = 30});
  @override
  Widget build(BuildContext context) {
    final ink = context.tone.ink;
    return Semantics(
      label: 'SheCare',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            'shecare',
            textScaler: TextScaler.noScaling,
            style: TextStyle(fontFamily: sans, fontWeight: FontWeight.w700, fontSize: size, letterSpacing: -size * .034, color: ink, height: 1),
          ),
          Padding(
            padding: EdgeInsets.only(left: size * .05, bottom: size * .1),
            child: Container(
              width: size * .24,
              height: size * .24,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: dotGradient),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
