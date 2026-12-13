import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/store.dart';
import '../data/vocab.dart';
import '../groups/share.dart' show hubPage;
import '../ui/common.dart';
import '../ui/vocab_ui.dart' show FlashcardsPage;
import 'galaxy_map.dart';
import 'sky_engine.dart';

// =====================================================================
//  Shavix 7.0 – «سفر شبانه» (Night Voyage)
//  One button instead of a menu: the app plans a ~10 minute route of
//  three stations – ① review  ② fresh practice  ③ challenge – and a
//  cinematic camera flies the ship from planet to planet.
// =====================================================================

class VoyageStop {
  final String kind; // review | practice | challenge
  final String title, why, emoji;
  final int minutes;
  final GalaxyWorld world;
  final List<Word> words; // for review
  const VoyageStop(this.kind, this.title, this.why, this.emoji, this.minutes, this.world, [this.words = const []]);
}

List<VoyageStop> planVoyage() {
  final stats = computeWorldStats();
  final today = Store.today();
  final stops = <VoyageStop>[];
  // ① review: due cards first; otherwise the weakest stars
  final due = [for (final id in Store.dueIds()) if (Vocab.byId.containsKey(id)) Vocab.byId[id]!];
  if (due.isNotEmpty) {
    stops.add(VoyageStop('review', 'مرور ستاره‌های کم‌نور', '${min(20, due.length)} کارت امروز نوبتشان است', '🌟', 4, worldById('review')!, due.take(20).toList()));
  } else {
    final weak = Store.srs.entries.where((e) => e.value.reps > 0 && Vocab.byId.containsKey(e.key)).toList()
      ..sort((a, b) => a.value.strength != b.value.strength ? a.value.strength.compareTo(b.value.strength) : a.value.due.compareTo(b.value.due));
    final w = [for (final e in weak.take(15)) Vocab.byId[e.key]!];
    if (w.isNotEmpty) {
      stops.add(VoyageStop('review', 'پرنورتر کردن ستاره‌ها', '۱۵ واژه‌یی که هنوز کم‌نورند', '✨', 3, worldById('review')!, w));
    } else {
      // brand-new learner: first lesson of book 1
      final first = Vocab.books.isEmpty ? <Word>[] : Vocab.unit(0, 0);
      stops.add(VoyageStop('review', 'اولین ستاره‌هایت', '۱۰ واژه‌ی اول تا آسمانت روشن شود', '🌱', 4, worldById('vocab')!, first.take(10).toList()));
    }
  }
  // ② fresh practice: the weakest skill world (that was not done today)
  const skills = ['speaking', 'listening', 'writing', 'grammar', 'reading', 'tprs', 'accent'];
  String pick = skills.first;
  var low = 1e9;
  for (final id in skills) {
    final s = stats[id];
    final score = s == null ? 0.0 : s.level + s.value;
    final fresh = SkyData.daysAway(id) == 0 ? 2.0 : 0.0; // already visited today → less urgent
    final r = (today + id.hashCode) % 7 * 0.01; // tiny daily variety
    if (score + fresh + r < low) {
      low = score + fresh + r;
      pick = id;
    }
  }
  final pw = worldById(pick)!;
  stops.add(VoyageStop('practice', 'تمرین تازه: ${pw.fa}', 'ضعیف‌ترین مهارت امروزت — ${pw.blurb}', '🪐', 4, pw));
  // ③ challenge: a game or a real-life mission, alternating by day
  final cw = worldById(today.isEven ? 'games' : 'roleplay')!;
  stops.add(VoyageStop('challenge', 'چالش: ${cw.fa}', cw.blurb, '☄️', 2, cw));
  return stops;
}

class NightVoyagePage extends StatefulWidget {
  final void Function(int tab) goTab;
  const NightVoyagePage({super.key, required this.goTab});
  @override
  State<NightVoyagePage> createState() => _NightVoyagePageState();
}

class _NightVoyagePageState extends State<NightVoyagePage> with TickerProviderStateMixin {
  late final List<VoyageStop> stops = planVoyage();
  late final AnimationController _fly = AnimationController(vsync: this, duration: const Duration(milliseconds: 1900));
  late final AnimationController _loop = AnimationController(vsync: this, duration: const Duration(seconds: 12))..repeat();
  int at = 0; // current station
  int from = 0;
  final done = <int>{};
  final _sw = Stopwatch()..start();
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    Tilt.start();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    // opening shot: fly in to the first station
    from = -1;
    _fly.forward(from: 0);
  }

  @override
  void dispose() {
    Tilt.stop();
    _tick?.cancel();
    _fly.dispose();
    _loop.dispose();
    super.dispose();
  }

  Future<void> _go(int i) async {
    if (i == at && _fly.isAnimating) return;
    HapticFeedback.lightImpact();
    setState(() {
      from = at;
      at = i;
    });
    await _fly.forward(from: 0);
  }

  Future<void> _start() async {
    final s = stops[at];
    SkyData.visit(s.world.id);
    if (s.kind == 'review') {
      if (s.words.isEmpty) {
        toast(context, 'کارتی برای مرور نیست ✓');
      } else {
        await push(context, FlashcardsPage(title: 'سفر شبانه • ایستگاه ۱', words: s.words));
      }
    } else {
      final page = hubPage(s.world.id);
      if (page != null) {
        await push(context, page);
      } else {
        openGalaxySection(context, s.world.id, widget.goTab);
      }
    }
    if (!mounted) return;
    setState(() => done.add(at));
    final next = [for (var i = 0; i < stops.length; i++) if (!done.contains(i)) i];
    if (next.isEmpty) {
      _finish();
    } else {
      await _go(next.first);
    }
  }

  void _finish() {
    HapticFeedback.heavyImpact();
    Store.bump('voyages');
    unawaited(Store.addXp(15, skill: 'games'));
    showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: const Color(0xF0141634),
        title: const Text('🌌 سفر امشب تمام شد!', style: TextStyle(color: kSkyInk, fontWeight: FontWeight.w900)),
        content: Text('سه ایستگاه در ${_sw.elapsed.inMinutes} دقیقه • +۱۵ امتیاز پاداش سفر\nستاره‌هایت پرنورتر شدند ✨', style: const TextStyle(color: kSkySoft, height: 1.7)),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              Navigator.maybePop(context);
            },
            child: const Text('بازگشت به کهکشان'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.of(context).disableAnimations;
    final s = stops[at];
    final total = stops.fold<int>(0, (a, e) => a + e.minutes);
    final el = _sw.elapsed;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(children: [
        Positioned.fill(
          child: RepaintBoundary(
            child: CustomPaint(painter: _VoyagePainter(stops, () => at, () => from, done, _fly, reduce ? null : _loop, Tilt.offset)),
          ),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
              child: Row(children: [
                GlassButton(icon: Icons.arrow_forward_rounded, label: 'بازگشت', onTap: () => Navigator.maybePop(context)),
                const SizedBox(width: 8),
                Expanded(
                  child: Glass(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      const Text('🚀 سفر شبانه', style: TextStyle(color: kSkyInk, fontWeight: FontWeight.w900, fontSize: 15)),
                      Text('مسیر امروز: ${stops.length} ایستگاه • حدود $total دقیقه • ${el.inMinutes}:${(el.inSeconds % 60).toString().padLeft(2, '0')}', style: const TextStyle(color: kSkySoft, fontSize: 12)),
                    ]),
                  ),
                ),
              ]),
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      for (var i = 0; i < stops.length; i++) ...[
                        if (i > 0) Expanded(child: Container(height: 2, color: done.contains(i - 1) ? kSkyGold : Colors.white24)),
                        GestureDetector(
                          onTap: () => _go(i),
                          child: Semantics(
                            button: true,
                            label: 'ایستگاه ${i + 1}: ${stops[i].title}',
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              width: i == at ? 44 : 34,
                              height: i == at ? 44 : 34,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: done.contains(i) ? kSkyGold : (i == at ? Colors.white24 : Colors.white10),
                                border: Border.all(color: i == at ? kSkyGold : Colors.white30, width: 2),
                              ),
                              child: Text(done.contains(i) ? '✓' : stops[i].emoji, style: TextStyle(fontSize: i == at ? 20 : 15, color: Colors.black)),
                            ),
                          ),
                        ),
                      ],
                    ]),
                    const SizedBox(height: 12),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 250),
                      child: Glass(
                        key: ValueKey(at),
                        padding: const EdgeInsets.all(16),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                          Text('ایستگاه ${at + 1} از ${stops.length} • حدود ${s.minutes} دقیقه', style: const TextStyle(color: kSkyGold, fontSize: 12, fontWeight: FontWeight.w800)),
                          const SizedBox(height: 4),
                          Text('${s.emoji} ${s.title}', style: const TextStyle(color: kSkyInk, fontSize: 19, fontWeight: FontWeight.w900)),
                          const SizedBox(height: 4),
                          Text(s.why, style: const TextStyle(color: kSkySoft, height: 1.5)),
                          const SizedBox(height: 14),
                          FilledButton.icon(
                            style: FilledButton.styleFrom(backgroundColor: kSkyGold, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(vertical: 14)),
                            onPressed: _fly.isAnimating ? null : _start,
                            icon: Icon(done.contains(at) ? Icons.replay_rounded : Icons.rocket_launch_rounded),
                            label: Text(done.contains(at) ? 'دوباره' : 'فرود و شروع', style: const TextStyle(fontWeight: FontWeight.w900)),
                          ),
                        ]),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

class _VoyagePainter extends CustomPainter {
  final List<VoyageStop> stops;
  final int Function() at, from;
  final Set<int> done;
  final Animation<double> fly;
  final Animation<double>? loop;
  final ValueNotifier<Offset> tilt;
  _VoyagePainter(this.stops, this.at, this.from, this.done, this.fly, this.loop, this.tilt) : super(repaint: Listenable.merge([fly, if (loop != null) loop, tilt]));

  static const _cols = [Color(0xFF7FB2FF), Color(0xFFFF9A6B), Color(0xFFB98CFF)];

  /// planet positions on a long, gently curving route (world units)
  Offset _p(int i) => Offset(i * 760.0, sin(i * 1.3) * 160);

  @override
  void paint(Canvas canvas, Size size) {
    final k = Curves.easeInOutCubic.transform(fly.value);
    final a = at(), f = from();
    final camFrom = f < 0 ? _p(0) + const Offset(-900, -300) : _p(f);
    final cam = Offset.lerp(camFrom, _p(a), k)!;
    final speed = sin(fly.value * pi); // 0 → 1 → 0 during the flight
    final t = loop?.value ?? 0;
    final tl = tilt.value;
    // background
    final r = Offset.zero & size;
    canvas.drawRect(r, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF02030C), Color(0xFF0A0F2E), Color(0xFF1A1240)]).createShader(r));
    // warp stars: streaks grow with the speed of the flight
    final dir = (_p(a) - camFrom);
    final nd = dir.distance == 0 ? const Offset(1, 0) : dir / dir.distance;
    final rnd = Random(3);
    final sp = Paint()..strokeCap = StrokeCap.round;
    for (var i = 0; i < 220; i++) {
      final depth = 0.2 + rnd.nextDouble() * 0.8;
      var x = (rnd.nextDouble() * size.width - cam.dx * depth * 0.4 + tl.dx * 30 * depth) % size.width;
      var y = (rnd.nextDouble() * size.height - cam.dy * depth * 0.4 + tl.dy * 30 * depth) % size.height;
      if (x < 0) x += size.width;
      if (y < 0) y += size.height;
      final p0 = Offset(x, y);
      final len = speed * 60 * depth;
      sp
        ..strokeWidth = 0.6 + depth * 1.2
        ..color = Colors.white.withAlpha((80 + 150 * depth * (0.7 + 0.3 * sin(t * 40 + i))).round().clamp(0, 255));
      if (len > 1) {
        canvas.drawLine(p0, p0 - nd * len, sp);
      } else {
        canvas.drawCircle(p0, sp.strokeWidth * 0.6, sp);
      }
    }
    // camera: centre the current point a little above the bottom card
    final scale = (size.shortestSide / 900).clamp(0.45, 1.2) * (1 - speed * 0.25);
    canvas.save();
    canvas.translate(size.width / 2 + tl.dx * 14, size.height * 0.40 + tl.dy * 14);
    canvas.scale(scale);
    canvas.translate(-cam.dx, -cam.dy);
    // route
    final route = Path()..moveTo(_p(0).dx, _p(0).dy);
    for (var i = 1; i < stops.length; i++) {
      final p0 = _p(i - 1), p1 = _p(i);
      route.quadraticBezierTo((p0.dx + p1.dx) / 2, min(p0.dy, p1.dy) - 160, p1.dx, p1.dy);
    }
    canvas.drawPath(
      route,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = Colors.white.withAlpha(40),
    );
    // planets
    for (var i = 0; i < stops.length; i++) {
      final c = _p(i);
      final col = _cols[i % _cols.length];
      final rad = i == a ? 130.0 : 95.0;
      canvas.drawCircle(c, rad * 1.9, Paint()..shader = RadialGradient(colors: [col.withAlpha(70), Colors.transparent]).createShader(Rect.fromCircle(center: c, radius: rad * 1.9)));
      final body = Rect.fromCircle(center: c, radius: rad);
      canvas.drawCircle(
        c,
        rad,
        Paint()
          ..shader = RadialGradient(center: const Alignment(-0.4, -0.45), radius: 1.1, colors: [Color.lerp(col, Colors.white, 0.45)!, col, Color.lerp(col, Colors.black, 0.75)!], stops: const [0, 0.45, 1]).createShader(body),
      );
      // bands that slowly turn
      canvas.save();
      canvas.clipPath(Path()..addOval(body));
      final bp = Paint()..color = Colors.white.withAlpha(22);
      for (var b = -3; b <= 3; b++) {
        final y = c.dy + b * rad * 0.28 + sin(t * 2 * pi + b) * 4;
        canvas.drawRect(Rect.fromLTWH(c.dx - rad, y, rad * 2, rad * 0.08), bp);
      }
      canvas.restore();
      if (i == 1) {
        // a ring for the middle planet
        canvas.drawOval(
          Rect.fromCenter(center: c, width: rad * 3.2, height: rad * 0.7),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 7
            ..color = Colors.white.withAlpha(50),
        );
      }
      final tp = TextPainter(
        text: TextSpan(text: '${done.contains(i) ? '✓ ' : ''}${stops[i].world.fa}', style: TextStyle(color: done.contains(i) ? kSkyGold : kSkyInk, fontSize: 30, fontWeight: FontWeight.w900)),
        textDirection: TextDirection.rtl,
      )..layout();
      tp.paint(canvas, c + Offset(-tp.width / 2, rad + 26));
    }
    // the ship (with a flame while flying)
    final ship = cam + Offset(0, -(a == f ? 170.0 : 170.0 + speed * 40)) + Offset(0, sin(t * 2 * pi * 3) * 6.0);
    final ang = speed > 0.02 ? nd.direction : 0.0;
    canvas.translate(ship.dx, ship.dy);
    canvas.rotate(ang + pi / 4);
    if (speed > 0.02) {
      canvas.drawCircle(const Offset(-30, 30), 22 * speed, Paint()..color = const Color(0xFFFF9A4D).withAlpha((200 * speed).round())..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12));
    }
    final tp = TextPainter(text: const TextSpan(text: '🚀', style: TextStyle(fontSize: 64)), textDirection: TextDirection.ltr)..layout();
    tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _VoyagePainter old) => true;
}
