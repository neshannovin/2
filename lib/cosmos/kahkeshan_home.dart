import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import '../core/cloud.dart';
import '../core/store.dart';
import '../core/voice.dart';
import '../data/vocab.dart';
import '../groups/dm.dart';
import '../groups/group_service.dart';
import '../groups/social_hub.dart';
import '../ui/common.dart';
import '../universe/helix_home.dart';
import '../universe/world_page.dart' show enterWorld;
import 'cosmos_data.dart';
import 'cosmos_render.dart';
import 'cosmos_ui.dart';
import 'galaxy_map.dart';
import 'memory_sky.dart';
import 'night_voyage.dart';
import 'sky_engine.dart';

// =====================================================================
//  Shavix 6.0 – «کهکشان» (Kahkeshan) – the new home, rebuilt from zero
//   • a real 3D solar system with a perspective camera: drag = orbit the
//     camera (yaw / pitch), pinch / wheel / +- = zoom, inertia, auto-drift
//   • the sky is a true celestial sphere (stars + Milky Way band) that
//     turns with the camera; an asteroid belt between Mars and Jupiter
//   • tap a world = smooth flight that frames its sunlit side and follows
//     it; tap again (or Enter) = land; long press = land directly
//   • smart «مأموریت بعدی» (next mission): due reviews → homework →
//     placement → your weakest skill; red badges on worlds that need you
//   • world card: progress, level, a real fact, the word of the day
//     (tap to hear), prev / next, land / open lesson / 🔭 astronomy page
//   • search sheet for every world, keyboard (arrows, +/-, Tab, Enter,
//     Esc, /), screen-reader labels, reduced-motion support
//   • battery friendly: paints by repaint only, stops its ticker when
//     still, and pauses the theme backdrop while visible
//  7.0 adds: «آسمان حافظه» (memory stars, constellations, living sky,
//   time-box), «سفر شبانه» (10-minute cinematic route), the space-fox
//   companion, progress-as-music, glass + gyroscope parallax and the
//   «پاتوق» social hub (class + private chats, calls, fellow learners).
// =====================================================================

const _ink = Color(0xFFF1F0FF);
const _soft = Color(0xFFB9B8D8);
const _glass = Color(0xE00A0C1C);
const _gold = Color(0xFFFFC85A);
const _alert = Color(0xFFFF4D6D);
const double _bodyK = 1.5; // world units -> rendered radius factor
const double _minDist = 110, _maxDist = 12000;

class _V3 {
  final double x, y, z;
  const _V3(this.x, this.y, this.z);
  static const zero = _V3(0, 0, 0);
  _V3 operator +(_V3 o) => _V3(x + o.x, y + o.y, z + o.z);
  static _V3 lerp(_V3 a, _V3 b, double p) => _V3(a.x + (b.x - a.x) * p, a.y + (b.y - a.y) * p, a.z + (b.z - a.z) * p);
}

/// Projected point: screen position, scale (px per world unit), depth.
class _P {
  final Offset o;
  final double s, d;
  const _P(this.o, this.s, this.d);
}

/// The camera for one frame (trig precomputed).
class _Cam {
  final double cy, sy, cp, sp, focal, dist;
  final Offset c;
  final _V3 tg;
  _Cam(double yaw, double pitch, this.dist, this.focal, this.c, this.tg)
      : cy = cos(yaw),
        sy = sin(yaw),
        cp = cos(pitch),
        sp = sin(pitch);

  _P? world(_V3 w) {
    final px = w.x - tg.x, py = w.y - tg.y, pz = w.z - tg.z;
    final x1 = px * cy - pz * sy;
    final z1 = px * sy + pz * cy;
    final y2 = py * cp - z1 * sp;
    final depth = dist + py * sp + z1 * cp;
    if (depth < 40) return null;
    final s = focal / depth;
    return _P(c + Offset(x1 * s, y2 * s), s, depth);
  }

  /// A direction on the celestial sphere (infinitely far away).
  Offset? sky(double x, double y, double z) {
    final x1 = x * cy - z * sy;
    final z1 = x * sy + z * cy;
    final y2 = y * cp - z1 * sp;
    final z2 = y * sp + z1 * cp;
    if (z2 < 0.1) return null;
    final k = focal * 0.9 / z2;
    return c + Offset(x1 * k, y2 * k);
  }
}

class _Hit {
  final String id;
  final Offset p;
  final double r;
  const _Hit(this.id, this.p, this.r);
}

typedef _Mission = ({String id, String title, String sub});

// =====================================================================
class KahkeshanHome extends StatefulWidget {
  final void Function(int tab) goTab;
  const KahkeshanHome({super.key, required this.goTab});
  @override
  State<KahkeshanHome> createState() => _KState();
}

class _KState extends State<KahkeshanHome> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_onTick);
  final frame = ValueNotifier<int>(0);
  final _focus = FocusNode();
  final hits = <_Hit>[];

  Map<String, WorldStat> stats = const {};
  Map<String, int> alerts = const {};
  _Mission? mission;

  // camera
  double t = 0, yaw = 0.35, pitch = 0.62, dist = 4200;
  _V3 target = _V3.zero;
  double cyFrac = 0.47;
  Size size = Size.zero;
  bool _sized = false;
  Duration _last = Duration.zero;
  double _idle = 99;
  bool hint = false;
  bool _reduce = false;

  // flight
  String? selected;
  bool flying = false;
  double _flyT = 0;
  double _fYaw = 0, _fPitch = 0, _fDist = 1, _tYaw = 0, _tPitch = 0, _tDist = 1;
  _V3 _fTarget = _V3.zero;
  _V3? _fixedTarget;
  static const _flyDur = 0.62;

  // gestures
  double _sYaw = 0, _sPitch = 0, _sDist = 1;
  Offset _sFocal = Offset.zero;
  double yawVel = 0;

  double get focal => min(size.width, size.height) * 1.05;
  double get _cyTarget => selected == null ? 0.47 : 0.33;
  _Cam cam() => _Cam(yaw + _tilt.dx * 0.06, (pitch + _tilt.dy * 0.04).clamp(0.06, 1.42), dist, focal, Offset(size.width / 2, size.height * cyFrac), target);

  @override
  void initState() {
    super.initState();
    _refresh();
    hint = !(Store.p.getBool('k6_hint') ?? false);
    Store.tick.addListener(_statsChanged);
    Groups.classes.addListener(_statsChanged);
    Space.animate.addListener(_kick);
    CosmoTex.prewarm([for (final w in kWorlds) w.body]);
    Tilt.start();
    Tilt.offset.addListener(_tilted);
    SkySound.init();
    SkySound.play();
    if (Cloud.signedIn || Dm.threads.value.isNotEmpty) Dm.refreshInbox().catchError((_) => 0);
    _kick();
  }

  // gyroscope parallax: a gentle camera sway that follows the phone
  Offset _tilt = Offset.zero;
  void _tilted() {
    if (_reduce || !mounted) return;
    _tilt = Tilt.offset.value;
    if (!_ticker.isActive) frame.value++;
  }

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
    _reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  }

  @override
  void dispose() {
    Tilt.offset.removeListener(_tilted);
    Tilt.stop();
    _setCover(false);
    Store.tick.removeListener(_statsChanged);
    Groups.classes.removeListener(_statsChanged);
    Space.animate.removeListener(_kick);
    _ticker.dispose();
    frame.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _refresh() {
    stats = computeWorldStats();
    var due = 0, pend = 0, gb = 0;
    try {
      due = Store.dueIds().where((e) => Vocab.byId.containsKey(e)).length;
    } catch (_) {}
    try {
      pend = Store.pendingCount;
    } catch (_) {}
    try {
      gb = Groups.badge;
    } catch (_) {}
    alerts = {if (due > 0) 'review': due, if (pend > 0) 'mailbox': pend, if (gb > 0) 'classes': gb};
    mission = _nextMission(due, pend);
  }

  _Mission _nextMission(int due, int pend) {
    if (due > 0) return (id: 'review', title: 'مرور امروز', sub: '$due کارت منتظر مرور توست');
    if (pend > 0) return (id: 'mailbox', title: 'تکالیف', sub: '$pend تکلیف انجام‌نشده داری');
    if (!Store.placed) return (id: 'placement', title: 'آزمون تعیین سطح', sub: '۸ دقیقه؛ مسیرت را دقیق می‌کند');
    const core = ['vocab', 'grammar', 'listening', 'speaking', 'reading', 'writing', 'tprs', 'series'];
    var best = core[Store.today() % core.length];
    var bv = 9.0;
    for (final id in core) {
      final v = stats[id]?.value ?? 0;
      if (v < bv - 0.02) {
        bv = v;
        best = id;
      }
    }
    final w = worldById(best)!;
    return (id: best, title: 'ادامه در ${w.fa}', sub: stats[best]?.text ?? w.blurb);
  }

  void _statsChanged() {
    if (!mounted) return;
    setState(_refresh);
    frame.value++;
  }

  bool get _anim => Space.animate.value && !_reduce;
  bool get _moving => _anim || flying || yawVel.abs() > 0.003 || (cyFrac - _cyTarget).abs() > 0.002;

  void _kick() {
    if (!_ticker.isActive && _moving) {
      _last = Duration.zero;
      _ticker.start();
    }
    frame.value++;
  }

  void _touch() {
    _idle = 0;
    if (hint) {
      setState(() => hint = false);
      Store.p.setBool('k6_hint', true);
    }
  }

  void _onTick(Duration now) {
    final dt = _last == Duration.zero ? 0.016 : ((now - _last).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _last = now;
    _idle += dt;
    if (_anim) t += dt;
    if (flying) {
      _flyT += dt / (_reduce ? 0.05 : _flyDur);
      _applyFlight(Curves.easeInOutCubic.transform(_flyT.clamp(0.0, 1.0)));
      if (_flyT >= 1) {
        flying = false;
        _fixedTarget = null;
      }
    } else if (selected != null) {
      target = pos(worldById(selected!)!);
    }
    if (!flying && yawVel.abs() > 0.003) {
      yaw += yawVel * dt;
      yawVel *= pow(0.05, dt).toDouble();
    } else if (_anim && !flying && selected == null && _idle > 6) {
      yaw += dt * 0.02; // slow cinematic drift when idle
    }
    cyFrac += (_cyTarget - cyFrac) * min(1.0, dt * 7);
    frame.value++;
    if (!_moving) _ticker.stop();
  }

  void _applyFlight(double p) {
    final to = _fixedTarget ?? (selected == null ? target : pos(worldById(selected!)!));
    target = _V3.lerp(_fTarget, to, p);
    yaw = _fYaw + (_tYaw - _fYaw) * p;
    pitch = _fPitch + (_tPitch - _fPitch) * p;
    dist = _fDist * pow(_tDist / _fDist, p).toDouble(); // log-space zoom feels natural
  }

  void _finishFlight() {
    if (!flying) return;
    _applyFlight(1);
    flying = false;
    _fixedTarget = null;
  }

  // ------------------------------------------------------------ geometry
  _V3 pos(GalaxyWorld w) {
    final f = w.fixed;
    if (f != null) return _V3(f.dx, -220 - f.distance * 0.12, f.dy);
    final a = w.angle + t * w.speed;
    final par = w.parent == null ? null : worldById(w.parent!);
    final base = par == null ? _V3.zero : pos(par);
    final incl = par == null ? 0.0 : 0.2;
    return base + _V3(cos(a) * w.orbit, sin(a) * w.orbit * incl, sin(a) * w.orbit);
  }

  double _fitDist() {
    final m = min(size.width, size.height * 1.3);
    return (1850 * focal / (m * 0.5)).clamp(900.0, 9000.0);
  }

  double _distFor(GalaxyWorld w) {
    final m = min(size.width, size.height);
    final b = w.body;
    final want = b.isLuminous && b.kind != BodyKind.star ? 0.36 : (w.id == 'classes' ? 0.16 : (w.isMoon ? 0.07 : 0.12));
    return (w.size * _bodyK * focal / (m * want)).clamp(_minDist + 20, 9000.0);
  }

  /// A yaw that puts the camera on the sunlit side of the world (3/4 view).
  double _niceYaw(GalaxyWorld w) {
    var root = w;
    while (root.parent != null) {
      root = worldById(root.parent!)!;
    }
    if (root.fixed != null || root.orbit <= 0) return yaw;
    final p = pos(root);
    final want = atan2(p.x, p.z) + 0.55;
    var d = (want - yaw) % (2 * pi);
    if (d > pi) d -= 2 * pi;
    return yaw + d;
  }

  void _fly({required double pitchTo, required double distTo, double? yawTo, _V3? fixed}) {
    _fTarget = target;
    _fYaw = yaw;
    _fPitch = pitch;
    _fDist = dist;
    _tYaw = yawTo ?? yaw;
    _tPitch = pitchTo;
    _tDist = distTo;
    _fixedTarget = fixed;
    _flyT = 0;
    flying = true;
    yawVel = 0;
    _kick();
  }

  void select(String? id) {
    HapticFeedback.selectionClick();
    _touch();
    setState(() => selected = id);
    if (id == null) {
      _kick();
      return;
    }
    final w = worldById(id)!;
    _fly(pitchTo: w.fixed != null ? 0.3 : 0.42, distTo: _distFor(w), yawTo: _niceYaw(w));
  }

  void step(int d) {
    final i = selected == null ? (d > 0 ? -1 : 0) : kWorlds.indexWhere((w) => w.id == selected);
    select(kWorlds[(i + d) % kWorlds.length].id);
  }

  void fitAll() {
    _touch();
    setState(() => selected = null);
    _fly(pitchTo: 0.62, distTo: _fitDist(), fixed: _V3.zero);
  }

  void _zoomBy(double f) {
    _touch();
    _finishFlight();
    dist = (dist * f).clamp(_minDist, _maxDist);
    _kick();
  }

  // ------------------------------------------------------------ navigation
  void land(String id) {
    _touch();
    SkyData.visit(id);
    enterWorld(context, id, goTab: widget.goTab);
  }

  void lesson(String id) {
    _touch();
    SkyData.visit(id);
    openGalaxySection(context, id, widget.goTab);
  }

  void openSky() {
    _touch();
    push(context, MemorySkyPage(goTab: widget.goTab));
  }

  void openVoyage() {
    _touch();
    push(context, NightVoyagePage(goTab: widget.goTab));
  }

  void openSocial() {
    _touch();
    push(context, const SocialHub());
  }

  void buddy(BuddyState b) {
    if (b.mood == BuddyMood.sleep) return openVoyage();
    final id = b.worldId;
    if (id != null && worldById(id) != null) return select(id);
    openSky();
  }

  Future<void> openSearch() async {
    _touch();
    final id = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xF20A0C1C),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (_) => _SearchSheet(stats: stats, alerts: alerts),
    );
    if (id != null && mounted) select(id);
  }

  void menu(String v) {
    switch (v) {
      case 'helix':
        push(
            context,
            Scaffold(
              backgroundColor: Colors.black,
              body: HelixHome(goTab: (i) {
                Navigator.of(context).maybePop();
                widget.goTab(i);
              }),
            ));
        break;
      case 'atlas':
        lesson('atlas');
        break;
      case 'motion':
        Space.setAnimate(!Space.animate.value);
        break;
      case 'simple':
        Store.setGalaxyView(false);
        break;
      case 'sky':
        openSky();
        break;
      case 'voyage':
        openVoyage();
        break;
      case 'social':
        openSocial();
        break;
      case 'music':
        SkySound.toggle().then((_) {
          if (mounted) toast(context, SkySound.on.value ? 'موسیقی کهکشان روشن شد – ${SkySound.awake()} ساز بیدارند 🎶' : 'موسیقی خاموش شد');
        });
        break;
    }
  }

  // ------------------------------------------------------------ input
  String? _hitTest(Offset p) {
    for (final h in hits) {
      if ((h.p - p).distance <= max(h.r, 16.0) + 10) return h.id;
    }
    return null;
  }

  KeyEventResult _key(FocusNode n, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    _touch();
    if (k == LogicalKeyboardKey.arrowLeft) {
      yaw -= 0.12;
    } else if (k == LogicalKeyboardKey.arrowRight) {
      yaw += 0.12;
    } else if (k == LogicalKeyboardKey.arrowUp) {
      pitch = (pitch + 0.08).clamp(0.08, 1.4);
    } else if (k == LogicalKeyboardKey.arrowDown) {
      pitch = (pitch - 0.08).clamp(0.08, 1.4);
    } else if (k == LogicalKeyboardKey.equal || k == LogicalKeyboardKey.numpadAdd) {
      _zoomBy(1 / 1.2);
    } else if (k == LogicalKeyboardKey.minus || k == LogicalKeyboardKey.numpadSubtract) {
      _zoomBy(1.2);
    } else if (k == LogicalKeyboardKey.tab) {
      step(HardwareKeyboard.instance.isShiftPressed ? -1 : 1);
    } else if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) {
      if (selected != null) land(selected!);
    } else if (k == LogicalKeyboardKey.escape) {
      selected != null ? select(null) : fitAll();
    } else if (k == LogicalKeyboardKey.slash || k == LogicalKeyboardKey.keyF) {
      openSearch();
    } else if (k == LogicalKeyboardKey.home) {
      fitAll();
    } else {
      return KeyEventResult.ignored;
    }
    frame.value++;
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final sel = selected == null ? null : worldById(selected!);
    final wide = MediaQuery.sizeOf(context).width >= 900;
    return Scaffold(
      backgroundColor: Colors.black,
      body: LayoutBuilder(builder: (context, cons) {
        size = Size(cons.maxWidth, cons.maxHeight);
        if (!_sized && size.width > 0 && size.height > 0) {
          _sized = true;
          dist = _fitDist();
        }
        return Stack(children: [
          Positioned.fill(
            child: Semantics(
              label: 'کهکشان آموزش: ${kWorlds.length} جهان. روی هر سیاره بزن تا به آن پرواز کنی؛ دوباره بزن تا فرود بیایی.',
              child: Focus(
                focusNode: _focus,
                autofocus: true,
                onKeyEvent: _key,
                child: Listener(
                  onPointerDown: (_) {
                    _finishFlight();
                    if (!_focus.hasFocus) _focus.requestFocus();
                  },
                  onPointerSignal: (e) {
                    if (e is PointerScrollEvent) _zoomBy(e.scrollDelta.dy > 0 ? 1.12 : 1 / 1.12);
                  },
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onScaleStart: (d) {
                      _sYaw = yaw;
                      _sPitch = pitch;
                      _sDist = dist;
                      _sFocal = d.localFocalPoint;
                      yawVel = 0;
                      _touch();
                    },
                    onScaleUpdate: (d) {
                      final m = d.localFocalPoint - _sFocal;
                      yaw = _sYaw - m.dx * 0.0065;
                      pitch = (_sPitch + m.dy * 0.0045).clamp(0.08, 1.4);
                      if (d.pointerCount > 1) dist = (_sDist / d.scale).clamp(_minDist, _maxDist);
                      _idle = 0;
                      frame.value++;
                    },
                    onScaleEnd: (d) {
                      if (d.pointerCount == 0) {
                        yawVel = (-d.velocity.pixelsPerSecond.dx * 0.0065).clamp(-4.0, 4.0);
                        _kick();
                      }
                    },
                    onTapUp: (d) {
                      final id = _hitTest(d.localPosition);
                      if (id == null) {
                        if (selected != null) select(null);
                      } else if (id == selected) {
                        land(id);
                      } else {
                        select(id);
                      }
                    },
                    onLongPressStart: (d) {
                      final id = _hitTest(d.localPosition);
                      if (id != null) land(id);
                    },
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: _KPainter(this, repaint: Listenable.merge([frame, CosmoTex.ready])),
                        size: Size.infinite,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: SafeArea(
              bottom: false,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                _Header(s: this),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  child: sel == null && mission != null ? _MissionChip(key: ValueKey(mission!.id), m: mission!, onTap: () => select(mission!.id)) : const SizedBox(key: ValueKey('none'), height: 0),
                ),
              ]),
            ),
          ),
          PositionedDirectional(
            start: 10,
            top: 0,
            bottom: 0,
            child: SafeArea(
              child: Align(
                alignment: const AlignmentDirectional(-1, -0.18),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  GlassButton(emoji: '🚀', label: 'سفر شبانه', showLabel: size.width >= 700, tint: const Color(0x33FF9A4D), onTap: openVoyage),
                  const SizedBox(height: 8),
                  GlassButton(emoji: '✨', label: 'آسمان حافظه', showLabel: size.width >= 700, tint: const Color(0x337C8CFF), onTap: openSky),
                  const SizedBox(height: 8),
                  ValueListenableBuilder<List<DmThread>>(
                    valueListenable: Dm.threads,
                    builder: (context, _, __) => ValueListenableBuilder(
                      valueListenable: Groups.classes,
                      builder: (context, _, __) => GlassButton(emoji: '💬', label: 'پاتوق', showLabel: size.width >= 700, tint: const Color(0x3344D7B6), badge: Dm.unread + Groups.badge, onTap: openSocial),
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (sel == null) SkyBuddy(size: 40, bubble: size.width >= 360, onTap: buddy),
                ]),
              ),
            ),
          ),
          if (size.width >= 600)
            PositionedDirectional(
              end: 10,
              top: 0,
              bottom: 0,
              child: Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  _RoundBtn(Icons.add_rounded, 'بزرگ‌نمایی', () => _zoomBy(1 / 1.25)),
                  const SizedBox(height: 8),
                  _RoundBtn(Icons.remove_rounded, 'کوچک‌نمایی', () => _zoomBy(1.25)),
                  const SizedBox(height: 8),
                  _RoundBtn(Icons.threesixty_rounded, 'نمای کامل', fitAll),
                ]),
              ),
            ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.only(bottom: wide ? 12 : 86),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      if (hint && sel == null)
                        const Padding(
                          padding: EdgeInsets.only(bottom: 10),
                          child: _Hint(),
                        ),
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 180),
                        switchInCurve: Curves.easeOutCubic,
                        transitionBuilder: (c, a) => FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: const Offset(0, 0.1), end: Offset.zero).animate(a), child: c)),
                        child: sel == null
                            ? const SizedBox(key: ValueKey('none'))
                            : _WorldCard(
                                key: ValueKey(sel.id),
                                w: sel,
                                stat: stats[sel.id],
                                alert: alerts[sel.id] ?? 0,
                                onLand: () => land(sel.id),
                                onLesson: () => lesson(sel.id),
                                onClose: () => select(null),
                                onStep: step,
                              ),
                      ),
                      const SizedBox(height: 8),
                      _JumpBar(selected: selected, stats: stats, alerts: alerts, onPick: select, onSearch: openSearch),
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

// ---------------------------------------------------------------- overlays
class _Header extends StatelessWidget {
  final _KState s;
  const _Header({required this.s});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
        valueListenable: Store.tick,
        builder: (context, _, __) {
          final goal = max(1, Store.dailyGoal);
          final today = Store.todayXp;
          final done = today >= goal;
          return Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 4, 0),
            child: Row(children: [
              Semantics(
                button: true,
                label: 'پروفایل',
                child: GestureDetector(
                  onTap: () => s.widget.goTab(5),
                  child: Container(
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white10, border: Border.all(color: _gold.withAlpha(140), width: 1.5)),
                    child: Text(Store.avatar, style: const TextStyle(fontSize: 22)),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(Store.name.isEmpty ? 'کهکشان آموزش تو' : 'کهکشان ${Store.name}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _ink, fontWeight: FontWeight.w900, fontSize: 16)),
                  const SizedBox(height: 2),
                  Text('${Store.levelName(Store.level)} • 🔥 ${Store.streak} روز • ${Store.learnedCount} واژه', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _soft, fontSize: 11.5)),
                ]),
              ),
              Tooltip(
                message: 'هدف امروز: $today از $goal XP',
                child: SizedBox(
                  width: 40,
                  height: 40,
                  child: Stack(alignment: Alignment.center, children: [
                    CircularProgressIndicator(value: (today / goal).clamp(0.0, 1.0), strokeWidth: 4, backgroundColor: Colors.white12, color: done ? const Color(0xFF5BE49B) : _gold),
                    Text(done ? '✓' : '${(100 * today / goal).clamp(0, 99).round()}٪', style: const TextStyle(color: _ink, fontSize: 10, fontWeight: FontWeight.w900)),
                  ]),
                ),
              ),
              IconButton(tooltip: 'جستجوی جهان‌ها ( / )', onPressed: s.openSearch, icon: const Icon(Icons.search_rounded, color: _ink)),
              ValueListenableBuilder<bool>(
                valueListenable: Space.animate,
                builder: (context, on, _) => PopupMenuButton<String>(
                  tooltip: 'بیشتر',
                  icon: const Icon(Icons.more_vert_rounded, color: _ink),
                  onSelected: s.menu,
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: 'voyage', child: ListTile(dense: true, leading: Text('🚀', style: TextStyle(fontSize: 20)), title: Text('سفر شبانه (۱۰ دقیقه)'))),
                    const PopupMenuItem(value: 'sky', child: ListTile(dense: true, leading: Text('✨', style: TextStyle(fontSize: 20)), title: Text('آسمان حافظه و صورت‌های فلکی'))),
                    const PopupMenuItem(value: 'social', child: ListTile(dense: true, leading: Text('💬', style: TextStyle(fontSize: 20)), title: Text('پاتوق: گفتگو، کلاس‌ها، هم‌مسیرها'))),
                    PopupMenuItem(value: 'music', child: ListTile(dense: true, leading: Icon(SkySound.on.value ? Icons.music_off_rounded : Icons.music_note_rounded), title: Text(SkySound.on.value ? 'خاموش کردن موسیقی کهکشان' : 'موسیقی کهکشان (پیشرفت = ساز)'))),
                    const PopupMenuDivider(),
                    const PopupMenuItem(value: 'atlas', child: ListTile(dense: true, leading: Icon(Icons.travel_explore_rounded), title: Text('اطلس کیهان'))),
                    const PopupMenuItem(value: 'helix', child: ListTile(dense: true, leading: Icon(Icons.all_inclusive_rounded), title: Text('مارپیچ کهکشانی (نسخه ۵)'))),
                    PopupMenuItem(value: 'motion', child: ListTile(dense: true, leading: Icon(on ? Icons.pause_circle_rounded : Icons.play_circle_rounded), title: Text(on ? 'توقف حرکت کهکشان' : 'کهکشان زنده'))),
                    const PopupMenuItem(value: 'simple', child: ListTile(dense: true, leading: Icon(Icons.view_agenda_rounded), title: Text('نمای ساده (فهرستی)'))),
                  ],
                ),
              ),
            ]),
          );
        },
      );
}

class _MissionChip extends StatelessWidget {
  final _Mission m;
  final VoidCallback onTap;
  const _MissionChip({super.key, required this.m, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final w = worldById(m.id);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Material(
        color: _glass,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: _gold.withAlpha(150))),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
            child: Row(children: [
              const Text('✦', style: TextStyle(color: _gold, fontSize: 18)),
              const SizedBox(width: 8),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text('مأموریت بعدی: ${m.title}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _ink, fontWeight: FontWeight.w900, fontSize: 13)),
                  Text(m.sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _soft, fontSize: 11.5)),
                ]),
              ),
              if (w != null) Icon(w.icon, color: w.body.accent, size: 20),
              const Icon(Icons.chevron_left_rounded, color: _soft),
            ]),
          ),
        ),
      ),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint();
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(color: _glass, borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.white24)),
        child: const Text('👆 بکش تا بچرخد • 🤏 دو انگشت یا چرخ موس برای زوم • روی هر جهان بزن', textAlign: TextAlign.center, style: TextStyle(color: _ink, fontSize: 12)),
      );
}

class _RoundBtn extends StatelessWidget {
  final IconData icon;
  final String tip;
  final VoidCallback onTap;
  const _RoundBtn(this.icon, this.tip, this.onTap);
  @override
  Widget build(BuildContext context) => Tooltip(
        message: tip,
        child: Material(
          color: _glass,
          shape: const CircleBorder(side: BorderSide(color: Colors.white24)),
          child: InkWell(customBorder: const CircleBorder(), onTap: onTap, child: Padding(padding: const EdgeInsets.all(9), child: Icon(icon, color: _ink, size: 20))),
        ),
      );
}

class _WorldCard extends StatelessWidget {
  final GalaxyWorld w;
  final WorldStat? stat;
  final int alert;
  final VoidCallback onLand, onLesson, onClose;
  final void Function(int) onStep;
  const _WorldCard({super.key, required this.w, required this.stat, required this.alert, required this.onLand, required this.onLesson, required this.onClose, required this.onStep});

  @override
  Widget build(BuildContext context) {
    final b = w.body;
    final day = Store.today();
    final fact = b.facts.isEmpty ? null : b.facts[day % b.facts.length];
    final wonder = b.wondersFa.isEmpty ? '' : b.wondersFa[day % b.wondersFa.length];
    final word = b.words.isEmpty ? null : Cosmos.wordOfDay(b);
    final s = stat ?? const WorldStat(0, 1, '');
    final acc = b.accent;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 12),
      decoration: BoxDecoration(
        color: _glass,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: acc.withAlpha(130)),
        boxShadow: [BoxShadow(color: acc.withAlpha(60), blurRadius: 34, spreadRadius: -6)],
      ),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          SizedBox(width: 56, height: 56, child: BodyThumb(b, size: 56)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(w.icon, color: acc, size: 18),
                const SizedBox(width: 6),
                Flexible(child: Text(w.fa, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _ink, fontWeight: FontWeight.w900, fontSize: 17.5))),
                if (alert > 0) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                    decoration: BoxDecoration(color: _alert, borderRadius: BorderRadius.circular(10)),
                    child: Text('$alert', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900)),
                  ),
                ],
              ]),
              Text('${w.en} • ${b.en} • ${b.kindFa}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: acc, fontSize: 11.5, fontWeight: FontWeight.w700)),
              Text(w.blurb, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _soft, fontSize: 11.5)),
            ]),
          ),
          Column(mainAxisSize: MainAxisSize.min, children: [
            IconButton(visualDensity: VisualDensity.compact, tooltip: 'بستن', onPressed: onClose, icon: const Icon(Icons.close_rounded, color: _soft)),
            Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(visualDensity: VisualDensity.compact, tooltip: 'جهان قبلی', onPressed: () => onStep(-1), icon: const Icon(Icons.chevron_right_rounded, color: _soft)),
              IconButton(visualDensity: VisualDensity.compact, tooltip: 'جهان بعدی', onPressed: () => onStep(1), icon: const Icon(Icons.chevron_left_rounded, color: _soft)),
            ]),
          ]),
        ]),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsetsDirectional.only(end: 6),
          child: Row(children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(value: s.value.clamp(0.0, 1.0), minHeight: 7, backgroundColor: Colors.white12, color: acc),
              ),
            ),
            const SizedBox(width: 8),
            Text('Lv ${s.level}', textDirection: TextDirection.ltr, style: TextStyle(color: acc, fontWeight: FontWeight.w900, fontSize: 12)),
          ]),
        ),
        const SizedBox(height: 4),
        if (s.text.isNotEmpty) Text(s.text, style: const TextStyle(color: _ink, fontSize: 12.5, fontWeight: FontWeight.w700)),
        if (fact != null) ...[
          const SizedBox(height: 5),
          Text('🔭 ${fact.label}: ${fact.value}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _soft, fontSize: 12)),
        ],
        if (wonder.isNotEmpty) Text('✦ $wonder', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _soft, fontSize: 11.5, height: 1.5)),
        if (word != null)
          InkWell(
            onTap: () => Voice.say(word.en),
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                Icon(Icons.volume_up_rounded, size: 16, color: acc),
                const SizedBox(width: 6),
                Text(word.en, textDirection: TextDirection.ltr, style: TextStyle(color: acc, fontWeight: FontWeight.w900)),
                const SizedBox(width: 6),
                Flexible(child: Text('• ${word.fa}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _soft, fontSize: 12))),
              ]),
            ),
          ),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsetsDirectional.only(end: 6),
          child: Row(children: [
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: acc, foregroundColor: Colors.black, minimumSize: const Size.fromHeight(44)),
                onPressed: onLand,
                icon: const Icon(Icons.rocket_launch_rounded, size: 18),
                label: Text('فرود در ${w.fa}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w900)),
              ),
            ),
            const SizedBox(width: 8),
            Tooltip(
              message: 'مستقیم به درس',
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(foregroundColor: _ink, side: BorderSide(color: acc.withAlpha(140)), minimumSize: const Size(48, 44), padding: const EdgeInsets.symmetric(horizontal: 12)),
                onPressed: onLesson,
                child: const Icon(Icons.school_rounded, size: 20),
              ),
            ),
            const SizedBox(width: 8),
            Tooltip(
              message: 'اطلاعات نجومی ${b.fa}',
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(foregroundColor: _ink, side: BorderSide(color: acc.withAlpha(140)), minimumSize: const Size(48, 44), padding: const EdgeInsets.symmetric(horizontal: 12)),
                onPressed: () => openBody(context, b),
                child: const Icon(Icons.travel_explore_rounded, size: 20),
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _JumpBar extends StatelessWidget {
  final String? selected;
  final Map<String, WorldStat> stats;
  final Map<String, int> alerts;
  final void Function(String) onPick;
  final VoidCallback onSearch;
  const _JumpBar({required this.selected, required this.stats, required this.alerts, required this.onPick, required this.onSearch});
  @override
  Widget build(BuildContext context) => SizedBox(
        height: 42,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 6),
            child: ActionChip(
              backgroundColor: _glass,
              side: const BorderSide(color: Colors.white24),
              shape: const StadiumBorder(),
              avatar: const Icon(Icons.apps_rounded, size: 16, color: _ink),
              label: const Text('همه', style: TextStyle(color: _ink, fontSize: 12, fontWeight: FontWeight.w700)),
              onPressed: onSearch,
            ),
          ),
          for (final w in kWorlds)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: Semantics(
                button: true,
                selected: selected == w.id,
                label: '${w.fa}، ${stats[w.id]?.text ?? ''}',
                child: InkWell(
                  borderRadius: BorderRadius.circular(21),
                  onTap: () => onPick(w.id),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                    decoration: BoxDecoration(
                      color: selected == w.id ? w.body.accent.withAlpha(90) : _glass,
                      borderRadius: BorderRadius.circular(21),
                      border: Border.all(color: w.body.accent.withAlpha(selected == w.id ? 230 : 70)),
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      SizedBox(
                        width: 18,
                        height: 18,
                        child: Stack(alignment: Alignment.center, children: [
                          CircularProgressIndicator(value: (stats[w.id]?.value ?? 0).clamp(0.0, 1.0), strokeWidth: 2, backgroundColor: Colors.white12, color: w.body.accent),
                          Icon(w.icon, size: 11, color: w.body.accent),
                        ]),
                      ),
                      const SizedBox(width: 6),
                      Text(w.fa, style: const TextStyle(color: _ink, fontSize: 12, fontWeight: FontWeight.w700)),
                      if ((alerts[w.id] ?? 0) > 0) ...[
                        const SizedBox(width: 5),
                        Container(width: 7, height: 7, decoration: const BoxDecoration(color: _alert, shape: BoxShape.circle)),
                      ],
                    ]),
                  ),
                ),
              ),
            ),
        ]),
      );
}

class _SearchSheet extends StatefulWidget {
  final Map<String, WorldStat> stats;
  final Map<String, int> alerts;
  const _SearchSheet({required this.stats, required this.alerts});
  @override
  State<_SearchSheet> createState() => _SearchSheetState();
}

class _SearchSheetState extends State<_SearchSheet> {
  String q = '';
  @override
  Widget build(BuildContext context) {
    final ql = q.trim().toLowerCase();
    final list = [
      for (final w in kWorlds)
        if (ql.isEmpty || w.fa.contains(ql) || w.en.toLowerCase().contains(ql) || w.blurb.contains(ql) || w.body.fa.contains(ql) || w.body.en.toLowerCase().contains(ql)) w
    ];
    final h = MediaQuery.sizeOf(context).height;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: min(h * 0.78, 640),
        child: Column(children: [
          const SizedBox(height: 10),
          Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2))),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              autofocus: false,
              style: const TextStyle(color: _ink),
              onChanged: (v) => setState(() => q = v),
              decoration: InputDecoration(
                hintText: 'جستجو: واژگان، Grammar، زحل…',
                hintStyle: const TextStyle(color: _soft),
                prefixIcon: const Icon(Icons.search_rounded, color: _soft),
                filled: true,
                fillColor: Colors.white10,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
              ),
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? const Center(child: Text('جهانی با این نام پیدا نشد', style: TextStyle(color: _soft)))
                : ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (_, i) {
                      final w = list[i];
                      final st = widget.stats[w.id];
                      final al = widget.alerts[w.id] ?? 0;
                      return ListTile(
                        onTap: () => Navigator.of(context).pop(w.id),
                        leading: SizedBox(width: 42, height: 42, child: BodyThumb(w.body, size: 42)),
                        title: Row(children: [
                          Flexible(child: Text(w.fa, style: const TextStyle(color: _ink, fontWeight: FontWeight.w800))),
                          const SizedBox(width: 6),
                          Text(w.body.fa, style: TextStyle(color: w.body.accent, fontSize: 11.5)),
                          if (al > 0) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6),
                              decoration: BoxDecoration(color: _alert, borderRadius: BorderRadius.circular(8)),
                              child: Text('$al', style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w900)),
                            ),
                          ],
                        ]),
                        subtitle: Text(st?.text.isNotEmpty == true ? st!.text : w.blurb, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _soft, fontSize: 12)),
                        trailing: SizedBox(
                          width: 30,
                          height: 30,
                          child: CircularProgressIndicator(value: (st?.value ?? 0).clamp(0.0, 1.0), strokeWidth: 3, backgroundColor: Colors.white12, color: w.body.accent),
                        ),
                      );
                    },
                  ),
          ),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------- painter
class _SkyPt {
  final double x, y, z, r, ph;
  final Color c;
  const _SkyPt(this.x, this.y, this.z, this.r, this.ph, this.c);
}

class _Rock {
  final double a, r, y, size;
  const _Rock(this.a, this.r, this.y, this.size);
}

class _KPainter extends CustomPainter {
  final _KState s;
  _KPainter(this.s, {super.repaint});

  static const _cols = [Color(0xFF9DB4FF), Color(0xFFC6D6FF), Color(0xFFF2F4FF), Color(0xFFFFF4E6), Color(0xFFFFDDB4), Color(0xFFFFC08A)];

  // Milky Way band: a great circle tilted against the orbital plane.
  static (double, double, double) _band(double th, double off) {
    const tilt = 1.05;
    final x = cos(th), y0 = off, z0 = sin(th);
    final n = sqrt(x * x + y0 * y0 + z0 * z0);
    final y = (y0 * cos(tilt) - z0 * sin(tilt)) / n;
    final z = (y0 * sin(tilt) + z0 * cos(tilt)) / n;
    return (x / n, y, z);
  }

  static final List<_SkyPt> _sky = () {
    final r = Random(7741);
    final out = <_SkyPt>[];
    for (var i = 0; i < 520; i++) {
      final u = r.nextDouble() * 2 - 1, th = r.nextDouble() * 2 * pi, q = sqrt(1 - u * u);
      final mag = pow(r.nextDouble(), 6).toDouble();
      out.add(_SkyPt(q * cos(th), u, q * sin(th), 0.4 + mag * 2.2, r.nextDouble() * 6.28, _cols[r.nextInt(_cols.length)]));
    }
    for (var i = 0; i < 700; i++) {
      final g = (r.nextDouble() + r.nextDouble() + r.nextDouble() - 1.5) * 0.12;
      final b = _band(r.nextDouble() * 2 * pi, g);
      out.add(_SkyPt(b.$1, b.$2, b.$3, 0.3 + r.nextDouble() * 0.5, r.nextDouble() * 6.28, _cols[1 + r.nextInt(3)]));
    }
    return out;
  }();

  static final List<(double, double, double, Color)> _glow = () {
    final r = Random(99);
    const cs = [Color(0xFF6B5BD8), Color(0xFF2B7BD8), Color(0xFFB0408A), Color(0xFFD8B080)];
    return List.generate(26, (i) {
      final b = _band(i / 26 * 2 * pi + r.nextDouble() * 0.2, (r.nextDouble() - 0.5) * 0.08);
      return (b.$1, b.$2, b.$3, cs[r.nextInt(cs.length)]);
    });
  }();

  static final List<_Rock> _belt = () {
    final r = Random(3);
    return List.generate(260, (_) => _Rock(r.nextDouble() * 2 * pi, 760 + (r.nextDouble() + r.nextDouble()) * 40, (r.nextDouble() - 0.5) * 26, 0.6 + r.nextDouble() * 1.3));
  }();

  static final Map<String, TextPainter> _labels = {};
  static TextPainter _text(String key, InlineSpan span) {
    final old = _labels[key];
    if (old != null) return old;
    if (_labels.length > 240) _labels.clear();
    final tp = TextPainter(textAlign: TextAlign.center, textDirection: TextDirection.rtl, text: span)..layout();
    _labels[key] = tp;
    return tp;
  }

  static TextPainter _label(String fa, String sub, bool sel, Color acc) => _text(
      'L|$fa|$sub|$sel',
      TextSpan(children: [
        TextSpan(text: fa, style: TextStyle(fontFamily: 'AppFont', fontSize: sel ? 13.5 : 12, fontWeight: FontWeight.w900, color: sel ? Colors.white : const Color(0xE6FFFFFF), shadows: const [Shadow(blurRadius: 6, color: Colors.black)])),
        if (sub.isNotEmpty) TextSpan(text: '\n$sub', style: TextStyle(fontFamily: 'AppFont', fontSize: 9.5, fontWeight: FontWeight.w700, color: acc.withAlpha(235), shadows: const [Shadow(blurRadius: 4, color: Colors.black)])),
      ]));

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    if (w <= 0 || h <= 0) return;
    final cam = s.cam();
    final t = s.t;
    final sel = s.selected;

    // ---- deep sky
    canvas.drawRect(Offset.zero & size, Paint()..shader = ui.Gradient.linear(Offset.zero, Offset(w * 0.4, h), const [Color(0xFF020309), Color(0xFF070B20), Color(0xFF03030A)], const [0, 0.55, 1]));
    final gp = Paint()..blendMode = BlendMode.screen;
    final gr = min(w, h) * 0.42;
    for (final g in _glow) {
      final o = cam.sky(g.$1, g.$2, g.$3);
      if (o == null || o.dx < -gr || o.dx > w + gr || o.dy < -gr || o.dy > h + gr) continue;
      gp.shader = ui.Gradient.radial(o, gr, [g.$4.withAlpha(34), g.$4.withAlpha(10), g.$4.withAlpha(0)], const [0, 0.5, 1]);
      canvas.drawCircle(o, gr, gp);
    }
    gp.shader = null;
    final sp = Paint();
    for (final st in _sky) {
      final o = cam.sky(st.x, st.y, st.z);
      if (o == null || o.dx < -4 || o.dx > w + 4 || o.dy < -4 || o.dy > h + 4) continue;
      final tw = 0.72 + 0.28 * sin(t * 1.7 + st.ph);
      sp.color = st.c.withAlpha((255 * tw * (0.35 + 0.65 * min(1.0, st.r / 1.4))).round().clamp(16, 255));
      canvas.drawCircle(o, st.r, sp);
      if (st.r > 1.7) {
        gp.shader = ui.Gradient.radial(o, st.r * 5, [st.c.withAlpha((80 * tw).round()), st.c.withAlpha(0)]);
        canvas.drawCircle(o, st.r * 5, gp);
        gp.shader = null;
      }
    }

    // ---- the Sun's light in space
    final sunP = cam.world(_V3.zero);
    if (sunP != null) {
      final rr = max(110 * _bodyK * sunP.s, 14.0) * 7;
      canvas.drawCircle(sunP.o, rr, Paint()..shader = ui.Gradient.radial(sunP.o, rr, const [Color(0x40FFC870), Color(0x12FF9A40), Color(0x00FF8030)], const [0, 0.35, 1])..blendMode = BlendMode.screen);
    }
    final sunO = sunP?.o ?? Offset(w / 2, -h);

    // ---- orbits
    final op = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final wd in kWorlds) {
      if (wd.fixed != null || wd.orbit <= 0) continue;
      final par = wd.parent == null ? null : worldById(wd.parent!);
      final c0 = par == null ? _V3.zero : s.pos(par);
      final cp = cam.world(c0);
      if (cp == null || wd.orbit * cp.s < 6) continue;
      final path = Path();
      var open = false;
      const n = 90;
      final incl = par == null ? 0.0 : 0.2;
      for (var i = 0; i <= n; i++) {
        final a = i / n * 2 * pi;
        final p = cam.world(c0 + _V3(cos(a) * wd.orbit, sin(a) * wd.orbit * incl, sin(a) * wd.orbit));
        if (p == null) {
          open = false;
          continue;
        }
        if (!open) {
          path.moveTo(p.o.dx, p.o.dy);
          open = true;
        } else {
          path.lineTo(p.o.dx, p.o.dy);
        }
      }
      final isSel = sel == wd.id;
      op
        ..color = isSel ? wd.body.accent.withAlpha(170) : Colors.white.withAlpha(par == null ? 34 : 24)
        ..strokeWidth = isSel ? 1.8 : 1;
      canvas.drawPath(path, op);
    }

    // ---- asteroid belt
    final rp = Paint();
    for (final rk in _belt) {
      final a = rk.a + t * (0.0045 * 760 / rk.r);
      final p = cam.world(_V3(cos(a) * rk.r, rk.y, sin(a) * rk.r));
      if (p == null || p.o.dx < 0 || p.o.dx > w || p.o.dy < 0 || p.o.dy > h) continue;
      rp.color = const Color(0xFFCDB89A).withAlpha((60 + 140 * min(1.0, p.s * 6)).round().clamp(0, 200));
      canvas.drawCircle(p.o, max(0.6, rk.size * p.s * 5), rp);
    }

    // ---- worlds, far to near
    final items = <(GalaxyWorld, _P, double)>[];
    for (final wd in kWorlds) {
      final p = cam.world(s.pos(wd));
      if (p == null) continue;
      final b = wd.body;
      final minR = wd.isMoon ? 4.5 : (wd.fixed != null ? (b.kind == BodyKind.star ? 3.0 : 16.0) : 6.5);
      final r = max(wd.size * _bodyK * p.s, minR);
      final cull = r * (b.isLuminous ? 4 : 2.6) + 70;
      if (p.o.dx < -cull || p.o.dx > w + cull || p.o.dy < -cull || p.o.dy > h + cull) continue;
      items.add((wd, p, r));
    }
    items.sort((a, b) => b.$2.d.compareTo(a.$2.d));
    s.hits.clear();
    for (final it in items) {
      final wd = it.$1, p = it.$2.o, r = it.$3;
      final b = wd.body;
      final st = s.stats[wd.id];
      final prog = (st?.value ?? 0).clamp(0.0, 1.0);
      final acc = b.accent;
      final isSel = sel == wd.id;
      if (b.isSphere) {
        final ar = r * (1.8 + prog * 0.6);
        canvas.drawCircle(p, ar, Paint()..shader = ui.Gradient.radial(p, ar, [acc.withAlpha((26 + 100 * prog).round()), acc.withAlpha(0)], const [0.45, 1])..blendMode = BlendMode.screen);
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
          final l = sunO - p;
          CosmoPaint.sphere(canvas, b, p, r, t, light: l.distance < 1 ? const Offset(-0.8, -0.6) : l, detail: r > 44);
      }
      // progress ring
      final ringR = b.look.rings ? r * 2.25 : (b.kind == BodyKind.star ? (wd.id == 'classes' ? r * 0.75 : r * 0.9 + 8) : (b.isLuminous ? r * 0.75 : r + 7));
      final ring = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = isSel ? 3.4 : 2.4
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withAlpha(isSel ? 50 : 24);
      canvas.drawCircle(p, ringR, ring);
      if (prog > 0.001) {
        ring
          ..color = acc
          ..shader = ui.Gradient.sweep(p, [acc, Colors.white, acc], const [0, 0.5, 1], TileMode.clamp, -pi / 2, 3 * pi / 2);
        canvas.drawArc(Rect.fromCircle(center: p, radius: ringR), -pi / 2, 2 * pi * prog, false, ring);
        ring.shader = null;
      }
      if (isSel) {
        // targeting brackets turning around the world + your little ship
        final br = ringR + 9 + 2 * sin(t * 4);
        final bp = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round
          ..color = acc.withAlpha(210);
        for (var k = 0; k < 4; k++) {
          canvas.drawArc(Rect.fromCircle(center: p, radius: br), t * 0.6 + k * pi / 2 - 0.3, 0.6, false, bp);
        }
        final a = t * 1.6;
        final ship = p + Offset(cos(a) * (br + 9), sin(a) * (br + 9) * 0.6);
        canvas.drawCircle(ship, 6, Paint()..shader = ui.Gradient.radial(ship, 6, [Colors.white.withAlpha(220), acc.withAlpha(0)])..blendMode = BlendMode.screen);
        canvas.drawCircle(ship, 1.8, Paint()..color = Colors.white);
      }
      // label
      if (!wd.isMoon || r >= 7 || isSel || cam.dist < 900) {
        final tp = _label(wd.fa, isSel || r > 26 ? (st?.text ?? '') : 'Lv ${st?.level ?? 1}', isSel, acc);
        tp.paint(canvas, p + Offset(-tp.width / 2, ringR + 6));
      }
      // attention badge
      final al = s.alerts[wd.id] ?? 0;
      if (al > 0) {
        final bo = p + Offset(ringR * 0.72, -ringR * 0.72);
        final pr = 9.0 + 1.5 * sin(t * 5);
        canvas.drawCircle(bo, pr + 5, Paint()..color = _alert.withAlpha(60));
        canvas.drawCircle(bo, pr, Paint()..color = _alert);
        final tp = _text('B|$al', TextSpan(text: al > 99 ? '99+' : '$al', style: const TextStyle(fontFamily: 'AppFont', fontSize: 9.5, fontWeight: FontWeight.w900, color: Colors.white)));
        tp.paint(canvas, bo - Offset(tp.width / 2, tp.height / 2));
      }
      s.hits.add(_Hit(wd.id, p, max(r, ringR * 0.8)));
    }
    // nearest first for hit testing
    final rev = s.hits.reversed.toList();
    s.hits
      ..clear()
      ..addAll(rev);
  }

  @override
  bool shouldRepaint(covariant _KPainter old) => old.s != s;
}
