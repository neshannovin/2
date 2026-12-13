import 'dart:math';
import 'package:flutter/material.dart';
import '../core/store.dart';
import 'cosmos_bodies.dart';

// =====================================================================
//  Shavix 4.2 – real astronomy data for the learning galaxy
//   • 26 real celestial bodies (planets, moons, stars, nebulae, a galaxy,
//     a black hole and exoplanets) with real facts, English words and a
//     render «look»; every part of the app lives on one of them
//     (see galaxy_map.dart)
//   • real Moon phase, «visited» passport, the chosen backdrop world
//  v4.2: «کیهان من» (birth date, signs, horoscope) was removed – it had
//  nothing to do with learning. Old birth data is wiped from the device.
// =====================================================================

enum BodyKind { star, planet, dwarf, moon, nebula, galaxy, blackHole, exoplanet }

/// How a body is drawn by cosmos_render.dart.
class BodyLook {
  /// texture generator: cratered, gas, ice, earth, venus, mars, lava, io,
  /// europa, titan, pluto, sun, star, none
  final String tex;
  final List<Color> palette;
  final Color atmosphere;
  final double atmo; // 0..1 strength of the atmospheric rim
  final double spin; // texture turns per ~minute (radians / second)
  final double tilt; // axial tilt shown on screen (radians)
  final bool rings;
  final List<Color> ringColors;
  final bool clouds;
  final Color glow; // star / special glow colour
  final int seed;
  const BodyLook({
    this.tex = 'cratered',
    this.palette = const [Color(0xFF8A8A8A), Color(0xFF5A5A5A), Color(0xFF3A3A3A)],
    this.atmosphere = const Color(0x00000000),
    this.atmo = 0,
    this.spin = 0.03,
    this.tilt = 0,
    this.rings = false,
    this.ringColors = const [Color(0xFFD9C7A0), Color(0xFFA88F68), Color(0xFF7A6448)],
    this.clouds = false,
    this.glow = const Color(0xFFFFFFFF),
    this.seed = 1,
  });
}

class Fact {
  final String label, value;
  const Fact(this.label, this.value);
}

class CosmoWord {
  final String en, fa;
  const CosmoWord(this.en, this.fa);
}

class Body {
  final String id, fa, en, subtitleFa, emoji;
  final BodyKind kind;
  final BodyLook look;
  final List<Fact> facts;
  final List<String> wondersFa; // «آیا می‌دانستی؟»
  final String mythFa; // the story behind the name
  final List<CosmoWord> words; // English words of this world
  final String mottoEn, mottoFa; // an English line to learn
  final double gravity; // in g (0 = not meaningful)
  final double yearInEarthYears; // 0 = not meaningful
  final double orbitAu; // distance from the Sun (orrery), 0 = not in orrery
  const Body({
    required this.id,
    required this.fa,
    required this.en,
    required this.subtitleFa,
    required this.emoji,
    required this.kind,
    required this.look,
    required this.facts,
    required this.wondersFa,
    required this.mythFa,
    required this.words,
    required this.mottoEn,
    required this.mottoFa,
    this.gravity = 0,
    this.yearInEarthYears = 0,
    this.orbitAu = 0,
  });

  bool get isSphere => kind == BodyKind.planet || kind == BodyKind.dwarf || kind == BodyKind.moon || kind == BodyKind.exoplanet;
  bool get isLuminous => kind == BodyKind.star || kind == BodyKind.nebula || kind == BodyKind.galaxy || kind == BodyKind.blackHole;

  /// UI accent that matches the body.
  Color get accent {
    if (isLuminous) return look.glow;
    if (look.atmo > 0.3) return look.atmosphere.withAlpha(255);
    return look.palette[min(1, look.palette.length - 1)];
  }

  String get kindFa => const {
        BodyKind.star: 'ستاره',
        BodyKind.planet: 'سیاره',
        BodyKind.dwarf: 'سیاره کوتوله',
        BodyKind.moon: 'قمر',
        BodyKind.nebula: 'سحابی',
        BodyKind.galaxy: 'کهکشان',
        BodyKind.blackHole: 'سیاهچاله',
        BodyKind.exoplanet: 'سیاره فراخورشیدی',
      }[kind]!;
}

// ------------------------------------------------------------------ Cosmos
class Cosmos {
  static const List<Body> bodies = kBodies;
  static final Map<String, Body> byId = {for (final b in kBodies) b.id: b};
  static Body body(String id) => byId[id] ?? byId['earth']!;



  // ---------------------------------------------------------------- state
  static final ValueNotifier<String> current = ValueNotifier<String>('earth');
  static final ValueNotifier<int> changed = ValueNotifier<int>(0);
  static Set<String> visited = <String>{};

  static void load() {
    try {
      final p = Store.p;
      // v4.2: the birth-date / horoscope feature is gone – remove its data
      for (final k in const ['cosmos_birth', 'cosmos_jalali', 'cosmos_weight', 'cosmos_asked']) {
        if (p.containsKey(k)) p.remove(k);
      }
      visited = (p.getStringList('cosmos_visited') ?? const <String>[]).toSet();
      final c = p.getString('cosmos_current');
      current.value = (c != null && byId.containsKey(c)) ? c : 'earth';
    } catch (_) {}
  }

  static Future<void> select(String id) async {
    if (!byId.containsKey(id)) return;
    current.value = id;
    visited.add(id);
    await Store.p.setString('cosmos_current', id);
    await Store.p.setStringList('cosmos_visited', visited.toList());
    changed.value++;
  }

  static Future<void> markVisited(String id) async {
    if (visited.add(id)) {
      await Store.p.setStringList('cosmos_visited', visited.toList());
      changed.value++;
    }
  }

  static Body get bodyNow => body(current.value);

  // ---------------------------------------------------------------- moon
  /// Real Moon phase 0..1 (0 = new, 0.5 = full) from a reference new moon.
  static double moonPhase([DateTime? at]) {
    final t = (at ?? DateTime.now()).toUtc();
    final ref = DateTime.utc(2000, 1, 6, 18, 14);
    const syn = 29.530588853;
    final days = t.difference(ref).inSeconds / 86400.0;
    var ph = (days % syn) / syn;
    if (ph < 0) ph += 1;
    return ph;
  }

  static String moonPhaseFa(double ph) {
    if (ph < 0.03 || ph > 0.97) return 'ماه نو';
    if (ph < 0.22) return 'هلال افزاینده';
    if (ph < 0.28) return 'تربیع اول';
    if (ph < 0.47) return 'کوژ افزاینده';
    if (ph < 0.53) return 'ماه کامل (بدر)';
    if (ph < 0.72) return 'کوژ کاهنده';
    if (ph < 0.78) return 'تربیع آخر';
    return 'هلال کاهنده';
  }

  static String moonPhaseEn(double ph) {
    if (ph < 0.03 || ph > 0.97) return 'New Moon';
    if (ph < 0.22) return 'Waxing Crescent';
    if (ph < 0.28) return 'First Quarter';
    if (ph < 0.47) return 'Waxing Gibbous';
    if (ph < 0.53) return 'Full Moon';
    if (ph < 0.72) return 'Waning Gibbous';
    if (ph < 0.78) return 'Last Quarter';
    return 'Waning Crescent';
  }

  /// A deterministic «word of the day» from a body.
  static CosmoWord wordOfDay(Body b) => b.words[(Store.today() + b.id.length) % b.words.length];

  // ---------------------------------------------------------------- format
  static String faNum(Object n) {
    const d = ['۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'];
    final sb = StringBuffer();
    for (final c in n.toString().split('')) {
      final i = c.codeUnitAt(0) - 48;
      if (i >= 0 && i <= 9) {
        sb.write(d[i]);
      } else if (c == '.') {
        sb.write('٫');
      } else if (c == ',') {
        sb.write('٬');
      } else {
        sb.write(c);
      }
    }
    return sb.toString();
  }

  static String faInt(num n) {
    final s = n.round().abs().toString();
    final out = StringBuffer();
    if (n < 0) out.write('-');
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) out.write(',');
      out.write(s[i]);
    }
    return faNum(out.toString());
  }

  static String faDec(double n, [int digits = 1]) => faNum(n.toStringAsFixed(digits));

  /// Big numbers in readable Persian (e.g. ۲۳٫۵ میلیارد).
  static String faBig(double n) {
    if (n >= 1e9) return '${faDec(n / 1e9)} میلیارد';
    if (n >= 1e6) return '${faDec(n / 1e6)} میلیون';
    return faInt(n);
  }
}
