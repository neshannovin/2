import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import '../core/store.dart';
import '../cosmos/cosmos_data.dart';
import '../cosmos/cosmos_render.dart';

// =====================================================================
//  v4 «کهکشان» (Galaxy) theme – realistic & cinematic deep space
//   • near-black sky with a procedurally generated Milky Way band
//     (dust lanes, warm bulge, cool arms) blended like a long exposure
//   • ~320 stars with real spectral colours (blue O/B … red M),
//     magnitude distribution, gentle scintillation and diffraction
//     spikes on the brightest ones
//   • YOUR world: the body you pick in the cosmic atlas is rendered as
//     a real, turning 3-D globe
//     rising from the corner – textures, clouds, rings, atmosphere,
//     terminator. Stars, nebulae, a galaxy or a black hole work too.
//     The Moon is shown with tonight's real phase.
//   • a satellite crosses the sky, meteors streak with ionised trails,
//     the Sun's glare leaks from off-screen
//   • touch anywhere → a «gravity well»: lensing rings + sparks that
//     spiral into your finger
//  One CustomPainter inside a RepaintBoundary, repainted through a
//  listenable (no widget rebuild per frame) at ~30 fps – 60 fps while a
//  touch effect plays – and paused completely while a full-screen view
//  (the learning galaxy) covers it. Motion can be switched off
//  (Space.animate). Old public API (colours, glass, hero) is kept.
// =====================================================================

class Space {
  static const void0 = Color(0xFF020309);
  static const deep = Color(0xFF070A1A);
  static const violet = Color(0xFF8B5CFF);
  static const magenta = Color(0xFFFF3DCB);
  static const cyan = Color(0xFF22E3FF);
  static const gold = Color(0xFFFFD166);
  static const ink = Color(0xFFEDEBFF);
  static const inkSoft = Color(0xFFB7B2E6);
  static const glass = Color(0xB80C0F22);
  static const glassStrong = Color(0xEE0B0E1F);
  static const hero = [Color(0xFF1B2A6B), Color(0xFF4B3BD0), Color(0xFFB04BE0)];

  /// Accent that follows the user's chosen world.
  static Color get accent => Cosmos.bodyNow.accent;

  static final ValueNotifier<bool> animate = ValueNotifier<bool>(true);

  /// > 0 while an opaque full-screen view hides the backdrop (it pauses).
  static final ValueNotifier<int> covered = ValueNotifier<int>(0);
  static void load() {
    animate.value = Store.p.getBool('space_anim') ?? true;
    Cosmos.load();
  }

  static void setAnimate(bool v) {
    animate.value = v;
    Store.p.setBool('space_anim', v);
  }
}

class _Burst {
  final Offset at;
  final double born;
  _Burst(this.at, this.born);
}

class SpaceBackdrop extends StatefulWidget {
  final Widget child;
  const SpaceBackdrop({super.key, required this.child});
  @override
  State<SpaceBackdrop> createState() => _SpaceBackdropState();
}

class _SpaceBackdropState extends State<SpaceBackdrop> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_onTick);
  late final List<SkyStar> stars;
  final bursts = <_Burst>[];
  final watch = Stopwatch()..start();
  final ValueNotifier<int> _frame = ValueNotifier<int>(0);
  int _lastMs = -1000;

  @override
  void initState() {
    super.initState();
    stars = Sky.make(320, 42);
    Space.animate.addListener(_sync);
    Space.covered.addListener(_sync);
    _sync();
    CosmoTex.prewarm([Cosmos.bodyNow]);
  }

  void _sync() {
    final run = Space.animate.value && Space.covered.value <= 0;
    if (run && !_ticker.isActive) {
      _ticker.start();
    } else if (!run && _ticker.isActive) {
      _ticker.stop();
    }
    _frame.value++;
  }

  void _onTick(Duration _) {
    final ms = watch.elapsedMilliseconds;
    final busy = bursts.isNotEmpty && _t - bursts.last.born < 1.5;
    // ~30 fps for the slow sky, full frame rate while a touch effect plays
    if (!busy && ms - _lastMs < 32) return;
    _lastMs = ms;
    _frame.value++;
  }

  @override
  void dispose() {
    Space.animate.removeListener(_sync);
    Space.covered.removeListener(_sync);
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  double get _t => watch.elapsedMilliseconds / 1000.0;

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) {
        if (!Space.animate.value) return;
        bursts.add(_Burst(e.localPosition, _t));
        if (bursts.length > 6) bursts.removeAt(0);
      },
      child: Stack(children: [
        Positioned.fill(
          child: RepaintBoundary(
            child: CustomPaint(
              painter: _SpacePainter(stars, () => Space.animate.value ? _t : 18.0, bursts, repaint: Listenable.merge([_frame, CosmoTex.ready, Cosmos.current, Cosmos.changed])),
            ),
          ),
        ),
        Positioned.fill(child: widget.child),
      ]),
    );
  }
}

class _SpacePainter extends CustomPainter {
  final List<SkyStar> stars;
  final double Function() clock;
  final List<_Burst> bursts;
  _SpacePainter(this.stars, this.clock, this.bursts, {super.repaint});
  late double t;

  @override
  void paint(Canvas canvas, Size size) {
    t = clock();
    final w = size.width, h = size.height;
    if (w <= 0 || h <= 0) return;
    final rect = Offset.zero & size;
    final m = min(w, h);
    final body = Cosmos.bodyNow;
    final accent = body.accent;

    // ---- deep sky
    canvas.drawRect(
        rect,
        Paint()
          ..shader = ui.Gradient.linear(Offset.zero, Offset(w * 0.3, h), [Space.void0, Space.deep, const Color(0xFF05040C)], [0, 0.55, 1]));
    // faint tint of your world in the far nebulosity
    canvas.drawCircle(Offset(w * 0.85, h * 0.85), max(w, h) * 0.8,
        Paint()..shader = ui.Gradient.radial(Offset(w * 0.85, h * 0.85), max(w, h) * 0.8, [accent.withAlpha(34), accent.withAlpha(8), accent.withAlpha(0)], [0, 0.5, 1]));

    Sky.milkyWay(canvas, size, t, opacity: 0.8);
    Sky.paint(canvas, size, stars, t);

    // ---- sunlight leaking from off-screen (for planets)
    if (body.isSphere) {
      final sun = Offset(-w * 0.08, -h * 0.1);
      canvas.drawCircle(sun, m * 0.75,
          Paint()..shader = ui.Gradient.radial(sun, m * 0.75, [const Color(0x55FFF1D6), const Color(0x14FFD9A0), const Color(0x00FFD9A0)], [0, 0.35, 1])..blendMode = BlendMode.screen);
    }

    // ---- your world
    _hero(canvas, size, body);

    // ---- satellite crossing (every ~45 s)
    final sp = (t % 45) / 45;
    if (sp < 0.55) {
      final q = sp / 0.55;
      final p = Offset(w * (-0.05 + 1.1 * q), h * (0.22 + 0.18 * q));
      final flare = (1 - ((q - 0.5).abs() / 0.04)).clamp(0.0, 1.0);
      canvas.drawCircle(p, 1.3 + flare * 2.2, Paint()..color = Colors.white.withAlpha((200 + 55 * flare).round()));
    }

    // ---- meteors
    for (var k = 0; k < 2; k++) {
      final period = 9.0 + k * 5.5;
      final idx = ((t + k * 3.7) / period).floor();
      final ph = ((t + k * 3.7) % period) / period;
      if (ph < 0.09) {
        final rnd = Random(idx * 31 + k);
        final q = ph / 0.09;
        final start = Offset(w * (0.2 + rnd.nextDouble() * 0.7), h * (0.02 + rnd.nextDouble() * 0.3));
        final ang = 2.3 + rnd.nextDouble() * 0.5;
        final dir = Offset(cos(ang), sin(ang));
        final len = m * (0.25 + rnd.nextDouble() * 0.2);
        final head = start + dir * len * q;
        final tail = head - dir * len * 0.45 * (0.3 + q);
        final fade = q < 0.8 ? 1.0 : (1 - (q - 0.8) / 0.2);
        final col = rnd.nextBool() ? const Color(0xFFB8FFD8) : const Color(0xFFFFF3D6);
        canvas.drawLine(
            tail,
            head,
            Paint()
              ..strokeWidth = 2.2
              ..strokeCap = StrokeCap.round
              ..shader = ui.Gradient.linear(tail, head, [col.withAlpha(0), col.withAlpha((240 * fade).round())]));
        canvas.drawCircle(head, 2.4, Paint()..color = Colors.white.withAlpha((255 * fade).round()));
        canvas.drawCircle(head, 9, Paint()..shader = ui.Gradient.radial(head, 9, [col.withAlpha((150 * fade).round()), col.withAlpha(0)])..blendMode = BlendMode.screen);
      }
    }

    // ---- gravity wells (touch)
    for (final b in bursts) {
      final age = t - b.born;
      if (age < 0 || age > 1.4) continue;
      final q = age / 1.4;
      for (var i = 0; i < 3; i++) {
        final r = 10 + (q * 120) * (1 - i * 0.2);
        canvas.drawCircle(
            b.at + Offset((i - 1) * 1.2, 0),
            r,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.0 * (1 - q)
              ..color = [const Color(0xFF8FD3FF), Colors.white, const Color(0xFFFFB3E6)][i].withAlpha((180 * (1 - q)).round()));
      }
      final spark = Paint()..color = accent.withAlpha((255 * (1 - q)).round());
      for (var i = 0; i < 16; i++) {
        final a = i * pi / 8 + b.born + q * 3.5;
        final d = 95 * (1 - q) + 6;
        canvas.drawCircle(b.at + Offset(cos(a), sin(a)) * d, 1.8 * (1 - q) + 0.6, spark);
      }
      canvas.drawCircle(b.at, 22 * (1 - q),
          Paint()..shader = ui.Gradient.radial(b.at, 22 * (1 - q) + 0.1, [Colors.white.withAlpha((200 * (1 - q)).round()), accent.withAlpha(0)])..blendMode = BlendMode.screen);
    }
  }

  void _hero(Canvas canvas, Size size, Body body) {
    final w = size.width, h = size.height, m = min(w, h);
    switch (body.kind) {
      case BodyKind.star:
        {
          final c = Offset(w * 0.86, h * 0.13);
          CosmoPaint.star(canvas, body, c, m * (body.id == 'sun' ? 0.075 : 0.03), t);
          _lensFlare(canvas, size, c, body.look.glow);
        }
      case BodyKind.nebula:
        CosmoPaint.nebula(canvas, body, Offset(w * 0.68, h * 0.42), max(w, h) * 0.42, t, opacity: 0.62);
      case BodyKind.galaxy:
        CosmoPaint.galaxy(canvas, body, Offset(w * 0.72, h * 0.3), m * 0.55, t, opacity: 0.85);
      case BodyKind.blackHole:
        CosmoPaint.blackHole(canvas, body, Offset(w * 0.8, h * 0.2), m * 0.07, t, detail: false);
      default:
        {
          final r = m * (body.look.rings ? 0.26 : 0.36);
          final c = Offset(w - r * (body.look.rings ? 1.35 : 0.62), h - r * (body.look.rings ? 1.0 : 0.6) + sin(t * 0.15) * 3);
          CosmoPaint.sphere(canvas, body, c, r, t, light: const Offset(-0.8, -0.6), moonPhase: body.id == 'moon' ? Cosmos.moonPhase() : null);
        }
    }
  }

  void _lensFlare(Canvas canvas, Size size, Offset src, Color tint) {
    final center = size.center(Offset.zero);
    final v = center - src;
    final p = Paint()..blendMode = BlendMode.screen;
    const ghosts = [(0.45, 18.0, 26), (0.8, 8.0, 40), (1.25, 34.0, 18), (1.55, 12.0, 30)];
    for (final g in ghosts) {
      final o = src + v * g.$1;
      p.shader = ui.Gradient.radial(o, g.$2, [tint.withAlpha(g.$3), tint.withAlpha(0)]);
      canvas.drawCircle(o, g.$2, p);
    }
  }

  @override
  bool shouldRepaint(covariant _SpacePainter old) => false;
}

/// Small planet icon used on the theme picker tile.
class GalaxyIcon extends StatelessWidget {
  final double size;
  const GalaxyIcon({super.key, this.size = 28});
  @override
  Widget build(BuildContext context) => Text('🪐', style: TextStyle(fontSize: size));
}
