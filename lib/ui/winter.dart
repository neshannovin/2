import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import '../core/store.dart';
import '../core/voice.dart';
import 'autumn.dart' show AutumnWind;

// =====================================================================
//  «زمستان» — the winter / Christmas theme of Shavix (default theme).
//
//  The idea: «شب یلدا» and Christmas are both celebrations of light in the
//  longest, darkest nights. The app becomes a frosted window on a snowy
//  evening: a pale winter sky with a quiet aurora, snowy hills with pines and
//  a little cottage whose window is still lit, a garland of fairy lights and
//  glass baubles that swing in the wind, and real six-armed snow crystals that
//  drift in layers. Touch the screen and a gust of wind blows the snow.
// =====================================================================

class Winter {
  static const snow = Color(0xFFF8FBFF);
  static const frost = Color(0xFFEAF2FB);
  static const ice = Color(0xFFD5E5F5);
  static const glacier = Color(0xFFA7C4E2);
  static const sky = Color(0xFF4F86C0);
  static const night = Color(0xFF1B2A4A);
  static const ink = Color(0xFF1C2A44);
  static const inkSoft = Color(0xFF5E6E8A);
  static const berry = Color(0xFFB8283B);
  static const ruby = Color(0xFF861A2A);
  static const pine = Color(0xFF1F6B55);
  static const fir = Color(0xFF134A3B);
  static const gold = Color(0xFFDDAA3C);
  static const candle = Color(0xFFF4C969);
  static const copper = Color(0xFFC27A37);
  static const plum = Color(0xFF59407E);

  static const bulbs = [berry, gold, pine, sky, candle, plum, berry, gold];
  static const hero = [Color(0xFF134A3B), Color(0xFF1F6B55), Color(0xFFB8283B)];
  static const night3 = [Color(0xFF14213D), Color(0xFF1B2A4A), Color(0xFF2E4A7A)];
}

/// Re-paints any app colour in the winter / Christmas palette while keeping the
/// variety between cards: violet -> midnight blue, purple -> plum, pink/red ->
/// cranberry, orange -> copper, yellow -> gold, green -> pine, blue/teal -> ice blue.
Color winterColor(Color c) {
  final h = HSLColor.fromColor(c);
  if (h.saturation < 0.12 || h.lightness > 0.93 || h.lightness < 0.07) return c;
  final x = h.hue;
  double hue, sat, light;
  if (x >= 245 && x < 272) {
    hue = 220;
    sat = 0.48;
    light = 0.32;
  } else if (x >= 272 && x < 305) {
    hue = 268;
    sat = 0.34;
    light = 0.38;
  } else if (x >= 305 || x < 14) {
    hue = 352;
    sat = 0.64;
    light = 0.42;
  } else if (x < 48) {
    hue = 28;
    sat = 0.58;
    light = 0.48;
  } else if (x < 70) {
    hue = 41;
    sat = 0.7;
    light = 0.54;
  } else if (x < 178) {
    hue = 158;
    sat = 0.52;
    light = 0.3;
  } else {
    hue = 207 + (x - 178) / 67 * 8;
    sat = 0.5;
    light = 0.42;
  }
  light = (light + (h.lightness - 0.5) * 0.28).clamp(0.2, 0.7);
  return HSLColor.fromAHSL(h.alpha, hue % 360, sat, light).toColor();
}

List<Color> winterize(List<Color> cs) => [for (final c in cs) winterColor(c)];

// ------------------------------------------------------------------ snow crystal

class SnowShapes {
  /// Draws a six-armed snow crystal of radius [r] at the origin.
  static void crystal(Canvas canvas, double r, Color color, {double alpha = 1, int kind = 0, bool outline = true}) {
    final arm = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = max(0.8, r * 0.13)
      ..color = color.withValues(alpha: alpha);
    final shade = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = max(1.4, r * 0.24)
      ..color = const Color(0xFF6F93BD).withValues(alpha: 0.22 * alpha);
    for (final p in outline ? [shade, arm] : [arm]) {
      for (var i = 0; i < 6; i++) {
        canvas.save();
        canvas.rotate(i * pi / 3);
        canvas.drawLine(Offset.zero, Offset(0, -r), p);
        if (kind == 0) {
          for (final f in const [0.45, 0.72]) {
            final b = r * (f == 0.45 ? 0.32 : 0.22);
            canvas.drawLine(Offset(0, -r * f), Offset(b * 0.87, -r * f - b * 0.5), p);
            canvas.drawLine(Offset(0, -r * f), Offset(-b * 0.87, -r * f - b * 0.5), p);
          }
        } else if (kind == 1) {
          final b = r * 0.3;
          canvas.drawLine(Offset(0, -r * 0.62), Offset(b * 0.87, -r * 0.62 + b * 0.5), p);
          canvas.drawLine(Offset(0, -r * 0.62), Offset(-b * 0.87, -r * 0.62 + b * 0.5), p);
          canvas.drawCircle(Offset(0, -r), r * 0.08, p);
        } else {
          final b = r * 0.26;
          canvas.drawLine(Offset(-b, -r * 0.55), Offset(b, -r * 0.55), p);
          canvas.drawLine(Offset(-b * 0.6, -r * 0.8), Offset(b * 0.6, -r * 0.8), p);
        }
        canvas.restore();
      }
    }
    canvas.drawCircle(Offset.zero, max(0.8, r * 0.12), Paint()..color = color.withValues(alpha: alpha));
  }

  /// A glass Christmas bauble of radius [r] whose cap is at the origin.
  static void bauble(Canvas canvas, double r, Color color, {double shine = 1}) {
    final c = Offset(0, r * 1.15);
    canvas.drawCircle(
        c.translate(r * 0.12, r * 0.18), r, Paint()..color = Colors.black.withValues(alpha: 0.12)..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.25));
    final rect = Rect.fromCircle(center: c, radius: r);
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.35, -0.4),
          radius: 0.95,
          colors: [Color.lerp(color, Colors.white, 0.45)!, color, Color.lerp(color, Colors.black, 0.35)!],
          stops: const [0, 0.55, 1],
        ).createShader(rect),
    );
    // gold band with a tiny etched snowflake
    final band = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.12
      ..color = Winter.candle.withValues(alpha: 0.85);
    canvas.drawArc(Rect.fromCenter(center: c, width: r * 2, height: r * 0.7), 0, pi, false, band);
    canvas.save();
    canvas.translate(c.dx, c.dy - r * 0.05);
    crystal(canvas, r * 0.32, Colors.white, alpha: 0.75, kind: 1, outline: false);
    canvas.restore();
    // highlight
    canvas.drawOval(Rect.fromCenter(center: c.translate(-r * 0.38, -r * 0.42), width: r * 0.42, height: r * 0.26),
        Paint()..color = Colors.white.withValues(alpha: 0.55 * shine));
    // cap
    final cap = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(0, r * 0.12), width: r * 0.62, height: r * 0.34), Radius.circular(r * 0.08));
    canvas.drawRRect(
        cap,
        Paint()
          ..shader = const LinearGradient(colors: [Color(0xFFFFE6A3), Color(0xFFC9932E), Color(0xFFFFE6A3)]).createShader(cap.outerRect));
    canvas.drawCircle(Offset.zero, r * 0.12, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.06
      ..color = const Color(0xFFC9932E));
  }
}

/// Static snowflake icon (section titles, buttons, theme picker).
class SnowflakeIcon extends StatelessWidget {
  final double size;
  final Color color;
  final int kind;
  final double angle;
  const SnowflakeIcon({super.key, this.size = 22, this.color = Winter.sky, this.kind = 0, this.angle = 0});
  @override
  Widget build(BuildContext context) => SizedBox(width: size, height: size, child: CustomPaint(painter: _FlakeIconPainter(color, kind, angle)));
}

class _FlakeIconPainter extends CustomPainter {
  final Color color;
  final int kind;
  final double angle;
  _FlakeIconPainter(this.color, this.kind, this.angle);
  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(size.width / 2, size.height / 2);
    canvas.rotate(angle);
    SnowShapes.crystal(canvas, size.shortestSide * 0.46, color, kind: kind, outline: false);
  }

  @override
  bool shouldRepaint(covariant _FlakeIconPainter old) => old.color != color || old.kind != kind || old.angle != angle;
}

/// A small glass bauble (section titles in winter).
class BaubleIcon extends StatelessWidget {
  final double size;
  final Color color;
  const BaubleIcon({super.key, this.size = 22, this.color = Winter.berry});
  @override
  Widget build(BuildContext context) => SizedBox(width: size, height: size * 1.25, child: CustomPaint(painter: _BaublePainter(color)));
}

class _BaublePainter extends CustomPainter {
  final Color color;
  _BaublePainter(this.color);
  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(size.width / 2, size.height * 0.06);
    SnowShapes.bauble(canvas, size.width * 0.44, color);
  }

  @override
  bool shouldRepaint(covariant _BaublePainter old) => old.color != color;
}

// ------------------------------------------------------------------ animated winter

class _Flake {
  double x = 0, y = 0, vy = 0, r = 0, depth = 0, rot = 0, vrot = 0, phase = 0, sway = 0, push = 0;
  int kind = 0;
  bool crystal = false;
}

class _Bauble {
  final double x, len, r, phase;
  final Color color;
  double angle = 0, vel = 0;
  _Bauble(this.x, this.len, this.r, this.phase, this.color);
}

/// Falling snow (+ optionally the fairy-light garland and swinging baubles).
class WinterSnow extends StatefulWidget {
  final int count;
  final bool foreground;
  final bool decorations;
  const WinterSnow({super.key, this.count = 46, this.foreground = false, this.decorations = false});
  @override
  State<WinterSnow> createState() => _WinterSnowState();
}

class _WinterSnowState extends State<WinterSnow> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final _rnd = Random(1225);
  final _flakes = <_Flake>[];
  final _baubles = <_Bauble>[];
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

  void _spawn(_Flake f, {bool anywhere = false}) {
    final fg = widget.foreground;
    f.depth = fg ? 1.0 : 0.15 + _rnd.nextDouble() * 0.85;
    f.crystal = fg || f.depth > 0.62;
    f.r = fg ? 9 + _rnd.nextDouble() * 7 : (f.crystal ? 3.5 + 6.5 * f.depth : 1.2 + 2.6 * f.depth);
    f.x = _rnd.nextDouble() * max(1.0, _size.width);
    f.y = anywhere ? _rnd.nextDouble() * _size.height : -20 - _rnd.nextDouble() * 80;
    f.vy = (fg ? 52.0 : 14 + 46 * f.depth) * (0.8 + _rnd.nextDouble() * 0.4);
    f.rot = _rnd.nextDouble() * pi;
    f.vrot = (_rnd.nextDouble() - 0.5) * (f.crystal ? 0.9 : 0);
    f.phase = _rnd.nextDouble() * pi * 2;
    f.sway = 6 + _rnd.nextDouble() * 18;
    f.push = 0;
    f.kind = _rnd.nextInt(3);
  }

  void _layoutBaubles() {
    _baubles.clear();
    if (!widget.decorations) return;
    // hang from the garland near the top-left corner
    final w = _size.width;
    final spots = <List<double>>[
      [0.05, 54, 11],
      [0.13, 86, 14],
      [0.22, 46, 9],
      if (w > 700) [0.31, 70, 12],
    ];
    const cols = [Winter.berry, Winter.gold, Winter.pine, Winter.plum];
    for (var i = 0; i < spots.length; i++) {
      _baubles.add(_Bauble(spots[i][0] * min(w, 900), spots[i][1], spots[i][2], i * 1.7, cols[i % cols.length]));
    }
  }

  void _tick(Duration now) {
    final dt = _last == Duration.zero ? 0.016 : min(0.05, (now - _last).inMicroseconds / 1e6);
    _last = now;
    if (_size.isEmpty) return;
    _t += dt;
    if (_flakes.isEmpty) {
      for (var i = 0; i < widget.count; i++) {
        final f = _Flake();
        _spawn(f, anywhere: true);
        _flakes.add(f);
      }
    }
    AutumnWind.gust *= exp(-dt * 0.9);
    final wind = 6 + 10 * sin(_t * 0.21) + 5 * sin(_t * 0.67 + 1.1) + AutumnWind.gust;
    final touch = AutumnWind.lastTouch;
    final sinceTouch = DateTime.now().millisecondsSinceEpoch - AutumnWind.touchMs;
    for (final f in _flakes) {
      final d = 0.35 + 0.65 * f.depth;
      if (touch != null && sinceTouch < 120) {
        final dx = f.x - touch.dx, dy = f.y - touch.dy;
        final dist = sqrt(dx * dx + dy * dy);
        if (dist < 200) {
          f.push += (dx >= 0 ? 1 : -1) * (200 - dist) * 0.8;
          f.vrot += (dx >= 0 ? 1 : -1) * 0.8;
        }
      }
      f.push *= exp(-dt * 1.5);
      f.vrot *= exp(-dt * 0.3);
      f.x += (wind * d + f.push + cos(_t * 0.9 + f.phase) * f.sway) * dt;
      f.y += (f.vy + sin(_t * 1.3 + f.phase) * 5) * dt;
      f.rot += f.vrot * dt;
      if (f.y > _size.height + 30 || f.x < -60 || f.x > _size.width + 60) {
        _spawn(f);
        if (wind > 25) f.x = -20 + _rnd.nextDouble() * _size.width * 0.6;
        if (wind < -10) f.x = _size.width * 0.4 + _rnd.nextDouble() * _size.width * 0.6;
      }
    }
    for (final b in _baubles) {
      // damped pendulum pushed by the wind
      final force = -9.0 * sin(b.angle) + (wind - 6) * 0.004 + 0.06 * sin(_t * 0.8 + b.phase);
      b.vel = (b.vel + force * dt) * exp(-dt * 0.6);
      b.angle = (b.angle + b.vel * dt).clamp(-0.7, 0.7);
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
      final s = Size(c.maxWidth, c.maxHeight);
      if (s.width != _size.width) {
        _size = s;
        _layoutBaubles();
      }
      _size = s;
      return RepaintBoundary(
        child: CustomPaint(size: Size.infinite, painter: _SnowPainter(this, _repaint)),
      );
    });
  }
}

class _SnowPainter extends CustomPainter {
  final _WinterSnowState s;
  _SnowPainter(this.s, Listenable repaint) : super(repaint: repaint);

  @override
  void paint(Canvas canvas, Size size) {
    final t = s._t;
    if (s.widget.decorations) _garland(canvas, size, t);
    final dot = Paint();
    final glow = Paint()..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.6);
    for (final f in s._flakes) {
      final a = s.widget.foreground ? 0.95 : 0.45 + 0.55 * f.depth;
      if (f.crystal) {
        canvas.save();
        canvas.translate(f.x, f.y);
        canvas.rotate(f.rot);
        SnowShapes.crystal(canvas, f.r, Colors.white, alpha: a, kind: f.kind);
        canvas.restore();
      } else {
        glow.color = const Color(0xFF7FA3CC).withValues(alpha: 0.28 * a);
        canvas.drawCircle(Offset(f.x + 0.6, f.y + 0.8), f.r * 1.1, glow);
        dot.color = Colors.white.withValues(alpha: a);
        canvas.drawCircle(Offset(f.x, f.y), f.r, dot);
      }
    }
  }

  /// Fairy-light garland across the top with twinkling bulbs + swinging baubles.
  void _garland(Canvas canvas, Size size, double t) {
    final w = size.width;
    final wire = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = const Color(0xFF2F3E55).withValues(alpha: 0.55);
    // two drooping swags
    final swag = w / 2;
    Offset at(double u) {
      final k = min(1, max(0, (u * 2).floor()));
      final lu = u * 2 - k;
      final x = k * swag + lu * swag;
      final y = 6 + 26 * sin(lu * pi) + 2 * sin(t * 0.7 + k);
      return Offset(x, y);
    }

    final path = Path()..moveTo(0, 6);
    for (var i = 1; i <= 80; i++) {
      final o = at(i / 80);
      path.lineTo(o.dx, o.dy);
    }
    canvas.drawPath(path, wire);
    final n = max(10, (w / 42).round());
    for (var i = 1; i < n; i++) {
      final u = i / n;
      final o = at(u);
      final col = Winter.bulbs[i % Winter.bulbs.length];
      final tw = 0.5 + 0.5 * sin(t * (1.3 + (i % 5) * 0.37) + i * 1.9);
      canvas.save();
      canvas.translate(o.dx, o.dy);
      canvas.rotate(0.25 * sin(i * 2.3));
      canvas.drawCircle(const Offset(0, 9), 11, Paint()
        ..color = col.withValues(alpha: 0.16 + 0.26 * tw)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7));
      canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-2.6, 0, 5.2, 4.2), const Radius.circular(1)), Paint()..color = const Color(0xFF3B4A60));
      canvas.drawOval(Rect.fromCenter(center: const Offset(0, 9.5), width: 7.4, height: 11), Paint()..color = Color.lerp(col, Colors.white, 0.18 + 0.35 * tw)!);
      canvas.drawOval(Rect.fromCenter(center: const Offset(-1.3, 7.6), width: 2.2, height: 3.6), Paint()..color = Colors.white.withValues(alpha: 0.55 * tw + 0.15));
      canvas.restore();
    }
    // baubles hanging on ribbons
    for (final b in s._baubles) {
      final top = Offset(b.x, at((b.x / max(1.0, w)).clamp(0.0, 1.0)).dy + 2);
      canvas.save();
      canvas.translate(top.dx, top.dy);
      canvas.rotate(b.angle);
      canvas.drawLine(Offset.zero, Offset(0, b.len), Paint()
        ..strokeWidth = 1.6
        ..color = Winter.berry.withValues(alpha: 0.7));
      // little bow on the ribbon
      final bow = Paint()..color = Winter.berry.withValues(alpha: 0.85);
      canvas.drawOval(Rect.fromCenter(center: const Offset(-4, 4), width: 8, height: 5), bow);
      canvas.drawOval(Rect.fromCenter(center: const Offset(4, 4), width: 8, height: 5), bow);
      canvas.translate(0, b.len);
      SnowShapes.bauble(canvas, b.r, b.color, shine: 0.8 + 0.2 * sin(t * 1.4 + b.phase));
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _SnowPainter old) => false;
}

// ------------------------------------------------------------------ backdrop

/// Frosted window on a snowy evening: sky, aurora, hills, pines, a lit cottage,
/// fairy lights, baubles and drifting snow.
class WinterBackdrop extends StatelessWidget {
  final Widget child;
  const WinterBackdrop({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) => AutumnWind.breeze(e.position, MediaQuery.sizeOf(context).width),
      child: Stack(fit: StackFit.expand, children: [
        const RepaintBoundary(child: CustomPaint(painter: _WinterScenePainter(), size: Size.infinite)),
        ValueListenableBuilder<bool>(
          valueListenable: Store.snow,
          builder: (context, on, _) => on ? const IgnorePointer(child: WinterSnow(count: 48, decorations: true)) : const IgnorePointer(child: _StaticGarland()),
        ),
        child,
        ValueListenableBuilder<bool>(
          valueListenable: Store.snow,
          builder: (context, on, _) => ValueListenableBuilder<int>(
            valueListenable: AutumnWind.calm,
            builder: (context, calm, _) => on && calm == 0 ? const IgnorePointer(child: WinterSnow(count: 4, foreground: true)) : const SizedBox.shrink(),
          ),
        ),
      ]),
    );
  }
}

/// When the animation is off, a still garland keeps the festive look.
class _StaticGarland extends StatelessWidget {
  const _StaticGarland();
  @override
  Widget build(BuildContext context) => const RepaintBoundary(child: CustomPaint(painter: _StillLightsPainter(), size: Size.infinite));
}

class _StillLightsPainter extends CustomPainter {
  const _StillLightsPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final path = Path()..moveTo(0, 6);
    for (var i = 1; i <= 80; i++) {
      final u = i / 80;
      final k = min(1, max(0, (u * 2).floor()));
      final lu = u * 2 - k;
      path.lineTo(k * w / 2 + lu * w / 2, 6 + 26 * sin(lu * pi));
    }
    canvas.drawPath(path, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = const Color(0xFF2F3E55).withValues(alpha: 0.5));
    final n = max(10, (w / 42).round());
    for (var i = 1; i < n; i++) {
      final u = i / n;
      final k = min(1, max(0, (u * 2).floor()));
      final lu = u * 2 - k;
      final o = Offset(k * w / 2 + lu * w / 2, 6 + 26 * sin(lu * pi));
      final col = Winter.bulbs[i % Winter.bulbs.length];
      canvas.drawCircle(o.translate(0, 9), 9, Paint()
        ..color = col.withValues(alpha: 0.28)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
      canvas.drawOval(Rect.fromCenter(center: o.translate(0, 9.5), width: 7.4, height: 11), Paint()..color = Color.lerp(col, Colors.white, 0.3)!);
    }
  }

  @override
  bool shouldRepaint(covariant _StillLightsPainter old) => false;
}

class _WinterScenePainter extends CustomPainter {
  const _WinterScenePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    final w = size.width, h = size.height;
    // pale winter sky
    canvas.drawRect(
      r,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFD7E5F5), Color(0xFFE9F0F9), Color(0xFFF5F8FC), Color(0xFFFAFCFE)],
          stops: [0, 0.35, 0.7, 1],
        ).createShader(r),
    );
    // soft winter sun behind the clouds
    canvas.drawRect(
      r,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0.78, -0.86),
          radius: 0.9,
          colors: [const Color(0xFFFFF4D6).withValues(alpha: 0.85), const Color(0x00FFF4D6)],
        ).createShader(r),
    );
    // aurora ribbons
    void ribbon(double y0, double amp, List<Color> cols, double blur, double thick) {
      final p = Path()..moveTo(-20, y0);
      for (var i = 0; i <= 24; i++) {
        final x = -20 + (w + 40) * i / 24;
        p.lineTo(x, y0 + amp * sin(i / 24 * pi * 2.2 + y0 * 0.01) + amp * 0.4 * sin(i / 24 * pi * 5.1));
      }
      canvas.drawPath(
        p,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = thick
          ..strokeCap = StrokeCap.round
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur)
          ..shader = LinearGradient(colors: cols).createShader(Rect.fromLTWH(0, y0 - amp, w, amp * 2 + 1)),
      );
    }

    ribbon(h * 0.12, 22, [const Color(0x0046C9A8), const Color(0x3346C9A8), const Color(0x2A7B8CFF), const Color(0x00B07BFF)], 18, 36);
    ribbon(h * 0.18, 16, [const Color(0x00B07BFF), const Color(0x22B07BFF), const Color(0x2246C9A8), const Color(0x0046C9A8)], 14, 22);
    // tiny far stars / glitter in the sky
    final g = Random(25);
    final star = Paint();
    for (var i = 0; i < (w * h / 9000).clamp(40, 260).toInt(); i++) {
      star.color = (g.nextBool() ? Colors.white : const Color(0xFF9DB7D8)).withValues(alpha: 0.25 + g.nextDouble() * 0.35);
      canvas.drawCircle(Offset(g.nextDouble() * w, g.nextDouble() * h * 0.55), 0.4 + g.nextDouble() * 0.9, star);
    }
    // distant mountains with snowy caps
    final base = h * 0.74;
    final mount = Path()..moveTo(0, base);
    final peaks = <Offset>[];
    for (var i = 0; i <= 8; i++) {
      final x = w * i / 8;
      final y = base - h * (0.1 + 0.07 * ((i * 37) % 5) / 4) - (i.isOdd ? h * 0.04 : 0);
      mount.lineTo(x - w / 16, base - h * 0.06);
      mount.lineTo(x, y);
      peaks.add(Offset(x, y));
    }
    mount.lineTo(w, base);
    mount.close();
    canvas.drawPath(mount, Paint()..color = const Color(0xFFC6D6EA).withValues(alpha: 0.75));
    final cap = Paint()..color = Colors.white.withValues(alpha: 0.85);
    for (final p in peaks) {
      canvas.drawPath(
          Path()
            ..moveTo(p.dx, p.dy)
            ..lineTo(p.dx - 22, p.dy + 26)
            ..lineTo(p.dx - 10, p.dy + 20)
            ..lineTo(p.dx - 2, p.dy + 28)
            ..lineTo(p.dx + 8, p.dy + 19)
            ..lineTo(p.dx + 22, p.dy + 26)
            ..close(),
          cap);
    }
    // two layers of snowy hills
    void hill(double y, double amp, Color c, double ph) {
      final p = Path()..moveTo(0, h);
      for (var i = 0; i <= 30; i++) {
        final x = w * i / 30;
        p.lineTo(x, y + amp * sin(i / 30 * pi * 2 + ph));
      }
      p.lineTo(w, h);
      p.close();
      canvas.drawPath(p, Paint()..color = c);
    }

    hill(h * 0.8, 16, const Color(0xFFDCE7F3), 0.4);
    // far pines
    _pines(canvas, size, h * 0.8, 0.55, const Color(0xFF9CB3CC), 7, 16, 0.4);
    hill(h * 0.86, 12, const Color(0xFFEAF1F9), 2.1);
    // cottage on the near hill with a glowing window
    _cottage(canvas, Offset(w * 0.8, h * 0.86 + 12 * sin(0.8 * pi * 2 + 2.1)), min(1.0, max(0.55, w / 900)));
    // near pines
    _pines(canvas, size, h * 0.87, 0.95, const Color(0xFF7895B5), 3, 50, 2.1);
    // snow ground with soft drift shadows
    hill(h * 0.93, 8, const Color(0xFFF8FBFE), 1.3);
    final drift = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = const Color(0xFFB9CDE3).withValues(alpha: 0.6);
    for (var i = 0; i < 5; i++) {
      final x = w * (0.1 + i * 0.2);
      canvas.drawPath(Path()..moveTo(x - 40, h * 0.955 + i % 2 * 8)..quadraticBezierTo(x, h * 0.94 + i % 2 * 8, x + 46, h * 0.958 + i % 2 * 8), drift);
    }
    // sparkles on the snow
    for (var i = 0; i < (w / 6).clamp(40, 220).toInt(); i++) {
      star.color = (g.nextBool() ? Colors.white : const Color(0xFFA9C4E3)).withValues(alpha: 0.5 + g.nextDouble() * 0.4);
      canvas.drawCircle(Offset(g.nextDouble() * w, h * 0.88 + g.nextDouble() * h * 0.12), 0.5 + g.nextDouble() * 0.9, star);
    }
    // holly sprig in the bottom-left corner
    _holly(canvas, Offset(18, h - 22), min(1.0, max(0.7, w / 800)));
    // frosted window corners with fern-like ice crystals
    for (final c in [Offset.zero, Offset(w, 0), Offset(0, h), Offset(w, h)]) {
      canvas.drawCircle(
          c,
          min(w, h) * 0.32,
          Paint()
            ..shader = RadialGradient(colors: [Colors.white.withValues(alpha: 0.6), Colors.white.withValues(alpha: 0)])
                .createShader(Rect.fromCircle(center: c, radius: min(w, h) * 0.32)));
    }
    final fern = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..color = Colors.white.withValues(alpha: 0.75);
    void frost(Offset o, double ang, double len, int depth) {
      if (depth == 0 || len < 4) return;
      final e = o + Offset(cos(ang), sin(ang)) * len;
      canvas.drawLine(o, e, fern..strokeWidth = depth * 0.45);
      frost(e, ang + 0.55 + g.nextDouble() * 0.2, len * 0.55, depth - 1);
      frost(e, ang - 0.55 - g.nextDouble() * 0.2, len * 0.55, depth - 1);
      frost(e, ang + (g.nextDouble() - 0.5) * 0.3, len * 0.7, depth - 1);
    }

    for (var i = 0; i < 4; i++) {
      frost(Offset(w, h - i * 30.0), pi + 0.6 + i * 0.25, 30, 4);
      frost(Offset(0, h - i * 26.0), -0.6 - i * 0.22, 26, 4);
    }
    // soft blue vignette
    canvas.drawRect(
      r,
      Paint()
        ..shader = RadialGradient(
          radius: 1.08,
          colors: [const Color(0x00000000), const Color(0xFF29456E).withValues(alpha: 0.1)],
          stops: const [0.66, 1],
        ).createShader(r),
    );
  }

  void _pines(Canvas canvas, Size size, double y, double scale, Color c, int n, int seed, double ph) {
    final g = Random(seed);
    final w = size.width;
    final tree = Paint()..color = c;
    final snow = Paint()..color = Colors.white.withValues(alpha: 0.9);
    for (var i = 0; i < n * max(1, (w / 420).round()); i++) {
      final x = g.nextDouble() * w;
      final s = (22 + g.nextDouble() * 26) * scale;
      final by = y + 10 * sin(x / w * pi * 2 + ph) + 4;
      canvas.drawRect(Rect.fromLTWH(x - s * 0.06, by - s * 0.12, s * 0.12, s * 0.16), Paint()..color = Color.lerp(c, Colors.brown, 0.3)!);
      for (var k = 0; k < 3; k++) {
        final ty = by - s * 0.1 - k * s * 0.32;
        final tw = s * (0.55 - k * 0.13);
        final tier = Path()
          ..moveTo(x, ty - s * 0.5)
          ..lineTo(x + tw, ty)
          ..lineTo(x - tw, ty)
          ..close();
        canvas.drawPath(tier, tree);
        canvas.drawPath(
            Path()
              ..moveTo(x, ty - s * 0.5)
              ..lineTo(x + tw * 0.55, ty - s * 0.22)
              ..quadraticBezierTo(x, ty - s * 0.3, x - tw * 0.55, ty - s * 0.22)
              ..close(),
            snow);
      }
    }
  }

  void _cottage(Canvas canvas, Offset ground, double s) {
    canvas.save();
    canvas.translate(ground.dx, ground.dy);
    canvas.scale(s);
    // warm glow on the snow
    canvas.drawOval(Rect.fromCenter(center: const Offset(0, 4), width: 150, height: 28), Paint()
      ..color = const Color(0xFFFFD78A).withValues(alpha: 0.35)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14));
    // walls
    canvas.drawRect(const Rect.fromLTWH(-34, -38, 68, 38), Paint()..color = const Color(0xFF8A6A57));
    for (var i = 0; i < 4; i++) {
      canvas.drawLine(Offset(-34, -30.0 + i * 8), Offset(34, -30.0 + i * 8), Paint()
        ..strokeWidth = 0.8
        ..color = const Color(0xFF6E5243));
    }
    // chimney + smoke
    canvas.drawRect(const Rect.fromLTWH(14, -72, 10, 22), Paint()..color = const Color(0xFF7A5A49));
    final smoke = Paint()
      ..color = Colors.white.withValues(alpha: 0.5)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);
    canvas.drawCircle(const Offset(22, -82), 7, smoke);
    canvas.drawCircle(const Offset(30, -96), 9, smoke);
    canvas.drawCircle(const Offset(42, -112), 11, smoke);
    // snowy roof
    final roof = Path()
      ..moveTo(-44, -36)
      ..lineTo(0, -70)
      ..lineTo(44, -36)
      ..close();
    canvas.drawPath(roof, Paint()..color = const Color(0xFF5B4336));
    canvas.drawPath(
        Path()
          ..moveTo(-48, -34)
          ..lineTo(0, -74)
          ..lineTo(48, -34)
          ..quadraticBezierTo(40, -28, 32, -34)
          ..quadraticBezierTo(22, -26, 12, -33)
          ..quadraticBezierTo(0, -27, -12, -33)
          ..quadraticBezierTo(-24, -26, -34, -34)
          ..quadraticBezierTo(-42, -28, -48, -34)
          ..close(),
        Paint()..color = Colors.white);
    // glowing windows
    for (final x in const [-22.0, 8.0]) {
      final win = Rect.fromLTWH(x, -28, 14, 13);
      canvas.drawRect(win.inflate(6), Paint()
        ..color = const Color(0xFFFFC765).withValues(alpha: 0.55)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
      canvas.drawRect(win, Paint()..color = const Color(0xFFFFD98A));
      final bar = Paint()
        ..strokeWidth = 1.2
        ..color = const Color(0xFF6E5243);
      canvas.drawLine(win.topCenter, win.bottomCenter, bar);
      canvas.drawLine(win.centerLeft, win.centerRight, bar);
    }
    // wreath on the door
    canvas.drawRect(const Rect.fromLTWH(-6, -22, 12, 22), Paint()..color = const Color(0xFF5B4336));
    canvas.drawCircle(const Offset(0, -15), 4, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..color = Winter.pine);
    canvas.drawCircle(const Offset(0, -11.5), 1.3, Paint()..color = Winter.berry);
    canvas.restore();
  }

  void _holly(Canvas canvas, Offset o, double s) {
    canvas.save();
    canvas.translate(o.dx, o.dy);
    canvas.scale(s);
    Path leaf() {
      final p = Path()..moveTo(0, 0);
      p.quadraticBezierTo(6, -6, 4, -12);
      p.quadraticBezierTo(10, -14, 9, -20);
      p.quadraticBezierTo(16, -22, 16, -30);
      p.quadraticBezierTo(4, -26, 0, -16);
      p.quadraticBezierTo(-4, -8, 0, 0);
      return p..close();
    }

    for (final a in const [-0.5, 0.35, 1.1]) {
      canvas.save();
      canvas.rotate(a);
      canvas.scale(1.4);
      canvas.drawPath(leaf(), Paint()..color = Winter.pine.withValues(alpha: 0.85));
      canvas.drawLine(Offset.zero, const Offset(12, -24), Paint()
        ..strokeWidth = 0.6
        ..color = Colors.white.withValues(alpha: 0.5));
      canvas.restore();
    }
    for (final b in const [Offset(4, -6), Offset(10, -2), Offset(6, 2)]) {
      canvas.drawCircle(b, 4.2, Paint()..color = Winter.berry);
      canvas.drawCircle(b.translate(-1.2, -1.4), 1.2, Paint()..color = Colors.white.withValues(alpha: 0.7));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _WinterScenePainter old) => false;
}

// ------------------------------------------------------------------ card decor

/// Snow crystals on gradient cards (instead of the round bubbles).
class SnowDecor extends StatelessWidget {
  const SnowDecor({super.key});
  @override
  Widget build(BuildContext context) => const IgnorePointer(child: CustomPaint(painter: _SnowDecorPainter(), size: Size.infinite));
}

class _SnowDecorPainter extends CustomPainter {
  const _SnowDecorPainter();
  @override
  void paint(Canvas canvas, Size size) {
    void flake(double x, double y, double r, double a, int k) {
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(a);
      SnowShapes.crystal(canvas, r, Colors.white, alpha: 0.16, kind: k, outline: false);
      canvas.restore();
    }

    flake(size.width * 0.07, size.height * 0.2, 30, 0.3, 0);
    flake(size.width * 0.92, size.height * 0.88, 40, 0.1, 1);
    if (size.width > 260) flake(size.width * 0.55, size.height * 0.08, 12, 0.5, 2);
    // a few tiny snow dots
    final g = Random(size.width.round());
    final p = Paint()..color = Colors.white.withValues(alpha: 0.22);
    for (var i = 0; i < 14; i++) {
      canvas.drawCircle(Offset(g.nextDouble() * size.width, g.nextDouble() * size.height), 0.8 + g.nextDouble() * 1.6, p);
    }
  }

  @override
  bool shouldRepaint(covariant _SnowDecorPainter old) => false;
}

/// A wavy layer of fresh snow (with little icicles) sitting on top of a card.
class SnowCap extends StatelessWidget {
  final double height;
  const SnowCap({super.key, this.height = 16});
  @override
  Widget build(BuildContext context) => IgnorePointer(child: SizedBox(height: height, width: double.infinity, child: const CustomPaint(painter: _SnowCapPainter())));
}

class _SnowCapPainter extends CustomPainter {
  const _SnowCapPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final g = Random(w.round() + 3);
    final p = Path()..moveTo(0, 0);
    p.lineTo(w, 0);
    p.lineTo(w, h * 0.45);
    var x = w;
    while (x > 0) {
      final step = 18 + g.nextDouble() * 26;
      final nx = max(0.0, x - step);
      final dip = h * (0.35 + g.nextDouble() * 0.4);
      p.quadraticBezierTo((x + nx) / 2, dip + h * 0.3, nx, h * (0.35 + g.nextDouble() * 0.2));
      x = nx;
    }
    p.close();
    canvas.drawPath(p.shift(const Offset(0, 1.5)), Paint()..color = const Color(0xFF7FA3CC).withValues(alpha: 0.25));
    canvas.drawPath(p, Paint()..color = Colors.white.withValues(alpha: 0.96));
    // icicles
    final ice = Paint()..color = Colors.white.withValues(alpha: 0.8);
    for (var i = 0; i < (w / 46).floor(); i++) {
      final ix = 14 + g.nextDouble() * (w - 28);
      final il = 3 + g.nextDouble() * 6;
      canvas.drawPath(
          Path()
            ..moveTo(ix - 2, h * 0.5)
            ..lineTo(ix + 2, h * 0.5)
            ..lineTo(ix, h * 0.5 + il)
            ..close(),
          ice);
    }
  }

  @override
  bool shouldRepaint(covariant _SnowCapPainter old) => false;
}

// ------------------------------------------------------------------ quotes + countdown

class _WQuote {
  final String text, by, fa;
  final bool en;
  const _WQuote(this.text, this.by, {this.fa = '', this.en = false});
}

const _wquotes = <_WQuote>[
  _WQuote('If Winter comes, can Spring be far behind?', 'Percy Bysshe Shelley', fa: 'اگر زمستان آمده، آیا بهار خیلی دور است؟', en: true),
  _WQuote('صبح امید که بُد معتکف پرده غیب\nگو برون آی که کار شب تار آخر شد', 'حافظ'),
  _WQuote('In the depth of winter, I finally learned that within me there lay an invincible summer.', 'Albert Camus',
      fa: 'در ژرفای زمستان سرانجام دریافتم که در درونم تابستانی شکست‌ناپذیر است.', en: true),
  _WQuote('و این منم\nزنی تنها\nدر آستانه فصلی سرد', 'فروغ فرخزاد'),
  _WQuote('I will honour Christmas in my heart, and try to keep it all the year.', 'Charles Dickens', fa: 'کریسمس را در دلم گرامی می‌دارم و می‌کوشم همه سال نگهش دارم.', en: true),
  _WQuote('سلامت را نمی‌خواهند پاسخ گفت\nسرها در گریبان است', 'مهدی اخوان ثالث'),
  _WQuote('What good is the warmth of summer, without the cold of winter to give it sweetness?', 'John Steinbeck',
      fa: 'گرمای تابستان چه ارزشی داشت، اگر سرمای زمستان نبود که شیرینش کند؟', en: true),
  _WQuote('شب یلدا بلند است و سحر نزدیک\nچراغی روشن کن، کتابی باز کن', 'شاویکس'),
  _WQuote('Winter is the time for comfort, for good food and warmth, for the touch of a friendly hand.', 'Edith Sitwell',
      fa: 'زمستان فصل آرامش است؛ فصل غذای خوب و گرما و لمس دستی دوستانه.', en: true),
  _WQuote('ای دل صبور باش و مخور غم که عاقبت\nاین شام صبح گردد و این شب سحر شود', 'حافظ'),
  _WQuote('I prefer winter and fall, when you feel the bone structure of the landscape.', 'Andrew Wyeth', fa: 'زمستان و پاییز را بیشتر دوست دارم؛ وقتی استخوان‌بندی منظره را حس می‌کنی.', en: true),
];

/// Days left until the next [month]/[day].
int daysUntil(int month, int day) {
  final n = DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  var t = DateTime(n.year, month, day);
  if (t.isBefore(today)) t = DateTime(n.year + 1, month, day);
  return t.difference(today).inDays;
}

/// «دفترچه زمستان»: a winter verse on a frosted card + festive countdowns.
class WinterQuoteCard extends StatefulWidget {
  const WinterQuoteCard({super.key});
  @override
  State<WinterQuoteCard> createState() => _WinterQuoteCardState();
}

class _WinterQuoteCardState extends State<WinterQuoteCard> {
  late int i = Store.today() % _wquotes.length;

  Widget _count(String label, int d, Color c, String emoji) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: c.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: c.withValues(alpha: 0.35)),
        ),
        child: Text(d == 0 ? '$emoji $label: امروز!' : '$emoji $d روز تا $label', style: TextStyle(color: c, fontWeight: FontWeight.w800, fontSize: 11.5)),
      );

  @override
  Widget build(BuildContext context) {
    final q = _wquotes[i];
    return GestureDetector(
      onTap: () => setState(() => i = (i + 1) % _wquotes.length),
      child: Container(
        margin: const EdgeInsets.only(top: 12, bottom: 4),
        decoration: BoxDecoration(
          gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xF7FFFFFF), Color(0xF0EEF4FB)]),
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: Winter.glacier.withValues(alpha: 0.6)),
          boxShadow: [BoxShadow(color: Winter.night.withValues(alpha: 0.14), blurRadius: 24, offset: const Offset(0, 10))],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(26),
          child: Stack(children: [
            const Positioned(left: -16, bottom: -18, child: SnowflakeIcon(size: 120, color: Color(0x334F86C0), angle: 0.2)),
            const Positioned(right: 14, top: 18, child: BaubleIcon(size: 20, color: Winter.berry)),
            const Positioned(right: 40, top: 12, child: BaubleIcon(size: 15, color: Winter.gold)),
            const Positioned(left: 0, right: 0, top: 0, child: SnowCap(height: 14)),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 22, 22, 16),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 600),
                transitionBuilder: (c, a) => FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: const Offset(0, 0.06), end: Offset.zero).animate(a), child: c)),
                child: Column(key: ValueKey(i), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    const SnowflakeIcon(size: 18, color: Winter.sky),
                    const SizedBox(width: 6),
                    Text('دفترچه زمستان', style: TextStyle(color: Winter.inkSoft.withValues(alpha: 0.95), fontWeight: FontWeight.w800, fontSize: 12.5, letterSpacing: 0.5)),
                  ]),
                  const SizedBox(height: 10),
                  Text(
                    q.text,
                    textAlign: TextAlign.center,
                    textDirection: q.en ? TextDirection.ltr : TextDirection.rtl,
                    style: TextStyle(color: Winter.ink, fontSize: q.en ? 16.5 : 18, height: 2.0, fontWeight: FontWeight.w700, fontStyle: q.en ? FontStyle.italic : FontStyle.normal),
                  ),
                  if (q.fa.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(q.fa, textAlign: TextAlign.center, style: const TextStyle(color: Winter.inkSoft, fontSize: 13, height: 1.8)),
                  ],
                  const SizedBox(height: 8),
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Container(width: 26, height: 1.4, color: Winter.gold.withValues(alpha: 0.7)),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(q.by,
                          textDirection: q.en ? TextDirection.ltr : TextDirection.rtl, style: const TextStyle(color: Winter.berry, fontWeight: FontWeight.w900, fontSize: 13)),
                    ),
                    const SizedBox(width: 8),
                    Container(width: 26, height: 1.4, color: Winter.gold.withValues(alpha: 0.7)),
                    if (q.en) ...[
                      const SizedBox(width: 6),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'شنیدن',
                        onPressed: () => Voice.say(q.text),
                        icon: const Icon(Icons.volume_up_rounded, color: Winter.berry, size: 20),
                      ),
                    ],
                  ]),
                  const SizedBox(height: 8),
                  Wrap(alignment: WrapAlignment.center, spacing: 6, runSpacing: 6, children: [
                    _count('شب یلدا', daysUntil(12, 20), Winter.berry, '🍉'),
                    _count('کریسمس', daysUntil(12, 25), Winter.pine, '🎄'),
                    _count('سال نو میلادی', daysUntil(1, 1), Winter.plum, '✨'),
                    _count('نوروز', daysUntil(3, 20), Winter.copper, '🌱'),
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
