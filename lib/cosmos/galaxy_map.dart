import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import '../core/store.dart';
import '../core/voice.dart';
import '../data/content.dart';
import '../data/grammar_data.dart';
import '../data/roleplay_data.dart';
import '../data/vocab.dart';
import '../groups/group_service.dart';
import '../groups/group_ui.dart';
import '../groups/share.dart' show hubPage;
import '../series/series_data.dart';
import '../ui/achievements.dart';
import '../ui/common.dart';
import '../ui/labs_v3.dart';
import '../ui/mailbox.dart';
import '../ui/placement.dart';
import '../ui/vocab_ui.dart';
import 'cosmos_data.dart';
import 'cosmos_render.dart';
import 'cosmos_ui.dart';

// =====================================================================
//  Shavix 4.2 – «کهکشان آموزش» (the learning galaxy)
//   Every part of the app is a real celestial body you fly between:
//     ☀️ the Sun        → کلاس‌ها (the community that lights everything)
//     ☿ Mercury        → دکتر لهجه       ♀ Venus   → گفتن
//     🌍 Earth          → واژگان  (🌙 Moon → داستان TPRS)
//     ♂ Mars           → نوشتن
//     ♃ Jupiter        → گرامر   (Io → بازی‌ها, Europa → شنیدن)
//     ♄ Saturn         → سینما   (Titan → خواندن)
//     ⛢ Uranus         → همه‌ی مهارت‌ها و آزمون‌ها
//     ♆ Neptune        → نقش‌آفرینی       ♇ Pluto → آزمون تعیین سطح
//     ✦ Polaris        → مرور امروز      ✦ Sirius → تکالیف
//     🌌 Andromeda      → آزمایشگاه‌ها    ☁ Orion Nebula → اطلس واقعی کیهان
//     ● Sagittarius A* → افتخارات
//   Real lighting from the Sun (terminator, atmosphere, rings), parallax
//   star layers and nebulae, progress rings + an aura that grows with
//   your progress on each world, real astronomy facts and English words
//   of every body (BodyPage). Built on the existing cosmos renderer.
//   Pan / pinch / mouse-wheel / keyboard; every flight is short (≤ 420 ms)
//   and can be skipped with a tap.
// =====================================================================

const double _tilt = 0.58; // viewing angle of the orbital plane
const _ink = Color(0xFFF1F0FF);
const _soft = Color(0xFFB9B8D8);
const _glass = Color(0xD90A0C1C);

class GalaxyWorld {
  final String id, fa, en, bodyId, blurb;
  final IconData icon;
  final double orbit, angle, speed, size;
  final String? parent;
  final Offset? fixed; // deep-sky objects: fixed position in plane units
  const GalaxyWorld(this.id, this.fa, this.en, this.bodyId, this.icon, this.blurb, {this.orbit = 0, this.angle = 0, this.speed = 0, this.size = 30, this.parent, this.fixed});
  Body get body => Cosmos.body(bodyId);
  bool get isMoon => parent != null;
}

const kWorlds = <GalaxyWorld>[
  GalaxyWorld('classes', 'کلاس‌ها', 'Classes', 'sun', Icons.groups_rounded, 'گفتگو با استاد و هم‌کلاسی‌ها، تکلیف، کلاس زنده', size: 110),
  GalaxyWorld('accent', 'دکتر لهجه', 'Accent Clinic', 'mercury', Icons.healing_rounded, 'W/V، TH، تکیه و صداهای سخت', orbit: 250, angle: 2.5, speed: 0.012, size: 24),
  GalaxyWorld('speaking', 'گفتن', 'Speaking', 'venus', Icons.mic_rounded, 'سایه‌خوانی، مصاحبه، زبان‌پیچ', orbit: 360, angle: -0.55, speed: 0.008, size: 38),
  GalaxyWorld('vocab', 'واژگان', 'Vocabulary', 'earth', Icons.style_rounded, '۶ کتاب، لغات تصویری، مرور فاصله‌دار', orbit: 510, angle: 0.95, speed: 0.006, size: 44),
  GalaxyWorld('tprs', 'داستان TPRS', 'Stories', 'moon', Icons.auto_stories_rounded, 'داستان با پرسش چرخشی و بازگویی', orbit: 92, angle: 1.0, speed: 0.06, size: 13, parent: 'vocab'),
  GalaxyWorld('writing', 'نوشتن', 'Writing', 'mars', Icons.edit_rounded, 'تله فینگلیش، ترجمه، تعمیرگاه جمله', orbit: 670, angle: 3.7, speed: 0.0048, size: 33),
  GalaxyWorld('grammar', 'گرامر', 'Grammar', 'jupiter', Icons.account_tree_rounded, 'گرامر به فارسی با آزمونک', orbit: 900, angle: -1.95, speed: 0.0034, size: 86),
  GalaxyWorld('games', 'بازی‌ها', 'Games', 'io', Icons.sports_esports_rounded, 'رگبار، حدس کلمه، باران کلمات', orbit: 150, angle: 0.4, speed: 0.05, size: 13, parent: 'grammar'),
  GalaxyWorld('listening', 'شنیدن', 'Listening', 'europa', Icons.headphones_rounded, 'دیکته، اعداد، نردبان سرعت', orbit: 200, angle: 3.3, speed: 0.04, size: 13, parent: 'grammar'),
  GalaxyWorld('series', 'سینما', 'Cinema', 'saturn', Icons.movie_filter_rounded, 'سریال و فیلم با زیرنویس دوزبانه', orbit: 1160, angle: 0.32, speed: 0.0026, size: 76),
  GalaxyWorld('reading', 'خواندن', 'Reading', 'titan', Icons.menu_book_rounded, 'داستان تعاملی، تندخوانی', orbit: 185, angle: 2.2, speed: 0.035, size: 16, parent: 'series'),
  GalaxyWorld('skills', 'مهارت‌ها و آزمون‌ها', 'All Skills', 'uranus', Icons.extension_rounded, 'آزمون جامع و همه‌ی مهارت‌ها', orbit: 1360, angle: -0.95, speed: 0.0019, size: 50),
  GalaxyWorld('roleplay', 'نقش‌آفرینی', 'Role-play', 'neptune', Icons.theater_comedy_rounded, '۴۰ مأموریت واقعی در ۸ دنیا', orbit: 1520, angle: 2.25, speed: 0.0016, size: 48),
  GalaxyWorld('placement', 'تعیین سطح', 'Placement', 'pluto', Icons.psychology_alt_rounded, 'آزمون ۸ دقیقه‌ای تعیین سطح', orbit: 1740, angle: -2.65, speed: 0.0012, size: 13),
  GalaxyWorld('review', 'مرور امروز', 'Daily Review', 'polaris', Icons.replay_rounded, 'ستاره‌ی راهنما: کارت‌هایی که امروز نوبتشان است', size: 20, fixed: Offset(-1250, -980)),
  GalaxyWorld('mailbox', 'تکالیف', 'Homework', 'sirius', Icons.mark_email_unread_rounded, 'تکالیف، آزمون‌ها و پیام صوتی استاد', size: 20, fixed: Offset(-1850, -160)),
  GalaxyWorld('labs', 'آزمایشگاه‌ها', 'Labs', 'andromeda', Icons.science_rounded, 'کهکشان حافظه، کپسول زمان، میدان مناظره', size: 360, fixed: Offset(2350, -1150)),
  GalaxyWorld('atlas', 'اطلس کیهان', 'Cosmic Atlas', 'orion', Icons.travel_explore_rounded, '۲۶ جرم واقعی با اطلاعات نجومی و واژه‌های انگلیسی', size: 340, fixed: Offset(-2250, 820)),
  GalaxyWorld('achievements', 'افتخارات', 'Achievements', 'sgra', Icons.emoji_events_rounded, 'نشان‌ها و رتبه‌ی تو', size: 64, fixed: Offset(1950, 1180)),
];

GalaxyWorld? worldById(String id) {
  for (final w in kWorlds) {
    if (w.id == id) return w;
  }
  return null;
}

/// Progress of one world (computed once per Store.tick, not per frame).
class WorldStat {
  final double value; // 0..1
  final int level;
  final String text;
  const WorldStat(this.value, this.level, this.text);
}

WorldStat _xpStat(int xp, String unit) {
  final l = sqrt(max(0, xp) / 60.0);
  final lvl = l.floor();
  return WorldStat(l - lvl, lvl + 1, 'سطح ${lvl + 1} • $xp $unit');
}

Map<String, WorldStat> computeWorldStats() {
  final out = <String, WorldStat>{};
  try {
    var total = 0;
    for (final b in Vocab.mainBookIds) {
      total += Vocab.books[b].length;
    }
    final learned = Store.learnedCount;
    out['vocab'] = WorldStat(total == 0 ? 0 : learned / total, 1 + (learned ~/ 150), '$learned واژه • ${Store.masteredCount} 💎');
    final st = Content.stories.length;
    final tp = Store.doneCount('tprs_');
    out['tprs'] = WorldStat(st == 0 ? 0 : tp / st, 1 + tp, '$tp از $st داستان');
    final rd = Store.doneCount('read_');
    out['reading'] = WorldStat(st == 0 ? 0 : min(1.0, rd / st), 1 + rd, '$rd از $st متن');
    final gr = Store.doneCount('gram_');
    out['grammar'] = WorldStat(kGrammar.isEmpty ? 0 : gr / kGrammar.length, 1 + gr, '$gr از ${kGrammar.length} درس');
    out['listening'] = _xpStat(Store.skillXp('listening'), 'XP');
    out['speaking'] = _xpStat(Store.skillXp('speaking'), 'XP');
    out['writing'] = _xpStat(Store.skillXp('writing'), 'XP');
    out['games'] = _xpStat(Store.skillXp('games'), 'XP');
    out['accent'] = _xpStat(Store.skillXp('speaking') ~/ 2 + Store.count('accent'), 'XP');
    final badges = TvProgress.totalBadges();
    final s = _xpStat(badges * 30, '');
    out['series'] = WorldStat(s.value, s.level, '$badges نشان • ${TvProgress.completedClips()} صحنه کامل');
    final rpDone = kRoleplays.where((r) => (Store.p.getInt('rp3_best_${r.id}') ?? -1) >= 0).length;
    out['roleplay'] = WorldStat(kRoleplays.isEmpty ? 0 : rpDone / kRoleplays.length, 1 + rpDone ~/ 5, '$rpDone از ${kRoleplays.length} مأموریت');
    out['skills'] = _xpStat(Store.xp, 'XP کل');
    out['placement'] = Store.placed ? WorldStat((Store.level + 1) / 6, Store.level + 1, 'سطح ${Store.levelName(Store.level)}') : const WorldStat(0, 1, 'هنوز انجام نشده');
    final due = Store.dueIds().where((e) => Vocab.byId.containsKey(e)).length;
    out['review'] = WorldStat(due == 0 ? 1 : max(0.0, 1 - due / 60), 1, due == 0 ? 'همه‌ی مرورها انجام شد ✓' : '$due کارت منتظر مرور');
    final pend = Store.pendingCount;
    out['mailbox'] = WorldStat(pend == 0 ? 1 : 0.25, 1, pend == 0 ? 'تکلیف انجام‌نشده‌ای نداری' : '$pend تکلیف منتظر توست');
    final cls = Groups.classes.value.length;
    out['classes'] = WorldStat(min(1.0, cls / 3), max(1, cls), cls == 0 ? 'به یک کلاس بپیوند' : '$cls کلاس${Groups.badge > 0 ? ' • ${Groups.badge} تازه' : ''}');
    final ab = allBadges();
    final got = ab.where((b) => b.unlocked).length;
    out['achievements'] = WorldStat(ab.isEmpty ? 0 : got / ab.length, 1 + got, '$got از ${ab.length} نشان');
    out['atlas'] = WorldStat(Cosmos.visited.length / Cosmos.bodies.length, 1 + Cosmos.visited.length ~/ 5, '${Cosmos.visited.length} از ${Cosmos.bodies.length} جرم کاوش‌شده');
    out['labs'] = _xpStat(Store.count('sessions') * 10, 'XP');
  } catch (_) {}
  return out;
}

/// v5.0: opens the real section page of a world (shared by the orbital
/// map, the learning helix and the world surfaces).
void openGalaxySection(BuildContext context, String id, void Function(int tab) goTab) {
  final w = worldById(id);
  if (w == null) return;
  Widget? page;
  switch (w.id) {
    case 'classes':
      page = const ClassesHome();
      break;
    case 'vocab':
      goTab(1);
      return;
    case 'series':
      goTab(2);
      return;
    case 'skills':
      goTab(3);
      return;
    case 'placement':
      page = const PlacementTest();
      break;
    case 'review':
      final ids = Store.dueIds().where((e) => Vocab.byId.containsKey(e)).take(60).toList();
      if (ids.isEmpty) {
        toast(context, 'امروز کارتی برای مرور نمانده ✓ از سیاره‌ی واژگان درس تازه بگیر.');
        return;
      }
      page = FlashcardsPage(title: 'مرور امروز', words: [for (final i in ids) Vocab.byId[i]!]);
      break;
    case 'mailbox':
      page = const MailboxPage();
      break;
    case 'labs':
      page = const _LabsPage();
      break;
    case 'atlas':
      page = const CosmosExplorer();
      break;
    case 'achievements':
      page = const AchievementsPage();
      break;
    default:
      page = hubPage(w.id);
  }
  if (page != null) push(context, page);
}

// =====================================================================
class GalaxyHome extends StatefulWidget {
  final void Function(int tab) goTab;
  const GalaxyHome({super.key, required this.goTab});
  @override
  State<GalaxyHome> createState() => _GalaxyHomeState();
}

class _GalaxyHomeState extends State<GalaxyHome> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_onTick);
  final ValueNotifier<int> frame = ValueNotifier<int>(0);
  final _focus = FocusNode();
  final hits = <(String, Offset, double)>[];

  Offset cam = Offset.zero;
  double zoom = 0.25;
  double t = 0;
  Duration _last = Duration.zero;
  bool _sized = false;
  Size _size = Size.zero;

  // flight
  String? selected;
  bool flying = false, follow = false;
  double _flyT = 0;
  Offset _fromCam = Offset.zero;
  double _fromZoom = 1, _toZoom = 1;
  static const _flyDur = 0.42;

  // gestures
  Offset _startCam = Offset.zero, _startFocal = Offset.zero;
  double _startZoom = 1;
  Offset vel = Offset.zero;

  Map<String, WorldStat> stats = const {};

  @override
  void initState() {
    super.initState();
    stats = computeWorldStats();
    Store.tick.addListener(_statsChanged);
    Groups.classes.addListener(_statsChanged);
    Space.animate.addListener(_kick);
    CosmoTex.prewarm([for (final w in kWorlds) w.body]);
    _kick();
  }

  // the map is opaque: pause the theme backdrop behind it while visible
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
    Store.tick.removeListener(_statsChanged);
    Groups.classes.removeListener(_statsChanged);
    Space.animate.removeListener(_kick);
    _ticker.dispose();
    frame.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _statsChanged() {
    if (!mounted) return;
    setState(() => stats = computeWorldStats());
    frame.value++;
  }

  bool get _moving => Space.animate.value || flying || vel.distance > 4;

  void _kick() {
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
    if (flying) {
      _flyT += dt / _flyDur;
      final p = Curves.easeOutCubic.transform(_flyT.clamp(0.0, 1.0));
      final target = _targetCam(selected);
      cam = Offset.lerp(_fromCam, target, p)!;
      zoom = _fromZoom + (_toZoom - _fromZoom) * p;
      if (_flyT >= 1) {
        flying = false;
        follow = true;
      }
    } else if (follow && selected != null) {
      cam = _targetCam(selected);
    } else if (vel.distance > 4) {
      cam += vel * dt;
      vel *= pow(0.03, dt).toDouble();
    }
    frame.value++;
    if (!_moving) _ticker.stop();
  }

  // ------------------------------------------------------------ geometry
  Offset planePos(GalaxyWorld w) {
    final f = w.fixed;
    if (f != null) return f;
    final a = w.angle + t * w.speed;
    final p = w.parent == null ? null : worldById(w.parent!);
    final base = p == null ? Offset.zero : planePos(p);
    return base + Offset(cos(a) * w.orbit, sin(a) * w.orbit * _tilt);
  }

  Offset _targetCam(String? id) {
    final w = id == null ? null : worldById(id);
    if (w == null) return cam;
    // keep the body above the info card
    return planePos(w) + Offset(0, (_size.height * 0.16) / max(0.05, _toZoom));
  }

  double _zoomFor(GalaxyWorld w) {
    final m = min(_size.width, _size.height);
    final want = w.body.isLuminous && w.body.kind != BodyKind.star ? m * 0.36 : (w.id == 'classes' ? m * 0.16 : (w.isMoon ? m * 0.07 : m * 0.12));
    return (want / w.size).clamp(0.08, 2.4);
  }

  void _fitAll() {
    final m = min(_size.width, _size.height);
    zoom = ((m * 0.5) / 760).clamp(0.08, 1.0);
    cam = Offset(0, m * 0.06 / zoom);
  }

  void select(String? id, {bool fly = true}) {
    HapticFeedback.selectionClick();
    setState(() => selected = id);
    follow = false;
    if (id == null || !fly) {
      _kick();
      return;
    }
    final w = worldById(id)!;
    _fromCam = cam;
    _fromZoom = zoom;
    _toZoom = _zoomFor(w);
    _flyT = 0;
    flying = true;
    vel = Offset.zero;
    _kick();
  }

  void _skipFlight() {
    if (!flying) return;
    _flyT = 1;
  }

  // ------------------------------------------------------------ navigation
  void open(GalaxyWorld w) => openGalaxySection(context, w.id, widget.goTab);

  // ------------------------------------------------------------ input
  String? _hitTest(Offset p) {
    String? best;
    var bd = 1e9;
    for (final h in hits) {
      final d = (h.$2 - p).distance - max(h.$3, 14.0);
      if (d < 22 && d < bd) {
        bd = d;
        best = h.$1;
      }
    }
    return best;
  }

  void _zoomAt(Offset focal, double factor) {
    final c = _size.center(Offset.zero);
    final before = cam + (focal - c) / zoom;
    zoom = (zoom * factor).clamp(0.06, 2.4);
    cam = before - (focal - c) / zoom;
    follow = false;
    flying = false;
    frame.value++;
  }

  KeyEventResult _key(FocusNode n, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    const step = 90.0;
    if (k == LogicalKeyboardKey.arrowLeft) cam += Offset(-step / zoom, 0);
    if (k == LogicalKeyboardKey.arrowRight) cam += Offset(step / zoom, 0);
    if (k == LogicalKeyboardKey.arrowUp) cam += Offset(0, -step / zoom);
    if (k == LogicalKeyboardKey.arrowDown) cam += Offset(0, step / zoom);
    if (k == LogicalKeyboardKey.equal || k == LogicalKeyboardKey.numpadAdd) _zoomAt(_size.center(Offset.zero), 1.2);
    if (k == LogicalKeyboardKey.minus || k == LogicalKeyboardKey.numpadSubtract) _zoomAt(_size.center(Offset.zero), 1 / 1.2);
    if (k == LogicalKeyboardKey.tab) {
      final i = selected == null ? -1 : kWorlds.indexWhere((w) => w.id == selected);
      select(kWorlds[(i + 1) % kWorlds.length].id);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.enter && selected != null) {
      open(worldById(selected!)!);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.escape && selected != null) {
      select(null);
      return KeyEventResult.handled;
    }
    follow = false;
    frame.value++;
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final sel = selected == null ? null : worldById(selected!);
    return Scaffold(
      backgroundColor: Colors.black,
      body: LayoutBuilder(builder: (context, cons) {
        _size = Size(cons.maxWidth, cons.maxHeight);
        if (!_sized && _size.width > 0) {
          _sized = true;
          _fitAll();
        }
        return Stack(children: [
          Positioned.fill(
            child: Focus(
              focusNode: _focus,
              autofocus: true,
              onKeyEvent: _key,
              child: Listener(
                onPointerDown: (_) {
                  _skipFlight();
                  if (!_focus.hasFocus) _focus.requestFocus();
                },
                onPointerSignal: (e) {
                  if (e is PointerScrollEvent) _zoomAt(e.localPosition, e.scrollDelta.dy > 0 ? 1 / 1.12 : 1.12);
                },
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onScaleStart: (d) {
                    _startCam = cam;
                    _startZoom = zoom;
                    _startFocal = d.localFocalPoint;
                    vel = Offset.zero;
                  },
                  onScaleUpdate: (d) {
                    final c = _size.center(Offset.zero);
                    if (d.pointerCount > 1 || (d.scale - 1).abs() > 0.01) {
                      final anchor = _startCam + (_startFocal - c) / _startZoom;
                      zoom = (_startZoom * d.scale).clamp(0.06, 2.4);
                      cam = anchor - (d.localFocalPoint - c) / zoom;
                    } else {
                      cam = _startCam - (d.localFocalPoint - _startFocal) / zoom;
                    }
                    if ((d.localFocalPoint - _startFocal).distance > 6) {
                      follow = false;
                      flying = false;
                    }
                    frame.value++;
                  },
                  onScaleEnd: (d) {
                    if (d.pointerCount == 0 && !flying && !follow) {
                      vel = -d.velocity.pixelsPerSecond / zoom;
                      _kick();
                    }
                  },
                  onTapUp: (d) {
                    final id = _hitTest(d.localPosition);
                    if (id == null) {
                      if (selected != null) select(null);
                    } else if (id == selected && !flying) {
                      open(worldById(id)!);
                    } else {
                      select(id);
                    }
                  },
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _GalaxyPainter(this, repaint: Listenable.merge([frame, CosmoTex.ready])),
                      size: Size.infinite,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(left: 0, right: 0, top: 0, child: SafeArea(bottom: false, child: _TopBar(goTab: widget.goTab, onFit: () => setState(() {
                  selected = null;
                  follow = false;
                  _fitAll();
                  frame.value++;
                })))),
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
                    constraints: const BoxConstraints(maxWidth: 620),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 160),
                        switchInCurve: Curves.easeOut,
                        transitionBuilder: (c, a) => FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: const Offset(0, 0.08), end: Offset.zero).animate(a), child: c)),
                        child: sel == null ? const SizedBox(key: ValueKey('none')) : _WorldCard(key: ValueKey(sel.id), w: sel, stat: stats[sel.id], onOpen: () => open(sel), onClose: () => select(null)),
                      ),
                      const SizedBox(height: 8),
                      _JumpBar(selected: selected, stats: stats, onPick: select),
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
}

class _LabsPage extends StatelessWidget {
  const _LabsPage();
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('آزمایشگاه‌ها')),
        body: ListView(padding: const EdgeInsets.all(16), children: const [LabsV3Section()]),
      );
}

// ---------------------------------------------------------------- overlays
class _TopBar extends StatelessWidget {
  final void Function(int) goTab;
  final VoidCallback onFit;
  const _TopBar({required this.goTab, required this.onFit});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
        valueListenable: Store.tick,
        builder: (context, _, __) {
          final goal = max(1, Store.dailyGoal);
          final today = Store.todayXp;
          return Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Row(children: [
              GestureDetector(
                onTap: () => goTab(5),
                child: CircleAvatar(radius: 21, backgroundColor: Colors.white12, child: Text(Store.avatar, style: const TextStyle(fontSize: 22))),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(Store.name.isEmpty ? 'کهکشان آموزش تو' : 'کهکشان ${Store.name}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _ink, fontWeight: FontWeight.w900, fontSize: 15.5)),
                  Text('${Store.levelName(Store.level)} • 🔥 ${Store.streak} • امروز $today/$goal XP', maxLines: 1, style: const TextStyle(color: _soft, fontSize: 11.5)),
                ]),
              ),
              SizedBox(
                width: 34,
                height: 34,
                child: CircularProgressIndicator(value: (today / goal).clamp(0.0, 1.0), strokeWidth: 4, backgroundColor: Colors.white12, color: const Color(0xFFFFD166)),
              ),
              IconButton(tooltip: 'نمای کامل کهکشان', onPressed: onFit, icon: const Icon(Icons.center_focus_strong_rounded, color: _ink)),
              const GalaxyViewToggle(compact: true),
            ]),
          );
        },
      );
}

/// «نمای کهکشانی / ساده» – instant switch of the home screen.
class GalaxyViewToggle extends StatelessWidget {
  final bool compact;
  const GalaxyViewToggle({super.key, this.compact = false});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: Store.galaxyView,
        builder: (context, on, _) {
          if (compact) {
            return IconButton(
              tooltip: on ? 'نمای ساده' : 'نمای کهکشانی',
              onPressed: () => Store.setGalaxyView(!on),
              icon: Icon(on ? Icons.view_agenda_rounded : Icons.public_rounded, color: on ? _ink : null),
            );
          }
          return SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: on,
            onChanged: Store.setGalaxyView,
            secondary: const Text('🪐', style: TextStyle(fontSize: 22)),
            title: const Text('نمای کهکشانی صفحه‌ی خانه'),
            subtitle: Text(on ? 'هر بخش برنامه یک سیاره است؛ خاموش = نمای ساده' : 'نمای ساده (فهرستی) فعال است'),
          );
        },
      );
}

class _WorldCard extends StatelessWidget {
  final GalaxyWorld w;
  final WorldStat? stat;
  final VoidCallback onOpen, onClose;
  const _WorldCard({super.key, required this.w, required this.stat, required this.onOpen, required this.onClose});

  @override
  Widget build(BuildContext context) {
    final b = w.body;
    final day = Store.today();
    final fact = b.facts.isEmpty ? null : b.facts[day % b.facts.length];
    final wonder = b.wondersFa.isEmpty ? '' : b.wondersFa[day % b.wondersFa.length];
    final word = Cosmos.wordOfDay(b);
    final s = stat ?? const WorldStat(0, 1, '');
    final acc = b.accent;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: _glass,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: acc.withAlpha(120)),
        boxShadow: [BoxShadow(color: acc.withAlpha(70), blurRadius: 30, spreadRadius: -6)],
      ),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          SizedBox(width: 54, height: 54, child: BodyThumb(b, size: 54)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(w.icon, color: acc, size: 18),
                const SizedBox(width: 6),
                Flexible(child: Text(w.fa, style: const TextStyle(color: _ink, fontWeight: FontWeight.w900, fontSize: 17))),
              ]),
              Text('${b.en} • ${b.kindFa}', textDirection: TextDirection.rtl, style: TextStyle(color: acc, fontSize: 12, fontWeight: FontWeight.w700)),
              Text(w.blurb, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _soft, fontSize: 11.5)),
            ]),
          ),
          IconButton(onPressed: onClose, icon: const Icon(Icons.close_rounded, color: _soft)),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(value: s.value.clamp(0.0, 1.0), minHeight: 7, backgroundColor: Colors.white12, color: acc),
            ),
          ),
          const SizedBox(width: 8),
          Text('Lv ${s.level}', textDirection: TextDirection.ltr, style: TextStyle(color: acc, fontWeight: FontWeight.w900, fontSize: 12)),
        ]),
        const SizedBox(height: 4),
        Text(s.text, style: const TextStyle(color: _ink, fontSize: 12.5, fontWeight: FontWeight.w700)),
        if (fact != null) ...[
          const SizedBox(height: 6),
          Text('🔭 ${fact.label}: ${fact.value}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _soft, fontSize: 12)),
        ],
        if (wonder.isNotEmpty) Text('✦ $wonder', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _soft, fontSize: 11.5, height: 1.5)),
        const SizedBox(height: 6),
        InkWell(
          onTap: () => Voice.say(word.en),
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(children: [
              Icon(Icons.volume_up_rounded, size: 16, color: acc),
              const SizedBox(width: 6),
              Text(word.en, textDirection: TextDirection.ltr, style: TextStyle(color: acc, fontWeight: FontWeight.w900)),
              const SizedBox(width: 6),
              Flexible(child: Text('• ${word.fa}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _soft, fontSize: 12))),
            ]),
          ),
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: acc, foregroundColor: Colors.black, minimumSize: const Size.fromHeight(44)),
              onPressed: onOpen,
              icon: const Icon(Icons.rocket_launch_rounded, size: 18),
              label: Text('ورود به ${w.fa}', style: const TextStyle(fontWeight: FontWeight.w900)),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: _ink, side: BorderSide(color: acc.withAlpha(140)), minimumSize: const Size(0, 44)),
            onPressed: () => openBody(context, b),
            icon: const Icon(Icons.travel_explore_rounded, size: 18),
            label: Text(b.en.replaceFirst('The ', '')),
          ),
        ]),
      ]),
    );
  }
}

class _JumpBar extends StatelessWidget {
  final String? selected;
  final Map<String, WorldStat> stats;
  final void Function(String) onPick;
  const _JumpBar({required this.selected, required this.stats, required this.onPick});
  @override
  Widget build(BuildContext context) => SizedBox(
        height: 40,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
          for (final w in kWorlds)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => onPick(w.id),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                  decoration: BoxDecoration(
                    color: selected == w.id ? w.body.accent.withAlpha(90) : _glass,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: w.body.accent.withAlpha(selected == w.id ? 220 : 70)),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(w.icon, size: 15, color: w.body.accent),
                    const SizedBox(width: 5),
                    Text(w.fa, style: const TextStyle(color: _ink, fontSize: 12, fontWeight: FontWeight.w700)),
                  ]),
                ),
              ),
            ),
        ]),
      );
}

// ---------------------------------------------------------------- painter
class _BgStar {
  final double x, y, depth, r, phase;
  final Color c;
  const _BgStar(this.x, this.y, this.depth, this.r, this.phase, this.c);
}

class _GalaxyPainter extends CustomPainter {
  final _GalaxyHomeState s;
  _GalaxyPainter(this.s, {super.repaint});

  static final List<_BgStar> _stars = () {
    final r = Random(4242);
    const cols = [Color(0xFF9DB4FF), Color(0xFFC6D6FF), Color(0xFFF2F4FF), Color(0xFFFFF4E6), Color(0xFFFFDDB4), Color(0xFFFFC08A)];
    return List.generate(420, (i) {
      final mag = pow(r.nextDouble(), 5).toDouble();
      return _BgStar(r.nextDouble(), r.nextDouble(), 0.04 + r.nextDouble() * 0.22, 0.35 + mag * 2.0, r.nextDouble() * 6.28, cols[r.nextInt(cols.length)]);
    });
  }();

  static const _nebulae = <(Offset, double, Color)>[
    (Offset(-1500, -700), 1300.0, Color(0xFF5B3BD0)),
    (Offset(1700, 900), 1500.0, Color(0xFF1E6FD0)),
    (Offset(-300, 1500), 1100.0, Color(0xFFB0307A)),
    (Offset(1200, -1400), 1000.0, Color(0xFF11A39A)),
  ];

  static final Map<String, TextPainter> _labels = {};

  static TextPainter _label(String key, String fa, String sub, bool sel, Color acc) {
    final k = '$key|$sub|$sel';
    final old = _labels[k];
    if (old != null) return old;
    if (_labels.length > 200) _labels.clear();
    final tp = TextPainter(
      textAlign: TextAlign.center,
      textDirection: TextDirection.rtl,
      text: TextSpan(children: [
        TextSpan(text: fa, style: TextStyle(fontFamily: 'AppFont', fontSize: sel ? 13.5 : 12, fontWeight: FontWeight.w900, color: sel ? Colors.white : const Color(0xE6FFFFFF), shadows: const [Shadow(blurRadius: 6, color: Colors.black)])),
        if (sub.isNotEmpty) TextSpan(text: '\n$sub', style: TextStyle(fontFamily: 'AppFont', fontSize: 9.5, fontWeight: FontWeight.w700, color: acc.withAlpha(230), shadows: const [Shadow(blurRadius: 4, color: Colors.black)])),
      ]),
    )..layout();
    _labels[k] = tp;
    return tp;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    if (w <= 0 || h <= 0) return;
    final c = size.center(Offset.zero);
    final z = s.zoom;
    final t = s.t;
    Offset toScreen(Offset p) => (p - s.cam) * z + c;

    // ---- deep sky
    canvas.drawRect(Offset.zero & size, Paint()..shader = ui.Gradient.linear(Offset.zero, Offset(w * 0.4, h), const [Color(0xFF020309), Color(0xFF060A1C), Color(0xFF03030A)], const [0, 0.55, 1]));
    for (final n in _nebulae) {
      final p = (n.$1 - s.cam) * (z * 0.45) + c;
      final r = n.$2 * z * 0.45 + min(w, h) * 0.35;
      if (p.dx + r < 0 || p.dx - r > w || p.dy + r < 0 || p.dy - r > h) continue;
      canvas.drawCircle(p, r, Paint()..shader = ui.Gradient.radial(p, r, [n.$3.withAlpha(46), n.$3.withAlpha(14), n.$3.withAlpha(0)], const [0, 0.45, 1])..blendMode = BlendMode.screen);
    }
    Sky.milkyWay(canvas, size, t, opacity: 0.55);
    final sp = Paint();
    final glow = Paint()..blendMode = BlendMode.screen;
    for (final st in _stars) {
      final px = ((st.x * w * 1.2 - s.cam.dx * z * st.depth) % (w * 1.2)) - w * 0.1;
      final py = ((st.y * h * 1.2 - s.cam.dy * z * st.depth) % (h * 1.2)) - h * 0.1;
      final tw = 0.75 + 0.25 * sin(t * 1.7 + st.phase);
      sp.color = st.c.withAlpha((255 * tw * (0.4 + 0.6 * min(1.0, st.r / 1.4))).round().clamp(18, 255));
      final o = Offset(px, py);
      canvas.drawCircle(o, st.r, sp);
      if (st.r > 1.55) {
        glow.shader = ui.Gradient.radial(o, st.r * 5, [st.c.withAlpha((80 * tw).round()), st.c.withAlpha(0)]);
        canvas.drawCircle(o, st.r * 5, glow);
        glow.shader = null;
      }
    }

    // ---- orbits
    final sun = toScreen(Offset.zero);
    final orbitPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final sel = s.selected;
    for (final wd in kWorlds) {
      if (wd.fixed != null || wd.orbit <= 0) continue;
      final parent = wd.parent == null ? null : worldById(wd.parent!);
      final center = parent == null ? sun : toScreen(s.planePos(parent));
      final rx = wd.orbit * z, ry = wd.orbit * _tilt * z;
      if (rx < 4) continue;
      final isSel = sel == wd.id;
      orbitPaint
        ..color = (isSel ? wd.body.accent.withAlpha(150) : Colors.white.withAlpha(parent == null ? 30 : 22))
        ..strokeWidth = isSel ? 1.6 : 1;
      canvas.drawOval(Rect.fromCenter(center: center, width: rx * 2, height: ry * 2), orbitPaint);
    }

    // ---- bodies (back to front)
    final items = <(GalaxyWorld, Offset, double, double)>[];
    for (final wd in kWorlds) {
      final pp = s.planePos(wd);
      final sc = toScreen(pp);
      final minR = wd.isMoon ? 5.0 : (wd.fixed != null ? (wd.body.kind == BodyKind.star ? 3.0 : 18.0) : 8.0);
      final r = max(wd.size * z, minR);
      final cull = r * (wd.body.isLuminous ? 4 : 2.5) + 60;
      if (sc.dx < -cull || sc.dx > w + cull || sc.dy < -cull || sc.dy > h + cull) continue;
      items.add((wd, sc, r, pp.dy));
    }
    items.sort((a, b) => a.$4.compareTo(b.$4));
    s.hits.clear();
    for (final it in items) {
      final wd = it.$1, p = it.$2, r = it.$3;
      final b = wd.body;
      final st = s.stats[wd.id];
      final prog = (st?.value ?? 0).clamp(0.0, 1.0);
      final acc = b.accent;
      final isSel = sel == wd.id;
      // aura grows with the progress on this world
      if (b.isSphere) {
        final ar = r * (1.9 + prog * 0.6);
        canvas.drawCircle(p, ar, Paint()..shader = ui.Gradient.radial(p, ar, [acc.withAlpha((30 + 110 * prog).round()), acc.withAlpha(0)], const [0.45, 1])..blendMode = BlendMode.screen);
      }
      switch (b.kind) {
        case BodyKind.star:
          CosmoPaint.star(canvas, b, p, wd.id == 'classes' ? r * 0.5 : r * 0.35, t, detail: r > 30, spikes: true);
          break;
        case BodyKind.nebula:
          CosmoPaint.nebula(canvas, b, p, r, t, opacity: 0.85);
          break;
        case BodyKind.galaxy:
          CosmoPaint.galaxy(canvas, b, p, r, t, opacity: 0.9);
          break;
        case BodyKind.blackHole:
          CosmoPaint.blackHole(canvas, b, p, r * 0.6, t, detail: r > 40);
          break;
        default:
          CosmoPaint.sphere(canvas, b, p, r, t, light: sun - p, detail: r > 48);
      }
      // progress ring
      final ringR = b.look.rings ? r * 2.25 : (b.kind == BodyKind.star ? (wd.id == 'classes' ? r * 0.75 : r * 0.9 + 8) : (b.isLuminous ? r * 0.75 : r + 7));
      final ring = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = isSel ? 3.4 : 2.4
        ..strokeCap = StrokeCap.round;
      ring.color = Colors.white.withAlpha(isSel ? 50 : 26);
      canvas.drawCircle(p, ringR, ring);
      if (prog > 0.001) {
        ring.shader = ui.Gradient.sweep(p, [acc, Colors.white, acc], const [0, 0.5, 1], TileMode.clamp, -pi / 2, 3 * pi / 2);
        canvas.drawArc(Rect.fromCircle(center: p, radius: ringR), -pi / 2, 2 * pi * prog, false, ring);
        ring.shader = null;
      }
      if (isSel) {
        final pulse = ringR + 6 + 2.5 * sin(t * 4 + 1);
        canvas.drawCircle(
            p,
            pulse,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.2
              ..color = acc.withAlpha(170));
        // your little ship orbiting the world you are visiting
        final a = t * 1.6;
        final ship = p + Offset(cos(a) * (pulse + 8), sin(a) * (pulse + 8) * 0.7);
        canvas.drawCircle(ship, 6, Paint()..shader = ui.Gradient.radial(ship, 6, [Colors.white.withAlpha(220), acc.withAlpha(0)])..blendMode = BlendMode.screen);
        canvas.drawCircle(ship, 1.8, Paint()..color = Colors.white);
      }
      // label
      final showLabel = !wd.isMoon || z > 0.32 || isSel || r >= 7;
      if (showLabel) {
        final tp = _label(wd.id, wd.fa, isSel || z > 0.45 ? (st?.text ?? '') : 'Lv ${st?.level ?? 1}', isSel, acc);
        tp.paint(canvas, p + Offset(-tp.width / 2, ringR + 6));
      }
      s.hits.add((wd.id, p, max(r, ringR * 0.8)));
    }
    // front-most first for hit testing
    final rev = s.hits.reversed.toList();
    s.hits
      ..clear()
      ..addAll(rev);
  }

  @override
  bool shouldRepaint(covariant _GalaxyPainter old) => false;
}
