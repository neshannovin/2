import 'space.dart';
import '../cosmos/cosmos_ui.dart';
import '../cosmos/cosmos_data.dart';
import '../cosmos/galaxy_map.dart' show GalaxyViewToggle;
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import '../core/store.dart';
import '../core/voice.dart';
import 'winter.dart';

// =====================================================================
//  «پاییز» — the artistic theme of Shavix.
//
//  The idea: in Persian «برگ» and «ورق» are both a leaf of a tree and a leaf
//  of a book. Saadi:  «برگ درختان سبز در نظر هوشیار / هر ورقش دفتری است معرفت کردگار»
//  So every falling leaf is a page of knowledge. The app becomes an old,
//  sun-warmed notebook: parchment paper, ink, a bare branch, and leaves
//  drifting in a slow wind. Touch the screen and you make a breeze.
// =====================================================================

class Autumn {
  static const parchment = Color(0xFFF6E8D2);
  static const paper = Color(0xFFFFF8EC);
  static const paperDeep = Color(0xFFEBD3AE);
  static const ink = Color(0xFF3B2416); // walnut ink
  static const inkSoft = Color(0xFF85644A);
  static const maple = Color(0xFFB8401C);
  static const crimson = Color(0xFF8E2424);
  static const wine = Color(0xFF6B2238);
  static const ember = Color(0xFFD9641E);
  static const amber = Color(0xFFE39B2D);
  static const gold = Color(0xFFF0C25A);
  static const ochre = Color(0xFFB7791F);
  static const bark = Color(0xFF6E4A2E);
  static const moss = Color(0xFF7A8436);

  static const leafColors = [maple, crimson, ember, amber, gold, ochre, bark, wine, maple, ember, amber];
  static const hero = [Color(0xFF8E2424), Color(0xFFB8401C), Color(0xFFE39B2D)];
}

/// Theme marker read by the custom widgets (so they rebuild when the theme changes).
class ShavixLook extends ThemeExtension<ShavixLook> {
  final bool autumn;
  final bool winter;
  final bool space;
  const ShavixLook({this.autumn = false, this.winter = false, this.space = false});
  @override
  ShavixLook copyWith({bool? autumn, bool? winter, bool? space}) => ShavixLook(autumn: autumn ?? this.autumn, winter: winter ?? this.winter, space: space ?? this.space);
  @override
  ShavixLook lerp(ThemeExtension<ShavixLook>? other, double t) => (other is ShavixLook && t > 0.5) ? other : this;
}

bool isSpace(BuildContext c) => Theme.of(c).extension<ShavixLook>()?.space ?? false;
bool isAutumn(BuildContext c) => Theme.of(c).extension<ShavixLook>()?.autumn ?? false;

/// The winter / Christmas theme (default).
bool isWinter(BuildContext c) => Theme.of(c).extension<ShavixLook>()?.winter ?? false;

/// Re-paints any app colour in the autumn palette, keeping the variety between
/// cards (violet -> wine, pink/red -> maple, orange -> ember, yellow -> gold,
/// green -> moss, blue/teal -> walnut & sienna).
Color autumnColor(Color c) {
  final h = HSLColor.fromColor(c);
  if (h.saturation < 0.12 || h.lightness > 0.93 || h.lightness < 0.07) return c;
  final x = h.hue;
  double hue, sat, light;
  if (x >= 245 && x < 300) {
    hue = 350 + (x - 245) / 55 * 8;
    sat = 0.55;
    light = 0.33;
  } else if (x >= 300 || x < 14) {
    hue = 6.0 + (x >= 300 ? (x - 300) / 60 * 6 : 6.0);
    sat = 0.66;
    light = 0.42;
  } else if (x < 48) {
    hue = 22 + (x - 14) / 34 * 10;
    sat = 0.78;
    light = 0.48;
  } else if (x < 70) {
    hue = 40;
    sat = 0.8;
    light = 0.55;
  } else if (x < 178) {
    hue = 58 + (x - 70) / 108 * 10;
    sat = 0.42;
    light = 0.38;
  } else {
    hue = 20 + (x - 178) / 67 * 14;
    sat = 0.48;
    light = 0.34;
  }
  light = (light + (h.lightness - 0.5) * 0.28).clamp(0.22, 0.7);
  return HSLColor.fromAHSL(h.alpha, hue % 360, sat, light).toColor();
}

List<Color> autumnize(List<Color> cs) => [for (final c in cs) autumnColor(c)];

/// Colours for the current theme.
List<Color> themed(BuildContext c, List<Color> cs) => isAutumn(c) ? autumnize(cs) : (isWinter(c) ? winterize(cs) : cs);
Color themedColor(BuildContext c, Color col) => isAutumn(c) ? autumnColor(col) : (isWinter(c) ? winterColor(col) : col);

// ------------------------------------------------------------------ leaf shapes

enum LeafKind { maple, oak, birch, ginkgo }

class LeafShapes {
  static final Map<LeafKind, Path> _body = {};
  static final Map<LeafKind, Path> _veins = {};

  static Path body(LeafKind k) => _body.putIfAbsent(k, () => _build(k));
  static Path veins(LeafKind k) => _veins.putIfAbsent(k, () => _buildVeins(k));

  static Offset _p(double deg, double r) {
    final a = deg * pi / 180;
    return Offset(r * sin(a), -r * cos(a));
  }

  static Path _build(LeafKind k) {
    switch (k) {
      case LeafKind.maple:
        // (angle from the top, clockwise, radius): lobes, teeth and valleys of a maple leaf
        const right = <List<double>>[
          [0, 1.0], [9, 0.72], [16, 0.8], [24, 0.52], [36, 0.6], [44, 0.44],
          [60, 0.98], [70, 0.7], [78, 0.78], [88, 0.5], [100, 0.56], [112, 0.38],
          [128, 0.74], [138, 0.55], [148, 0.42], [162, 0.24], [176, 0.14],
        ];
        final pts = <Offset>[for (final e in right) _p(e[0], e[1])];
        final left = <Offset>[for (final e in right.reversed) _p(-e[0], e[1])];
        final path = Path()..moveTo(pts.first.dx, pts.first.dy);
        for (final o in pts.skip(1)) {
          path.lineTo(o.dx, o.dy);
        }
        path.lineTo(0, 0.16);
        for (final o in left) {
          path.lineTo(o.dx, o.dy);
        }
        path.close();
        return path;
      case LeafKind.oak:
        final path = Path();
        const n = 120;
        for (var i = 0; i <= n; i++) {
          final t = i / n * 2 * pi;
          final lobes = (1 + 0.32 * pow(sin(5.5 * t).abs(), 0.6) - 0.176).toDouble();
          final taper = 0.72 + 0.28 * cos(t); // wider towards the tip, narrow at the stem
          final x = 0.46 * lobes * taper * sin(t);
          final y = -0.95 * cos(t) * (cos(t) > 0 ? 1 : 0.82);
          if (i == 0) {
            path.moveTo(x, y);
          } else {
            path.lineTo(x, y);
          }
        }
        return path..close();
      case LeafKind.birch:
        return Path()
          ..moveTo(0, -1)
          ..quadraticBezierTo(0.62, -0.3, 0.05, 0.7)
          ..lineTo(-0.05, 0.7)
          ..quadraticBezierTo(-0.62, -0.3, 0, -1)
          ..close();
      case LeafKind.ginkgo:
        return Path()
          ..moveTo(0, 0.18)
          ..cubicTo(-0.25, 0.02, -0.78, -0.25, -0.74, -0.62)
          ..quadraticBezierTo(-0.42, -0.92, -0.06, -0.74)
          ..lineTo(0, -0.52)
          ..lineTo(0.06, -0.74)
          ..quadraticBezierTo(0.42, -0.92, 0.74, -0.62)
          ..cubicTo(0.78, -0.25, 0.25, 0.02, 0, 0.18)
          ..close();
    }
  }

  static Path _buildVeins(LeafKind k) {
    final v = Path();
    switch (k) {
      case LeafKind.maple:
        v.moveTo(0, 0.7);
        v.lineTo(0, -0.9);
        for (final a in const [60.0, 128.0]) {
          for (final s in const [1.0, -1.0]) {
            v.moveTo(0, 0.1);
            final o = _p(a * s, a > 100 ? 0.64 : 0.86);
            v.lineTo(o.dx, o.dy);
          }
        }
        break;
      case LeafKind.oak:
      case LeafKind.birch:
        v.moveTo(0, 0.8);
        v.lineTo(0, -0.85);
        for (var i = 0; i < 4; i++) {
          final y = 0.35 - i * 0.3;
          v.moveTo(0, y);
          v.lineTo(0.3, y - 0.22);
          v.moveTo(0, y);
          v.lineTo(-0.3, y - 0.22);
        }
        break;
      case LeafKind.ginkgo:
        v.moveTo(0, 0.72);
        v.lineTo(0, 0.16);
        for (var i = -3; i <= 3; i++) {
          v.moveTo(0, 0.16);
          final o = _p(i * 16.0, 0.82);
          v.lineTo(o.dx, o.dy);
        }
        break;
    }
    return v;
  }

  /// Draws one leaf centred at the origin with the given size (in px).
  static void paint(Canvas canvas, LeafKind k, double size, Color color, {double flip = 1, double alpha = 1, bool shadow = false}) {
    canvas.save();
    canvas.scale(size * (flip >= 0 ? 1.0 : -1.0) * max(0.18, min(1.0, flip.abs())), size);
    final back = flip < 0;
    final col = back ? Color.lerp(color, Colors.black, 0.18)! : color;
    if (shadow) {
      canvas.drawPath(
        body(k).shift(const Offset(0.06, 0.1)),
        Paint()
          ..color = Colors.black.withValues(alpha: 0.16 * alpha)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.08),
      );
    }
    canvas.drawPath(body(k), Paint()..color = col.withValues(alpha: alpha));
    // sunlit half
    canvas.save();
    canvas.clipRect(const Rect.fromLTWH(-1.2, -1.2, 1.2, 2.4));
    canvas.drawPath(body(k), Paint()..color = Colors.white.withValues(alpha: (back ? 0.03 : 0.09) * alpha));
    canvas.restore();
    canvas.drawPath(
      veins(k),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.035
        ..strokeCap = StrokeCap.round
        ..color = Color.lerp(col, const Color(0xFFFFE9C2), 0.45)!.withValues(alpha: 0.55 * alpha),
    );
    canvas.restore();
  }
}

/// A single static leaf (decoration, icons, previews).
class LeafIcon extends StatelessWidget {
  final double size;
  final Color color;
  final LeafKind kind;
  final double angle;
  const LeafIcon({super.key, this.size = 22, this.color = Autumn.maple, this.kind = LeafKind.maple, this.angle = 0});
  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _LeafIconPainter(kind, color, angle)),
      );
}

class _LeafIconPainter extends CustomPainter {
  final LeafKind kind;
  final Color color;
  final double angle;
  _LeafIconPainter(this.kind, this.color, this.angle);
  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(size.width / 2, size.height / 2);
    canvas.rotate(angle);
    LeafShapes.paint(canvas, kind, size.shortestSide * 0.48, color);
  }

  @override
  bool shouldRepaint(covariant _LeafIconPainter old) => old.color != color || old.kind != kind || old.angle != angle;
}

// ------------------------------------------------------------------ falling leaves

class _Leaf {
  double x = 0, y = 0, vy = 0, rot = 0, vrot = 0, flip = 0, vflip = 0, size = 0, depth = 0, phase = 0, sway = 0, push = 0;
  LeafKind kind = LeafKind.maple;
  Color color = Autumn.maple;
}

/// Shared wind so a touch anywhere makes every layer move.
class AutumnWind {
  static double gust = 0;
  static Offset? lastTouch;
  static int touchMs = 0;

  /// While > 0 (e.g. in the video player) the foreground leaves step aside.
  static final ValueNotifier<int> calm = ValueNotifier<int>(0);

  static void breeze(Offset at, double width) {
    lastTouch = at;
    touchMs = DateTime.now().millisecondsSinceEpoch;
    gust += (at.dx < width / 2 ? 1 : -1) * 70;
    gust = gust.clamp(-160.0, 160.0);
  }
}

class FallingLeaves extends StatefulWidget {
  final int count;
  final bool foreground;
  const FallingLeaves({super.key, this.count = 14, this.foreground = false});
  @override
  State<FallingLeaves> createState() => _FallingLeavesState();
}

class _FallingLeavesState extends State<FallingLeaves> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final _rnd = Random(1405);
  final _leaves = <_Leaf>[];
  final _repaint = ValueNotifier<int>(0);
  Duration _last = Duration.zero;
  double _t = 0;
  Size _size = Size.zero;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick)..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _repaint.dispose();
    super.dispose();
  }

  void _spawn(_Leaf l, {bool anywhere = false}) {
    final fg = widget.foreground;
    l.depth = fg ? 1.0 : 0.25 + _rnd.nextDouble() * 0.75;
    l.size = (fg ? 20 + _rnd.nextDouble() * 14 : 7 + 15 * l.depth) * (0.85 + _rnd.nextDouble() * 0.3);
    l.x = _rnd.nextDouble() * max(1.0, _size.width);
    l.y = anywhere ? _rnd.nextDouble() * _size.height : -40 - _rnd.nextDouble() * 120;
    l.vy = (fg ? 46.0 : 18 + 34 * l.depth) * (0.8 + _rnd.nextDouble() * 0.4);
    l.rot = _rnd.nextDouble() * pi * 2;
    l.vrot = (_rnd.nextDouble() - 0.5) * 1.6;
    l.flip = _rnd.nextDouble() * pi * 2;
    l.vflip = 1.2 + _rnd.nextDouble() * 2.2;
    l.phase = _rnd.nextDouble() * pi * 2;
    l.sway = 14 + _rnd.nextDouble() * 26;
    l.push = 0;
    final r = _rnd.nextDouble();
    l.kind = r < 0.5 ? LeafKind.maple : (r < 0.7 ? LeafKind.oak : (r < 0.87 ? LeafKind.birch : LeafKind.ginkgo));
    // one leaf in thirty is still green: holding on to summer
    l.color = _rnd.nextInt(30) == 0 ? Autumn.moss : Autumn.leafColors[_rnd.nextInt(Autumn.leafColors.length)];
    if (l.kind == LeafKind.ginkgo) l.color = _rnd.nextBool() ? Autumn.gold : Autumn.amber;
  }

  void _tick(Duration now) {
    final dt = _last == Duration.zero ? 0.016 : min(0.05, (now - _last).inMicroseconds / 1e6);
    _last = now;
    if (_size.isEmpty) return;
    _t += dt;
    if (_leaves.isEmpty) {
      for (var i = 0; i < widget.count; i++) {
        final l = _Leaf();
        _spawn(l, anywhere: true);
        _leaves.add(l);
      }
    }
    AutumnWind.gust *= exp(-dt * 0.9);
    final wind = 10 + 16 * sin(_t * 0.23) + 8 * sin(_t * 0.71 + 1.3) + AutumnWind.gust;
    final touch = AutumnWind.lastTouch;
    final sinceTouch = DateTime.now().millisecondsSinceEpoch - AutumnWind.touchMs;
    for (final l in _leaves) {
      final d = 0.45 + 0.55 * l.depth;
      if (touch != null && sinceTouch < 120) {
        final dx = l.x - touch.dx, dy = l.y - touch.dy;
        final dist = sqrt(dx * dx + dy * dy);
        if (dist < 220) {
          l.push += (dx >= 0 ? 1 : -1) * (220 - dist) * 0.9;
          l.vrot += (dx >= 0 ? 1 : -1) * 1.5;
          l.vflip += 1.5;
        }
      }
      l.push *= exp(-dt * 1.6);
      l.vrot = l.vrot * exp(-dt * 0.4) + (_rnd.nextDouble() - 0.5) * 0.05;
      l.vflip = max(1.0, l.vflip * exp(-dt * 0.5));
      l.x += (wind * d + l.push + cos(_t * 1.1 + l.phase) * l.sway) * dt;
      l.y += (l.vy + sin(_t * 1.7 + l.phase) * 9) * dt;
      l.rot += l.vrot * dt;
      l.flip += l.vflip * dt;
      if (l.y > _size.height + 50 || l.x < -80 || l.x > _size.width + 80) {
        _spawn(l);
        if (wind > 30) l.x = -30 + _rnd.nextDouble() * _size.width * 0.6;
        if (wind < -10) l.x = _size.width * 0.4 + _rnd.nextDouble() * _size.width * 0.6;
      }
    }
    _repaint.value++;
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (still) {
      if (_ticker.isActive) _ticker.stop();
    } else if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
    return LayoutBuilder(builder: (context, c) {
      _size = Size(c.maxWidth, c.maxHeight);
      return RepaintBoundary(
        child: CustomPaint(size: Size.infinite, painter: _LeavesPainter(_leaves, _repaint, widget.foreground)),
      );
    });
  }
}

class _LeavesPainter extends CustomPainter {
  final List<_Leaf> leaves;
  final bool fg;
  _LeavesPainter(this.leaves, Listenable repaint, this.fg) : super(repaint: repaint);
  @override
  void paint(Canvas canvas, Size size) {
    for (final l in leaves) {
      canvas.save();
      canvas.translate(l.x, l.y);
      canvas.rotate(l.rot);
      final alpha = fg ? 0.92 : (0.35 + 0.55 * l.depth);
      LeafShapes.paint(canvas, l.kind, l.size, l.color, flip: cos(l.flip), alpha: alpha, shadow: fg || l.depth > 0.8);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _LeavesPainter old) => false;
}

// ------------------------------------------------------------------ backdrop

/// Sun-warmed parchment, a bare ink branch and drifting leaves.
class AutumnBackdrop extends StatelessWidget {
  final Widget child;
  const AutumnBackdrop({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) => AutumnWind.breeze(e.position, MediaQuery.sizeOf(context).width),
      child: Stack(fit: StackFit.expand, children: [
        const RepaintBoundary(child: CustomPaint(painter: _PaperPainter(), size: Size.infinite)),
        ValueListenableBuilder<bool>(
          valueListenable: Store.leaves,
          builder: (context, on, _) => on ? const IgnorePointer(child: FallingLeaves(count: 16)) : const SizedBox.shrink(),
        ),
        child,
        ValueListenableBuilder<bool>(
          valueListenable: Store.leaves,
          builder: (context, on, _) => ValueListenableBuilder<int>(
            valueListenable: AutumnWind.calm,
            builder: (context, calm, _) => on && calm == 0 ? const IgnorePointer(child: FallingLeaves(count: 3, foreground: true)) : const SizedBox.shrink(),
          ),
        ),
      ]),
    );
  }
}

class _PaperPainter extends CustomPainter {
  const _PaperPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    canvas.drawRect(
      r,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFF8ECD9), Color(0xFFF2DFC2), Color(0xFFE9CDA4)],
        ).createShader(r),
    );
    // low autumn sun
    canvas.drawRect(
      r,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0.85, -0.95),
          radius: 1.1,
          colors: [const Color(0xFFFFD48A).withValues(alpha: 0.55), const Color(0x00FFD48A)],
        ).createShader(r),
    );
    // paper grain
    final g = Random(7);
    final dot = Paint();
    final n = (size.width * size.height / 900).clamp(200, 2600).toInt();
    for (var i = 0; i < n; i++) {
      dot.color = (g.nextBool() ? const Color(0xFF6E4A2E) : Colors.white).withValues(alpha: 0.025 + g.nextDouble() * 0.04);
      canvas.drawCircle(Offset(g.nextDouble() * size.width, g.nextDouble() * size.height), 0.5 + g.nextDouble() * 1.1, dot);
    }
    // ink branch from the top-left corner
    final s = min(size.width, size.height) / 900;
    canvas.save();
    canvas.translate(-10, -6);
    canvas.scale(max(0.55, s * 1.25));
    final ink = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..color = Autumn.bark.withValues(alpha: 0.22);
    canvas.drawPath(Path()..moveTo(0, 40)..cubicTo(120, 60, 200, 30, 330, 92)..cubicTo(390, 120, 430, 118, 480, 150), ink..strokeWidth = 9);
    canvas.drawPath(Path()..moveTo(150, 52)..quadraticBezierTo(190, 110, 180, 170), ink..strokeWidth = 4.5);
    canvas.drawPath(Path()..moveTo(300, 80)..quadraticBezierTo(330, 30, 380, 18), ink..strokeWidth = 3.5);
    canvas.drawPath(Path()..moveTo(410, 125)..quadraticBezierTo(420, 175, 455, 205), ink..strokeWidth = 2.5);
    // a few last leaves still on the branch
    const hang = [
      [180.0, 176.0, 0.3, 0.0],
      [383.0, 20.0, -0.9, 4.0],
      [455.0, 210.0, 0.5, 2.0],
      [478.0, 152.0, 1.4, 3.0],
    ];
    for (final h in hang) {
      canvas.save();
      canvas.translate(h[0], h[1]);
      canvas.rotate(h[2]);
      LeafShapes.paint(canvas, LeafKind.maple, 16, Autumn.leafColors[h[3].toInt()], alpha: 0.55);
      canvas.restore();
    }
    canvas.restore();
    // vignette
    canvas.drawRect(
      r,
      Paint()
        ..shader = RadialGradient(
          radius: 1.05,
          colors: [const Color(0x00000000), const Color(0xFF5A3A22).withValues(alpha: 0.16)],
          stops: const [0.62, 1],
        ).createShader(r),
    );
  }

  @override
  bool shouldRepaint(covariant _PaperPainter old) => false;
}

/// Faint leaf silhouettes that replace the round "bubbles" on gradient cards.
class LeafDecor extends StatelessWidget {
  const LeafDecor({super.key});
  @override
  Widget build(BuildContext context) => const IgnorePointer(child: CustomPaint(painter: _LeafDecorPainter(), size: Size.infinite));
}

class _LeafDecorPainter extends CustomPainter {
  const _LeafDecorPainter();
  @override
  void paint(Canvas canvas, Size size) {
    void leaf(double x, double y, double s, double a, LeafKind k) {
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(a);
      canvas.scale(s);
      canvas.drawPath(LeafShapes.body(k), Paint()..color = Colors.white.withValues(alpha: 0.1));
      canvas.drawPath(
        LeafShapes.veins(k),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.03
          ..color = Colors.white.withValues(alpha: 0.12),
      );
      canvas.restore();
    }

    leaf(size.width * 0.06, size.height * 0.1, 54, 0.6, LeafKind.maple);
    leaf(size.width * 0.93, size.height * 0.95, 70, -2.4, LeafKind.oak);
    if (size.width > 260) leaf(size.width * 0.5, -6, 26, 2.8, LeafKind.ginkgo);
  }

  @override
  bool shouldRepaint(covariant _LeafDecorPainter old) => false;
}

// ------------------------------------------------------------------ quotes

class _Quote {
  final String text, by, fa;
  final bool en;
  const _Quote(this.text, this.by, {this.fa = '', this.en = false});
}

const _quotes = <_Quote>[
  _Quote('برگ درختان سبز در نظر هوشیار\nهر ورقش دفتری است معرفت کردگار', 'سعدی'),
  _Quote('Autumn is a second spring when every leaf is a flower.', 'Albert Camus', fa: 'پاییز بهار دوم است، وقتی هر برگ گلی است.', en: true),
  _Quote('چشم‌ها را باید شست\nجور دیگر باید دید', 'سهراب سپهری'),
  _Quote('How beautifully leaves grow old. How full of light and color are their last days.', 'John Burroughs', fa: 'برگ‌ها چه زیبا پیر می‌شوند؛ واپسین روزهایشان چه پر از نور و رنگ است.', en: true),
  _Quote('این قافله عمر عجب می‌گذرد\nدریاب دمی که با طرب می‌گذرد', 'خیام'),
  _Quote('Life starts all over again when it gets crisp in the fall.', 'F. Scott Fitzgerald', fa: 'وقتی هوای پاییز خنک می‌شود، زندگی از نو آغاز می‌شود.', en: true),
  _Quote('هرگز نمیرد آن که دلش زنده شد به عشق\nثبت است بر جریده عالم دوام ما', 'حافظ'),
  _Quote('Every leaf speaks bliss to me, fluttering from the autumn tree.', 'Emily Brontë', fa: 'هر برگ که از درخت پاییزی فرو می‌افتد، با من از شادی سخن می‌گوید.', en: true),
  _Quote('هر کسی کو دور ماند از اصل خویش\nباز جوید روزگار وصل خویش', 'مولانا'),
  _Quote('زندگی خالی نیست\nمهربانی هست، سیب هست، ایمان هست', 'سهراب سپهری'),
  _Quote('تنها صداست که می‌ماند', 'فروغ فرخزاد'),
];

/// "Page of the day": a philosophical verse on parchment, with a pressed leaf.
class AutumnQuoteCard extends StatefulWidget {
  const AutumnQuoteCard({super.key});
  @override
  State<AutumnQuoteCard> createState() => _AutumnQuoteCardState();
}

class _AutumnQuoteCardState extends State<AutumnQuoteCard> {
  late int i = Store.today() % _quotes.length;

  @override
  Widget build(BuildContext context) {
    final q = _quotes[i];
    return GestureDetector(
      onTap: () => setState(() => i = (i + 1) % _quotes.length),
      child: Container(
        margin: const EdgeInsets.only(top: 12, bottom: 4),
        decoration: BoxDecoration(
          color: Autumn.paper.withValues(alpha: 0.88),
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: Autumn.ochre.withValues(alpha: 0.35)),
          boxShadow: [BoxShadow(color: Autumn.bark.withValues(alpha: 0.16), blurRadius: 24, offset: const Offset(0, 10))],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(26),
          child: Stack(children: [
            const Positioned(left: -14, bottom: -18, child: LeafIcon(size: 120, color: Color(0x33B8401C), angle: 0.5)),
            Positioned(right: 14, top: 12, child: Text('❝', style: TextStyle(fontSize: 46, height: 1, color: Autumn.maple.withValues(alpha: 0.35)))),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 18, 22, 16),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 600),
                transitionBuilder: (c, a) => FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: const Offset(0, 0.06), end: Offset.zero).animate(a), child: c)),
                child: Column(key: ValueKey(i), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    const LeafIcon(size: 18, angle: -0.4),
                    const SizedBox(width: 6),
                    Text('ورقِ امروز', style: TextStyle(color: Autumn.inkSoft.withValues(alpha: 0.9), fontWeight: FontWeight.w800, fontSize: 12.5, letterSpacing: 0.5)),
                  ]),
                  const SizedBox(height: 10),
                  Text(
                    q.text,
                    textAlign: TextAlign.center,
                    textDirection: q.en ? TextDirection.ltr : TextDirection.rtl,
                    style: TextStyle(
                      color: Autumn.ink,
                      fontSize: q.en ? 17 : 18.5,
                      height: 2.0,
                      fontWeight: FontWeight.w700,
                      fontStyle: q.en ? FontStyle.italic : FontStyle.normal,
                    ),
                  ),
                  if (q.fa.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(q.fa, textAlign: TextAlign.center, style: const TextStyle(color: Autumn.inkSoft, fontSize: 13, height: 1.8)),
                  ],
                  const SizedBox(height: 8),
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Container(width: 26, height: 1.4, color: Autumn.ochre.withValues(alpha: 0.6)),
                    const SizedBox(width: 8),
                    Text(q.by, textDirection: q.en ? TextDirection.ltr : TextDirection.rtl, style: const TextStyle(color: Autumn.maple, fontWeight: FontWeight.w900, fontSize: 13)),
                    const SizedBox(width: 8),
                    Container(width: 26, height: 1.4, color: Autumn.ochre.withValues(alpha: 0.6)),
                    if (q.en) ...[
                      const SizedBox(width: 6),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'شنیدن',
                        onPressed: () => Voice.say(q.text),
                        icon: const Icon(Icons.volume_up_rounded, color: Autumn.maple, size: 20),
                      ),
                    ],
                  ]),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ theme picker

class ThemePicker extends StatelessWidget {
  const ThemePicker({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: Store.theme,
      builder: (context, cur, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('تم برنامه', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
        const SizedBox(height: 4),
        const GalaxyViewToggle(),
        const SizedBox(height: 6),
        _tile(context, 'space', 'کهکشان واقع‌گرا 🪐  (نسخه ۴)', const [Color(0xFF04030D), Color(0xFF3B1BB3), Color(0xFFFF3DCB)], Space.cyan, Icons.rocket_launch_rounded, cur),
        if (cur == 'space') ...[
          const SizedBox(height: 8),
          ValueListenableBuilder<int>(
            valueListenable: Cosmos.changed,
            builder: (context, _, __) => FilledButton.tonalIcon(
              onPressed: () => Navigator.of(context).push(warpRoute(const CosmosExplorer(), tint: Cosmos.bodyNow.accent)),
              icon: const Text('🔭', style: TextStyle(fontSize: 18)),
              label: Text('اطلس کیهان • پس‌زمینه: ${Cosmos.bodyNow.fa}'),
            ),
          ),
        ],
        if (cur == 'space')
          ValueListenableBuilder<bool>(
            valueListenable: Space.animate,
            builder: (_, on, __) => SwitchListTile(contentPadding: EdgeInsets.zero, value: on, onChanged: Space.setAnimate, title: const Text('کهکشان زنده باشد (چرخش سیاره، شهاب، ماهواره، لمس گرانشی)')),
          ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: _tile(context, 'winter', 'زمستان', const [Color(0xFFEAF2FB), Color(0xFFC9DCF0)], Winter.berry, null, cur)),
          const SizedBox(width: 10),
          Expanded(child: _tile(context, 'autumn', 'پاییز', const [Color(0xFFF8ECD9), Color(0xFFE9CDA4)], Autumn.maple, null, cur)),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: _tile(context, 'light', 'روشن', const [Color(0xFFF6F4FF), Color(0xFFE6E0FF)], const Color(0xFF6C4DFF), Icons.wb_sunny_rounded, cur)),
          const SizedBox(width: 10),
          Expanded(child: _tile(context, 'dark', 'تیره', const [Color(0xFF0E0B1F), Color(0xFF2A1F6B)], const Color(0xFF9D7BFF), Icons.dark_mode_rounded, cur)),
        ]),
        if (cur == 'winter') ...[
          const SizedBox(height: 6),
          ValueListenableBuilder<bool>(
            valueListenable: Store.snow,
            builder: (context, on, _) => SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('برف و چراغ‌های جشن ❄️'),
              subtitle: const Text('بارش برف، ریسه‌های چشمک‌زن و گوی‌های تاب‌خورده؛ صفحه را لمس کن تا باد بوزد'),
              value: on,
              onChanged: Store.setSnow,
            ),
          ),
        ],
        if (cur == 'autumn') ...[
          const SizedBox(height: 6),
          ValueListenableBuilder<bool>(
            valueListenable: Store.leaves,
            builder: (context, on, _) => SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('برگ‌ریزان 🍂'),
              subtitle: const Text('برگ‌های در حال افتادن؛ صفحه را لمس کن تا نسیم بوزد'),
              value: on,
              onChanged: Store.setLeaves,
            ),
          ),
        ],
      ]),
    );
  }

  Widget _tile(BuildContext context, String id, String label, List<Color> bg, Color accent, IconData? icon, String cur) {
    final sel = id == cur;
    return GestureDetector(
      onTap: () => Store.setTheme(id),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 260),
          height: 96,
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: bg, begin: Alignment.topRight, end: Alignment.bottomLeft),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: sel ? accent : Colors.black12, width: sel ? 2.5 : 1),
            boxShadow: sel ? [BoxShadow(color: accent.withValues(alpha: 0.35), blurRadius: 16, offset: const Offset(0, 6))] : null,
          ),
          child: Stack(children: [
            if (id == 'winter') ...[
              const Positioned(left: 10, top: 8, child: SnowflakeIcon(size: 24, color: Winter.sky, angle: 0.3)),
              const Positioned(right: 14, top: 4, child: BaubleIcon(size: 16, color: Winter.berry)),
              const Positioned(right: 34, top: 2, child: BaubleIcon(size: 12, color: Winter.gold)),
              const Positioned(left: 26, bottom: 26, child: SnowflakeIcon(size: 14, color: Winter.glacier, kind: 1)),
              const Positioned(left: 0, right: 0, top: 0, child: SnowCap(height: 10)),
            ],
            if (id == 'autumn') ...[
              const Positioned(left: 8, top: 6, child: LeafIcon(size: 26, color: Autumn.maple, angle: 0.4)),
              const Positioned(right: 12, top: 18, child: LeafIcon(size: 18, color: Autumn.amber, kind: LeafKind.ginkgo, angle: -0.6)),
              const Positioned(left: 30, bottom: 30, child: LeafIcon(size: 15, color: Autumn.crimson, kind: LeafKind.oak, angle: 1.2)),
            ],
            Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (icon != null) Icon(icon, color: accent, size: 28) else if (id == 'winter') const Text('🎄', style: TextStyle(fontSize: 26)) else const LeafIcon(size: 30),
                const SizedBox(height: 6),
                Text(label,
                    style: TextStyle(
                        fontWeight: FontWeight.w900,
                        color: (id == 'dark' || id == 'space') ? Colors.white : (id == 'autumn' ? Autumn.ink : (id == 'winter' ? Winter.ink : const Color(0xFF1B1640))))),
              ]),
            ),
            if (sel) Positioned(left: 8, bottom: 8, child: Icon(Icons.check_circle_rounded, size: 18, color: accent)),
          ]),
        ),
      ),
    );
  }
}
