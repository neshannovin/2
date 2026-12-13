import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sensors_plus/sensors_plus.dart';
import '../core/store.dart';
import '../data/vocab.dart';
import 'galaxy_map.dart';

// =====================================================================
//  Shavix 7.0 – shared engine of the «living sky»
//   • SkyData   : memory stars (one per word), constellations (one per
//                 lesson), birth days (time box), badges, sky mood
//                 (hour of day, meteor showers, clouds), world visits
//   • SkySound  : progress made audible – a generated, seamless 8 s loop;
//                 every world adds its own voice as you grow in it
//   • Tilt      : gyroscope / accelerometer parallax (mouse on desktop)
//   • Glass     : frosted-glass panels that let the light through
//   • SkyBuddy  : «روباه فضایی» – a tiny companion with moods
// =====================================================================

const kSkyInk = Color(0xFFF4F2FF);
const kSkySoft = Color(0xFFBDBBDD);
const kSkyGold = Color(0xFFFFC85A);

/// Persian names + emoji of the constellations (one per lesson).
const kConstellations = <List<String>>[
  ['شیر', '🦁'], ['عقاب', '🦅'], ['دلفین', '🐬'], ['خرس', '🐻'], ['قو', '🦢'], ['اژدها', '🐉'],
  ['کمان‌دار', '🏹'], ['کژدم', '🦂'], ['ماهی', '🐟'], ['گرگ', '🐺'], ['روباه', '🦊'], ['اسب بالدار', '🦄'],
  ['خرچنگ', '🦀'], ['قوچ', '🐏'], ['گاو', '🐂'], ['جغد', '🦉'], ['نهنگ', '🐋'], ['پروانه', '🦋'],
  ['تاج', '👑'], ['چنگ', '🎻'], ['کشتی', '⛵'], ['ققنوس', '🔥'], ['لاک‌پشت', '🐢'], ['طاووس', '🦚'],
  ['زرافه', '🦒'], ['فیل', '🐘'], ['پنگوئن', '🐧'], ['هشت‌پا', '🐙'], ['آهو', '🦌'], ['زنبور', '🐝'],
];

class MemStar {
  final Word word;
  final Offset pos;
  final bool learned;
  final int strength; // 0..5
  final int overdue; // days, 0 = fine
  final int born; // day number
  final double seed;
  const MemStar(this.word, this.pos, this.learned, this.strength, this.overdue, this.born, this.seed);

  /// 0..1 brightness on [day] (time box) – today when day == null.
  double glow(int today, [int? day]) {
    if (!learned) return 0;
    final d = day ?? today;
    if (d < born) return 0;
    var s = strength.toDouble();
    if (day != null && day < today) s = max(1, s * ((d - born + 1) / (today - born + 1)).clamp(0.0, 1.0));
    var g = 0.28 + 0.144 * s;
    if (day == null && overdue > 0) g *= (1 - overdue / 14).clamp(0.3, 1.0);
    return g.clamp(0.0, 1.0);
  }
}

class MemConst {
  final int index, book, unit;
  final Offset center;
  final List<MemStar> stars;
  final List<int> chain; // indices into stars (learned only), drawn as light lines
  const MemConst(this.index, this.book, this.unit, this.center, this.stars, this.chain);
  String get name => kConstellations[index % kConstellations.length][0];
  String get emoji => kConstellations[index % kConstellations.length][1];
  String get key => '${book}_$unit';
  String get lesson => '${Vocab.shortTitle(book)} • ${Vocab.unitLabel(book, unit)}';
  int get learned => stars.where((s) => s.learned).length;
  int get overdue => stars.where((s) => s.overdue > 0).length;
  bool get complete => stars.isNotEmpty && stars.every((s) => s.learned && s.strength >= 3);
  double get progress => stars.isEmpty ? 0 : stars.fold<double>(0, (a, s) => a + (s.learned ? s.strength.clamp(0, 3) / 3 : 0)) / stars.length;
  int bornDay() => stars.where((s) => s.learned).fold<int>(1 << 30, (a, s) => min(a, s.born));
}

class SkyMood {
  final double hour; // 0..24
  final int streak, gap; // gap = days since last practice
  const SkyMood(this.hour, this.streak, this.gap);
  int get meteors => streak >= 3 ? min(14, streak + 2) : 0;
  double get clouds => gap >= 2 ? ((gap - 1) / 4).clamp(0.0, 1.0) : 0;

  /// background gradient (top → bottom)
  List<Color> get colors {
    final h = hour;
    if (h >= 5 && h < 8) return const [Color(0xFF1B1F4B), Color(0xFF6B4A8C), Color(0xFFF29E7B)]; // dawn
    if (h >= 8 && h < 17) return const [Color(0xFF0B2A5C), Color(0xFF1E4F96), Color(0xFF4C86C9)]; // day
    if (h >= 17 && h < 20) return const [Color(0xFF1A1340), Color(0xFF5B2A6E), Color(0xFFE0706A)]; // dusk
    return const [Color(0xFF02030C), Color(0xFF070B22), Color(0xFF11143A)]; // night
  }

  /// how visible the stars are (day sky is washed out a little)
  double get starVis => (hour >= 8 && hour < 17) ? 0.78 : 1.0;
  String get label {
    final h = hour;
    if (h >= 5 && h < 8) return 'سپیده‌دم';
    if (h >= 8 && h < 17) return 'روز';
    if (h >= 17 && h < 20) return 'غروب';
    return 'شب پرستاره';
  }

  String get message {
    if (gap >= 2) return 'ابرها آمده‌اند… با یک مرور کوتاه آسمان باز می‌شود ☁️';
    if (meteors > 0) return '$streak روز پشت سر هم! شهاب‌باران به افتخار توست ☄️';
    if (gap == 0) return 'امروز تمرین کردی؛ آسمانت صاف است ✨';
    return 'یک تمرین کوچک امروز، ستاره‌ها را روشن نگه می‌دارد 🌙';
  }
}

class SkyData {
  final List<MemConst> consts;
  final List<MemStar> all;
  final int today, firstDay;
  final double radius; // half-size of the world
  final SkyMood mood;
  final List<String> newBadges;
  SkyData._(this.consts, this.all, this.today, this.firstDay, this.radius, this.mood, this.newBadges);

  int get learned => all.where((s) => s.learned).length;
  int get dim => all.where((s) => s.learned && s.overdue > 0).length;
  int get completeCount => consts.where((c) => c.complete).length;
  List<Word> get dueWords => [for (final s in all) if (s.learned && s.overdue >= 0 && (Store.srs[s.word.id]?.due ?? 1 << 30) <= today) s.word];

  static int _h(String s) {
    var h = 2166136261;
    for (final c in s.codeUnits) {
      h = ((h ^ c) * 16777619) & 0x7fffffff;
    }
    return h;
  }

  static double _r(String s) => (_h(s) % 100000) / 100000.0;

  static SkyData build({DateTime? now}) {
    final today = Store.today();
    final born = Store.jmap('sky_born');
    var bornDirty = false;
    final consts = <MemConst>[];
    final all = <MemStar>[];
    var k = 0;
    var maxR = 300.0;
    var first = today;
    final books = <int>[...Vocab.mainBookIds, ...Vocab.clipBookIds];
    for (final b in books) {
      if (b >= Vocab.books.length) continue;
      for (var u = 0; u < Vocab.unitCount(b); u++) {
        final words = Vocab.unit(b, u);
        // the very first unit is always in the sky (a dark seed for new learners)
        if (!words.any((w) => Store.srs.containsKey(w.id)) && !(b == books.first && u == 0)) continue;
        // golden-angle spiral of constellations
        final a = k * 2.39996323;
        final r = 170 + 150 * sqrt(k.toDouble());
        final c = Offset(cos(a) * r, sin(a) * r);
        maxR = max(maxR, r + 140);
        final stars = <MemStar>[];
        for (var i = 0; i < words.length; i++) {
          final w = words[i];
          final card = Store.srs[w.id];
          final learned = card != null && (card.reps > 0 || card.lapses > 0);
          final ang = _r('${w.id}a') * pi * 2;
          final rad = 22 + _r('${w.id}r') * 92;
          var bd = today;
          if (learned) {
            final v = born[w.id];
            if (v is num) {
              bd = v.toInt();
            } else {
              bd = min(today, max(today - 400, card.due - card.interval - 1));
              born[w.id] = bd;
              bornDirty = true;
            }
            first = min(first, bd);
          }
          stars.add(MemStar(w, c + Offset(cos(ang) * rad, sin(ang) * rad), learned, card?.strength ?? 0, card == null || !learned ? 0 : max(0, today - card.due), bd, _r('${w.id}s')));
        }
        // chain: learned stars ordered by angle around the centre → a figure
        final idx = [for (var i = 0; i < stars.length; i++) if (stars[i].learned) i];
        idx.sort((x, y) => (stars[x].pos - c).direction.compareTo((stars[y].pos - c).direction));
        consts.add(MemConst(k, b, u, c, stars, idx));
        all.addAll(stars);
        k++;
      }
    }
    if (bornDirty) Store.setJmap('sky_born', born);
    // badges for complete constellations
    final have = (Store.p.getStringList('sky_badges') ?? const <String>[]).toSet();
    final fresh = <String>[];
    for (final c in consts) {
      if (c.complete && !have.contains(c.key)) {
        have.add(c.key);
        fresh.add('${c.emoji} ${c.name}');
      }
    }
    if (fresh.isNotEmpty) Store.p.setStringList('sky_badges', have.toList());
    final n = now ?? DateTime.now();
    final last = Store.p.getInt('lastDay') ?? (today - 30);
    final mood = SkyMood(n.hour + n.minute / 60, Store.streak, max(0, today - last));
    return SkyData._(consts, all, today, min(first, today), maxR, mood, fresh);
  }

  // --------------------------------------------------------- world visits
  static void visit(String worldId) => Store.p.setInt('visit_$worldId', Store.today());
  static int daysAway(String worldId) {
    final v = Store.p.getInt('visit_$worldId');
    return v == null ? 999 : Store.today() - v;
  }

  /// a world you have not opened for a long time (for the buddy)
  static GalaxyWorld? lonelyWorld() {
    const ids = ['speaking', 'listening', 'writing', 'grammar', 'reading', 'tprs', 'roleplay', 'games', 'accent'];
    GalaxyWorld? best;
    var bestD = 6;
    for (final id in ids) {
      final d = daysAway(id);
      if (d != 999 && d > bestD) {
        bestD = d;
        best = worldById(id);
      }
    }
    return best;
  }

  static String dayLabel(int day, int today) {
    final d = today - day;
    if (d <= 0) return 'امروز';
    if (d == 1) return 'دیروز';
    if (d < 30) return '$d روز پیش';
    final dt = DateTime(2020, 1, 1).add(Duration(days: day));
    return '${dt.year}/${dt.month}/${dt.day}';
  }
}

// =====================================================================
//  Sound – every world is one voice of a small generated orchestra
// =====================================================================
class SkySound {
  static final ValueNotifier<bool> on = ValueNotifier<bool>(false);
  static AudioPlayer? _pl;
  static String _sig = '';
  static bool _inited = false;

  static void init() {
    if (_inited) return;
    _inited = true;
    on.value = Store.p.getBool('sky_music') ?? false;
  }

  static Future<void> toggle() async {
    init();
    on.value = !on.value;
    await Store.p.setBool('sky_music', on.value);
    if (on.value) {
      await play();
    } else {
      await stop();
    }
  }

  /// (world, 0..1 strength) of every voice that is already «awake»
  static List<double> voices() {
    final st = computeWorldStats();
    const ids = ['vocab', 'listening', 'speaking', 'reading', 'writing', 'grammar', 'tprs', 'games', 'series', 'roleplay'];
    return [
      for (final id in ids)
        () {
          final s = st[id];
          if (s == null) return 0.0;
          return (s.value * 0.6 + (s.level - 1) * 0.12).clamp(0.0, 1.0);
        }(),
    ];
  }

  static int awake() => voices().where((v) => v > 0.04).length;

  static Future<void> play() async {
    init();
    if (!on.value) return;
    try {
      final v = voices();
      final sig = v.map((e) => (e * 10).round()).join(',');
      _pl ??= AudioPlayer();
      if (sig == _sig && _pl!.state == PlayerState.playing) return;
      _sig = sig;
      final bytes = await compute(renderLoop, v);
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/shavix_sky_${sig.hashCode.abs()}.wav');
      if (!f.existsSync()) await f.writeAsBytes(bytes, flush: true);
      await _pl!.setReleaseMode(ReleaseMode.loop);
      await _pl!.play(DeviceFileSource(f.path), volume: 0.4);
    } catch (e) {
      debugPrint('sky sound: $e');
    }
  }

  static Future<void> stop() async {
    try {
      await _pl?.stop();
    } catch (_) {}
  }

  /// Renders a seamless 8 s loop (16 kHz, 16-bit mono WAV).
  /// Every frequency / LFO has a whole number of cycles in 8 s.
  static Uint8List renderLoop(List<double> v) {
    const sr = 16000, secs = 8, n = sr * secs;
    double q(double f) => (f * secs).roundToDouble() / secs;
    // pentatonic voices (C major pentatonic, spread over 3 octaves)
    final freqs = [329.63, 392.0, 440.0, 523.25, 587.33, 659.25, 783.99, 880.0, 196.0, 261.63].map(q).toList();
    final rates = [0.125, 0.25, 0.375, 0.125, 0.5, 0.25, 0.375, 0.625, 0.125, 0.25];
    final drone = [q(65.41), q(98.0), q(130.81)];
    final out = Float64List(n);
    for (var i = 0; i < n; i++) {
      final t = i / sr;
      // the quiet sky: a soft drone that is always there
      var s = 0.0;
      for (var d = 0; d < drone.length; d++) {
        s += sin(2 * pi * drone[d] * t) * (0.05 - d * 0.012) * (0.75 + 0.25 * sin(2 * pi * 0.125 * t + d));
      }
      for (var k = 0; k < v.length && k < freqs.length; k++) {
        final a = v[k];
        if (a <= 0.04) continue;
        final lfo = 0.5 + 0.5 * sin(2 * pi * rates[k] * t + k * 1.7);
        final f = freqs[k];
        // warm tone: fundamental + a little 2nd / 3rd harmonic
        final w = sin(2 * pi * f * t) + 0.25 * sin(4 * pi * f * t) + (k.isEven ? 0.1 * sin(6 * pi * f * t) : 0);
        s += w * a * 0.055 * lfo;
        // the strongest voices also play a gentle «pluck» every 2 seconds
        if (a > 0.5) {
          final ph = (t + k * 0.25) % 2.0;
          s += sin(2 * pi * f * 2 * t) * exp(-ph * 4.5) * a * 0.05;
        }
      }
      out[i] = s;
    }
    var peak = 0.0;
    for (final x in out) {
      peak = max(peak, x.abs());
    }
    final g = peak > 0.9 ? 0.9 / peak : 1.0;
    final data = ByteData(44 + n * 2);
    void str(int o, String s) {
      for (var i = 0; i < s.length; i++) {
        data.setUint8(o + i, s.codeUnitAt(i));
      }
    }

    str(0, 'RIFF');
    data.setUint32(4, 36 + n * 2, Endian.little);
    str(8, 'WAVE');
    str(12, 'fmt ');
    data.setUint32(16, 16, Endian.little);
    data.setUint16(20, 1, Endian.little);
    data.setUint16(22, 1, Endian.little);
    data.setUint32(24, sr, Endian.little);
    data.setUint32(28, sr * 2, Endian.little);
    data.setUint16(32, 2, Endian.little);
    data.setUint16(34, 16, Endian.little);
    str(36, 'data');
    data.setUint32(40, n * 2, Endian.little);
    for (var i = 0; i < n; i++) {
      data.setInt16(44 + i * 2, (out[i] * g * 32767).round().clamp(-32768, 32767), Endian.little);
    }
    return data.buffer.asUint8List();
  }
}

// =====================================================================
//  Tilt – parallax from the phone's gyroscope / accelerometer
// =====================================================================
class Tilt {
  static final ValueNotifier<Offset> offset = ValueNotifier<Offset>(Offset.zero);
  static StreamSubscription? _sub;
  static int _users = 0;
  static Offset _s = Offset.zero;

  static void start() {
    _users++;
    if (_sub != null) return;
    try {
      if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return;
      _sub = accelerometerEventStream(samplingPeriod: SensorInterval.uiInterval).listen((e) {
        // x: left/right tilt, y: forward/back (≈9.8 when upright)
        final target = Offset((-e.x / 9.8).clamp(-1.0, 1.0), ((e.y - 6.5) / 9.8).clamp(-1.0, 1.0));
        _s = Offset.lerp(_s, target, 0.12)!;
        if ((_s - offset.value).distance > 0.004) offset.value = _s;
      }, onError: (_) {}, cancelOnError: true);
    } catch (_) {
      _sub = null;
    }
  }

  static void stop() {
    _users = max(0, _users - 1);
    if (_users == 0) {
      _sub?.cancel();
      _sub = null;
    }
  }

  /// desktop: the mouse position (−1..1) drives the same parallax
  static void mouse(Offset local, Size size) {
    if (size.isEmpty) return;
    offset.value = Offset((local.dx / size.width) * 2 - 1, (local.dy / size.height) * 2 - 1) * 0.6;
  }
}

// =====================================================================
//  Glass – frosted panels with light passing through
// =====================================================================
class Glass extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius, blur;
  final Color? tint;
  final VoidCallback? onTap;
  const Glass({super.key, required this.child, this.padding = const EdgeInsets.all(12), this.radius = 22, this.blur = 18, this.tint, this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = tint ?? Colors.white;
    Widget body = Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [t.withAlpha(46), t.withAlpha(14), Colors.black.withAlpha(60)],
          stops: const [0, 0.55, 1],
        ),
        border: Border.all(color: Colors.white.withAlpha(40), width: 1),
        boxShadow: [BoxShadow(color: Colors.black.withAlpha(70), blurRadius: 24, offset: const Offset(0, 10))],
      ),
      child: child,
    );
    if (onTap != null) {
      body = Material(type: MaterialType.transparency, child: InkWell(borderRadius: BorderRadius.circular(radius), onTap: onTap, child: body));
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur), child: body),
    );
  }
}

class GlassButton extends StatelessWidget {
  final IconData? icon;
  final String? emoji;
  final String label;
  final VoidCallback onTap;
  final Color? tint;
  final bool showLabel;
  final int badge;
  const GlassButton({super.key, this.icon, this.emoji, required this.label, required this.onTap, this.tint, this.showLabel = false, this.badge = 0});
  @override
  Widget build(BuildContext context) {
    final ic = emoji != null ? Text(emoji!, style: const TextStyle(fontSize: 20)) : Icon(icon, color: kSkyInk, size: 22);
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        label: label,
        child: Stack(clipBehavior: Clip.none, children: [
          Glass(
            radius: 18,
            blur: 14,
            tint: tint,
            onTap: onTap,
            padding: EdgeInsets.symmetric(horizontal: showLabel ? 14 : 11, vertical: 11),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              ic,
              if (showLabel) ...[
                const SizedBox(width: 8),
                Text(label, style: const TextStyle(color: kSkyInk, fontWeight: FontWeight.w800, fontSize: 13)),
              ],
            ]),
          ),
          if (badge > 0)
            PositionedDirectional(
              top: -4,
              end: -4,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(color: const Color(0xFFFF4D6D), borderRadius: BorderRadius.circular(9)),
                child: Text(badge > 99 ? '99+' : '$badge', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)),
              ),
            ),
        ]),
      ),
    );
  }
}

// =====================================================================
//  SkyBuddy – the little space fox
// =====================================================================
enum BuddyMood { happy, point, sleep, idle, lonely }

class BuddyState {
  final BuddyMood mood;
  final String say;
  final String? worldId;
  const BuddyState(this.mood, this.say, [this.worldId]);

  static BuddyState now() {
    final xp = Store.xp;
    final seen = Store.p.getInt('buddy_xp') ?? xp;
    final due = Store.dueIds().where((e) => Vocab.byId.containsKey(e)).length;
    final last = Store.p.getInt('lastDay') ?? (Store.today() - 30);
    final gap = Store.today() - last;
    if (xp > seen) {
      Store.p.setInt('buddy_xp', xp);
      return BuddyState(BuddyMood.happy, 'آفرین! +${xp - seen} امتیاز 🎉 ادامه بده!');
    }
    if (Store.p.getInt('buddy_xp') == null) Store.p.setInt('buddy_xp', xp);
    if (gap >= 2) return const BuddyState(BuddyMood.sleep, 'خوابم برده بود… بیا با هم یه مرور کوچیک کنیم؟ 💤');
    if (due > 0) return BuddyState(BuddyMood.point, '$due ستاره دارن کم‌نور می‌شن! بریم مرور 👉', 'review');
    final lone = SkyData.lonelyWorld();
    if (lone != null) return BuddyState(BuddyMood.lonely, 'دلم برای «${lone.fa}» تنگ شده… ${SkyData.daysAway(lone.id)} روزه نرفتیم!', lone.id);
    return const BuddyState(BuddyMood.idle, 'من همسفرتم! هر وقت خواستی «سفر شبانه» رو بزن 🚀');
  }
}

class SkyBuddy extends StatefulWidget {
  final void Function(BuddyState s)? onTap;
  final double size;
  final bool bubble;
  const SkyBuddy({super.key, this.onTap, this.size = 46, this.bubble = true});
  @override
  State<SkyBuddy> createState() => _SkyBuddyState();
}

class _SkyBuddyState extends State<SkyBuddy> with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400))..repeat();
  BuddyState s = BuddyState.now();
  bool open = true;
  Timer? _hide;

  @override
  void initState() {
    super.initState();
    Store.tick.addListener(_re);
    _autoHide();
  }

  void _autoHide() {
    _hide?.cancel();
    open = widget.bubble;
    _hide = Timer(const Duration(seconds: 7), () {
      if (mounted) setState(() => open = false);
    });
  }

  void _re() {
    if (!mounted) return;
    setState(() => s = BuddyState.now());
    _autoHide();
  }

  @override
  void dispose() {
    Store.tick.removeListener(_re);
    _hide?.cancel();
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.of(context).disableAnimations;
    final face = switch (s.mood) { BuddyMood.sleep => '😴', BuddyMood.happy => '🦊', _ => '🦊' };
    final extra = switch (s.mood) { BuddyMood.sleep => '💤', BuddyMood.happy => '✨', BuddyMood.point => '👉', BuddyMood.lonely => '🥺', BuddyMood.idle => '' };
    return Semantics(
      button: true,
      label: 'همسفر: ${s.say}',
      child: GestureDetector(
        onTap: () {
          if (!open) {
            setState(() => open = true);
            _autoHide();
            return;
          }
          widget.onTap?.call(s);
        },
        child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.center, children: [
          AnimatedBuilder(
            animation: _a,
            builder: (context, _) {
              final t = reduce ? 0.0 : _a.value;
              double dy = 0, rot = 0, sc = 1;
              switch (s.mood) {
                case BuddyMood.happy:
                  dy = -(sin(t * pi * 4).abs()) * 9;
                  rot = sin(t * pi * 4) * 0.12;
                  break;
                case BuddyMood.sleep:
                  sc = 1 + sin(t * pi * 2) * 0.04; // breathing
                  rot = -0.25;
                  break;
                case BuddyMood.point:
                  rot = sin(t * pi * 2) * 0.08;
                  dy = sin(t * pi * 2) * 2;
                  break;
                case BuddyMood.lonely:
                  rot = sin(t * pi * 2) * 0.05 - 0.08;
                  break;
                case BuddyMood.idle:
                  dy = sin(t * pi * 2) * 3; // floating
              }
              final blink = !reduce && s.mood != BuddyMood.sleep && (t * 2400 % 2400) > 2300;
              return SizedBox(
                width: widget.size + 16,
                height: widget.size + 18,
                child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
                  // soft glow
                  Container(
                    width: widget.size,
                    height: widget.size,
                    decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: const Color(0xFFFF9A4D).withAlpha(s.mood == BuddyMood.sleep ? 30 : 90), blurRadius: 22)]),
                  ),
                  Transform.translate(
                    offset: Offset(0, dy),
                    child: Transform.rotate(
                      angle: rot,
                      child: Transform.scale(
                        scale: sc,
                        child: Text(blink ? '😌' : face, style: TextStyle(fontSize: widget.size * 0.8)),
                      ),
                    ),
                  ),
                  // tiny space helmet ring
                  Positioned(
                    bottom: 2,
                    child: Container(width: widget.size * 0.7, height: 5, decoration: BoxDecoration(color: Colors.white.withAlpha(50), borderRadius: BorderRadius.circular(4))),
                  ),
                  if (extra.isNotEmpty)
                    Positioned(
                      top: s.mood == BuddyMood.sleep ? -4 - (t * 8) : -2,
                      right: s.mood == BuddyMood.point ? null : -2,
                      left: s.mood == BuddyMood.point ? -6 : null,
                      child: Opacity(opacity: s.mood == BuddyMood.sleep ? (1 - t).clamp(0.2, 1.0) : 1, child: Text(extra, style: const TextStyle(fontSize: 15))),
                    ),
                ]),
              );
            },
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            child: open
                ? ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 210),
                    child: Glass(
                      radius: 16,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      child: Text(s.say, style: const TextStyle(color: kSkyInk, fontSize: 12, height: 1.45, fontWeight: FontWeight.w600)),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ]),
      ),
    );
  }
}
