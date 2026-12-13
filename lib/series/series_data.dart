import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';
import '../core/applog.dart';
import '../core/store.dart';

// =====================================================================
//  «آموزش با سریال» — data layer
//
//  catalog.json  (list of series / seasons)          -> SeriesInfo
//     ├─ index.json   (files on the media host)       -> video / thumbnail / subtitle URLs
//     └─ all_clips.json (lesson content of every clip) -> TvClip
//
//  Everything is read from the media host (media.shavix.xyz) and cached on
//  the device; a copy of the first season ships inside the app (assets) so the
//  section works even before the server files exist or while offline.
//  New series need only new files on the host + one entry in catalog.json.
// =====================================================================

const kSeriesHost = 'https://media.shavix.xyz/series';
const kCatalogUrl = '$kSeriesHost/catalog.json';

double _d(dynamic v, [double def = 0]) => v is num ? v.toDouble() : (double.tryParse('$v') ?? def);
int _i(dynamic v, [int def = 0]) => v is num ? v.toInt() : (int.tryParse('$v') ?? def);
String _s(dynamic v, [String def = '']) => v == null ? def : '$v';
List<String> _ls(dynamic v) => v is List ? [for (final e in v) '$e'] : const [];
Map<String, dynamic> _m(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List<Map<String, dynamic>> _lm(dynamic v) => v is List ? [for (final e in v) _m(e)] : const [];

// ------------------------------------------------------------------ models

class SeriesInfo {
  final String id, titleEn, titleFa, episodeLabel, descriptionFa, level, accent, genreFa;
  final int season;
  final String indexUrl, dataUrl, assetIndex, assetData, poster;
  final int color, color2;
  final bool isNew; // v2.8: «تازه» badge on the shelf
  final String kind; // v3: 'series' | 'movie'
  final int year;
  bool get isMovie => kind == 'movie';
  SeriesInfo.fromJson(Map<String, dynamic> j)
      : id = _s(j['id']),
        titleEn = _s(j['title_en']),
        titleFa = _s(j['title_fa'], _s(j['title_en'])),
        episodeLabel = _s(j['episode_label']),
        descriptionFa = _s(j['description_fa']),
        level = _s(j['level']),
        accent = _s(j['accent'], 'American'),
        genreFa = _s(j['genre_fa']),
        season = _i(j['season'], 1),
        indexUrl = _s(j['index']),
        dataUrl = _s(j['data']),
        assetIndex = _s(j['asset_index']),
        assetData = _s(j['asset_data']),
        poster = _s(j['poster']),
        color = _hex(_s(j['color'], '#B8283B')),
        color2 = _hex(_s(j['color2'], '#1B2A4A')),
        isNew = j['new'] == true,
        kind = _s(j['kind'], 'series'),
        year = _i(j['year'], 0);

  static int _hex(String h) {
    var x = h.replaceAll('#', '');
    if (x.length == 6) x = 'FF$x';
    return int.tryParse(x, radix: 16) ?? 0xFFB8283B;
  }
}

class TvLine {
  final int id;
  final double start, end;
  final String en, fa, type; // speech | sound | song
  TvLine.fromJson(Map<String, dynamic> j)
      : id = _i(j['line_id']),
        start = _d(j['start']),
        end = _d(j['end']),
        en = _s(j['en']),
        fa = _s(j['fa']),
        type = _s(j['type'], 'speech');
  bool get speech => type == 'speech';
  bool get sound => type == 'sound';
  int get wordCount => en.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
}

class TvWord {
  final String w, pos, ipa, fa, def, ex;
  final int? lineId;
  final double? start, end;
  TvWord.fromJson(Map<String, dynamic> j)
      : w = _s(j['w']),
        pos = _s(j['pos']),
        ipa = _s(j['ipa']),
        fa = _s(j['fa']),
        def = _s(j['en']),
        ex = _s(j['ex']),
        lineId = j['line_id'] == null ? null : _i(j['line_id']),
        start = j['start'] == null ? null : _d(j['start']),
        end = j['end'] == null ? null : _d(j['end']);

  /// Display / search form: "date (someone)" -> "date".
  String get head => w.replaceAll(RegExp(r'\(.*?\)'), '').trim();
  String get key => 'tv:${head.toLowerCase()}';
}

class TvExpr {
  final String phrase, fa, note, ex;
  TvExpr.fromJson(Map<String, dynamic> j)
      : phrase = _s(j['phrase']),
        fa = _s(j['fa']),
        note = _s(j['note_fa']),
        ex = _s(j['ex']);
}

class TvGrammar {
  final String title, point;
  final List<String> examples;
  TvGrammar.fromJson(Map<String, dynamic> j)
      : title = _s(j['title_fa']),
        point = _s(j['point_fa']),
        examples = _ls(j['examples']);
}

class TvMcq {
  final String q, qFa, explain;
  final List<String> options;
  final int answer;
  TvMcq.fromJson(Map<String, dynamic> j)
      : q = _s(j['q_en'], _s(j['q'])),
        qFa = _s(j['q_fa']),
        explain = _s(j['explain_fa']),
        options = _ls(j['options']),
        answer = _i(j['answer']);
}

class TvSeg {
  final int lineId;
  final double start, end;
  final String sentence, answer, full, fa;
  TvSeg.fromJson(Map<String, dynamic> j)
      : lineId = _i(j['line_id']),
        start = _d(j['start']),
        end = _d(j['end']),
        sentence = _s(j['sentence']),
        answer = _s(j['answer']),
        full = _s(j['full'], _s(j['answer'])),
        fa = _s(j['fa']);
}

class TvTf {
  final String s, fa;
  final bool answer;
  TvTf.fromJson(Map<String, dynamic> j)
      : s = _s(j['s']),
        fa = _s(j['fa']),
        answer = j['answer'] == true || '${j['answer']}'.toLowerCase() == 'true';
}

class TvOrder {
  final String instructionFa;
  final List<String> labels, items;
  final String answer;
  TvOrder.fromJson(Map<String, dynamic> j)
      : instructionFa = _s(j['instruction_fa'], 'جمله‌ها را به ترتیب شنیدن مرتب کن'),
        labels = [for (final e in _lm(j['items'])) _s(e['label'])],
        items = [for (final e in _lm(j['items'])) _s(e['en'])],
        answer = _s(j['answer']);

  /// Item texts in the correct order.
  List<String> get correct => [
        for (final ch in answer.split(''))
          if (labels.contains(ch)) items[labels.indexOf(ch)]
      ];
}

class TvExam {
  final List<TvMcq> comprehension, vocabulary;
  final List<TvSeg> cloze, dictation;
  final List<TvTf> trueFalse;
  final TvOrder? ordering;
  final String speakFa, speakEn, writeFa, writeEn;
  TvExam.fromJson(Map<String, dynamic> j)
      : comprehension = [for (final e in _lm(j['comprehension_mcq'])) TvMcq.fromJson(e)],
        vocabulary = [for (final e in _lm(j['vocabulary_mcq'])) TvMcq.fromJson(e)],
        cloze = [for (final e in _lm(j['listening_cloze'])) TvSeg.fromJson(e)],
        dictation = [for (final e in _lm(j['dictation'])) TvSeg.fromJson(e)],
        trueFalse = [for (final e in _lm(j['true_false'])) TvTf.fromJson(e)],
        ordering = j['ordering'] is Map ? TvOrder.fromJson(_m(j['ordering'])) : null,
        speakFa = _s(_m(j['speaking'])['fa']),
        speakEn = _s(_m(j['speaking'])['en']),
        writeFa = _s(_m(j['writing'])['fa']),
        writeEn = _s(_m(j['writing'])['en']);
}

class TvClip {
  final SeriesInfo series;
  final String id;
  final int number;
  final String titleEn, titleFa, level, warning, sceneFa, summaryFa, episodeStart;
  final List<String> topics, characters, culture;
  final int sensitivity; // 0 none .. 3 adults only
  final double duration;
  final int wordCount, wpm;
  final List<TvLine> lines;
  final List<TvWord> words;
  final List<TvExpr> expressions;
  final List<TvGrammar> grammar;
  final TvExam exam;
  final String video, thumbnail, subEn, subFa;

  /// Scene inside a full-episode file (direct link): play only
  /// [vStart]..[vEnd] seconds of [video]. Both 0 = the file is the clip itself.
  final double vStart, vEnd;

  TvClip._(this.series, Map<String, dynamic> j, Map<String, String> urls)
      : id = _s(j['clip_id']),
        number = _i(j['number']),
        titleEn = _s(j['title_en']),
        titleFa = _s(j['title_fa']),
        level = _s(j['cefr_level'], 'B1'),
        warning = _s(j['content_warning_fa']),
        sceneFa = _s(j['scene_fa']),
        summaryFa = _s(j['summary_fa']),
        episodeStart = _s(j['episode_start']),
        topics = _ls(j['topics']),
        characters = _ls(j['characters']),
        culture = _ls(j['culture_notes_fa']),
        sensitivity = j['sensitivity'] != null ? _i(j['sensitivity']) : guessSensitivity(_s(j['content_warning_fa'])),
        duration = _d(j['duration_sec'], 60),
        wordCount = _i(j['word_count']),
        wpm = _i(j['words_per_minute']),
        lines = [for (final e in _lm(j['transcript'])) TvLine.fromJson(e)],
        words = [for (final e in _lm(j['vocabulary'])) TvWord.fromJson(e)],
        expressions = [for (final e in _lm(j['expressions'])) TvExpr.fromJson(e)],
        grammar = [for (final e in _lm(j['grammar'])) TvGrammar.fromJson(e)],
        exam = TvExam.fromJson(_m(j['exam'])),
        video = urls['video'] ?? '',
        thumbnail = urls['thumbnail'] ?? '',
        subEn = urls['en'] ?? '',
        subFa = urls['fa'] ?? '',
        vStart = _d(urls['vstart'] ?? j['video_start']),
        vEnd = _d(urls['vend'] ?? j['video_end']);

  /// True when the clip is a part of a longer video (seek + stop at the end).
  bool get segmented => vEnd > vStart;

  static int guessSensitivity(String w) {
    final t = w.trim();
    if (t.startsWith('ندارد')) return 0;
    if (t.startsWith('کم')) return 1;
    if (t.startsWith('متوسط')) return 2;
    if (t.startsWith('بالا')) return 3;
    return 1;
  }

  String get key => '${series.id}/$id';
  List<TvLine> get speech => lines.where((l) => l.speech).toList();
  TvLine? line(int id) {
    for (final l in lines) {
      if (l.id == id) return l;
    }
    return null;
  }

  /// Index of the line playing at [t] seconds (or -1).
  int lineAt(double t) {
    for (var k = 0; k < lines.length; k++) {
      final l = lines[k];
      if (t >= l.start - 0.05 && t < l.end + 0.15) return k;
    }
    return -1;
  }

  /// The vocabulary entry whose head word appears in [token] (or null).
  TvWord? wordFor(String token) {
    final t = token.toLowerCase().replaceAll(RegExp(r"[^a-z']"), '');
    if (t.length < 2) return null;
    for (final w in words) {
      final h = w.head.toLowerCase();
      final first = h.split(' ').first;
      if (first.length >= 3 && (t == first || (t.startsWith(first.substring(0, first.length > 4 ? first.length - 1 : first.length)) && t.length - first.length <= 3))) {
        return w;
      }
    }
    return null;
  }
}

class SeriesSeason {
  final SeriesInfo info;
  final List<TvClip> clips;
  final String source; // server | cache | asset
  SeriesSeason(this.info, this.clips, this.source);
  int get totalWords => clips.fold(0, (a, c) => a + c.words.length);
  double get totalMinutes => clips.fold(0.0, (a, c) => a + c.duration) / 60;
}

// ------------------------------------------------------------------ repository

class SeriesRepo {
  static List<SeriesInfo>? _catalog;
  static final Map<String, SeriesSeason> _seasons = {};
  static final Map<String, Future<SeriesSeason?>> _loading = {};
  static final ValueNotifier<int> version = ValueNotifier<int>(0);
  static final Set<String> _bg = {};

  static Future<Directory> _cacheDir() async {
    final base = await getApplicationSupportDirectory();
    final d = Directory('${base.path}${Platform.pathSeparator}series_cache');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  static String _name(String url) => url.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_');

  static Future<String?> _readCache(String url) async {
    try {
      final f = File('${(await _cacheDir()).path}${Platform.pathSeparator}${_name(url)}.json');
      if (await f.exists()) return await f.readAsString();
    } catch (_) {}
    return null;
  }

  static Future<void> _writeCache(String url, String body) async {
    try {
      final f = File('${(await _cacheDir()).path}${Platform.pathSeparator}${_name(url)}.json');
      await f.writeAsString(body, flush: true);
    } catch (_) {}
  }

  /// GET a UTF-8 text file (null on any failure).
  static Future<String?> fetch(String url, {int seconds = 12}) async {
    if (url.isEmpty) return null;
    HttpClient? client;
    try {
      client = HttpClient()..connectionTimeout = Duration(seconds: seconds);
      final sep = url.contains('?') ? '&' : '?';
      final req = await client.getUrl(Uri.parse('$url${sep}t=${DateTime.now().millisecondsSinceEpoch ~/ 600000}')).timeout(Duration(seconds: seconds));
      final res = await req.close().timeout(Duration(seconds: seconds));
      if (res.statusCode != 200) {
        await res.drain<void>();
        return null;
      }
      return await res.transform(utf8.decoder).join().timeout(Duration(seconds: seconds * 3));
    } catch (e) {
      AppLog.w('series fetch $url: $e');
      return null;
    } finally {
      client?.close(force: true);
    }
  }

  /// Data revision stored as the first key of all_clips.json ({"rev":4,...}).
  static int _rev(String? raw) {
    if (raw == null) return -1;
    final head = raw.length > 200 ? raw.substring(0, 200) : raw;
    final m = RegExp(r'"rev"\s*:\s*(\d+)').firstMatch(head);
    return m == null ? 0 : int.parse(m.group(1)!);
  }

  static Future<String?> _asset(String path) async {
    if (path.isEmpty) return null;
    try {
      return await rootBundle.loadString(path);
    } catch (_) {
      return null;
    }
  }

  /// Network first (fresh), then cache, then the bundled asset.
  static Future<(String?, String)> _get(String url, String asset, {bool preferCache = false}) async {
    if (preferCache) {
      final c = await _readCache(url);
      if (c != null) return (c, 'cache');
    }
    final n = await fetch(url);
    if (n != null && n.trimLeft().startsWith('{')) {
      unawaited(_writeCache(url, n));
      return (n, 'server');
    }
    final c = await _readCache(url);
    if (c != null) return (c, 'cache');
    return (await _asset(asset), 'asset');
  }

  static Future<List<SeriesInfo>> catalog({bool refresh = false}) async {
    if (_catalog != null && !refresh) return _catalog!;
    final out = <String, SeriesInfo>{};
    void add(String? raw) {
      if (raw == null) return;
      try {
        final j = jsonDecode(raw);
        for (final s in _lm(j is Map ? j['series'] : null)) {
          final info = SeriesInfo.fromJson(s);
          if (info.id.isNotEmpty) out[info.id] = info;
        }
      } catch (e) {
        AppLog.w('series catalog: $e');
      }
    }

    add(await _asset('assets/series/catalog.json'));
    final remote = await fetch(kCatalogUrl, seconds: 8);
    if (remote != null) {
      unawaited(_writeCache(kCatalogUrl, remote));
      add(remote);
    } else {
      add(await _readCache(kCatalogUrl));
    }
    _catalog = out.values.toList();
    return _catalog!;
  }

  static SeriesSeason? cached(String id) => _seasons[id];

  static Future<SeriesSeason?> season(SeriesInfo info, {bool refresh = false}) {
    if (!refresh && _seasons.containsKey(info.id)) return Future.value(_seasons[info.id]);
    if (!refresh && _loading.containsKey(info.id)) return _loading[info.id]!;
    final f = _loadSeason(info, refresh: refresh);
    _loading[info.id] = f;
    return f.whenComplete(() => _loading.remove(info.id));
  }

  static Future<SeriesSeason?> _loadSeason(SeriesInfo info, {bool refresh = false}) async {
    try {
      final (idxRaw, _) = await _get(info.indexUrl, info.assetIndex, preferCache: !refresh);
      final idx = idxRaw == null ? <String, dynamic>{} : _m(jsonDecode(idxRaw));
      final base = _s(idx['base_url'], info.indexUrl.contains('/') ? info.indexUrl.substring(0, info.indexUrl.lastIndexOf('/')) : '');
      // file URLs of every clip
      final urls = <String, Map<String, String>>{};
      for (final c in _lm(idx['clips'])) {
        final id = _s(c['id']);
        final subs = _m(c['subtitles']);
        urls[id] = {
          'video': _s(_m(c['video'])['url']),
          'thumbnail': _s(_m(c['thumbnail'])['url']),
          'meta': _s(_m(c['meta'])['url']),
          'en': _s(_m(subs['en_vtt'])['url'], _s(_m(subs['en_srt'])['url'])),
          'fa': _s(_m(subs['fa_vtt'])['url'], _s(_m(subs['fa_srt'])['url'])),
          if (_m(c['video'])['start'] != null) 'vstart': _s(_m(c['video'])['start']),
          if (_m(c['video'])['end'] != null) 'vend': _s(_m(c['video'])['end']),
        };
      }
      // lesson content: all_clips.json (one file) or every clip json
      var dataUrl = info.dataUrl;
      if (dataUrl.isEmpty) {
        for (final f in _lm(idx['other_files'])) {
          if (_s(f['name']) == 'all_clips.json') dataUrl = _s(f['url']);
        }
      }
      final (fetched, src) = await _get(dataUrl, info.assetData, preferCache: !refresh);
      // v4: a newer bundled data revision (e.g. corrected subtitles) wins over
      // an older copy from the server or the offline cache.
      var dataRaw = fetched;
      if (info.assetData.isNotEmpty && src != 'asset') {
        final bundled = await _asset(info.assetData);
        if (bundled != null && _rev(bundled) > _rev(dataRaw)) dataRaw = bundled;
      }
      var metas = <Map<String, dynamic>>[];
      // v4.2: the big all_clips.json is decoded in a background isolate
      if (dataRaw != null) metas = List<Map<String, dynamic>>.of(_lm(_m(await _decodeBg(dataRaw))['clips']));
      if (metas.isEmpty) {
        final futures = [for (final e in urls.entries) _get(e.value['meta'] ?? '', '')];
        for (final r in await Future.wait(futures)) {
          if (r.$1 != null) metas.add(_m(jsonDecode(r.$1!)));
        }
      }
      final clips = <TvClip>[];
      for (final j in metas) {
        final id = _s(j['clip_id']);
        final u = Map<String, String>.from(urls[id] ?? const {});
        final files = _m(j['files']);
        String guess(String k) => files[k] == null ? '' : '$base/$id/${files[k]}';
        u['video'] = (u['video'] ?? '').isNotEmpty ? u['video']! : (_s(j['video_url']).isNotEmpty ? _s(j['video_url']) : guess('video'));
        u['thumbnail'] = (u['thumbnail'] ?? '').isNotEmpty ? u['thumbnail']! : (_s(j['thumbnail_url']).isNotEmpty ? _s(j['thumbnail_url']) : guess('thumbnail'));
        clips.add(TvClip._(info, j, u));
      }
      clips.sort((a, b) => a.number.compareTo(b.number));
      if (clips.isEmpty) return null;
      final s = SeriesSeason(info, clips, src);
      _seasons[info.id] = s;
      version.value++;
      // shown instantly from cache / app copy: fetch the newest files once in the background
      if (!refresh && src != 'server' && _bg.add(info.id)) {
        Future.delayed(const Duration(seconds: 2), () => season(info, refresh: true));
      }
      return s;
    } catch (e, st) {
      AppLog.w('series season ${info.id}: $e\n$st');
      return null;
    }
  }
}

// ------------------------------------------------------------------ progress

/// Five badges per clip: watched, vocabulary, speaking, writing, exam.
class TvProgress {
  static const badges = ['watch', 'vocab', 'speak', 'write', 'exam'];
  static const badgeFa = {'watch': 'تماشا', 'vocab': 'واژگان', 'speak': 'گفتار', 'write': 'نوشتن', 'exam': 'آزمون'};
  static final ValueNotifier<int> changed = ValueNotifier<int>(0);
  // deferred: progress is also saved while widgets are being disposed
  static void _bump() => Future.microtask(() => changed.value++);

  static Map<String, dynamic> _all() => Store.jmap('tv_prog');
  static Map<String, dynamic> of(String key) => _m(_all()[key]);

  static void _set(String key, void Function(Map<String, dynamic> m) f) {
    final all = _all();
    final m = _m(all[key]);
    f(m);
    m['at'] = DateTime.now().millisecondsSinceEpoch;
    all[key] = m;
    Store.setJmap('tv_prog', all);
    Store.p.setString('tv_last', key);
    _bump();
  }

  static bool has(String key, String badge) => of(key)[badge] == true;
  static int count(String key) => badges.where((b) => has(key, b)).length;
  static void award(String key, String badge) => _set(key, (m) => m[badge] = true);
  static int examBest(String key) => _i(of(key)['exam_best']);
  static void saveExam(String key, int pct) => _set(key, (m) {
        if (pct > _i(m['exam_best'])) m['exam_best'] = pct;
        if (pct >= 70) m['exam'] = true;
        m['exam_tries'] = _i(m['exam_tries']) + 1;
      });
  static double watched(String key) => _d(of(key)['watched']);
  static void saveWatched(String key, double frac) => _set(key, (m) {
        if (frac > _d(m['watched'])) m['watched'] = double.parse(frac.toStringAsFixed(2));
        if (frac >= 0.9) m['watch'] = true;
      });
  static double lastPos(String key) => _d(of(key)['pos']);
  static void savePos(String key, double s) => _set(key, (m) => m['pos'] = double.parse(s.toStringAsFixed(1)));
  static int speakBest(String key) => _i(of(key)['speak_best']);
  static void saveSpeak(String key, int pct) => _set(key, (m) {
        if (pct > _i(m['speak_best'])) m['speak_best'] = pct;
        if (pct >= 60) m['speak'] = true;
      });
  static String draft(String key) => _s(of(key)['draft']);
  static void saveDraft(String key, String t) => _set(key, (m) => m['draft'] = t);
  static String? get lastKey => Store.p.getString('tv_last');
  static int totalBadges() {
    var n = 0;
    for (final v in _all().values) {
      final m = _m(v);
      n += badges.where((b) => m[b] == true).length;
    }
    return n;
  }

  static int completedClips() => _all().values.where((v) => badges.every((b) => _m(v)[b] == true)).length;
  static int startedClips() => _all().length;

  // ---- "my series words" deck (spaced repetition via Store.srs) ----
  static Map<String, dynamic> words() => Store.jmap('tv_words');
  static bool inDeck(TvWord w) => words().containsKey(w.key);
  static void addWord(TvWord w, TvClip c) {
    final m = words();
    m[w.key] = {'w': w.head, 'fa': w.fa, 'ipa': w.ipa, 'pos': w.pos, 'ex': w.ex, 'clip': c.key, 'start': w.start, 'end': w.end, 'title': c.titleFa};
    Store.setJmap('tv_words', m);
    Store.card(w.key);
    Store.saveSrs();
    _bump();
  }

  static void addRaw(String word, String fa, String ex, TvClip c, double start, double end) {
    final k = 'tv:${word.toLowerCase()}';
    final m = words();
    m[k] = {'w': word, 'fa': fa, 'ipa': '', 'pos': '', 'ex': ex, 'clip': c.key, 'start': start, 'end': end, 'title': c.titleFa};
    Store.setJmap('tv_words', m);
    Store.card(k);
    Store.saveSrs();
    _bump();
  }

  static void removeWord(String key) {
    final m = words();
    m.remove(key);
    Store.setJmap('tv_words', m);
    Store.srs.remove(key);
    Store.saveSrs();
    _bump();
  }

  static List<String> dueWords() {
    final t = Store.today();
    final w = words();
    return w.keys.where((k) => (Store.srs[k]?.due ?? 0) <= t).toList();
  }

  // ---- settings ----
  static bool get family => Store.p.getBool('tv_family') ?? false; // hide adult (3) clips
  static set family(bool v) {
    Store.p.setBool('tv_family', v);
    _bump();
  }

  static String get subMode => Store.p.getString('tv_sub') ?? 'both'; // both | en | fa | none
  static set subMode(String v) => Store.p.setString('tv_sub', v);
  static bool warned(String key) => Store.p.getBool('tv_warn_$key') ?? false;
  static void setWarned(String key) => Store.p.setBool('tv_warn_$key', true);
}

dynamic _jsonDecode(String s) => jsonDecode(s);

/// Large JSON documents are decoded off the UI thread.
Future<dynamic> _decodeBg(String raw) async {
  if (raw.length < 60000) return jsonDecode(raw);
  try {
    return await compute(_jsonDecode, raw);
  } catch (_) {
    return jsonDecode(raw);
  }
}
