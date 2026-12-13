import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import '../core/cloud.dart';
import '../core/store.dart';
import '../core/voice.dart';
import '../cosmos/cosmos_data.dart';
import '../cosmos/cosmos_render.dart';
import '../cosmos/cosmos_ui.dart';
import '../cosmos/galaxy_map.dart';
import '../groups/group_service.dart';
import '../series/series_data.dart';
import '../ui/common.dart';
import '../ui/space.dart';
import 'uni_ideas.dart';
import 'uni_social.dart';
import 'uni_state.dart';
import 'world_page.dart';
import 'world_play.dart';
import 'world_social_ui.dart';

// =====================================================================
//  Shavix 5.0 – «مارپیچ کهکشانی» (the learning helix) – the new home
//   • every section is a real celestial body on a glowing 3D double
//     ribbon that recedes into the depth of space; scroll / drag / wheel
//     spins the helix, the front world gets a gold progress ring
//   • moons orbit their planet (TPRS, games, listening, reading), the Sun
//     (classes) glows on the edge, deep-sky worlds wait at the far end
//   • live travellers per world, governors 👑, learning weather ⛈,
//     tonight's galaxy event 🌠, the word-of-the-day comet ☄️
//   • tap = fly to / land on a world, long press = radial menu
//   • chips: challenges · daily missions · galaxy events · friends ·
//     guide; the old orbital map stays one tap away
// =====================================================================

const _ink = Color(0xFFF1F0FF);
const _soft = Color(0xFFB9B8D8);
const _glass = Color(0xD90A0C1C);
const _gold = Color(0xFFFFC85A);

class HelixHome extends StatefulWidget {
  final void Function(int tab) goTab;
  const HelixHome({super.key, required this.goTab});
  @override
  State<HelixHome> createState() => _HelixHomeState();
}

class _Hit {
  final String id;
  final Offset p;
  final double r;
  const _Hit(this.id, this.p, this.r);
}

class _HelixHomeState extends State<HelixHome> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_onTick);
  final frame = ValueNotifier<int>(0);
  final frontN = ValueNotifier<String>('');
  void _syncFront() {
    final f = front;
    if (frontN.value != f) {
      frontN.value = f;
      HapticFeedback.selectionClick();
    }
  }

  final _focus = FocusNode();
  final hits = <_Hit>[];
  Offset cometHead = const Offset(-999, -999);

  double s = 0; // scroll position (index of the front world)
  double vel = 0;
  double t = 0;
  double? _target;
  Duration _last = Duration.zero;
  Map<String, WorldStat> stats = const {};
  Set<String> storms = const {};
  WWord wod = const WWord('', '');
  GalaxyEvent? event;
  Timer? _social;

  List<String> get order => kHelixOrder;
  String get front => order[s.round().clamp(0, order.length - 1)];

  @override
  void initState() {
    super.initState();
    stats = computeWorldStats();
    _cache();
    final saved = Store.p.getInt('helix_pos') ?? 2; // Earth first
    s = saved.clamp(0, order.length - 1).toDouble();
    frontN.value = front;
    Store.tick.addListener(_statsChanged);
    Groups.classes.addListener(_statsChanged);
    Uni.changed.addListener(_uniChanged);
    Space.animate.addListener(_kick);
    Social.counts.addListener(_kick);
    Social.governors.addListener(_kick);
    Cloud.state.addListener(_cloud);
    CosmoTex.prewarm([for (final w in kWorlds) w.body]);
    _cloud();
    _kick();
  }

  void _cloud() {
    _social?.cancel();
    if (Social.online) {
      Social.refreshStats();
      Social.refreshInbox();
      Social.watchInbox();
      _social = Timer.periodic(const Duration(seconds: 60), (_) {
        Social.refreshStats();
        Social.refreshInbox();
      });
    } else {
      Social.unwatchInbox();
      Social.counts.value = const {};
      Social.inbox.value = const [];
    }
  }

  // the helix is opaque: pause the theme backdrop behind it while visible
  bool _covering = false;
  void _setCover(bool v) {
    if (v == _covering) return;
    _covering = v;
    Space.covered.value += v ? 1 : -1;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _setCover(TickerMode.of(context));
  }

  @override
  void dispose() {
    _setCover(false);
    _social?.cancel();
    Store.tick.removeListener(_statsChanged);
    Groups.classes.removeListener(_statsChanged);
    Uni.changed.removeListener(_uniChanged);
    Space.animate.removeListener(_kick);
    Social.counts.removeListener(_kick);
    Social.governors.removeListener(_kick);
    Cloud.state.removeListener(_cloud);
    _ticker.dispose();
    frame.dispose();
    frontN.dispose();
    _snapT?.cancel();
    _focus.dispose();
    super.dispose();
  }

  void _statsChanged() {
    if (!mounted) return;
    setState(() {
      stats = computeWorldStats();
      _cache();
    });
    frame.value++;
  }

  void _uniChanged() {
    if (!mounted) return;
    _cache();
    _kick();
  }

  /// Things the painter needs that are too costly to compute per frame.
  void _cache() {
    storms = {for (final id in [...order, 'classes']) if (Uni.stormy(id, stats)) id};
    wod = Uni.wordOfDay();
    event = Uni.nextEvent;
  }

  bool get _moving => Space.animate.value || vel.abs() > 0.01 || _target != null;

  void _kick() {
    if (!mounted) return;
    if (!_ticker.isActive && _moving) {
      _last = Duration.zero;
      _ticker.start();
    }
    frame.value++;
  }

  void _onTick(Duration now) {
    final dt = _last == Duration.zero ? 0.016 : ((now - _last).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _last = now;
    if (Space.animate.value) t += dt;
    final tg = _target;
    if (tg != null) {
      s += (tg - s) * min(1.0, dt * 9);
      if ((tg - s).abs() < 0.002) {
        s = tg;
        _target = null;
        _saved();
      }
    } else if (vel.abs() > 0.01) {
      s = (s + vel * dt).clamp(-0.4, order.length - 0.6);
      vel *= pow(0.04, dt).toDouble();
      if (vel.abs() < 0.6) {
        vel = 0;
        _snap();
      }
    }
    _syncFront();
    frame.value++;
    if (!_moving) _ticker.stop();
  }

  void _snap() {
    _target = s.round().clamp(0, order.length - 1).toDouble();
    _kick();
  }

  void _saved() {
    Store.p.setInt('helix_pos', s.round().clamp(0, order.length - 1));
    if (mounted) setState(() {});
  }

  void goTo(String id) {
    final i = order.indexOf(id);
    if (i < 0) {
      _enter(id);
      return;
    }
    HapticFeedback.selectionClick();
    _target = i.toDouble();
    vel = 0;
    _kick();
  }

  void _enter(String id) => enterWorld(context, id, goTab: widget.goTab);

  // ------------------------------------------------------------ input
  String? _hitTest(Offset p) {
    if ((p - cometHead).distance < 30) return '__comet';
    String? best;
    var bd = 1e9;
    for (final h in hits) {
      final d = (h.p - p).distance - h.r;
      if (d < 16 && d < bd) {
        bd = d;
        best = h.id;
      }
    }
    return best;
  }

  void _tap(Offset p) {
    final id = _hitTest(p);
    if (id == null) return;
    if (id == '__comet') {
      _comet();
      return;
    }
    if (id == front || !order.contains(id)) {
      _enter(id);
    } else {
      goTo(id);
    }
  }

  void _comet() {
    final w = wod;
    Voice.say(w.en);
    showDialog<void>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('☄️ واژه‌ی روز'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(w.en, textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900)),
          Text(w.fa, style: const TextStyle(fontSize: 18)),
        ]),
        actions: [
          TextButton(onPressed: () => Voice.say(w.en), child: const Text('دوباره بشنو')),
          FilledButton(
              onPressed: () async {
                Navigator.pop(d);
                await Uni.countToday('comet');
              },
              child: const Text('یاد گرفتم')),
        ],
      ),
    );
  }

  Future<void> _radial(Offset p) async {
    final id = _hitTest(p);
    if (id == null || id == '__comet') return;
    final w = worldById(id);
    if (w == null) return;
    HapticFeedback.mediumImpact();
    final pack = packOf(id);
    final quick = pack.ideas.firstWhere((i) => i.action == 'quiz', orElse: () => pack.ideas.first);
    final worm = pack.ideas.where((i) => i.action == 'travel').map((i) => i.arg).firstWhere((_) => true, orElse: () => '');
    final items = <(String, String, VoidCallback)>[
      ('🛬', 'ورود', () => _enter(id)),
      ('⚡', 'درس سریع', () => push(context, QuizPage(pack: pack, mode: quick.action == 'quiz' ? 'quiz' : 'listen', title: '${w.fa} • درس سریع'))),
      ('👥', 'چه کسانی این‌جا هستند', () => pickTraveller(context, id, title: 'هم‌سفرهای ${w.fa}').then((t) {
            if (t != null && mounted) showTravellerCard(context, t, pack);
          })),
      ('💌', 'دعوت دوست', () => pickTraveller(context, id, title: 'چه کسی را برای مطالعه در ${w.fa} دعوت کنی؟').then((t) async {
            if (t == null) return;
            try {
              await Social.request(t.user, 'study', id);
              if (mounted) toast(context, 'دعوت برای ${t.name} فرستاده شد 📚');
            } catch (e) {
              if (mounted) toast(context, Social.errorFa(e));
            }
          })),
      if (worm.isNotEmpty && worldById(worm) != null) ('🌀', 'کرم‌چاله به ${worldById(worm)!.fa}', () => _enter(worm)),
      ('🎯', 'مأموریت‌ها', () => showMissionsSheet(context)),
    ];
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'menu',
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 160),
      pageBuilder: (ctx, a, b) {
        final size = MediaQuery.sizeOf(ctx);
        final c = Offset(p.dx.clamp(110.0, size.width - 110), p.dy.clamp(150.0, size.height - 200));
        const rr = 96.0;
        return Stack(children: [
          Positioned(
            left: c.dx - 60,
            top: c.dy - 20,
            width: 120,
            child: Text(w.fa, textAlign: TextAlign.center, style: const TextStyle(color: _ink, fontWeight: FontWeight.w900, fontSize: 15, decoration: TextDecoration.none, shadows: [Shadow(blurRadius: 8)])),
          ),
          for (var k = 0; k < items.length; k++)
            Positioned(
              left: c.dx + cos(-pi / 2 + k * 2 * pi / items.length) * rr - 38,
              top: c.dy + sin(-pi / 2 + k * 2 * pi / items.length) * rr - 30,
              width: 76,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(40),
                  onTap: () {
                    Navigator.pop(ctx);
                    items[k].$3();
                  },
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Container(
                      width: 46,
                      height: 46,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: _glass, border: Border.all(color: w.body.accent), boxShadow: [BoxShadow(color: w.body.accent.withAlpha(90), blurRadius: 14)]),
                      child: Text(items[k].$1, style: const TextStyle(fontSize: 20)),
                    ),
                    const SizedBox(height: 3),
                    Text(items[k].$2, maxLines: 2, textAlign: TextAlign.center, style: const TextStyle(color: _ink, fontSize: 10.5, fontWeight: FontWeight.w700)),
                  ]),
                ),
              ),
            ),
        ]);
      },
    );
  }

  KeyEventResult _key(FocusNode n, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.arrowRight) {
      goTo(order[min(order.length - 1, s.round() + 1)]);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowDown || k == LogicalKeyboardKey.arrowLeft) {
      goTo(order[max(0, s.round() - 1)]);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.enter) {
      _enter(front);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  // ------------------------------------------------------------ build
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: LayoutBuilder(builder: (context, cons) {
        final h = cons.maxHeight;
        return Stack(children: [
          Positioned.fill(
            child: Focus(
              focusNode: _focus,
              autofocus: true,
              onKeyEvent: _key,
              child: Listener(
                onPointerSignal: (e) {
                  if (e is PointerScrollEvent) {
                    _target = null;
                    s = (s + e.scrollDelta.dy / 260).clamp(-0.3, order.length - 0.7);
                    vel = 0;
                    _snapLater();
                    _syncFront();
                    frame.value++;
                  }
                },
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragStart: (_) {
                    _target = null;
                    vel = 0;
                  },
                  onVerticalDragUpdate: (d) {
                    // drag up = travel deeper into the helix
                    s = (s - d.delta.dy / (h * 0.2)).clamp(-0.4, order.length - 0.6);
                    _syncFront();
                    frame.value++;
                  },
                  onVerticalDragEnd: (d) {
                    vel = -d.velocity.pixelsPerSecond.dy / (h * 0.2);
                    if (vel.abs() < 0.6) {
                      _snap();
                    } else {
                      _kick();
                    }
                  },
                  onTapUp: (d) => _tap(d.localPosition),
                  onLongPressStart: (d) => _radial(d.localPosition),
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _HelixPainter(this, repaint: Listenable.merge([frame, CosmoTex.ready])),
                      size: Size.infinite,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(left: 0, right: 0, top: 0, child: SafeArea(bottom: false, child: _Header(state: this))),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 86),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      AnimatedBuilder(animation: Listenable.merge([frontN, Social.counts, Store.tick, Uni.changed]), builder: (_, __) => _FrontCard(state: this)),
                      const SizedBox(height: 8),
                      _Chips(state: this),
                      const SizedBox(height: 6),
                      const Text('برای پیمودن کهکشان بکش یا اسکرول کن 🚀 • نگه دار = منو', style: TextStyle(color: _soft, fontSize: 11.5)),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ]);
      }),
    );
  }

  Timer? _snapT;
  void _snapLater() {
    _snapT?.cancel();
    _snapT = Timer(const Duration(milliseconds: 180), _snap);
  }
}

// ------------------------------------------------------------------ header
class _Header extends StatelessWidget {
  final _HelixHomeState state;
  const _Header({required this.state});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
        valueListenable: Store.tick,
        builder: (context, _, __) {
          final goal = max(1, Store.dailyGoal);
          final today = Store.todayXp;
          final due = Store.dueIds().length;
          final pend = Store.pendingCount;
          final last = TvProgress.lastKey;
          return Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                GestureDetector(
                  onTap: () => state.widget.goTab(5),
                  child: CircleAvatar(radius: 22, backgroundColor: Colors.white12, child: Text(Store.avatar, style: const TextStyle(fontSize: 22))),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(Store.name.isEmpty ? 'کهکشان آموزش' : 'کهکشان ${Store.name}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _ink, fontWeight: FontWeight.w900, fontSize: 18)),
                    const Text('SHAVIX GALAXY', textDirection: TextDirection.ltr, style: TextStyle(color: Color(0xFF7FA6FF), fontWeight: FontWeight.w900, fontSize: 11, letterSpacing: 2)),
                  ]),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(color: _glass, borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white24)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
                    Text('${Store.xp} XP ⭐', textDirection: TextDirection.ltr, style: const TextStyle(color: _gold, fontWeight: FontWeight.w900, fontSize: 13)),
                    Text('🔥 ${Store.streak} • ⛽ ${(today * 100 ~/ goal).clamp(0, 999)}%', style: const TextStyle(color: _ink, fontSize: 11)),
                  ]),
                ),
                ValueListenableBuilder<List<WorldReq>>(
                  valueListenable: Social.inbox,
                  builder: (_, l, __) => IconButton(
                    tooltip: 'پیام‌ها و درخواست‌ها',
                    onPressed: () => push(context, const InboxPage()),
                    icon: Badge(isLabelVisible: l.isNotEmpty, label: Text('${l.length}'), child: const Icon(Icons.mail_rounded, color: _ink)),
                  ),
                ),
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert_rounded, color: _ink),
                  onSelected: (v) {
                    switch (v) {
                      case 'map':
                        Navigator.of(context).push(MaterialPageRoute<void>(
                            builder: (c) => GalaxyHome(goTab: (i) {
                                  Navigator.of(c).pop();
                                  state.widget.goTab(i);
                                })));
                        break;
                      case 'simple':
                        Store.setGalaxyView(false);
                        break;
                      case 'guide':
                        push(context, const GalaxyGuidePage());
                        break;
                      case 'passport':
                        showPassport(context);
                        break;
                      case 'rover':
                        _renameRover(context);
                        break;
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'guide', child: Text('📖 راهنمای کهکشان و همه‌ی امکانات')),
                    PopupMenuItem(value: 'passport', child: Text('🛂 گذرنامه‌ی کیهانی')),
                    PopupMenuItem(value: 'map', child: Text('🪐 نقشه‌ی مداری (نمای قبلی)')),
                    PopupMenuItem(value: 'rover', child: Text('🤖 نام همراه کوچک')),
                    PopupMenuItem(value: 'simple', child: Text('📋 نمای ساده (فهرستی)')),
                  ],
                ),
              ]),
              const SizedBox(height: 6),
              // floating widgets (from the orbit-tornado design)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  _Float('⭐', due == 0 ? 'مرور امروز ✓' : 'مرور امروز • $due کارت', () => state._enter('review')),
                  _Float('💠', pend == 0 ? 'تکلیفی نداری' : 'تکالیف • $pend', () => state._enter('mailbox')),
                  if (last != null) _Float('🎬', 'ادامه‌ی سینما', () => state.widget.goTab(2)),
                  if (Groups.badge > 0) _Float('☀️', 'کلاس • ${Groups.badge} تازه', () => state._enter('classes')),
                ]),
              ),
            ]),
          );
        },
      );
}

Future<void> _renameRover(BuildContext context) async {
  final c = TextEditingController(text: Uni.roverName);
  final v = await showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      title: const Text('🤖 نام همراه کوچک تو'),
      content: TextField(controller: c, maxLength: 16),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: const Text('انصراف')),
        FilledButton(onPressed: () => Navigator.pop(d, c.text), child: const Text('ذخیره')),
      ],
    ),
  );
  c.dispose();
  if (v != null) await Uni.setRoverName(v);
}

class _Float extends StatelessWidget {
  final String emoji, text;
  final VoidCallback onTap;
  const _Float(this.emoji, this.text, this.onTap);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsetsDirectional.only(end: 6),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(color: _glass, borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.white24)),
            child: Text('$emoji $text', style: const TextStyle(color: _ink, fontSize: 11.5, fontWeight: FontWeight.w700)),
          ),
        ),
      );
}

// ------------------------------------------------------------------ front card
class _FrontCard extends StatelessWidget {
  final _HelixHomeState state;
  const _FrontCard({required this.state});
  @override
  Widget build(BuildContext context) {
    final id = state.front;
    final w = worldById(id);
    if (w == null) return const SizedBox.shrink();
    final st = state.stats[id] ?? const WorldStat(0, 1, '');
    final live = Social.counts.value[id] ?? 0;
    final acc = w.body.accent;
    final first = !Uni.stamped(id);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(color: _glass, borderRadius: BorderRadius.circular(22), border: Border.all(color: acc.withAlpha(140)), boxShadow: [BoxShadow(color: acc.withAlpha(60), blurRadius: 24, spreadRadius: -6)]),
      child: Row(children: [
        Icon(w.icon, color: acc),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text('${w.fa} • ${w.body.en.replaceFirst('The ', '')}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _ink, fontWeight: FontWeight.w900, fontSize: 15)),
            Text(first ? 'سفرت را از این‌جا شروع کن ✨' : st.text, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _soft, fontSize: 11.5)),
            if (live > 0) Text('🟢 $live هم‌سفر همین الان این‌جا', style: TextStyle(color: acc, fontSize: 11, fontWeight: FontWeight.w800)),
          ]),
        ),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: acc, foregroundColor: Colors.black),
          onPressed: () => state._enter(id),
          icon: const Icon(Icons.rocket_launch_rounded, size: 18),
          label: Text(first ? 'فرود' : 'ورود', style: const TextStyle(fontWeight: FontWeight.w900)),
        ),
      ]),
    );
  }
}

// ------------------------------------------------------------------ chips
class _Chips extends StatelessWidget {
  final _HelixHomeState state;
  const _Chips({required this.state});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
        valueListenable: Uni.changed,
        builder: (context, _, __) {
          final ms = Uni.missionsToday();
          final done = ms.where(Uni.missionClaimed).length;
          final ch = Uni.kChallenges.where((c) => !Uni.challengeClaimed(c)).length;
          final e = Uni.nextEvent;
          final mins = e.start.difference(DateTime.now()).inMinutes;
          final when = e.live ? 'زنده!' : (mins < 60 ? '$mins دقیقه دیگر' : '${(mins / 60).round()} ساعت دیگر');
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(children: [
              _Chip('🏆', 'چالش‌ها', '$ch فعال', () => showMissionsSheet(context)),
              _Chip('📋', 'مأموریت‌های روزانه', '$done/${ms.length} انجام شد', () => showMissionsSheet(context)),
              _Chip('🎉', 'رویداد کهکشان', '${worldById(e.worldId)?.fa ?? ''} • $when', () => state.goTo(e.worldId)),
              _Chip('✨', 'دوستان', '${Uni.friends.length} ستاره', () => showFriendsSheet(context, onJump: state._enter)),
              _Chip('📖', 'راهنما', '۲۰ امکان + ۱۰ ارتباط', () => push(context, const GalaxyGuidePage())),
            ]),
          );
        },
      );
}

class _Chip extends StatelessWidget {
  final String emoji, title, sub;
  final VoidCallback onTap;
  const _Chip(this.emoji, this.title, this.sub, this.onTap);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsetsDirectional.only(end: 8),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(color: _glass, borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.white24)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(emoji, style: const TextStyle(fontSize: 20)),
              const SizedBox(width: 6),
              Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(title, style: const TextStyle(color: _ink, fontWeight: FontWeight.w900, fontSize: 12)),
                Text(sub, style: const TextStyle(color: _soft, fontSize: 10.5)),
              ]),
            ]),
          ),
        ),
      );
}

// ------------------------------------------------------------------ painter
class _Star {
  final double x, y, d, r, p;
  const _Star(this.x, this.y, this.d, this.r, this.p);
}

class _HelixPainter extends CustomPainter {
  final _HelixHomeState s;
  _HelixPainter(this.s, {super.repaint});

  static final List<_Star> _stars = () {
    final r = Random(777);
    return List.generate(380, (_) => _Star(r.nextDouble(), r.nextDouble(), 0.02 + r.nextDouble() * 0.12, 0.3 + pow(r.nextDouble(), 5).toDouble() * 2.2, r.nextDouble() * 6.28));
  }();

  static final Map<String, TextPainter> _tp = {};
  static TextPainter _text(String key, String text, TextStyle st, {TextDirection dir = TextDirection.rtl}) {
    final k = '$key|$text|${st.fontSize}|${st.color.hashCode}';
    final old = _tp[k];
    if (old != null) return old;
    if (_tp.length > 400) _tp.clear();
    final tp = TextPainter(text: TextSpan(text: text, style: st), textDirection: dir, maxLines: 1)..layout();
    _tp[k] = tp;
    return tp;
  }

  // helix geometry -------------------------------------------------
  static const double _k = 0.40; // depth falloff
  static const double _turn = 1.9; // radians per world

  ({Offset p, double sc, double z}) at(Size size, double u) {
    final w = size.width, h = size.height;
    final yFront = h * 0.66, yTop = h * 0.19;
    double y, sc;
    if (u >= 0) {
      final e = exp(-u * _k);
      y = yTop + (yFront - yTop) * e;
      sc = e;
    } else {
      y = yFront - u * h * 0.32;
      sc = 1 - u * 0.9;
    }
    final th = u * _turn + 0.7;
    final rad = w * 0.27 * (0.25 + 0.75 * min(1.0, sc));
    final x = w * 0.5 + sin(th) * rad;
    return (p: Offset(x, y), sc: sc, z: cos(th));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    if (w <= 0 || h <= 0) return;
    final t = s.t;
    final order = s.order;
    // ---- deep sky
    canvas.drawRect(Offset.zero & size, Paint()..shader = ui.Gradient.linear(Offset.zero, Offset(w * 0.3, h), const [Color(0xFF020309), Color(0xFF070B22), Color(0xFF03030A)], const [0, 0.55, 1]));
    for (final n in const [(Offset(0.15, 0.3), 0.6, Color(0xFF5B3BD0)), (Offset(0.9, 0.55), 0.7, Color(0xFF1E6FD0)), (Offset(0.3, 0.8), 0.5, Color(0xFFB0307A)), (Offset(0.8, 0.15), 0.45, Color(0xFF11A39A))]) {
      final o = Offset(n.$1.dx * w, n.$1.dy * h + s.s * 6);
      final r = n.$2 * max(w, h);
      canvas.drawCircle(o, r, Paint()..shader = ui.Gradient.radial(o, r, [n.$3.withAlpha(44), n.$3.withAlpha(0)])..blendMode = BlendMode.screen);
    }
    Sky.milkyWay(canvas, size, t, opacity: 0.6);
    final sp = Paint();
    for (final st in _stars) {
      final y = ((st.y * h * 1.2 + s.s * st.d * h) % (h * 1.2)) - h * 0.1;
      final tw = 0.7 + 0.3 * sin(t * 1.5 + st.p);
      sp.color = Colors.white.withAlpha((255 * tw * (0.35 + 0.65 * min(1.0, st.r / 1.4))).round().clamp(20, 255));
      canvas.drawCircle(Offset(st.x * w, y), st.r, sp);
    }

    // ---- the Sun (classes) on the left edge
    final sunP = Offset(-w * 0.06, h * 0.42);
    final sunR = w * 0.2;
    final sun = Cosmos.body('sun');
    CosmoPaint.star(canvas, sun, sunP, sunR * 0.55, t, detail: true, spikes: true);
    s.hits.clear();
    s.hits.add(_Hit('classes', sunP + Offset(sunR * 0.35, 0), sunR * 0.55));
    _label(canvas, sunP + Offset(sunR * 0.55 + 6, -sunR * 0.75), 'classes', 'کلاس‌ها', 'Sun', null, left: false, scale: 0.9, acc: const Color(0xFFFFB547));

    // ---- ribbons (two strands like the reference)
    final n = order.length;
    for (final strand in const [0.0, 0.42]) {
      final pts = <({Offset p, double sc})>[];
      for (var u = -0.9; u <= n - s.s + 0.2; u += 0.06) {
        final a = at(size, u);
        final th = u * _turn + 0.7 + strand;
        final rad = w * 0.27 * (0.25 + 0.75 * min(1.0, a.sc));
        pts.add((p: Offset(w * 0.5 + sin(th) * rad, a.p.dy + 18 * a.sc), sc: a.sc));
      }
      final col = strand == 0 ? _gold : const Color(0xFF7FC8FF);
      for (var i = 1; i < pts.length; i++) {
        final a = pts[i - 1], b = pts[i];
        final sc = min(1.4, b.sc);
        final alpha = (40 + 180 * min(1.0, sc)).round().clamp(0, 230);
        canvas.drawLine(
            a.p,
            b.p,
            Paint()
              ..strokeWidth = 1.2 + 5 * sc
              ..strokeCap = StrokeCap.round
              ..color = col.withAlpha((alpha * 0.35).round())
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4));
        canvas.drawLine(
            a.p,
            b.p,
            Paint()
              ..strokeWidth = 0.8 + 1.6 * sc
              ..strokeCap = StrokeCap.round
              ..color = col.withAlpha(alpha));
      }
    }

    // ---- worlds, back to front
    final items = <(int, double)>[];
    for (var i = 0; i < n; i++) {
      final u = i - s.s;
      if (u < -1.1 || u > n) continue;
      items.add((i, u));
    }
    items.sort((a, b) => b.$2.compareTo(a.$2));
    final frontId = s.front;
    final event = s.event ?? Uni.nextEvent;
    final worldHits = <_Hit>[];
    for (final it in items) {
      final id = order[it.$1];
      final gw = worldById(id);
      if (gw == null) continue;
      final a = at(size, it.$2);
      final b = gw.body;
      final m = min(w, h);
      final f = (gw.size / 50).clamp(0.55, 1.25);
      var r = m * 0.15 * f * a.sc;
      if (b.isLuminous && b.kind != BodyKind.star) r *= 1.15;
      if (b.kind == BodyKind.star) r = max(6.0, m * 0.04 * a.sc);
      if (r < 2) continue;
      final p = a.p;
      final fade = it.$2 < 0 ? (1 + it.$2).clamp(0.0, 1.0) : 1.0;
      if (fade <= 0.02) continue;
      if (fade < 1) canvas.saveLayer(null, Paint()..color = Colors.white.withAlpha((255 * fade).round()));
      final st = s.stats[id];
      final prog = (st?.value ?? 0).clamp(0.0, 1.0);
      final isFront = id == frontId;
      // aura
      if (b.isSphere) {
        canvas.drawCircle(p, r * 1.9, Paint()..shader = ui.Gradient.radial(p, r * 1.9, [b.accent.withAlpha((30 + 90 * prog).round()), b.accent.withAlpha(0)], const [0.45, 1])..blendMode = BlendMode.screen);
      }
      CosmoPaint.body(canvas, b, p, r, t, light: sunP - p, detail: r > 40, moonPhase: b.id == 'moon' ? Cosmos.moonPhase() : null);
      // moons of this planet
      final moons = kHelixMoons[id] ?? const <String>[];
      for (var k = 0; k < moons.length; k++) {
        final mw = worldById(moons[k]);
        if (mw == null) continue;
        final ang = t * 0.35 + k * 2.4 + it.$1;
        final mp = p + Offset(cos(ang) * r * 1.75, sin(ang) * r * 0.75);
        final mr = max(4.0, r * 0.24);
        CosmoPaint.body(canvas, mw.body, mp, mr, t, light: sunP - mp, detail: false);
        if (a.sc > 0.45) _label(canvas, mp + Offset(mr + 4, -mr - 6), moons[k], mw.fa, '', s.stats[moons[k]], left: false, scale: 0.72, acc: mw.body.accent, small: true);
        worldHits.add(_Hit(moons[k], mp, mr + 6));
      }
      // progress ring
      final ringR = b.look.rings ? r * 2.15 : r + 7 * a.sc + 2;
      final ring = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = isFront ? 4 : 2;
      ring.color = Colors.white.withAlpha(isFront ? 50 : 22);
      canvas.drawCircle(p, ringR, ring);
      if (prog > 0.001) {
        ring.shader = ui.Gradient.sweep(p, [_gold, Colors.white, _gold], const [0, 0.5, 1], TileMode.clamp, -pi / 2, 3 * pi / 2);
        canvas.drawArc(Rect.fromCircle(center: p, radius: ringR), -pi / 2, 2 * pi * prog, false, ring);
        ring.shader = null;
      }
      if (isFront) {
        final pulse = ringR + 8 + 3 * sin(t * 3);
        canvas.drawCircle(
            p,
            pulse,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.2
              ..color = _gold.withAlpha(150));
        final pct = _text('pct$id', '${(prog * 100).round()}%', const TextStyle(fontFamily: 'AppFont', color: _ink, fontWeight: FontWeight.w900, fontSize: 15), dir: TextDirection.ltr);
        pct.paint(canvas, p + Offset(-ringR - pct.width - 10, -pct.height / 2));
      }
      // weather / event / governor marks
      if (s.storms.contains(id)) {
        final tp = _text('storm', '⛈', const TextStyle(fontSize: 18));
        tp.paint(canvas, p + Offset(r * 0.6, -r - tp.height));
      }
      if (event.worldId == id) _eventShower(canvas, p, r, t, event.live);
      // label
      final leftSide = p.dx > w * 0.5;
      _label(canvas, leftSide ? p + Offset(-ringR - 8, -14 * a.sc - 8) : p + Offset(ringR + 8, -14 * a.sc - 8), id, gw.fa, b.en.replaceFirst('The ', '').toUpperCase(), st,
          left: leftSide, scale: (0.65 + 0.45 * min(1.0, a.sc)).clamp(0.6, 1.1), acc: b.accent, live: Social.counts.value[id] ?? 0, crown: Social.governors.value.containsKey(id));
      if (fade < 1) canvas.restore();
      worldHits.add(_Hit(id, p, max(r, 18)));
    }
    // front-most first
    s.hits.addAll(worldHits.reversed);

    // ---- word-of-the-day comet
    final cyc = (t * 0.045) % 1.0;
    final head = Offset(w * (1.15 - cyc * 1.4), h * (0.12 + cyc * 0.1));
    final tail = head + Offset(w * 0.18, -h * 0.03);
    canvas.drawLine(
        head,
        tail,
        Paint()
          ..strokeWidth = 5
          ..strokeCap = StrokeCap.round
          ..shader = ui.Gradient.linear(head, tail, [const Color(0xEEFFFFFF), const Color(0x0087CEFF)]));
    canvas.drawCircle(head, 3.2, Paint()..color = Colors.white);
    final wtp = _text('comet', '☄️ ${s.wod.en}', const TextStyle(fontFamily: 'AppFont', color: _ink, fontSize: 11.5, fontWeight: FontWeight.w800), dir: TextDirection.ltr);
    wtp.paint(canvas, head + const Offset(-10, 8));
    s.cometHead = head;
  }

  void _eventShower(Canvas c, Offset p, double r, double t, bool live) {
    final paint = Paint()
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    final n = live ? 6 : 2;
    for (var i = 0; i < n; i++) {
      final ph = ((t * 0.5 + i / n) % 1);
      final start = p + Offset(r * 2.2 - ph * r * 3, -r * 2 + ph * r * 1.6) + Offset(i * 9.0, 0);
      final end = start + Offset(r * 0.5, -r * 0.3);
      paint.shader = ui.Gradient.linear(start, end, [Colors.white.withAlpha((230 * (1 - ph)).round()), Colors.white.withAlpha(0)]);
      c.drawLine(start, end, paint);
    }
  }

  void _label(Canvas c, Offset anchor, String id, String fa, String en, WorldStat? st, {required bool left, required double scale, required Color acc, int live = 0, bool crown = false, bool small = false}) {
    final title = _text('t$id', '${crown ? '👑 ' : ''}$fa', TextStyle(fontFamily: 'AppFont', color: _ink, fontWeight: FontWeight.w900, fontSize: 14 * scale, shadows: const [Shadow(blurRadius: 6, color: Colors.black)]));
    final sub = en.isEmpty ? null : _text('e$id', en, TextStyle(fontFamily: 'AppFont', color: acc, fontWeight: FontWeight.w800, fontSize: 10 * scale, letterSpacing: 0.8, shadows: const [Shadow(blurRadius: 4, color: Colors.black)]), dir: TextDirection.ltr);
    final pct = st == null || small ? null : _text('p$id', '${(st.value.clamp(0.0, 1.0) * 100).round()}%', TextStyle(fontFamily: 'AppFont', color: _ink, fontSize: 9.5 * scale, fontWeight: FontWeight.w800), dir: TextDirection.ltr);
    final liveT = live > 0 ? _text('l$id', '$live نفر اینجا', TextStyle(fontFamily: 'AppFont', color: const Color(0xFF7DFFB0), fontSize: 9.5 * scale, fontWeight: FontWeight.w800)) : null;
    double y = anchor.dy;
    double xFor(double width) => left ? anchor.dx - width : anchor.dx;
    title.paint(c, Offset(xFor(title.width), y));
    y += title.height;
    if (sub != null) {
      sub.paint(c, Offset(xFor(sub.width), y));
      y += sub.height + 2;
    }
    var x = xFor(0);
    for (final chip in [pct, liveT]) {
      if (chip == null) continue;
      final rw = chip.width + 10;
      final rx = left ? x - rw : x;
      final rr = RRect.fromRectAndRadius(Rect.fromLTWH(rx, y, rw, chip.height + 4), const Radius.circular(6));
      c.drawRRect(rr, Paint()..color = const Color(0xB0101426));
      c.drawRRect(
          rr,
          Paint()
            ..style = PaintingStyle.stroke
            ..color = Colors.white24);
      chip.paint(c, Offset(rx + 5, y + 2));
      x = left ? rx - 4 : rx + rw + 4;
    }
  }

  @override
  bool shouldRepaint(covariant _HelixPainter old) => false;
}

// =====================================================================
//  GalaxyGuidePage – every feature, every social idea, every world
// =====================================================================
class GalaxyGuidePage extends StatelessWidget {
  const GalaxyGuidePage({super.key});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('راهنمای کهکشان')),
      body: ListView(padding: const EdgeInsets.all(14), children: [
        const InfoBox('هر بخش اپ یک جهان واقعی است. روی مارپیچ بکش، روی جهان بزن تا فرود بیایی؛ در هر جهان ۶ کمپ، ۱۵ شگفتی زنده، ۱۰ ایده‌ی ویژه و هم‌سفرهای واقعی منتظرت هستند.'),
        const SectionTitle('🌌 ۲۰ امکان کهکشان'),
        for (final f in kGlobalFeatures) ListTile(leading: Text(f.emoji, style: const TextStyle(fontSize: 24)), title: Text(f.fa), subtitle: Text(f.desc)),
        const SectionTitle('🤝 ۱۰ راه ارتباط و سفر'),
        for (final f in kSocialIdeas) ListTile(leading: Text(f.emoji, style: const TextStyle(fontSize: 24)), title: Text(f.fa), subtitle: Text(f.desc)),
        const SectionTitle('🪐 جهان‌ها'),
        for (final w in kWorlds)
          ExpansionTile(
            leading: SizedBox(width: 36, height: 36, child: BodyThumb(w.body, size: 36)),
            title: Text('${w.fa} • ${w.body.en}'),
            subtitle: Text(packOf(w.id).theme.ambientFa, maxLines: 2),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const Text('✨ ۱۵ شگفتی', style: TextStyle(fontWeight: FontWeight.w900)),
                  for (final b in packOf(w.id).beauties) Text('${b.emoji} ${b.fa} (${b.en}) – ${b.desc}', style: const TextStyle(height: 1.7, fontSize: 12.5)),
                  const SizedBox(height: 8),
                  const Text('🧪 ۱۰ ایده‌ی ویژه', style: TextStyle(fontWeight: FontWeight.w900)),
                  for (final i in packOf(w.id).ideas) Text('${i.emoji} ${i.fa} – ${i.desc}', style: const TextStyle(height: 1.7, fontSize: 12.5)),
                  const SizedBox(height: 12),
                ]),
              ),
            ],
          ),
      ]),
    );
  }
}

