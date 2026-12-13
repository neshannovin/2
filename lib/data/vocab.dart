import 'dart:math';
import 'package:flutter/services.dart' show rootBundle;
import 'clips.dart';
import 'content.dart';

class Word {
  final String en;
  final String fa;
  final int book; // 0..5 = main books, 6.. = picture-word (video) books
  final int unit; // 0..
  const Word(this.en, this.fa, this.book, this.unit);
  String get id => en.toLowerCase();

  /// Real movie/TV clips for this word (empty for most words of the main books).
  List<Clip> get clips => Clips.of(id);
  bool get hasClips => Clips.has(id);
}

class Vocab {
  static const int unitSize = 20;

  /// Number of classic text books (the picture-word books come after them).
  static const int mainBooks = 6;
  static final List<List<Word>> books = [];
  static final Map<String, Word> byId = {};
  static final List<List<List<Word>>> _units = [];
  static final List<List<int>> _lessonNo = [];
  static final List<String> bookTitles = [
    'کتاب ۱ — پایه (A1)',
    'کتاب ۲ — مقدماتی (A2)',
    'کتاب ۳ — متوسط (B1)',
    'کتاب ۴ — متوسط بالا (B1+)',
    'کتاب ۵ — پیشرفته (B2)',
    'کتاب ۶ — حرفه‌ای (C1)',
  ];

  static bool isClipBook(int b) => b >= mainBooks;
  static List<int> get mainBookIds => List<int>.generate(min(mainBooks, books.length), (i) => i);
  static List<int> get clipBookIds => [for (var b = mainBooks; b < books.length; b++) b];

  static Future<void> load() async {
    books.clear();
    byId.clear();
    _units.clear();
    _lessonNo.clear();
    bookTitles.removeRange(mainBooks, bookTitles.length);
    // v4.2: the six book files and the picture-word JSON are read in
    // parallel; the 900 KB JSON is decoded in a background isolate.
    final clipsReady = Clips.prefetch();
    final raws = await Future.wait([for (var b = 0; b < mainBooks; b++) rootBundle.loadString('assets/fa/b${b + 1}.txt')]);
    for (var b = 0; b < mainBooks; b++) {
      final raw = raws[b];
      final list = <Word>[];
      for (final line in raw.split('\n')) {
        final t = line.trim();
        final i = t.indexOf('=');
        if (i <= 0) continue;
        final en = t.substring(0, i).trim();
        final fa = t.substring(i + 1).trim();
        final w = Word(en, fa, b, list.length ~/ unitSize);
        list.add(w);
        byId.putIfAbsent(w.id, () => w);
      }
      books.add(list);
      final units = <List<Word>>[];
      for (var s = 0; s < list.length; s += unitSize) {
        units.add(list.sublist(s, min(s + unitSize, list.length)));
      }
      _units.add(units);
      _lessonNo.add(List<int>.generate(units.length, (i) => i + 1));
    }
    // ---- picture words (video clips): one book per set, one unit per lesson ----
    await clipsReady;
    await Clips.load(firstBook: mainBooks, add: (title, lessons, numbers) {
      final b = books.length;
      final list = <Word>[for (final l in lessons) ...l];
      books.add(list);
      _units.add(lessons);
      _lessonNo.add(numbers);
      bookTitles.add(title);
      for (final w in list) {
        byId.putIfAbsent(w.id, () => w);
      }
      return b;
    });
  }

  static int unitCount(int b) => _units[b].length;
  static List<Word> unit(int b, int u) => _units[b][u.clamp(0, _units[b].length - 1)];

  /// Lesson number shown to the learner (the picture-word books keep the lesson numbers of the original book).
  static int lessonNo(int b, int u) => (u >= 0 && u < _lessonNo[b].length) ? _lessonNo[b][u] : u + 1;
  static String unitLabel(int b, int u) => 'درس ${lessonNo(b, u)}';
  static String shortTitle(int b) => isClipBook(b) ? Clips.setFor(b)?.fa ?? bookTitles[b] : 'کتاب ${b + 1}';

  /// e.g. "کتاب ۲ • درس ۴" or "۵۰۴ واژه ضروری • درس ۷"
  static String where(Word w) => '${shortTitle(w.book)} • ${unitLabel(w.book, w.unit)}';

  static List<Word> get all => books.expand((e) => e).toList();

  static Word random(Random r, {int? book}) {
    final l = book == null ? all : books[book];
    return l[r.nextInt(l.length)];
  }

  /// Persian meanings of random other words (for multiple choice distractors).
  static List<String> distractorsFa(Word w, int n, Random r) {
    final pool = books[w.book];
    final out = <String>{};
    var guard = 0;
    while (out.length < n && guard < 200) {
      guard++;
      final x = pool[r.nextInt(pool.length)];
      if (x.id != w.id && x.fa != w.fa) out.add(x.fa);
    }
    return out.toList();
  }

  static List<String> distractorsEn(Word w, int n, Random r) {
    final pool = books[w.book];
    final out = <String>{};
    var guard = 0;
    while (out.length < n && guard < 200) {
      guard++;
      final x = pool[r.nextInt(pool.length)];
      if (x.id != w.id) out.add(x.en);
    }
    return out.toList();
  }

  /// Dictionary lookup with light English stemming (walked -> walk, cities -> city ...)
  static String? lookup(String token) {
    var t = token.toLowerCase().replaceAll(RegExp(r"[^a-z'\-]"), '');
    if (t.isEmpty) return null;
    if (t.endsWith("'s")) t = t.substring(0, t.length - 2);
    final cands = <String>[t];
    void add(String s) {
      if (s.length > 1) cands.add(s);
    }

    if (t.endsWith('ies')) add('${t.substring(0, t.length - 3)}y');
    if (t.endsWith('ied')) add('${t.substring(0, t.length - 3)}y');
    if (t.endsWith('es')) add(t.substring(0, t.length - 2));
    if (t.endsWith('s')) add(t.substring(0, t.length - 1));
    if (t.endsWith('ed')) {
      add(t.substring(0, t.length - 2));
      add(t.substring(0, t.length - 1));
      if (t.length > 4 && t[t.length - 3] == t[t.length - 4]) add(t.substring(0, t.length - 3));
    }
    if (t.endsWith('ing')) {
      final s = t.substring(0, t.length - 3);
      add(s);
      add('${s}e');
      if (s.length > 2 && s[s.length - 1] == s[s.length - 2]) add(s.substring(0, s.length - 1));
    }
    if (t.endsWith('ly')) add(t.substring(0, t.length - 2));
    if (t.endsWith('er')) add(t.substring(0, t.length - 2));
    if (t.endsWith('est')) add(t.substring(0, t.length - 3));
    for (final c in cands) {
      final g = Content.glossary[c];
      if (g != null) return g;
      final w = byId[c];
      if (w != null) return w.fa;
    }
    return null;
  }

  /// true if [text] contains [word] in any simple inflected form.
  static bool textUses(String text, String word) {
    final w = word.toLowerCase();
    for (final tok in text.toLowerCase().split(RegExp(r"[^a-z'\-]+"))) {
      if (tok.isEmpty) continue;
      if (tok == w) return true;
      if (tok.startsWith(w) && tok.length - w.length <= 3) return true;
      if (w.endsWith('e') && tok.startsWith(w.substring(0, w.length - 1)) && tok.length - w.length <= 3) return true;
      if (w.endsWith('y') && tok.startsWith(w.substring(0, w.length - 1)) && tok.length - w.length <= 3) return true;
    }
    return false;
  }
}
