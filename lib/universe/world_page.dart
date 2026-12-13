import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import '../core/store.dart';
import '../core/voice.dart';
import '../cosmos/cosmos_render.dart';
import '../cosmos/cosmos_ui.dart';
import '../cosmos/galaxy_map.dart';
import '../ui/common.dart';
import '../ui/space.dart';
import 'uni_ideas.dart';
import 'uni_social.dart';
import 'uni_state.dart';
import 'world_play.dart';
import 'world_scene.dart';
import 'world_social_ui.dart';

// =====================================================================
//  Shavix 5.0 – entering a world
//   WorldLanding  cinematic dive into the atmosphere (≈1.4 s, tap = skip,
//                 instant when «motion» is off)
//   WorldPage     the surface: 6 camps on a glowing footstep path, live
//                 travellers standing at their camps, time capsules, the
//                 rover companion, the governor, 15 wonders, 10 ideas,
//                 rooms, beacon and travel (wormholes / friends / passport)
// =====================================================================

const _ink = Color(0xFFF1F0FF);
const _soft = Color(0xFFB9B8D8);
const _glass = Color(0xD90A0C1C);

/// Opens a world with the landing animation.
Future<void> enterWorld(BuildContext context, String worldId, {required void Function(int tab) goTab, bool replace = false}) async {
  final w = worldById(worldId);
  if (w == null) return;
  HapticFeedback.mediumImpact();
  final route = PageRouteBuilder<void>(
    opaque: true,
    transitionDuration: const Duration(milliseconds: 160),
    pageBuilder: (_, __, ___) => WorldLanding(worldId: worldId, goTab: goTab),
    transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
  );
  final nav = Navigator.of(context);
  if (replace) {
    await nav.pushReplacement(route);
  } else {
    await nav.push(route);
  }
}

// ------------------------------------------------------------------ landing
class WorldLanding extends StatefulWidget {
  final String worldId;
  final void Function(int tab) goTab;
  const WorldLanding({super.key, required this.worldId, required this.goTab});
  @override
  State<WorldLanding> createState() => _WorldLandingState();
}

class _WorldLandingState extends State<WorldLanding> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));
  bool _gone = false;

  @override
  void initState() {
    super.initState();
    final w = worldById(widget.worldId)!;
    CosmoTex.prewarm([w.body, ...bodiesOf(packOf(widget.worldId))]);
    if (!Space.animate.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _go());
    } else {
      c.forward().whenComplete(_go);
    }
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  void _go() {
    if (_gone || !mounted) return;
    _gone = true;
    Navigator.of(context).pushReplacement(PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (_, __, ___) => WorldPage(worldId: widget.worldId, goTab: widget.goTab),
      transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final w = worldById(widget.worldId)!;
    final goal = max(1, Store.dailyGoal);
    final fuel = (Store.todayXp / goal).clamp(0.0, 1.0);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _go,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: AnimatedBuilder(
          animation: c,
          builder: (context, _) => Stack(fit: StackFit.expand, children: [
            CustomPaint(painter: _LandingPainter(w, c.value)),
            Center(
              child: Opacity(
                opacity: (1 - (c.value - 0.55).abs() * 2.2).clamp(0.0, 1.0),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('فرود روی ${w.body.en.replaceFirst('The ', '')}', style: const TextStyle(color: _ink, fontSize: 28, fontWeight: FontWeight.w900, shadows: [Shadow(blurRadius: 12)])),
                  Text(w.fa, style: TextStyle(color: w.body.accent, fontSize: 20, fontWeight: FontWeight.w800, shadows: const [Shadow(blurRadius: 12)])),
                ]),
              ),
            ),
            Positioned(
              right: 18,
              top: 120,
              bottom: 160,
              child: Column(children: [
                const Text('⛽', style: TextStyle(fontSize: 18)),
                const SizedBox(height: 6),
                Expanded(
                  child: RotatedBox(
                    quarterTurns: 3,
                    child: ClipRRect(borderRadius: BorderRadius.circular(8), child: LinearProgressIndicator(value: fuel, minHeight: 10, backgroundColor: Colors.white12, color: const Color(0xFFFFD166))),
                  ),
                ),
                const SizedBox(height: 6),
                Text('${(fuel * 100).round()}%', style: const TextStyle(color: _ink, fontSize: 11)),
              ]),
            ),
            const Positioned(left: 0, right: 0, bottom: 40, child: Text('برای رد شدن بزن', textAlign: TextAlign.center, style: TextStyle(color: _soft, fontSize: 12))),
          ]),
        ),
      ),
    );
  }
}

class _LandingPainter extends CustomPainter {
  final GalaxyWorld w;
  final double v;
  _LandingPainter(this.w, this.v);
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final m = min(size.width, size.height);
    // warp streaks
    final r = Random(9);
    final p = Paint()..strokeCap = StrokeCap.round;
    for (var i = 0; i < 120; i++) {
      final a = r.nextDouble() * pi * 2;
      final d0 = r.nextDouble() * m * 0.9;
      final len = (v * v) * m * 0.6 * (0.3 + r.nextDouble());
      final dir = Offset(cos(a), sin(a));
      p
        ..strokeWidth = 1 + r.nextDouble() * 1.5
        ..color = Colors.white.withAlpha((200 * (1 - v)).round().clamp(0, 255));
      canvas.drawLine(c + dir * d0, c + dir * (d0 + len), p);
    }
    // the world grows
    final e = Curves.easeInCubic.transform(v.clamp(0.0, 1.0));
    final rad = m * (0.12 + e * 1.6);
    CosmoPaint.body(canvas, w.body, c + Offset(0, rad * 0.25 * e), rad, v * 4, light: const Offset(-1, -0.6), detail: rad < 900);
    // atmosphere fills the screen
    final atm = ((v - 0.55) / 0.45).clamp(0.0, 1.0);
    if (atm > 0) {
      canvas.drawRect(Offset.zero & size, Paint()..shader = ui.Gradient.linear(Offset.zero, Offset(0, size.height), [packOf(w.id).theme.sky[1].withAlpha((255 * atm).round()), packOf(w.id).theme.sky[2].withAlpha((255 * atm).round())]));
    }
  }

  @override
  bool shouldRepaint(covariant _LandingPainter old) => old.v != v;
}

// ------------------------------------------------------------------ the world
class WorldPage extends StatefulWidget with FullWidthPage {
  final String worldId;
  final void Function(int tab) goTab;
  const WorldPage({super.key, required this.worldId, required this.goTab});
  @override
  State<WorldPage> createState() => _WorldPageState();
}

class _WorldPageState extends State<WorldPage> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  final ValueNotifier<double> clock = ValueNotifier<double>(0);
  Duration _last = Duration.zero;
  late WorldPack pack = packOf(widget.worldId);
  late GalaxyWorld world = worldById(widget.worldId)!;
  WorldStat stat = const WorldStat(0, 1, '');
  List<Traveller> travellers = const [];
  int notesCount = 0;
  String? spotlight;
  Timer? _spotTimer, _poll;
  int mySpot = 0;
  String tip = '';
  String? socialErr;
  // cached per change (not per frame)
  Set<String> fx = const {};
  int flagsN = 0, learned = 0, mastered = 0;

  @override
  void initState() {
    super.initState();
    stat = computeWorldStats()[world.id] ?? const WorldStat(0, 1, '');
    _cache();
    CosmoTex.prewarm([world.body, ...bodiesOf(pack)]);
    _ticker.start();
    Space.animate.addListener(_motion);
    Uni.changed.addListener(_refreshLocal);
    Store.tick.addListener(_refreshLocal);
    tip = _tips()[Random().nextInt(_tips().length)];
    WidgetsBinding.instance.addPostFrameCallback((_) => _arrive());
  }

  Future<void> _arrive() async {
    final first = await Uni.stamp(world.id);
    if (first && mounted) toast(context, '🛂 مهر ${world.fa} در گذرنامه‌ات خورد! (${Uni.passport.length} جهان)');
    Social.enter(world.id, spot: mySpot);
    _loadSocial();
    _poll = Timer.periodic(const Duration(seconds: 30), (_) => _loadSocial());
  }

  Future<void> _loadSocial() async {
    if (!Social.online || !Social.serverReady) return;
    try {
      final l = await Social.here(world.id);
      var n = 0;
      try {
        n = (await Social.notes(world.id)).length;
      } catch (_) {}
      if (mounted) {
        setState(() {
          travellers = l;
          notesCount = n;
          socialErr = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => socialErr = Social.errorFa(e));
    }
  }

  void _refreshLocal() {
    if (!mounted) return;
    setState(() {
      stat = computeWorldStats()[world.id] ?? stat;
      _cache();
    });
  }

  void _cache() {
    fx = activeFx;
    flagsN = Uni.flags(world.id).length;
    learned = Store.learnedCount;
    mastered = Store.masteredCount;
  }

  void _motion() {
    if (Space.animate.value && !_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  @override
  void dispose() {
    Social.leave();
    _poll?.cancel();
    _spotTimer?.cancel();
    Space.animate.removeListener(_motion);
    Uni.changed.removeListener(_refreshLocal);
    Store.tick.removeListener(_refreshLocal);
    _ticker.dispose();
    clock.dispose();
    _sheetTab.dispose();
    _sheetCtl.dispose();
    super.dispose();
  }

  void _tick(Duration now) {
    final dt = _last == Duration.zero ? 0.016 : ((now - _last).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _last = now;
    clock.value += dt;
    if (!Space.animate.value) _ticker.stop();
  }

  // ------------------------------------------------------------ wonders
  Set<String> get activeFx {
    final s = <String>{};
    final b = pack.beauties;
    for (var i = 0; i < min(5, b.length); i++) {
      s.add(b[i].fx);
    }
    // two more rotate every day
    final d = Store.today();
    if (b.length > 5) {
      s.add(b[5 + d % (b.length - 5)].fx);
      s.add(b[5 + (d * 3 + 1) % (b.length - 5)].fx);
    }
    s.addAll(Uni.pins(world.id));
    // learning weather
    if (Uni.stormy(world.id, {world.id: stat})) s.add('storm');
    if (world.id == 'review' && stat.value >= 1) s.add('rainbow');
    if (world.id == 'vocab' || world.id == 'review') {
      if (Store.dueIds().isNotEmpty) s.add('rain');
    }
    if (Uni.flags(world.id).isNotEmpty) s.add('flags');
    s.add('footprints');
    return s;
  }

  void summon(Beauty b) {
    HapticFeedback.selectionClick();
    setState(() => spotlight = b.fx);
    _spotTimer?.cancel();
    _spotTimer = Timer(const Duration(seconds: 14), () {
      if (mounted) setState(() => spotlight = null);
    });
    toast(context, '${b.emoji} ${b.fa} – ${b.desc}');
    Voice.say(b.en);
  }

  // ------------------------------------------------------------ actions
  void _openSection() => openGalaxySection(context, world.id, (i) {
        Navigator.of(context).popUntil((r) => r.isFirst);
        widget.goTab(i);
      });

  void _travel(String id) {
    if (id == world.id) return;
    enterWorld(context, id, goTab: widget.goTab, replace: true);
  }

  Future<void> _idea(WorldIdea idea, {int spot = 0}) async {
    if (spot != mySpot) {
      setState(() => mySpot = spot);
      Social.move(spot, status: idea.fa);
    }
    await runIdea(context, pack, idea, openSection: _openSection, travel: _travel, spot: spot);
    if (mounted) _refreshLocal();
  }

  List<String> _tips() => [
        '${Uni.roverName}: سلام! من همراه تو هستم. روی کمپ‌ها بزن تا شروع کنیم 🤖',
        '${Uni.roverName}: «${pack.greetingEn}»',
        '${Uni.roverName}: ${pack.greetingFa}',
        '${Uni.roverName}: واژه‌ی امروز این جهان: ${pack.words[Store.today() % pack.words.length].en} = ${pack.words[Store.today() % pack.words.length].fa}',
        '${Uni.roverName}: روی «شگفتی‌ها» بزن تا آسمان این‌جا را عوض کنی ✨',
        '${Uni.roverName}: یک کپسول زمان بگذار؛ مسافر بعدی ممنونت می‌شود 💌',
        '${Uni.roverName}: ${pack.theme.ambientFa}',
      ];

  @override
  Widget build(BuildContext context) {
    final spots = campSpots(pack.theme.terrain);
    final acc = pack.theme.glow;
    final gov = Social.governors.value[world.id];
    return Scaffold(
      backgroundColor: Colors.black,
      body: LayoutBuilder(builder: (context, cons) {
        final w = cons.maxWidth, h = cons.maxHeight;
        final camps = <Widget>[];
        for (var i = 0; i < min(6, pack.ideas.length); i++) {
          final idea = pack.ideas[i];
          final sp = spots[i];
          final sc = depthScale(sp.dy);
          final here = travellers.where((t) => t.spot == i).length;
          camps.add(Positioned(
            left: sp.dx * w - 62 * sc - 8,
            top: sp.dy * h - 66 * sc,
            width: 124 * sc + 16,
            child: _Camp(idea: idea, scale: sc, accent: acc, people: here, main: i == 0, mine: mySpot == i, onTap: () => _idea(idea, spot: i)),
          ));
        }
        // travellers stand next to their camp
        final people = <Widget>[];
        for (var k = 0; k < min(24, travellers.length); k++) {
          final t = travellers[k];
          final sp = spots[t.spot.clamp(0, spots.length - 1)];
          final sc = depthScale(sp.dy);
          final hsh = t.user.hashCode;
          final dx = ((hsh % 7) - 3) * 16.0 * sc + (hsh.isEven ? 70 : -70) * sc;
          final dy = ((hsh ~/ 7) % 3) * 10.0 * sc + 8 * sc;
          people.add(Positioned(
            left: sp.dx * w + dx - 20,
            top: sp.dy * h + dy - 10,
            child: _Astronaut(t: t, scale: sc, accent: acc, onTap: () => showTravellerCard(context, t, pack)),
          ));
        }
        return Stack(children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: ValueListenableBuilder<double>(
                valueListenable: clock,
                builder: (_, t, __) => CustomPaint(
                  painter: WorldScenePainter(pack: pack, t: t, fx: fx, spotlight: spotlight, progress: stat.value, flags: flagsN, learned: learned, mastered: mastered),
                ),
              ),
            ),
          ),
          ...camps,
          ...people,
          // rover companion with a tip
          Positioned(
            left: 12,
            bottom: 150,
            right: w * 0.3,
            child: GestureDetector(
              onTap: () => setState(() => tip = _tips()[Random().nextInt(_tips().length)]),
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                const Text('🤖', style: TextStyle(fontSize: 30)),
                const SizedBox(width: 6),
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(color: _glass, borderRadius: BorderRadius.circular(14), border: Border.all(color: acc.withAlpha(90))),
                    child: Text(tip, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _ink, fontSize: 11.5, height: 1.5)),
                  ),
                ),
              ]),
            ),
          ),
          // top bar
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(6, 6, 10, 0),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    IconButton(onPressed: () => Navigator.maybePop(context), icon: const Icon(Icons.arrow_back_rounded, color: _ink)),
                    SizedBox(width: 34, height: 34, child: BodyThumb(world.body, size: 34)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(world.fa, style: const TextStyle(color: _ink, fontWeight: FontWeight.w900, fontSize: 17, shadows: [Shadow(blurRadius: 8)])),
                        Text('${world.body.en} • سطح ${stat.level} • ${stat.text}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: acc, fontSize: 11.5, fontWeight: FontWeight.w700, shadows: const [Shadow(blurRadius: 6)])),
                      ]),
                    ),
                    IconButton(tooltip: 'مأموریت‌ها', onPressed: () => showMissionsSheet(context), icon: const Text('🎯', style: TextStyle(fontSize: 20))),
                    ValueListenableBuilder<List<WorldReq>>(
                      valueListenable: Social.inbox,
                      builder: (_, l, __) => IconButton(
                        tooltip: 'پیام‌ها',
                        onPressed: () => push(context, const InboxPage()),
                        icon: Badge(isLabelVisible: l.isNotEmpty, label: Text('${l.length}'), child: const Icon(Icons.mail_rounded, color: _ink)),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 4),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    _Pill(Social.online ? '🟢 ${travellers.length} هم‌سفر این‌جا' : '👤 مهمان', onTap: () => _sheet(2)),
                    if (gov != null) _Pill('👑 ${gov.name} (${gov.wxp} XP)', onTap: () => toast(context, 'فرماندار این هفته‌ی ${world.fa}: ${gov.name} با ${gov.wxp} XP. تو: ${Uni.worldXp(world.id)} XP')),
                    _Pill('🏳️ ${Uni.flags(world.id).length}', onTap: () => showFlagSheet(context, pack)),
                    _Pill('💌 ${notesCount + Uni.localCapsules(world.id).length}', onTap: () => push(context, CapsulePage(pack: pack, spot: mySpot))),
                    if (Uni.nextEvent.worldId == world.id) _Pill(Uni.nextEvent.live ? '🌠 رویداد زنده!' : '🌠 رویداد امشب ۲۱:۰۰', onTap: _event),
                  ]),
                ]),
              ),
            ),
          ),
          // bottom sheet
          DraggableScrollableSheet(
            controller: _sheetCtl,
            initialChildSize: 0.13,
            minChildSize: 0.13,
            maxChildSize: 0.86,
            snap: true,
            builder: (context, sc) => _WorldSheet(state: this, controller: sc),
          ),
        ]);
      }),
    );
  }

  final _sheetTab = ValueNotifier<int>(0);
  final _sheetCtl = DraggableScrollableController();
  void _sheet(int tab, {bool open = true}) {
    _sheetTab.value = tab;
    if (open && _sheetCtl.isAttached && _sheetCtl.size < 0.5) {
      _sheetCtl.animateTo(0.62, duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic);
    }
  }

  Future<void> _event() async {
    final e = Uni.nextEvent;
    if (!e.live) {
      toast(context, 'رویداد ساعت ۲۱:۰۰ شروع می‌شود؛ آن موقع این‌جا آزمونک با XP دوبرابر داریم 🌠');
      return;
    }
    await push(context, QuizPage(pack: pack, mode: 'event', title: '🌠 بارش شهابی ${world.fa}', xpFactor: 2));
  }
}

class _Pill extends StatelessWidget {
  final String text;
  final VoidCallback? onTap;
  const _Pill(this.text, {this.onTap});
  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(color: _glass, borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.white24)),
          child: Text(text, style: const TextStyle(color: _ink, fontSize: 11.5, fontWeight: FontWeight.w700)),
        ),
      );
}

class _Camp extends StatelessWidget {
  final WorldIdea idea;
  final double scale;
  final Color accent;
  final int people;
  final bool main, mine;
  final VoidCallback onTap;
  const _Camp({required this.idea, required this.scale, required this.accent, required this.people, required this.main, required this.mine, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final s = scale;
    return GestureDetector(
      onTap: onTap,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 64 * s,
          height: 42 * s,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.vertical(top: Radius.circular(40 * s), bottom: Radius.circular(8 * s)),
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.white.withAlpha(90), accent.withAlpha(60)]),
            border: Border.all(color: mine ? Colors.white : accent.withAlpha(200), width: mine ? 2 : 1.2),
            boxShadow: [BoxShadow(color: accent.withAlpha(main ? 150 : 90), blurRadius: 22 * s, spreadRadius: -2)],
          ),
          alignment: Alignment.center,
          child: Text(idea.emoji, style: TextStyle(fontSize: 22 * s)),
        ),
        const SizedBox(height: 3),
        Container(
          padding: EdgeInsets.symmetric(horizontal: 7 * s, vertical: 3 * s),
          decoration: BoxDecoration(color: _glass, borderRadius: BorderRadius.circular(10)),
          child: Text(
            people > 0 ? '${idea.fa} • $people👤' : idea.fa,
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: _ink, fontSize: max(9.5, 12 * s), fontWeight: main ? FontWeight.w900 : FontWeight.w700),
          ),
        ),
      ]),
    );
  }
}

class _Astronaut extends StatelessWidget {
  final Traveller t;
  final double scale;
  final Color accent;
  final VoidCallback onTap;
  const _Astronaut({required this.t, required this.scale, required this.accent, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final s = scale;
    return GestureDetector(
      onTap: onTap,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(color: _glass, borderRadius: BorderRadius.circular(8)),
          child: Text('${t.name.length > 10 ? '${t.name.substring(0, 10)}…' : t.name}${t.mentor ? ' 🎓' : ''}', style: TextStyle(color: _ink, fontSize: max(9.0, 10.5 * s))),
        ),
        Container(
          width: 30 * s + 8,
          height: 30 * s + 8,
          decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withAlpha(220), border: Border.all(color: accent, width: 2), boxShadow: [BoxShadow(color: accent.withAlpha(120), blurRadius: 12)]),
          alignment: Alignment.center,
          child: Text(t.avatar, style: TextStyle(fontSize: 16 * s + 4)),
        ),
      ]),
    );
  }
}

// ------------------------------------------------------------------ bottom sheet
class _WorldSheet extends StatelessWidget {
  final _WorldPageState state;
  final ScrollController controller;
  const _WorldSheet({required this.state, required this.controller});

  @override
  Widget build(BuildContext context) {
    final pack = state.pack;
    final acc = pack.theme.glow;
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xF20A0C1C),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        border: Border.all(color: acc.withAlpha(90)),
        boxShadow: [BoxShadow(color: acc.withAlpha(60), blurRadius: 30)],
      ),
      child: ValueListenableBuilder<int>(
        valueListenable: state._sheetTab,
        builder: (context, tab, _) => ListView(controller: controller, padding: const EdgeInsets.fromLTRB(14, 8, 14, 30), children: [
          Center(child: Container(width: 44, height: 5, decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(4)))),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final e in const [(0, '🧪 ایده‌ها'), (1, '✨ شگفتی‌ها'), (2, '👥 هم‌سفرها'), (3, '🚀 سفر')])
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: ChoiceChip(
                    selected: tab == e.$1,
                    onSelected: (_) => state._sheet(e.$1, open: false),
                    label: Text(e.$2),
                    selectedColor: acc.withAlpha(110),
                    labelStyle: const TextStyle(color: _ink, fontWeight: FontWeight.w800),
                    backgroundColor: Colors.white10,
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 10),
          if (tab == 0) ..._ideas(context),
          if (tab == 1) ..._wonders(context),
          if (tab == 2) ..._people(context),
          if (tab == 3) ..._travel(context),
        ]),
      ),
    );
  }

  List<Widget> _ideas(BuildContext context) {
    final pack = state.pack;
    return [
      Text('«${pack.greetingEn}»', textDirection: TextDirection.ltr, style: const TextStyle(color: _ink, fontWeight: FontWeight.w800)),
      Text(pack.greetingFa, style: const TextStyle(color: _soft, fontSize: 12)),
      const SizedBox(height: 10),
      for (var i = 0; i < pack.ideas.length; i++)
        Card(
          color: Colors.white.withAlpha(16),
          child: ListTile(
            leading: Text(pack.ideas[i].emoji, style: const TextStyle(fontSize: 26)),
            title: Text(pack.ideas[i].fa, style: const TextStyle(color: _ink, fontWeight: FontWeight.w800)),
            subtitle: Text(pack.ideas[i].desc, style: const TextStyle(color: _soft, fontSize: 12)),
            trailing: Icon(i < 6 ? Icons.place_rounded : Icons.chevron_left_rounded, color: pack.theme.glow),
            onTap: () => state._idea(pack.ideas[i], spot: i < 6 ? i : state.mySpot),
          ),
        ),
    ];
  }

  List<Widget> _wonders(BuildContext context) {
    final pack = state.pack;
    final pins = Uni.pins(state.world.id);
    final on = state.fx;
    return [
      const Text('روی هر شگفتی بزن تا در آسمان ظاهر شود؛ نگه داری = سنجاق همیشگی 📌', style: TextStyle(color: _soft, fontSize: 12)),
      const SizedBox(height: 8),
      for (final b in pack.beauties)
        Card(
          color: (on.contains(b.fx) || state.spotlight == b.fx) ? pack.theme.glow.withAlpha(40) : Colors.white.withAlpha(12),
          child: ListTile(
            leading: Text(b.emoji, style: const TextStyle(fontSize: 24)),
            title: Text(b.fa, style: const TextStyle(color: _ink, fontWeight: FontWeight.w800)),
            subtitle: Text('${b.en} – ${b.desc}', style: const TextStyle(color: _soft, fontSize: 11.5)),
            trailing: pins.contains(b.fx) ? const Icon(Icons.push_pin_rounded, color: _ink, size: 18) : null,
            onTap: () => state.summon(b),
            onLongPress: () async {
              await Uni.togglePin(state.world.id, b.fx);
              if (context.mounted) toast(context, pins.contains(b.fx) ? 'سنجاق برداشته شد' : '📌 «${b.fa}» همیشه در این جهان دیده می‌شود');
            },
          ),
        ),
    ];
  }

  List<Widget> _people(BuildContext context) {
    final pack = state.pack;
    final l = state.travellers;
    return [
      if (!Social.online) loginNotice(context),
      if (state.socialErr != null) InfoBox(state.socialErr!, color: kOrange),
      if (Social.online) ...[
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: Uni.invisible,
          onChanged: (v) async {
            await Uni.setInvisible(v);
            Social.enter(state.world.id, spot: state.mySpot);
            if (context.mounted) toast(context, v ? 'حالت نامرئی: دیگران تو را نمی‌بینند 🫥' : 'دیگران تو را در جهان‌ها می‌بینند 🟢');
          },
          title: const Text('حالت نامرئی', style: TextStyle(color: _ink)),
          subtitle: const Text('وقتی روشن است، در فهرست هم‌سفرها دیده نمی‌شوی', style: TextStyle(color: _soft, fontSize: 11.5)),
        ),
        Row(children: [
          Expanded(child: FilledButton.tonalIcon(onPressed: () => showRoomsSheet(context, pack, kind: pack.id == 'series' ? 'watch' : 'pod'), icon: const Icon(Icons.meeting_room_rounded), label: const Text('اتاق‌ها'))),
          const SizedBox(width: 8),
          Expanded(child: FilledButton.tonalIcon(onPressed: () => openBeacon(context, pack), icon: const Text('✋'), label: const Text('فانوس سؤال'))),
        ]),
        const SizedBox(height: 8),
        Text(l.isEmpty ? 'الان کس دیگری در ${state.world.fa} نیست. یک اتاق بساز تا بقیه بیایند!' : '${l.length} هم‌سفر در ${state.world.fa}:', style: const TextStyle(color: _ink, fontWeight: FontWeight.w800)),
        for (final t in l)
          Card(
            color: Colors.white.withAlpha(14),
            child: ListTile(
              leading: Text(t.avatar, style: const TextStyle(fontSize: 26)),
              title: Text('${t.name}${t.mentor ? ' 🎓' : ''}', style: const TextStyle(color: _ink, fontWeight: FontWeight.w800)),
              subtitle: Text('سطح ${t.levelName} • ${t.spot < pack.ideas.length ? pack.ideas[t.spot].fa : ''}', style: const TextStyle(color: _soft, fontSize: 12)),
              trailing: const Icon(Icons.more_horiz_rounded, color: _soft),
              onTap: () => showTravellerCard(context, t, pack),
            ),
          ),
      ],
    ];
  }

  List<Widget> _travel(BuildContext context) {
    final here = state.world.id;
    final links = state.pack.ideas.where((i) => i.action == 'travel').map((i) => i.arg).toSet();
    return [
      Row(children: [
        Expanded(child: FilledButton.tonalIcon(onPressed: () => showFriendsSheet(context, onJump: state._travel), icon: const Text('✨'), label: const Text('صورت فلکی دوستان'))),
        const SizedBox(width: 8),
        Expanded(child: FilledButton.tonalIcon(onPressed: () => showPassport(context), icon: const Text('🛂'), label: Text('گذرنامه (${Uni.passport.length})'))),
      ]),
      const SizedBox(height: 10),
      if (links.isNotEmpty) const Text('🌀 کرم‌چاله‌های این جهان', style: TextStyle(color: _ink, fontWeight: FontWeight.w900)),
      for (final id in links)
        if (worldById(id) != null)
          Card(
            color: Colors.white.withAlpha(16),
            child: ListTile(
              leading: SizedBox(width: 36, height: 36, child: BodyThumb(worldById(id)!.body, size: 36)),
              title: Text(worldById(id)!.fa, style: const TextStyle(color: _ink, fontWeight: FontWeight.w800)),
              subtitle: Text(worldById(id)!.blurb, style: const TextStyle(color: _soft, fontSize: 11.5)),
              trailing: const Icon(Icons.rocket_launch_rounded, color: _ink),
              onTap: () => state._travel(id),
            ),
          ),
      const SizedBox(height: 8),
      const Text('🚀 پرش به هر جهان', style: TextStyle(color: _ink, fontWeight: FontWeight.w900)),
      const SizedBox(height: 6),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final w in kWorlds)
          if (w.id != here)
            ActionChip(
              avatar: Icon(w.icon, size: 16, color: w.body.accent),
              label: Text('${w.fa}${Uni.stamped(w.id) ? '' : ' •'}'),
              onPressed: () => state._travel(w.id),
            ),
      ]),
      const SizedBox(height: 6),
      const Text('• یعنی هنوز به آن جهان سفر نکرده‌ای', style: TextStyle(color: _soft, fontSize: 11)),
    ];
  }
}

/// «گذرنامه‌ی کیهانی» – stamps of the worlds you visited.
Future<void> showPassport(BuildContext context) async {
  final p = Uni.passport;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      builder: (ctx, sc) => GridView.count(
        controller: sc,
        crossAxisCount: 3,
        padding: const EdgeInsets.all(14),
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        children: [
          for (final w in kWorlds)
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: p.containsKey(w.id) ? w.body.accent : Colors.white24, width: p.containsKey(w.id) ? 2 : 1),
                color: p.containsKey(w.id) ? w.body.accent.withAlpha(30) : Colors.transparent,
              ),
              padding: const EdgeInsets.all(6),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Opacity(opacity: p.containsKey(w.id) ? 1 : 0.3, child: SizedBox(width: 46, height: 46, child: BodyThumb(w.body, size: 46))),
                const SizedBox(height: 4),
                Text(w.fa, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                Text(p.containsKey(w.id) ? '✓ مهر خورده' : '🔒', style: const TextStyle(fontSize: 10.5)),
              ]),
            ),
        ],
      ),
    ),
  );
}
