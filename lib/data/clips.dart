import 'dart:convert';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart' show rootBundle;
import 'vocab.dart';
import 'watermark.dart';

/// One short movie / TV clip in which a word is used.
class Clip {
  final String title; // the subtitle line spoken in the clip
  final String url;
  final String word; // display form of the word
  final int book; // picture-word book the clip belongs to
  final int lesson; // original lesson number
  const Clip(this.title, this.url, this.word, this.book, this.lesson);
}

/// A picture-word (video) set, e.g. "504 Absolutely Essential Words".
class ClipSet {
  final String id, fa, en, level;
  final int book;
  final int wordCount, clipCount, lessonCount;
  const ClipSet(this.id, this.fa, this.en, this.level, this.book, this.wordCount, this.clipCount, this.lessonCount);
}

/// Loads assets/clips/picture_words.json and indexes every clip by word.
class Clips {
  static final Map<String, List<Clip>> _byWord = {};
  static final List<ClipSet> sets = [];
  static int totalClips = 0;
  static int totalWords = 0;

  static List<Clip> of(String id) => _byWord[id.toLowerCase()] ?? const [];
  static bool has(String id) => _byWord.containsKey(id.toLowerCase());
  static ClipSet? setFor(int book) {
    for (final s in sets) {
      if (s.book == book) return s;
    }
    return null;
  }

  static Future<Map<String, dynamic>>? _data;

  /// Starts reading + decoding picture_words.json in a background isolate.
  static Future<Map<String, dynamic>> prefetch() => _data ??= () async {
        final raw = await rootBundle.loadString('assets/clips/picture_words.json');
        try {
          return await compute(_decodeMap, raw);
        } catch (_) {
          return _decodeMap(raw); // isolates unavailable → same work here
        }
      }();

  /// [add] registers one book in [Vocab] and returns its book index.
  static Future<void> load({
    required int firstBook,
    required int Function(String title, List<List<Word>> lessons, List<int> lessonNumbers) add,
  }) async {
    _byWord.clear();
    sets.clear();
    totalClips = 0;
    final data = await prefetch();
    _data = null; // free the decoded JSON after indexing
    final seenUrl = <String>{};
    final uniqueWords = <String>{};
    var book = firstBook;
    for (final s in (data['sets'] as List)) {
      final m = s as Map<String, dynamic>;
      final lessons = <List<Word>>[];
      final numbers = <int>[];
      final pending = <List<dynamic>>[]; // [id, Clip]
      var wc = 0, cc = 0;
      var u = 0;
      for (final l in (m['lessons'] as List)) {
        final lm = l as Map<String, dynamic>;
        final n = (lm['n'] as num).toInt();
        final words = <Word>[];
        for (final w in (lm['words'] as List)) {
          final wm = w as Map<String, dynamic>;
          final en = (wm['w'] as String).trim();
          final word = Word(en, (wm['fa'] as String?) ?? '', book, u);
          words.add(word);
          wc++;
          uniqueWords.add(word.id);
          for (final c in (wm['c'] as List)) {
            final cl = c as List;
            final url = cl[1] as String;
            if (!seenUrl.add(url)) continue;
            pending.add([word.id, Clip(cl[0] as String, url, en, book, n)]);
            cc++;
          }
        }
        if (words.isEmpty) continue;
        lessons.add(words);
        numbers.add(n);
        u++;
      }
      final title = '🎬 ${m['fa']} — ${m['en']}';
      final b = add(title, lessons, numbers);
      for (final p in pending) {
        _byWord.putIfAbsent(p[0] as String, () => <Clip>[]).add(p[1] as Clip);
      }
      sets.add(ClipSet(m['id'] as String, m['fa'] as String, m['en'] as String, (m['level'] as String?) ?? '', b, wc, cc, lessons.length));
      totalClips += cc;
      book = b + 1;
    }
    totalWords = uniqueWords.length;
    await Watermark.load();
  }
}

Map<String, dynamic> _decodeMap(String raw) => jsonDecode(raw) as Map<String, dynamic>;
