import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/store.dart';
import '../core/voice.dart';
import '../data/vocab.dart';
import '../ui/common.dart';
import '../ui/vocab_ui.dart' show FlashcardsPage;
import 'galaxy_map.dart';
import 'night_voyage.dart';
import 'sky_engine.dart';

// =====================================================================
//  Shavix 7.0 – «آسمان حافظه» (Memory Sky)
//   1. every word you learn is a star: new = faint, every good review =
//      brighter, an overdue review = the star dims and flickers
//   2. words of one lesson form a constellation joined by lines of light;
//      complete it (all words ≥ strength 3) → its figure lights up + badge
//   3. a living sky: dawn / day / dusk / night by the clock, meteor
//      showers for streaks, clouds when practice stops
//   7. frosted glass panels + gyroscope / mouse parallax
//   8. time box: drag the slider to watch your sky being born, day by day
// =====================================================================

class MemorySkyPage extends StatefulWidget {
  final void Function(int tab)? goTab;
  const MemorySkyPage({super.key, this.goTab});
  @override
  State<MemorySkyPage> createState() => _MemorySkyPageState();
}

class _MemorySkyPageState extends State<MemorySkyPage> with SingleTickerProviderStateMixin {
  late SkyData data = SkyData.build();
  late final AnimationController _clock = AnimationController(vsync: this, duration: const Duration(seconds: 20))..repeat();
  final _tc = TransformationController();
  bool _fitted = false;
  Size _size = Size.zero;
  int? day; // null = today (live); otherwise time-box day
  Timer? _play;
  MemStar? picked;

  @override
  void initState() {
    super.initState();
    Tilt.start();
    SkySound.init();
    unawaited(SkySound.play());
    Store.tick.addListener(_reload);
    WidgetsBinding.instance.addPostFrameCallback((_) => _celebrate());
  }

  void _reload() {
    if (!mounted) return;
    setState(() => data = SkyData.build());
    _celebrate();
    unawaited(SkySound.play());
  }

  void _celebrate() {
    if (!mounted || data.newBadges.isEmpty) return;
    HapticFeedback.mediumImpact();
    showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: const Color(0xF0141634),
        title: const Text('🏅 صورت فلکی کامل شد!', style: TextStyle(color: kSkyInk, fontWeight: FontWeight.w900)),
        content: Text('${data.newBadges.join('  •  ')}\n\nهمه‌ی ستاره‌هایش روشن است و نشانش به افتخارات تو اضافه شد.', style: const TextStyle(color: kSkySoft, height: 1.6)),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('عالی!'))],
      ),
    );
  }

  @override
  void dispose() {
    Store.tick.removeListener(_reload);
    Tilt.stop();
    _play?.cancel();
    _clock.dispose();
    _tc.dispose();
    super.dispose();
  }

  double get _world => data.radius * 2 + 200;

  void _fit(Size s) {
    _size = s;
    if (_fitted || s.isEmpty) return;
    _fitted = true;
    final sc = (min(s.width, s.height) / (data.radius * 2 + 120)).clamp(0.12, 2.0);
    final w = _world;
    _tc.value = Matrix4.identity()
      ..translateByDouble(s.width / 2 - w / 2 * sc, s.height / 2 - w / 2 * sc, 0, 1)
      ..scaleByDouble(sc, sc, 1, 1);
  }

  void _focusOn(Offset worldPos, {double scale = 1.4}) {
    final w = _world;
    final p = worldPos + Offset(w / 2, w / 2);
    _tc.value = Matrix4.identity()
      ..translateByDouble(_size.width / 2 - p.dx * scale, _size.height / 2 - p.dy * scale, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
  }

  void _tap(Offset local) {
    final w = _world;
    final p = local - Offset(w / 2, w / 2);
    final sc = _tc.value.getMaxScaleOnAxis();
    MemStar? best;
    var bd = 26 / sc + 6;
    for (final s in data.all) {
      if (!s.learned) continue;
      final d = (s.pos - p).distance;
      if (d < bd) {
        bd = d;
        best = s;
      }
    }
    if (best == null) {
      // tapped a constellation centre?
      for (final c in data.consts) {
        if ((c.center - p).distance < 60) {
          _openConst(c);
          return;
        }
      }
      setState(() => picked = null);
      return;
    }
    HapticFeedback.selectionClick();
    setState(() => picked = best);
  }

  void _togglePlay() {
    if (_play != null) {
      _play?.cancel();
      setState(() => _play = null);
      return;
    }
    final span = max(1, data.today - data.firstDay);
    var d = data.firstDay;
    final step = max(1, (span / 90).ceil());
    setState(() => day = d);
    _play = Timer.periodic(const Duration(milliseconds: 70), (t) {
      d += step;
      if (!mounted) return t.cancel();
      if (d >= data.today) {
        t.cancel();
        setState(() {
          _play = null;
          day = null;
        });
        return;
      }
      setState(() => day = d);
    });
  }

  Future<void> _review(List<Word> words, String title) async {
    if (words.isEmpty) {
      toast(context, 'اینجا کارتی برای مرور نیست ✓');
      return;
    }
    await push(context, FlashcardsPage(title: title, words: words.take(60).toList()));
    if (mounted) _reload();
  }

  void _openConst(MemConst c) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => Padding(
        padding: const EdgeInsets.all(12),
        child: Glass(
          padding: const EdgeInsets.all(18),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('${c.emoji}  صورت فلکی «${c.name}»', style: const TextStyle(color: kSkyInk, fontSize: 18, fontWeight: FontWeight.w900)),
            const SizedBox(height: 4),
            Text(c.lesson, style: const TextStyle(color: kSkySoft)),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(value: c.progress, minHeight: 8, backgroundColor: Colors.white12, color: c.complete ? kSkyGold : const Color(0xFF8FB8FF)),
            ),
            const SizedBox(height: 8),
            Text(c.complete ? '🏅 کامل! همه‌ی ستاره‌ها روشن‌اند.' : '${c.learned} از ${c.stars.length} ستاره متولد شده • ${c.overdue} ستاره کم‌نور', style: const TextStyle(color: kSkySoft, fontSize: 13)),
            const SizedBox(height: 14),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final s in c.stars)
                Chip(
                  visualDensity: VisualDensity.compact,
                  backgroundColor: s.learned ? Color.lerp(const Color(0xFF26305E), const Color(0xFF6B5418), s.strength / 5) : Colors.white10,
                  side: BorderSide(color: s.overdue > 0 ? const Color(0xFFFF6B8A) : Colors.white24),
                  label: Text(s.word.en, style: TextStyle(color: s.learned ? kSkyInk : Colors.white38, fontSize: 12)),
                ),
            ]),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: () {
                Navigator.pop(context);
                _review(c.stars.map((s) => s.word).toList(), 'صورت فلکی ${c.name}');
              },
              icon: const Icon(Icons.auto_awesome_rounded),
              label: Text(c.complete ? 'درخشان نگهش دار (مرور)' : 'روشن کردن ستاره‌ها'),
            ),
          ]),
        ),
      ),
    );
  }

  void _constList() {
    final list = [...data.consts]..sort((a, b) => b.overdue.compareTo(a.overdue) != 0 ? b.overdue.compareTo(a.overdue) : a.progress.compareTo(b.progress));
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xF20A0C1C),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        maxChildSize: 0.92,
        builder: (context, sc) => ListView(controller: sc, padding: const EdgeInsets.all(14), children: [
          Text('صورت‌های فلکی تو (${data.completeCount}/${data.consts.length} کامل)', style: const TextStyle(color: kSkyInk, fontWeight: FontWeight.w900, fontSize: 16)),
          const SizedBox(height: 10),
          if (list.isEmpty) const Text('هنوز ستاره‌ای نداری. اولین درس واژگان را شروع کن تا اولین ستاره‌ات متولد شود 🌱', style: TextStyle(color: kSkySoft, height: 1.6)),
          for (final c in list)
            ListTile(
              leading: Text(c.emoji, style: TextStyle(fontSize: 26, color: Colors.white.withAlpha(c.complete ? 255 : 120))),
              title: Text('${c.name}${c.complete ? '  🏅' : ''}', style: const TextStyle(color: kSkyInk, fontWeight: FontWeight.w800)),
              subtitle: Text('${c.lesson} • ${(c.progress * 100).round()}٪${c.overdue > 0 ? ' • ${c.overdue} کم‌نور' : ''}', style: const TextStyle(color: kSkySoft, fontSize: 12)),
              trailing: c.overdue > 0 ? const Icon(Icons.flare_rounded, color: Color(0xFFFF6B8A)) : null,
              onTap: () {
                Navigator.pop(context);
                _focusOn(c.center);
                setState(() {});
                _openConst(c);
              },
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.of(context).disableAnimations;
    final mood = data.mood;
    final due = data.dueWords;
    return Scaffold(
      backgroundColor: Colors.black,
      body: LayoutBuilder(builder: (context, cons) {
        _fit(Size(cons.maxWidth, cons.maxHeight));
        return MouseRegion(
          onHover: (e) => Tilt.mouse(e.localPosition, _size),
          child: Stack(children: [
            // ---------- the living sky backdrop (screen space, parallax)
            Positioned.fill(
              child: RepaintBoundary(
                child: CustomPaint(painter: _BackdropPainter(mood, reduce ? null : _clock, Tilt.offset)),
              ),
            ),
            // ---------- stars & constellations (pan / zoom)
            Positioned.fill(
              child: Semantics(
                label: 'آسمان حافظه: ${data.learned} ستاره، ${data.completeCount} صورت فلکی کامل، ${data.dim} ستاره کم‌نور',
                child: InteractiveViewer(
                  transformationController: _tc,
                  constrained: false,
                  minScale: 0.08,
                  maxScale: 6,
                  boundaryMargin: const EdgeInsets.all(1200),
                  child: GestureDetector(
                    onTapUp: (d) => _tap(d.localPosition),
                    child: RepaintBoundary(
                      child: CustomPaint(
                        size: Size.square(_world),
                        painter: _StarPainter(data, day, reduce ? null : _clock, _tc),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            // ---------- clouds drift over everything when practice stops
            if (mood.clouds > 0)
              Positioned.fill(
                child: IgnorePointer(
                  child: RepaintBoundary(child: CustomPaint(painter: _CloudPainter(mood.clouds, reduce ? null : _clock))),
                ),
              ),
            // ---------- header
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Row(children: [
                      GlassButton(icon: Icons.arrow_forward_rounded, label: 'بازگشت', onTap: () => Navigator.maybePop(context)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Glass(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                            Text('آسمان حافظه • ${mood.label}', style: const TextStyle(color: kSkyInk, fontWeight: FontWeight.w900, fontSize: 15)),
                            Text('⭐ ${data.learned}   🏅 ${data.completeCount}   🌘 ${data.dim} کم‌نور', style: const TextStyle(color: kSkySoft, fontSize: 12)),
                          ]),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ValueListenableBuilder<bool>(
                        valueListenable: SkySound.on,
                        builder: (context, on, _) => GlassButton(icon: on ? Icons.music_note_rounded : Icons.music_off_rounded, label: on ? 'موسیقی پیشرفت: روشن' : 'موسیقی پیشرفت: خاموش', onTap: SkySound.toggle),
                      ),
                      const SizedBox(width: 8),
                      GlassButton(emoji: '✨', label: 'صورت‌های فلکی', onTap: _constList),
                    ]),
                    const SizedBox(height: 8),
                    Glass(
                      radius: 14,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      child: Text(mood.message, style: const TextStyle(color: kSkyInk, fontSize: 12)),
                    ),
                  ]),
                ),
              ),
            ),
            // ---------- bottom: star card / time box / buddy
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 640),
                      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: SkyBuddy(onTap: (s) {
                            if (s.mood == BuddyMood.point || s.mood == BuddyMood.sleep) {
                              _review(due, 'مرور ستاره‌های کم‌نور');
                            } else if (s.worldId != null && widget.goTab != null) {
                              openGalaxySection(context, s.worldId!, widget.goTab!);
                            } else {
                              push(context, NightVoyagePage(goTab: widget.goTab ?? (_) {}));
                            }
                          }),
                        ),
                        const SizedBox(height: 8),
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 180),
                          child: picked == null ? const SizedBox.shrink() : _StarCard(key: ValueKey(picked!.word.id), s: picked!, today: data.today, onClose: () => setState(() => picked = null), onReview: () => _review([picked!.word], picked!.word.en)),
                        ),
                        if (picked != null) const SizedBox(height: 8),
                        Glass(
                          padding: const EdgeInsets.fromLTRB(8, 4, 14, 4),
                          child: Row(children: [
                            IconButton(
                              tooltip: _play == null ? 'پخش جعبه‌ی زمان' : 'توقف',
                              onPressed: data.today > data.firstDay ? _togglePlay : null,
                              icon: Icon(_play == null ? Icons.play_circle_fill_rounded : Icons.pause_circle_filled_rounded, color: kSkyGold, size: 30),
                            ),
                            Expanded(
                              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(
                                  day == null ? 'جعبه‌ی زمان • امروز' : 'جعبه‌ی زمان • ${SkyData.dayLabel(day!, data.today)} — ${data.all.where((s) => s.learned && s.born <= day!).length} ستاره',
                                  style: const TextStyle(color: kSkySoft, fontSize: 12),
                                ),
                                SliderTheme(
                                  data: SliderTheme.of(context).copyWith(trackHeight: 3, thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7)),
                                  child: Slider(
                                    min: data.firstDay.toDouble(),
                                    max: max(data.firstDay + 1, data.today).toDouble(),
                                    value: (day ?? data.today).toDouble().clamp(data.firstDay.toDouble(), max(data.firstDay + 1, data.today).toDouble()),
                                    activeColor: kSkyGold,
                                    inactiveColor: Colors.white24,
                                    onChanged: data.today > data.firstDay
                                        ? (v) {
                                            _play?.cancel();
                                            _play = null;
                                            setState(() => day = v.round() >= data.today ? null : v.round());
                                          }
                                        : null,
                                  ),
                                ),
                              ]),
                            ),
                          ]),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
          ]),
        );
      }),
    );
  }
}

class _StarCard extends StatelessWidget {
  final MemStar s;
  final int today;
  final VoidCallback onClose, onReview;
  const _StarCard({super.key, required this.s, required this.today, required this.onClose, required this.onReview});
  @override
  Widget build(BuildContext context) {
    final card = Store.srs[s.word.id];
    final dueIn = card == null ? 0 : card.due - today;
    return Glass(
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(s.word.en, textDirection: TextDirection.ltr, style: const TextStyle(color: kSkyInk, fontSize: 20, fontWeight: FontWeight.w900)),
            Text(s.word.fa, style: const TextStyle(color: kSkySoft)),
            const SizedBox(height: 4),
            Row(children: [
              for (var i = 0; i < 5; i++) Icon(i < s.strength ? Icons.star_rounded : Icons.star_border_rounded, size: 16, color: kSkyGold),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  s.overdue > 0 ? '${s.overdue} روز از مرورش گذشته — کم‌نور شده' : (dueIn <= 0 ? 'امروز نوبت مرور است' : 'مرور بعدی: $dueIn روز دیگر'),
                  style: TextStyle(color: s.overdue > 0 ? const Color(0xFFFF8FA6) : kSkySoft, fontSize: 12),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ]),
            Text('متولد: ${SkyData.dayLabel(s.born, today)} • ${Vocab.where(s.word)}', style: const TextStyle(color: Colors.white38, fontSize: 11)),
          ]),
        ),
        IconButton(tooltip: 'بشنو', onPressed: () => Voice.say(s.word.en), icon: const Icon(Icons.volume_up_rounded, color: kSkyInk)),
        IconButton(tooltip: 'مرور همین ستاره', onPressed: onReview, icon: const Icon(Icons.auto_awesome_rounded, color: kSkyGold)),
        IconButton(tooltip: 'بستن', onPressed: onClose, icon: const Icon(Icons.close_rounded, color: kSkySoft)),
      ]),
    );
  }
}

// ---------------------------------------------------------------- painters
class _BackdropPainter extends CustomPainter {
  final SkyMood mood;
  final Animation<double>? clock;
  final ValueNotifier<Offset> tilt;
  _BackdropPainter(this.mood, this.clock, this.tilt) : super(repaint: Listenable.merge([if (clock != null) clock, tilt]));

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    final cs = mood.colors;
    canvas.drawRect(r, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: cs).createShader(r));
    final t = clock?.value ?? 0;
    final tl = tilt.value;
    // three parallax layers of far stars
    for (var layer = 0; layer < 3; layer++) {
      final rnd = Random(91 + layer);
      final par = (layer + 1) * 10.0;
      final p = Paint();
      for (var i = 0; i < 110; i++) {
        final x = (rnd.nextDouble() * size.width + tl.dx * par) % size.width;
        final y = (rnd.nextDouble() * size.height + tl.dy * par) % size.height;
        final tw = 0.55 + 0.45 * sin(t * pi * 2 * (1 + i % 5) + i);
        p.color = Colors.white.withAlpha((mood.starVis * (40 + layer * 30) * tw).round().clamp(0, 255));
        canvas.drawCircle(Offset(x, y), 0.5 + layer * 0.35, p);
      }
    }
    // soft milky band
    canvas.save();
    canvas.translate(size.width / 2 + tl.dx * 18, size.height / 2 + tl.dy * 18);
    canvas.rotate(-0.45);
    final band = Rect.fromCenter(center: Offset.zero, width: size.longestSide * 1.6, height: size.shortestSide * 0.35);
    canvas.drawOval(
      band,
      Paint()
        ..shader = RadialGradient(colors: [const Color(0x22B9A8FF), const Color(0x00000000)]).createShader(band)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 30),
    );
    canvas.restore();
    // meteor shower for streaks
    final n = mood.meteors;
    if (n > 0 && clock != null) {
      for (var i = 0; i < n; i++) {
        final ph = (t * 3 + i / n) % 1.0;
        if (ph > 0.35) continue; // each meteor is visible a third of its cycle
        final rnd = Random(i * 7919);
        final sx = rnd.nextDouble() * size.width * 1.2;
        final sy = rnd.nextDouble() * size.height * 0.5 - 40;
        final k = ph / 0.35;
        final head = Offset(sx - k * 260, sy + k * 170);
        final tail = head + const Offset(90, -59);
        canvas.drawLine(
          head,
          tail,
          Paint()
            ..strokeWidth = 2
            ..strokeCap = StrokeCap.round
            ..shader = LinearGradient(colors: [Colors.white.withAlpha((230 * (1 - k)).round()), Colors.transparent]).createShader(Rect.fromPoints(head, tail)),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _BackdropPainter old) => old.mood != mood;
}

class _CloudPainter extends CustomPainter {
  final double amount;
  final Animation<double>? clock;
  _CloudPainter(this.amount, this.clock) : super(repaint: clock);
  @override
  void paint(Canvas canvas, Size size) {
    final t = clock?.value ?? 0;
    final rnd = Random(5);
    final n = (4 + amount * 8).round();
    for (var i = 0; i < n; i++) {
      final y = rnd.nextDouble() * size.height;
      final w = 220 + rnd.nextDouble() * 320;
      final x = ((rnd.nextDouble() + t * (0.6 + i % 3 * 0.2)) % 1.4 - 0.2) * size.width;
      final rect = Rect.fromCenter(center: Offset(x, y), width: w, height: w * 0.42);
      canvas.drawOval(
        rect,
        Paint()
          ..color = const Color(0xFF9AA3C7).withAlpha((70 * amount).round())
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 38),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CloudPainter old) => old.amount != amount;
}

class _StarPainter extends CustomPainter {
  final SkyData data;
  final int? day;
  final Animation<double>? clock;
  final TransformationController tc;
  _StarPainter(this.data, this.day, this.clock, this.tc) : super(repaint: Listenable.merge([if (clock != null) clock, tc]));

  static Color _col(int strength) => Color.lerp(const Color(0xFF9CC4FF), kSkyGold, strength / 5)!;

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock?.value ?? 0;
    final sc = tc.value.getMaxScaleOnAxis();
    canvas.translate(size.width / 2, size.height / 2);
    final vis = data.mood.starVis;
    final line = Paint()
      ..strokeWidth = 1.2 / sc.clamp(0.4, 3)
      ..style = PaintingStyle.stroke;
    final glow = Paint()..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
    final core = Paint();
    for (final c in data.consts) {
      final cBorn = c.bornDay();
      if (day != null && cBorn > day!) continue;
      final complete = day == null && c.complete;
      // the figure lights up when the constellation is complete
      if (complete) {
        final halo = Rect.fromCircle(center: c.center, radius: 130);
        canvas.drawCircle(c.center, 130, Paint()..shader = RadialGradient(colors: [kSkyGold.withAlpha(46), Colors.transparent]).createShader(halo));
        final tp = TextPainter(text: TextSpan(text: c.emoji, style: const TextStyle(fontSize: 120)), textDirection: TextDirection.ltr)..layout();
        canvas.saveLayer(halo, Paint()..color = Colors.white.withAlpha(60));
        tp.paint(canvas, c.center - Offset(tp.width / 2, tp.height / 2));
        canvas.restore();
      }
      // lines of light between the learned stars
      final ch = [for (final i in c.chain) if (c.stars[i].glow(data.today, day) > 0) c.stars[i]];
      for (var i = 0; i + 1 < ch.length; i++) {
        final a = ch[i], b = ch[i + 1];
        final g = min(a.glow(data.today, day), b.glow(data.today, day));
        line.color = (complete ? kSkyGold : const Color(0xFF9CC4FF)).withAlpha((vis * 30 + g * (complete ? 120 : 70)).round().clamp(0, 255));
        canvas.drawLine(a.pos, b.pos, line);
      }
      if (complete && ch.length > 2) {
        line.color = kSkyGold.withAlpha(90);
        canvas.drawLine(ch.last.pos, ch.first.pos, line);
      }
      // stars
      for (final s in c.stars) {
        if (!s.learned || (day != null && s.born > day!)) {
          // unborn word: a tiny ghost so you can see what is left
          if (day == null) {
            core.color = Colors.white.withAlpha(22);
            canvas.drawCircle(s.pos, 1.3, core);
          }
          continue;
        }
        var g = s.glow(data.today, day) * vis;
        if (day == null && s.overdue > 0) {
          // dim + flicker: the star is asking for a review
          g *= 0.55 + 0.45 * (0.5 + 0.5 * sin(t * pi * 2 * 9 + s.seed * 40)).clamp(0.0, 1.0);
        } else {
          g *= 0.85 + 0.15 * sin(t * pi * 2 * 2 + s.seed * 30);
        }
        final col = day == null && s.overdue > 0 ? const Color(0xFFB0A2C8) : _col(s.strength);
        final r = 1.6 + s.strength * 0.75;
        glow.color = col.withAlpha((g * 150).round().clamp(0, 255));
        canvas.drawCircle(s.pos, r * 2.6, glow);
        core.color = Color.lerp(col, Colors.white, 0.55)!.withAlpha((g * 255).round().clamp(0, 255));
        canvas.drawCircle(s.pos, r, core);
        if (s.strength >= 5 && day == null) {
          // mastered: a little cross-shaped sparkle
          final sp = Paint()
            ..color = Colors.white.withAlpha((g * 160).round())
            ..strokeWidth = 0.8;
          canvas.drawLine(s.pos - Offset(r * 3, 0), s.pos + Offset(r * 3, 0), sp);
          canvas.drawLine(s.pos - Offset(0, r * 3), s.pos + Offset(0, r * 3), sp);
        }
        if (sc > 1.6) {
          final tp = TextPainter(text: TextSpan(text: s.word.en, style: TextStyle(color: Colors.white.withAlpha((g * 200).round()), fontSize: 9)), textDirection: TextDirection.ltr)..layout();
          tp.paint(canvas, s.pos + Offset(r + 3, -tp.height / 2));
        }
      }
      // constellation label
      if (sc > 0.35) {
        final tp = TextPainter(
          text: TextSpan(text: '${c.emoji} ${c.name}', style: TextStyle(color: (complete ? kSkyGold : kSkySoft).withAlpha(complete ? 230 : 150), fontSize: 12, fontWeight: FontWeight.w800)),
          textDirection: TextDirection.rtl,
        )..layout();
        tp.paint(canvas, c.center + Offset(-tp.width / 2, 118));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _StarPainter old) => old.data != data || old.day != day;
}
