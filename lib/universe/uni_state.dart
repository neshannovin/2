import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import '../core/store.dart';
import '../cosmos/galaxy_map.dart';
import 'uni_ideas.dart';

// =====================================================================
//  Shavix 5.0 – local state of the living worlds (synced with the account
//  like every other user key of Store.p):
//    passport stamps · flags · ghost records · daily missions · weekly
//    challenges · world XP of the week (governor) · pinned wonders ·
//    journal · invisible mode · galaxy events
// =====================================================================

class Mission {
  final String id, emoji, fa;
  final int goal, xp;
  final String counter; // key in the day map
  const Mission(this.id, this.emoji, this.fa, this.counter, this.goal, this.xp);
}

class Challenge {
  final String id, emoji, fa;
  final int goal, xp;
  final String counter;
  const Challenge(this.id, this.emoji, this.fa, this.counter, this.goal, this.xp);
}

class GalaxyEvent {
  final String worldId;
  final DateTime start, end;
  final String fa;
  const GalaxyEvent(this.worldId, this.start, this.end, this.fa);
  bool get live {
    final n = DateTime.now();
    return n.isAfter(start) && n.isBefore(end);
  }
}

/// Order of the worlds on the helix (front → far end). The Sun (classes)
/// glows on the side, moons orbit their parent planet.
const kHelixOrder = <String>['accent', 'speaking', 'vocab', 'writing', 'grammar', 'series', 'skills', 'roleplay', 'placement', 'review', 'mailbox', 'atlas', 'labs', 'achievements'];
const kHelixMoons = <String, List<String>>{
  'vocab': ['tprs'],
  'grammar': ['games', 'listening'],
  'series': ['reading'],
};

String? skillOfWorld(String id) => const {
      'vocab': 'vocab',
      'listening': 'listening',
      'speaking': 'speaking',
      'accent': 'speaking',
      'writing': 'writing',
      'grammar': 'grammar',
      'reading': 'reading',
      'tprs': 'tprs',
      'games': 'games',
      'skills': 'exam',
      'placement': 'exam',
      'roleplay': 'speaking',
      'series': 'listening',
    }[id];

class Uni {
  static final ValueNotifier<int> changed = ValueNotifier<int>(0);
  static void _bump() => changed.value++;

  // ------------------------------------------------------------ json helpers
  static Map<String, dynamic> _j(String k) {
    try {
      final s = Store.p.getString(k);
      if (s == null || s.isEmpty) return <String, dynamic>{};
      final v = jsonDecode(s);
      return v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  static Future<void> _setJ(String k, Map<String, dynamic> m) async {
    await Store.p.setString(k, jsonEncode(m));
    _bump();
  }

  static int _int(Object? v) => v is num ? v.toInt() : (int.tryParse('$v') ?? 0);

  static int get week => Store.today() ~/ 7;

  // ------------------------------------------------------------ passport
  static Map<String, dynamic> get passport => _j('uni_passport');
  static bool stamped(String id) => passport.containsKey(id);
  static Future<bool> stamp(String id) async {
    final m = passport;
    final first = !m.containsKey(id);
    if (first) m[id] = Store.today();
    await _setJ('uni_passport', m);
    await countToday('visits', unique: id);
    await countWeek('worlds', unique: id);
    return first;
  }

  // ------------------------------------------------------------ flags
  /// Levels of a world on which a flag was planted.
  static List<int> flags(String id) {
    final v = _j('uni_flags')[id];
    return v is List ? [for (final e in v) _int(e)] : <int>[];
  }

  static int get totalFlags {
    var n = 0;
    _j('uni_flags').forEach((k, v) => n += v is List ? v.length : 0);
    return n;
  }

  static Future<bool> plantFlag(String id, int level) async {
    final m = _j('uni_flags');
    final l = flags(id);
    if (l.contains(level)) return false;
    l.add(level);
    m[id] = l;
    await _setJ('uni_flags', m);
    return true;
  }

  // ------------------------------------------------------------ ghost records
  static int best(String id) => Store.p.getInt('uni_best_$id') ?? 0;
  static Future<bool> saveBest(String id, int score) async {
    if (score <= best(id)) return false;
    await Store.p.setInt('uni_best_$id', score);
    _bump();
    return true;
  }

  // ------------------------------------------------------------ day / week counters
  static Map<String, dynamic> get today => _j('uni_day_${Store.today()}');
  static int todayCount(String k) {
    final v = today[k];
    if (v is List) return v.length;
    return _int(v);
  }

  static Future<void> countToday(String k, {int by = 1, String? unique}) async {
    final key = 'uni_day_${Store.today()}';
    final m = _j(key);
    if (unique != null) {
      final l = m[k] is List ? List<String>.from((m[k] as List).map((e) => '$e')) : <String>[];
      if (l.contains(unique)) return;
      l.add(unique);
      m[k] = l;
    } else {
      m[k] = _int(m[k]) + by;
    }
    await _setJ(key, m);
    // keep only the last 10 days
    final t = Store.today();
    for (final old in Store.p.getKeys().where((e) => e.startsWith('uni_day_')).toList()) {
      final d = int.tryParse(old.substring(8)) ?? t;
      if (t - d > 10) await Store.p.remove(old);
    }
  }

  static Map<String, dynamic> get thisWeek => _j('uni_week_$week');
  static int weekCount(String k) {
    final v = thisWeek[k];
    if (v is List) return v.length;
    return _int(v);
  }

  static Future<void> countWeek(String k, {int by = 1, String? unique}) async {
    final key = 'uni_week_$week';
    final m = _j(key);
    if (unique != null) {
      final l = m[k] is List ? List<String>.from((m[k] as List).map((e) => '$e')) : <String>[];
      if (l.contains(unique)) return;
      l.add(unique);
      m[k] = l;
    } else {
      m[k] = _int(m[k]) + by;
    }
    await _setJ(key, m);
  }

  /// XP earned inside a world this week (for «فرماندار سیاره»).
  static int worldXp(String id) => _int(_j('uni_wxp_$week')[id]);

  /// Rewards an activity: XP (with the right skill), counters, world XP.
  static Future<void> reward(String worldId, int xp, {String? counter}) async {
    if (xp > 0) {
      await Store.addXp(xp, skill: skillOfWorld(worldId));
      final key = 'uni_wxp_$week';
      final m = _j(key);
      m[worldId] = _int(m[worldId]) + xp;
      await _setJ(key, m);
    }
    if (counter != null) {
      await countToday(counter);
      await countWeek(counter);
    }
  }

  // ------------------------------------------------------------ missions
  static const _pool = <Mission>[
    Mission('m_visit3', '🛂', 'به ۳ جهان مختلف سفر کن', 'visits', 3, 15),
    Mission('m_quiz', '🧩', 'یک آزمونک در هر جهانی کامل کن', 'quiz', 1, 10),
    Mission('m_quiz3', '🧩', '۳ آزمونک کامل کن', 'quiz', 3, 25),
    Mission('m_say', '🗣️', 'جمله‌های یک جهان را بلند تکرار کن', 'say', 1, 10),
    Mission('m_write', '✍️', 'یک متن کوتاه در یک جهان بنویس', 'write', 1, 15),
    Mission('m_rain', '🌧️', 'یک دور «باران واژه» بازی کن', 'rain', 1, 10),
    Mission('m_capsule', '💌', 'یک کپسول زمان بگذار', 'capsule', 1, 10),
    Mission('m_focus', '🧘', 'یک جلسه‌ی تمرکز را تمام کن', 'focus', 1, 15),
    Mission('m_spell', '🔤', 'یک دور هجی را تمام کن', 'spell', 1, 10),
    Mission('m_listen', '👂', 'یک دور شنیدن را تمام کن', 'listen', 1, 10),
    Mission('m_fact', '🔭', 'دانستنی‌های یک جهان را بخوان', 'fact', 1, 5),
    Mission('m_ghost', '👻', 'با شبح خودت مسابقه بده', 'ghost', 1, 10),
  ];

  static List<Mission> missionsToday() {
    final r = Random(Store.today() * 31 + 7);
    final l = List<Mission>.from(_pool)..shuffle(r);
    final out = <Mission>[];
    final used = <String>{};
    for (final m in l) {
      if (used.add(m.counter)) out.add(m);
      if (out.length == 3) break;
    }
    return out;
  }

  static bool missionDone(Mission m) => todayCount(m.counter) >= m.goal;
  static bool missionClaimed(Mission m) => (today['claimed'] is List) && (today['claimed'] as List).contains(m.id);
  static Future<bool> claimMission(Mission m) async {
    if (!missionDone(m) || missionClaimed(m)) return false;
    await countToday('claimed', unique: m.id);
    await Store.addXp(m.xp);
    _bump();
    return true;
  }

  static int get missionsLeft => missionsToday().where((m) => !missionClaimed(m)).length;

  // ------------------------------------------------------------ weekly challenges
  static const kChallenges = <Challenge>[
    Challenge('c_worlds', '🧭', 'در این هفته به ۸ جهان سفر کن', 'worlds', 8, 60),
    Challenge('c_quiz', '🧩', '۱۵ آزمونک در این هفته', 'quiz', 15, 80),
    Challenge('c_write', '✍️', '۵ متن در این هفته بنویس', 'write', 5, 70),
    Challenge('c_focus', '🧘', '۵ جلسه‌ی تمرکز', 'focus', 5, 60),
    Challenge('c_duel', '⚔️', '۳ دوئل یا مسابقه با شبح', 'duel', 3, 60),
    Challenge('c_say', '🗣️', '۷ بار تمرین گفتن', 'say', 7, 50),
  ];

  static bool challengeClaimed(Challenge c) => (thisWeek['claimed'] is List) && (thisWeek['claimed'] as List).contains(c.id);
  static Future<bool> claimChallenge(Challenge c) async {
    if (weekCount(c.counter) < c.goal || challengeClaimed(c)) return false;
    await countWeek('claimed', unique: c.id);
    await Store.addXp(c.xp);
    _bump();
    return true;
  }

  // ------------------------------------------------------------ events
  /// One galaxy event every evening 21:00–21:30 in a rotating world.
  static GalaxyEvent eventFor(int dayOffset) {
    final n = DateTime.now();
    final d = DateTime(n.year, n.month, n.day).add(Duration(days: dayOffset));
    final dayNo = Store.today() + dayOffset;
    final ids = kHelixOrder;
    final w = ids[(dayNo * 5 + 3) % ids.length];
    final start = DateTime(d.year, d.month, d.day, 21);
    final name = worldById(w)?.fa ?? w;
    return GalaxyEvent(w, start, start.add(const Duration(minutes: 30)), 'بارش شهابی $name: آزمونک با XP دوبرابر');
  }

  static GalaxyEvent get nextEvent {
    final e = eventFor(0);
    if (DateTime.now().isBefore(e.end)) return e;
    return eventFor(1);
  }

  // ------------------------------------------------------------ pinned wonders
  static List<String> pins(String world) => Store.p.getStringList('uni_pins_$world') ?? const <String>[];
  static Future<void> togglePin(String world, String fx) async {
    final l = List<String>.from(pins(world));
    if (!l.remove(fx)) l.add(fx);
    await Store.p.setStringList('uni_pins_$world', l);
    _bump();
  }

  // ------------------------------------------------------------ journal
  static List<Map<String, dynamic>> get journal {
    final m = _j('uni_journal');
    final l = m['items'];
    return l is List ? [for (final e in l) if (e is Map) Map<String, dynamic>.from(e)] : <Map<String, dynamic>>[];
  }

  static Future<void> addJournal(String world, String prompt, String text) async {
    final l = journal;
    l.insert(0, {'w': world, 'p': prompt, 't': text, 'at': DateTime.now().millisecondsSinceEpoch});
    while (l.length > 120) {
      l.removeLast();
    }
    await _setJ('uni_journal', {'items': l});
  }

  // ------------------------------------------------------------ local capsules (offline)
  static List<Map<String, dynamic>> localCapsules(String world) {
    final l = _j('uni_caps')[world];
    return l is List ? [for (final e in l) if (e is Map) Map<String, dynamic>.from(e)] : <Map<String, dynamic>>[];
  }

  static Future<void> addLocalCapsule(String world, String text) async {
    final m = _j('uni_caps');
    final l = localCapsules(world);
    l.insert(0, {'t': text, 'at': DateTime.now().millisecondsSinceEpoch});
    while (l.length > 30) {
      l.removeLast();
    }
    m[world] = l;
    await _setJ('uni_caps', m);
  }

  // ------------------------------------------------------------ settings
  static bool get invisible => Store.p.getBool('uni_invisible') ?? false;
  static Future<void> setInvisible(bool v) async {
    await Store.p.setBool('uni_invisible', v);
    _bump();
  }

  static String get roverName => Store.p.getString('uni_rover') ?? 'پیکو';
  static Future<void> setRoverName(String v) async {
    await Store.p.setString('uni_rover', v.trim().isEmpty ? 'پیکو' : v.trim());
    _bump();
  }

  /// Friends (accepted contacts) – {userId: {name, avatar}}.
  static Map<String, dynamic> get friends => _j('uni_friends');
  static Future<void> addFriend(String id, String name, String avatar) async {
    final m = friends;
    m[id] = {'name': name, 'avatar': avatar};
    await _setJ('uni_friends', m);
  }

  static Future<void> removeFriend(String id) async {
    final m = friends;
    m.remove(id);
    await _setJ('uni_friends', m);
  }

  /// Blocked users (never shown, requests ignored).
  static Set<String> get blocked => (Store.p.getStringList('uni_blocked') ?? const <String>[]).toSet();
  static Future<void> block(String id) async {
    final s = blocked..add(id);
    await Store.p.setStringList('uni_blocked', s.toList());
    await removeFriend(id);
  }

  static Future<void> unblock(String id) async {
    final s = blocked..remove(id);
    await Store.p.setStringList('uni_blocked', s.toList());
    _bump();
  }

  // ------------------------------------------------------------ weather
  /// A world «storms» when it is behind: low progress after a visit, or
  /// (Earth) many stubborn words.
  static bool stormy(String id, Map<String, WorldStat> stats) {
    if (id == 'vocab' && Store.stubborn().length >= 6) return true;
    final s = stats[id];
    if (s == null) return false;
    if (id == 'review') return s.value < 0.5;
    if (id == 'mailbox') return s.value < 0.5;
    return stamped(id) && s.level <= 1 && s.value < 0.08;
  }

  // ------------------------------------------------------------ word of day
  static WWord wordOfDay() {
    final all = <WWord>[for (final p in kPacks.values) ...p.words];
    return all[(Store.today() * 13) % all.length];
  }
}
