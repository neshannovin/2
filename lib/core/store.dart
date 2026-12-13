import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'prefs.dart';

/// One spaced-repetition card (SM-2 inspired, tuned for vocabulary).
class SrsCard {
  double ease;
  int interval; // days
  int due; // day number
  int reps;
  int lapses;
  SrsCard({this.ease = 2.5, this.interval = 0, this.due = 0, this.reps = 0, this.lapses = 0});

  Map<String, dynamic> toJson() => {'e': ease, 'i': interval, 'd': due, 'r': reps, 'l': lapses};
  factory SrsCard.fromJson(Map<String, dynamic> j) => SrsCard(
        ease: (j['e'] as num).toDouble(),
        interval: (j['i'] as num).toInt(),
        due: (j['d'] as num).toInt(),
        reps: (j['r'] as num).toInt(),
        lapses: (j['l'] as num).toInt(),
      );

  bool get mastered => interval >= 21;

  /// 0..5 strength used for the mastery dots in the UI.
  int get strength {
    if (reps == 0) return 0;
    if (interval >= 21) return 5;
    if (interval >= 10) return 4;
    if (interval >= 5) return 3;
    if (interval >= 2) return 2;
    return 1;
  }

  /// grade: 0 = forgot, 1 = hard, 2 = good, 3 = easy
  void review(int grade) {
    final today = Store.today();
    if (grade == 0) {
      reps = 0;
      lapses++;
      interval = 0;
      ease = max(1.3, ease - 0.2);
      due = today;
      return;
    }
    reps++;
    if (reps == 1) {
      interval = grade == 3 ? 3 : 1;
    } else if (reps == 2) {
      interval = grade == 1 ? 3 : (grade == 3 ? 8 : 6);
    } else {
      final f = grade == 1 ? 0.8 : (grade == 3 ? 1.35 : 1.0);
      final int next = (interval * ease * f).round();
      interval = min(365, max(interval + 1, next));
    }
    if (grade == 1) ease = max(1.3, ease - 0.15);
    if (grade == 3) ease = min(3.0, ease + 0.15);
    due = today + interval;
  }
}

class Store {
  /// SharedPreferences behind a change-tracking proxy (see prefs.dart).
  static late Prefs p;
  static final Map<String, SrsCard> srs = {};
  static final ValueNotifier<bool> dark = ValueNotifier<bool>(false);
  static final ValueNotifier<int> tick = ValueNotifier<int>(0); // bump to refresh UI

  // Teacher access is decided by the account role on the server (Cloud).
  static const String teacherName = 'آموزشگاه توکان';
  static const String teacherMainRoom = 'yaghoubi-main';

  static Future<void> init() async {
    p = Prefs(await SharedPreferences.getInstance());
    // v4.1: the old fixed teacher password / login flag are gone for good.
    await p.raw.remove('tpass');
    await p.raw.remove('tlogged');
    reloadSrs();
    dark.value = p.getBool('dark') ?? false;
    theme.value = p.getString('theme') ?? 'space';
    // v2.6: the winter / Christmas theme becomes the default for everyone once.
    if (p.getBool('winter_default_v1') != true) {
      await p.setBool('winter_default_v1', true);
      theme.value = 'winter';
      await p.setString('theme', 'winter');
      await p.setBool('dark', false);
      dark.value = false;
    }
    // v3: the new «کهکشان» (galaxy) theme becomes the default for everyone once.
    if (p.getBool('space_default_v3') != true) {
      await p.setBool('space_default_v3', true);
      theme.value = 'space';
      await p.setString('theme', 'space');
      await p.setBool('dark', false);
    }
    dark.value = theme.value == 'dark' || theme.value == 'space';
    leaves.value = p.getBool('leaves') ?? true;
    snow.value = p.getBool('snow') ?? true;
    galaxyView.value = p.getBool('galaxy_view') ?? true;
    if (p.getString('uid') == null) await p.setString('uid', randomUid());
    checkStreak();
  }

  static String randomUid() {
    const chars = 'abcdefghijkmnpqrstuvwxyz23456789';
    final r = Random.secure();
    return List.generate(12, (_) => chars[r.nextInt(chars.length)]).join();
  }

  /// Re-reads the in-memory SRS deck from storage (after a cloud merge).
  static void reloadSrs() {
    srs.clear();
    final raw = p.getString('srs');
    if (raw == null) return;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      m.forEach((k, v) => srs[k] = SrsCard.fromJson(v as Map<String, dynamic>));
    } catch (_) {}
  }

  /// Re-applies everything that is cached in memory after storage changed
  /// underneath (cloud pull / merge).
  static void reloadFromPrefs() {
    reloadSrs();
    final t = p.getString('theme');
    if (t != null) theme.value = t;
    dark.value = theme.value == 'dark' || theme.value == 'space';
    leaves.value = p.getBool('leaves') ?? true;
    snow.value = p.getBool('snow') ?? true;
    galaxyView.value = p.getBool('galaxy_view') ?? true;
    checkStreak();
    refresh();
  }

  static int today() {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day).difference(DateTime(2020, 1, 1)).inDays;
  }

  static void refresh() => tick.value++;

  // ---------------- profile ----------------
  static String get uid => p.getString('uid') ?? 'unknown';
  static String get name => p.getString('name') ?? '';
  static set name(String v) => p.setString('name', v);
  static String get avatar => p.getString('avatar') ?? '🦊';
  static set avatar(String v) => p.setString('avatar', v);
  static bool get onboarded => p.getBool('onboarded') ?? false;
  static set onboarded(bool v) => p.setBool('onboarded', v);
  static int get level => p.getInt('level') ?? 0; // 0..5  (A1..C1)
  static set level(int v) => p.setInt('level', v);
  static bool get placed => p.getBool('placed') ?? false;
  static set placed(bool v) => p.setBool('placed', v);
  static String get accent => p.getString('accent') ?? 'en-US';
  static set accent(String v) => p.setString('accent', v);
  static double get rate => p.getDouble('rate') ?? 0.45;
  static set rate(double v) => p.setDouble('rate', v);
  static int get dailyGoal => p.getInt('goal') ?? 60;
  static set dailyGoal(int v) => p.setInt('goal', v);
  static void setDark(bool v) => setTheme(v ? 'dark' : 'light');

  /// 'winter' (default, Christmas) | 'autumn' | 'light' | 'dark'
  static final ValueNotifier<String> theme = ValueNotifier<String>('winter');
  static final ValueNotifier<bool> leaves = ValueNotifier<bool>(true);
  static final ValueNotifier<bool> snow = ValueNotifier<bool>(true);

  /// v4.2: home screen as the learning galaxy («نمای کهکشانی») or the
  /// classic list («ساده»). Independent of the theme, switches instantly.
  static final ValueNotifier<bool> galaxyView = ValueNotifier<bool>(true);
  static void setGalaxyView(bool v) {
    galaxyView.value = v;
    p.setBool('galaxy_view', v);
  }

  static void setSnow(bool v) {
    snow.value = v;
    p.setBool('snow', v);
  }
  static void setTheme(String t) {
    theme.value = t;
    dark.value = t == 'dark' || t == 'space';
    p.setString('theme', t);
    p.setBool('dark', t == 'dark');
  }

  static void setLeaves(bool v) {
    leaves.value = v;
    p.setBool('leaves', v);
  }

  static const avatars = ['🦊', '🐼', '🦁', '🐯', '🐨', '🐸', '🦉', '🐬', '🦄', '🐙', '🐝', '🦋', '🌻', '🚀', '⭐', '🎧'];

  // ---------------- XP / streak ----------------
  static int get xp => p.getInt('xp') ?? 0;
  static int get todayXp => p.getInt('dxp_${today()}') ?? 0;
  static int get streak => p.getInt('streak') ?? 0;
  static int get bestStreak => p.getInt('bestStreak') ?? 0;

  static void checkStreak() {
    final last = p.getInt('lastDay') ?? -10;
    if (today() - last > 1) p.setInt('streak', 0);
  }

  static Future<void> addXp(int n, {String? skill}) async {
    if (n <= 0) return;
    await p.setInt('xp', xp + n);
    await p.setInt('dxp_${today()}', todayXp + n);
    final last = p.getInt('lastDay') ?? -10;
    final t = today();
    if (last != t) {
      final s = (t - last == 1) ? streak + 1 : 1;
      await p.setInt('streak', s);
      if (s > bestStreak) await p.setInt('bestStreak', s);
      await p.setInt('lastDay', t);
    }
    if (skill != null) await p.setInt('sk_$skill', skillXp(skill) + n);
    refresh();
  }

  static int skillXp(String skill) => p.getInt('sk_$skill') ?? 0;
  static Map<String, int> get skillMap => {
        for (final s in ['vocab', 'listening', 'speaking', 'reading', 'writing', 'grammar', 'tprs', 'games', 'exam']) s: skillXp(s),
      };

  /// Generic counters for achievements.
  static int count(String k) => p.getInt('cnt_$k') ?? 0;
  static void bump(String k, [int by = 1]) => p.setInt('cnt_$k', count(k) + by);

  /// XP for the last 7 days (oldest first)
  static List<int> week() {
    final t = today();
    return List<int>.generate(7, (i) => p.getInt('dxp_${t - 6 + i}') ?? 0);
  }

  static String levelName(int l) => const ['A1', 'A2', 'B1', 'B1+', 'B2', 'C1'][l.clamp(0, 5)];
  static String levelFa(int l) => const ['مبتدی', 'پایه', 'متوسط', 'متوسط رو به بالا', 'پیشرفته', 'حرفه‌ای'][l.clamp(0, 5)];

  // ---------------- SRS ----------------
  static void saveSrs() {
    p.setString('srs', jsonEncode(srs.map((k, v) => MapEntry(k, v.toJson()))));
  }

  static SrsCard card(String id) => srs.putIfAbsent(id, () => SrsCard(due: today()));
  static bool known(String id) => srs.containsKey(id) && srs[id]!.reps > 0;
  static int strength(String id) => srs[id]?.strength ?? 0;
  static List<String> dueIds() {
    final t = today();
    final l = srs.entries.where((e) => e.value.due <= t).map((e) => e.key).toList();
    l.sort((a, b) => srs[a]!.due.compareTo(srs[b]!.due));
    return l;
  }

  /// Words the learner keeps forgetting.
  static List<String> stubborn() {
    final l = srs.entries.where((e) => e.value.lapses >= 2).map((e) => e.key).toList();
    l.sort((a, b) => srs[b]!.lapses.compareTo(srs[a]!.lapses));
    return l;
  }

  static int get learnedCount => srs.values.where((c) => c.reps > 0).length;
  static int get masteredCount => srs.values.where((c) => c.mastered).length;

  // ---------------- unit / content progress ----------------
  static int unitStars(int b, int u) => p.getInt('us_${b}_$u') ?? 0;
  static void setUnitStars(int b, int u, int s) {
    if (s > unitStars(b, u)) p.setInt('us_${b}_$u', s);
  }

  static bool done(String key) => p.getBool('done_$key') ?? false;
  static void markDone(String key) => p.setBool('done_$key', true);
  static int doneCount(String prefix) => p.getKeys().where((k) => k.startsWith('done_$prefix')).length;

  static String hook(String id) => p.getString('hook_$id') ?? '';
  static void setHook(String id, String v) => p.setString('hook_$id', v);

  // ---------------- JSON helpers ----------------
  static Map<String, dynamic> jmap(String key) {
    final s = p.getString(key);
    if (s == null) return {};
    try {
      return Map<String, dynamic>.from(jsonDecode(s) as Map);
    } catch (_) {
      return {};
    }
  }

  static void setJmap(String key, Map<String, dynamic> m) => p.setString(key, jsonEncode(m));

  // ---------------- student side: assignments from the teacher ----------------
  /// id -> assignment json
  static Map<String, dynamic> get inbox => jmap('inbox');
  static set inbox(Map<String, dynamic> m) => setJmap('inbox', m);

  /// id -> {score,total,at,...} what this student submitted
  static Map<String, dynamic> get mySubs => jmap('mysubs');
  static void saveMySub(String id, Map<String, dynamic> s) {
    final m = mySubs;
    m[id] = s;
    setJmap('mysubs', m);
  }

  /// id -> feedback json
  static Map<String, dynamic> get feedback => jmap('feedback');
  static set feedback(Map<String, dynamic> m) => setJmap('feedback', m);

  // v4.2: the nav bar asks for this on every rebuild – decode the two JSON
  // blobs only when they really changed (same String instance = unchanged).
  static String? _pcInbox, _pcSubs;
  static int _pc = 0;
  static int get pendingCount {
    final ri = p.getString('inbox'), rs = p.getString('mysubs');
    if (identical(ri, _pcInbox) && identical(rs, _pcSubs)) return _pc;
    final subs = mySubs;
    _pc = inbox.entries.where((e) {
      final v = e.value;
      final t = v is Map ? v['type'] : null;
      return t != 'sticker' && !subs.containsKey(e.key);
    }).length;
    _pcInbox = ri;
    _pcSubs = rs;
    return _pc;
  }

  static int get lastSync => p.getInt('lastSync') ?? 0;
  static set lastSync(int v) => p.setInt('lastSync', v);

  // ---------------- teacher ----------------

  /// assignments the teacher has sent: id -> json (kept to re-publish)
  static Map<String, dynamic> get sent => jmap('sent');
  static set sent(Map<String, dynamic> m) => setJmap('sent', m);

  /// Wipes the data on THIS device only. Nothing is deleted on the server
  /// (the cloud layer signs out first, without pushing, so the account copy
  /// stays exactly as it was and comes back on the next login).
  static Future<void> resetAll({bool keepUid = true}) async {
    final oldUid = uid;
    await p.clear();
    await p.raw.setString('uid', keepUid ? oldUid : randomUid());
    srs.clear();
    dark.value = false;
    refresh();
  }
}
