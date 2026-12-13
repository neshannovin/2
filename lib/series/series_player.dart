import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';
import '../core/applog.dart';
import '../core/match.dart';
import '../core/platform.dart';
import '../core/store.dart';
import '../core/voice.dart';
import '../ui/common.dart';
import 'series_data.dart';
import 'series_relearn.dart';

// =====================================================================
//  TvPlayer  – one video controller per clip with learning features:
//              synced bilingual subtitles, line seeking, A-B loop of a line,
//              segment playback (vocab / cloze / dictation / shadowing),
//              «جمله‌به‌جمله» auto pause and «چالش حین تماشا» pop quizzes.
//              v2.8: «پیشگوی دیالوگ» (predict the next line before you hear
//              it) and «زیرنویس محوشونده» (adaptive fading subtitles).
//  TvScreen  – the cinematic 16:9 screen with subtitles and overlays.
//  TvControls – scrubber with line + vocabulary markers and learning toggles.
// =====================================================================

class TvPlayer extends ChangeNotifier {
  final TvClip clip;
  TvPlayer(this.clip) {
    subMode = TvProgress.subMode;
    for (final w in clip.words) {
      final id = w.lineId;
      if (id == null) continue;
      final k = clip.lines.indexWhere((l) => l.id == id);
      if (k >= 0 && !_quizAt.containsKey(k)) _quizAt[k] = w;
    }
    fade = (Store.p.getInt('tv_fade') ?? 0).clamp(0, 3);
    _known = _knownWords();
    _pickOracle();
    _pickV3();
  }

  // =================================================================
  //  v3 – three new watch modes
  //   «شکارچی واژه»  hunter : target words are shown; tap 🎯 when you hear one
  //   «گوش بی‌تصویر» blind  : picture + subtitles off; after some lines the
  //                           film stops and you choose what was said (fa)
  //   «مترجم همزمان» interp : the film stops BEFORE a line, you see the
  //                           Persian and must say the English first
  // =================================================================
  bool hunter = false, blind = false, interp = false;
  List<TvWord> hunterTargets = const [];
  final List<int> _hunterLines = [];
  final Set<int> hunterCaught = {};
  int hunterMiss = 0;
  int hunterFlash = 0; // 1 hit · -1 miss · 0 idle
  String hunterLast = '';
  final Set<int> _blindAt = {}, _blindDone = {}, _interpAt = {}, _interpDone = {};
  int blindLine = -1;
  List<String> blindOptions = const [];
  int? blindPicked;
  int interpLine = -1;
  static int get blindRight => Store.p.getInt('tv_bl_ok') ?? 0;
  static int get blindTotal => Store.p.getInt('tv_bl_all') ?? 0;
  static int get interpBest => Store.p.getInt('tv_ip_best') ?? 0;

  void _pickV3() {
    final t = <TvWord>[];
    for (final w in clip.words) {
      final id = w.lineId;
      if (id == null) continue;
      final k = clip.lines.indexWhere((l) => l.id == id);
      if (k < 0) continue;
      t.add(w);
      _hunterLines.add(k);
      if (t.length >= 8) break;
    }
    hunterTargets = t;
    final ok = <int>[];
    for (var j = 0; j < clip.lines.length; j++) {
      final l = clip.lines[j];
      if (l.speech && l.wordCount >= 4 && l.wordCount <= 16 && l.fa.isNotEmpty) ok.add(j);
    }
    final step = max(2, ok.length ~/ 6);
    for (var n = 1; n < ok.length && _blindAt.length < 6; n += step) {
      _blindAt.add(ok[n]);
    }
    final ok2 = <int>[];
    for (var j = 1; j < clip.lines.length; j++) {
      final l = clip.lines[j];
      if (l.speech && l.wordCount >= 3 && l.wordCount <= 10 && l.fa.isNotEmpty) ok2.add(j);
    }
    final step2 = max(3, ok2.length ~/ 5);
    for (var n = step2 ~/ 2; n < ok2.length && _interpAt.length < 5; n += step2) {
      _interpAt.add(ok2[n]);
    }
  }

  /// Called from [_tick] while playing; returns true when the film must pause.
  bool _v3Tick(double p) {
    if (interp && interpLine < 0) {
      for (final j in _interpAt) {
        if (_interpDone.contains(j)) continue;
        final l = clip.lines[j];
        if (p >= l.start - 0.35 && p < l.start + 0.25) {
          _interpDone.add(j);
          interpLine = j;
          return true;
        }
      }
    }
    if (blind && blindLine < 0) {
      for (final j in _blindAt) {
        if (_blindDone.contains(j)) continue;
        final l = clip.lines[j];
        if (p >= l.end - 0.05 && p < l.end + 0.4) {
          _blindDone.add(j);
          _pausedFor = j;
          _openBlind(j);
          return true;
        }
      }
    }
    return false;
  }

  void setHunter(bool v) {
    hunter = v;
    if (v) {
      hunterCaught.clear();
      hunterMiss = 0;
    }
    _notify();
  }

  void hunterTap() {
    final p = pos;
    var hit = -1;
    for (var i = 0; i < hunterTargets.length; i++) {
      if (hunterCaught.contains(i)) continue;
      final l = clip.lines[_hunterLines[i]];
      if (p >= l.start - 0.3 && p <= l.end + 1.2) {
        hit = i;
        break;
      }
    }
    if (hit >= 0) {
      hunterCaught.add(hit);
      hunterFlash = 1;
      hunterLast = hunterTargets[hit].head;
      Store.addXp(2, skill: 'listening');
    } else {
      hunterMiss++;
      hunterFlash = -1;
      hunterLast = '';
    }
    _notify();
    Future.delayed(const Duration(milliseconds: 900), () {
      if (_disposed) return;
      hunterFlash = 0;
      _notify();
    });
  }

  void setBlind(bool v) {
    blind = v;
    if (v) _blindDone.clear();
    blindLine = -1;
    _notify();
  }

  void _openBlind(int j) {
    final right = clip.lines[j].fa;
    final pool = <String>[
      for (var i = 0; i < clip.lines.length; i++)
        if ((i - j).abs() > 1 && clip.lines[i].speech && clip.lines[i].fa.isNotEmpty && clip.lines[i].fa != right) clip.lines[i].fa
    ]..shuffle(Random(j * 17 + clip.number));
    blindOptions = [right, ...pool.toSet().take(2)]..shuffle(Random(j + 3));
    blindPicked = null;
    blindLine = j;
  }

  bool get blindRightNow => blindLine >= 0 && blindPicked != null && blindOptions[blindPicked!] == clip.lines[blindLine].fa;

  void pickBlind(int i) {
    if (blindLine < 0 || blindPicked != null || i < 0 || i >= blindOptions.length) return;
    blindPicked = i;
    Store.p.setInt('tv_bl_all', blindTotal + 1);
    if (blindOptions[i] == clip.lines[blindLine].fa) {
      Store.p.setInt('tv_bl_ok', blindRight + 1);
      Store.addXp(3, skill: 'listening');
    }
    _notify();
  }

  Future<void> blindReplay() async {
    final j = blindLine;
    if (j < 0) return;
    await playLine(j);
    blindLine = j; // keep the card open while the line is replayed
    _notify();
  }

  void setInterp(bool v) {
    interp = v;
    if (v) _interpDone.clear();
    interpLine = -1;
    _notify();
  }

  void interpScored(double score) {
    final pct = (score * 100).round();
    if (pct > interpBest) Store.p.setInt('tv_ip_best', pct);
    Store.addXp(pct >= 80 ? 4 : (pct >= 50 ? 2 : 1), skill: 'speaking');
  }

  Future<void> interpHear() async {
    final j = interpLine;
    interpLine = -1;
    _notify();
    if (j >= 0) await playLine(j);
  }

  Future<void> interpSkip() async {
    interpLine = -1;
    await play();
  }



  // ---- v2.8 «پیشگوی دیالوگ»: predict the next line ----
  bool oracle = false;
  int oracleLine = -1; // index of the line to predict (overlay shown)
  List<String> oracleOptions = const [];
  int? oraclePicked;
  final Set<int> _oracleAt = {}; // pause after these lines
  final Set<int> _oracleDone = {};
  List<int> get oracleLines => _oracleAt.toList();
  static int get oracleRight => Store.p.getInt('tv_or_ok') ?? 0;
  static int get oracleTotal => Store.p.getInt('tv_or_all') ?? 0;

  void _pickOracle() {
    final ok = <int>[];
    for (var j = 1; j + 1 < clip.lines.length; j++) {
      final a = clip.lines[j], b = clip.lines[j + 1];
      if (a.speech && b.speech && b.wordCount >= 3 && b.wordCount <= 16) ok.add(j);
    }
    if (ok.isEmpty) return;
    final step = max(3, ok.length ~/ 5);
    var last = -10;
    for (var n = step ~/ 2; n < ok.length && _oracleAt.length < 5; n += step) {
      final j = ok[n];
      if (j - last < 3) continue;
      _oracleAt.add(j);
      last = j;
    }
  }

  void _openOracle(int k) {
    final right = clip.lines[k].en;
    final pool = <String>[
      for (var i = 0; i < clip.lines.length; i++)
        if ((i - k).abs() > 1 && clip.lines[i].speech && clip.lines[i].wordCount >= 3 && clip.lines[i].en != right) clip.lines[i].en
    ]..shuffle(Random(k * 31 + clip.number));
    oracleOptions = [right, ...pool.toSet().take(2)]..shuffle(Random(k + 7));
    oraclePicked = null;
    oracleLine = k;
  }

  void pickOracle(int i) {
    if (oracleLine < 0 || oraclePicked != null || i < 0 || i >= oracleOptions.length) return;
    oraclePicked = i;
    final ok = oracleOptions[i] == clip.lines[oracleLine].en;
    Store.p.setInt('tv_or_all', oracleTotal + 1);
    if (ok) {
      Store.p.setInt('tv_or_ok', oracleRight + 1);
      Store.addXp(3, skill: 'listening');
    }
    _notify();
  }

  bool get oracleRightNow => oracleLine >= 0 && oraclePicked != null && oracleOptions[oraclePicked!] == clip.lines[oracleLine].en;

  void setOracle(bool v) {
    oracle = v;
    if (v) _oracleDone.clear();
    _notify();
  }

  void closeOracle() {
    oracleLine = -1;
    _notify();
  }

  // ---- v2.8 «زیرنویس محوشونده»: adaptive fading subtitles ----
  int fade = 0; // 0 off | 1 light | 2 medium | 3 keywords only
  Set<String> _known = {};

  Set<String> _knownWords() {
    final s = <String>{...TvRelearn.masteredWords()};
    for (final e in TvProgress.words().entries) {
      final card = Store.srs[e.key];
      final v = e.value;
      if (card != null && card.interval >= 7 && v is Map) s.add('${v['w']}'.toLowerCase());
    }
    return s;
  }

  void setFade(int v) {
    fade = v.clamp(0, 3);
    Store.p.setInt('tv_fade', fade);
    _known = _knownWords();
    _notify();
  }

  /// Should this English token be hidden while the film is playing?
  bool hideToken(String token) {
    if (fade <= 0) return false;
    final t = token.toLowerCase().replaceAll(RegExp(r"[^a-z']"), '');
    if (t.isEmpty) return false;
    final key = clip.wordFor(token) != null;
    if (fade >= 3) return !key; // keywords only
    if (key) return false; // key words of the scene stay visible
    if (kFadeCore.contains(t)) return true;
    if (fade >= 2 && (kFadeCommon.contains(t) || _known.contains(t))) return true;
    return false;
  }

  VideoPlayerController? ctrl;
  bool loading = true;
  String? error;
  double pos = 0;
  double dur = 0;
  int line = -1;
  String subMode = 'both'; // both | en | fa | none
  bool examLock = false; // hide subtitles during the exam
  bool autoPause = false; // pause after every spoken line
  bool challenge = false; // vocabulary pop quiz while watching
  double speed = 1.0;
  bool muted = false;
  bool fullscreen = false;
  int loopLine = -1;
  double? _segEnd;
  int _segLine = -1;
  int _pausedFor = -1;
  int pausedLine = -1; // auto-pause card shown for this line
  TvWord? quiz; // pop quiz word
  final Map<int, TvWord> _quizAt = {};
  final Set<int> _quizDone = {};
  final Set<int> _seen = {};
  bool _disposed = false;
  int _lastSave = 0;

  /// Called when a segment (playSegment) has finished.
  void Function()? onSegmentEnd;

  // ---- scenes inside a full episode (direct link) ----
  // All public times (pos, dur, line times) are relative to the scene start;
  // the controller works with absolute times of the episode file.
  double get _off => clip.segmented ? clip.vStart : 0.0;
  Duration _abs(double rel) => Duration(milliseconds: ((max(0.0, rel) + _off) * 1000).round());
  bool _endHandled = false;

  bool get playing => ctrl?.value.isPlaying ?? false;
  bool get ready => ctrl?.value.isInitialized ?? false;
  TvLine? get current => line >= 0 && line < clip.lines.length ? clip.lines[line] : null;
  List<int> get quizLines => _quizAt.keys.toList();

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> init() async {
    if (Plat.isWindows && AppLog.pluginFailed('VideoPlayerWin')) {
      loading = false;
      error = 'پخش‌کننده ویدیو روی این سیستم بارگذاری نشد.';
      _notify();
      return;
    }
    if (clip.video.isEmpty) {
      loading = false;
      error = 'آدرس ویدیوی این کلیپ پیدا نشد.';
      _notify();
      return;
    }
    loading = true;
    error = null;
    _notify();
    final c = VideoPlayerController.networkUrl(Uri.parse(clip.video), videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true));
    try {
      await c.initialize().timeout(const Duration(seconds: 40));
    } catch (e) {
      AppLog.w('tv load ${clip.key}: $e');
      try {
        await c.dispose();
      } catch (_) {}
      if (_disposed) return;
      loading = false;
      error = 'کلیپ بارگذاری نشد. اتصال اینترنت را بررسی کن و دوباره تلاش کن.';
      _notify();
      return;
    }
    if (_disposed) {
      c.dispose();
      return;
    }
    ctrl = c;
    final full = c.value.duration.inMilliseconds / 1000;
    dur = clip.segmented ? (full > 0 ? min(clip.vEnd, full) - clip.vStart : clip.vEnd - clip.vStart) : full;
    if (dur <= 0) dur = clip.duration;
    c.addListener(_tick);
    try {
      await c.setPlaybackSpeed(speed);
      await c.setVolume(muted ? 0 : 1);
      final resume = TvProgress.lastPos(clip.key);
      if (resume > 3 && resume < dur - 5) {
        await c.seekTo(_abs(resume));
      } else if (clip.segmented) {
        await c.seekTo(_abs(0));
      }
    } catch (_) {}
    loading = false;
    _notify();
  }

  Future<void> retry() async {
    final c = ctrl;
    ctrl = null;
    c?.removeListener(_tick);
    if (c != null) Future.delayed(const Duration(milliseconds: 500), c.dispose);
    await init();
  }

  void _tick() {
    final c = ctrl;
    if (c == null || _disposed) return;
    final v = c.value;
    if (v.hasError && error == null) {
      error = 'پخش کلیپ با خطا روبه‌رو شد.';
      _notify();
      return;
    }
    var p = v.position.inMilliseconds / 1000 - _off;
    if (clip.segmented) {
      // stop at the end of the scene (the file continues with the next scene)
      if (p >= dur - 0.05 && _segEnd == null) {
        if (v.isPlaying && !_endHandled) {
          _endHandled = true;
          c.pause();
        }
        p = min(p, dur);
      } else if (p < dur - 0.3) {
        _endHandled = false;
      }
      if (p < 0) p = 0;
    }
    final changed = (p - pos).abs() > 0.04;
    pos = p;
    if (v.isPlaying && p >= 0 && p <= dur) _seen.add(p.floor());
    final k = clip.lineAt(p);
    var notify = changed;
    if (k != line) {
      line = k;
      notify = true;
    }
    // segment end
    final se = _segEnd;
    if (se != null && p >= se) {
      if (loopLine >= 0 && _segLine == loopLine) {
        final l = clip.lines[loopLine];
        c.seekTo(_abs(l.start - 0.15));
      } else {
        _segEnd = null;
        _segLine = -1;
        c.pause();
        onSegmentEnd?.call();
      }
      notify = true;
    } else if (v.isPlaying && se == null) {
      if (_v3Tick(p)) {
        c.pause();
        notify = true;
      } else
      // learning pauses at the end of a spoken line
      for (var j = 0; j < clip.lines.length; j++) {
        final l = clip.lines[j];
        if (p >= l.end - 0.05 && p < l.end + 0.35 && j != _pausedFor) {
          if (challenge && _quizAt.containsKey(j) && !_quizDone.contains(j)) {
            _pausedFor = j;
            _quizDone.add(j);
            quiz = _quizAt[j];
            c.pause();
            notify = true;
            break;
          }
          if (oracle && _oracleAt.contains(j) && !_oracleDone.contains(j)) {
            _pausedFor = j;
            _oracleDone.add(j);
            _openOracle(j + 1);
            c.pause();
            notify = true;
            break;
          }
          if (autoPause && l.speech) {
            _pausedFor = j;
            pausedLine = j;
            c.pause();
            notify = true;
            break;
          }
        }
      }
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastSave > 6000 && dur > 0) {
      _lastSave = now;
      _saveProgress();
    }
    if (notify) _notify();
  }

  void _saveProgress() {
    if (dur <= 0) return;
    TvProgress.saveWatched(clip.key, (_seen.length / dur).clamp(0.0, 1.0));
    TvProgress.savePos(clip.key, pos > dur - 3 ? 0 : pos);
  }

  double get watchedFrac => dur <= 0 ? 0 : (_seen.length / dur).clamp(0.0, 1.0);

  Future<void> play() async {
    final c = ctrl;
    if (c == null) return;
    await Voice.stop();
    pausedLine = -1;
    quiz = null;
    oracleLine = -1;
    blindLine = -1;
    interpLine = -1;
    if (clip.segmented) {
      if (pos >= dur - 0.25) await c.seekTo(_abs(0));
      _endHandled = false;
    } else if (c.value.position >= c.value.duration - const Duration(milliseconds: 200)) {
      await c.seekTo(Duration.zero);
    }
    await c.play();
    _notify();
  }

  Future<void> pause() async {
    await ctrl?.pause();
    _notify();
  }

  Future<void> toggle() async => playing ? pause() : play();

  Future<void> seek(double s) async {
    final c = ctrl;
    if (c == null) return;
    _segEnd = null;
    _pausedFor = -1;
    pausedLine = -1;
    quiz = null;
    oracleLine = -1;
    _endHandled = false;
    await c.seekTo(_abs(s.clamp(0.0, max(0.0, dur - 0.1))));
    _notify();
  }

  Future<void> seekBy(double s) => seek(pos + s);

  /// Plays [start]..[end] once (or in a loop when the line is looped).
  Future<void> playSegment(double start, double end, {int lineIndex = -1}) async {
    final c = ctrl;
    if (c == null) return;
    await Voice.stop();
    pausedLine = -1;
    quiz = null;
    oracleLine = -1;
    _pausedFor = lineIndex;
    _segLine = lineIndex;
    _endHandled = false;
    await c.seekTo(_abs(start - 0.15));
    _segEnd = min(end + 0.2, clip.segmented ? dur : double.infinity);
    await c.play();
    _notify();
  }

  Future<void> playLine(int k) async {
    if (k < 0 || k >= clip.lines.length) return;
    final l = clip.lines[k];
    await playSegment(l.start, l.end, lineIndex: k);
  }

  TvLine? lineById(int id) => clip.line(id);
  Future<void> playLineId(int id) async {
    final k = clip.lines.indexWhere((l) => l.id == id);
    if (k >= 0) await playLine(k);
  }

  Future<void> toggleLoop(int k) async {
    if (loopLine == k) {
      loopLine = -1;
      _notify();
      return;
    }
    loopLine = k;
    await playLine(k);
  }

  int _neighbour(int dir) {
    final base = line >= 0 ? line : clip.lineAt(pos);
    var k = base < 0 ? (dir > 0 ? -1 : clip.lines.length) : base;
    if (base < 0) {
      for (var j = 0; j < clip.lines.length; j++) {
        if (clip.lines[j].start > pos) {
          k = dir > 0 ? j - 1 : j;
          break;
        }
      }
    }
    for (var j = k + dir; j >= 0 && j < clip.lines.length; j += dir) {
      if (clip.lines[j].speech) return j;
    }
    return -1;
  }

  Future<void> nextLine() async {
    final k = _neighbour(1);
    if (k >= 0) {
      await seek(clip.lines[k].start - 0.1);
      await play();
    }
  }

  Future<void> prevLine() async {
    final k = _neighbour(-1);
    if (k >= 0) {
      await seek(clip.lines[k].start - 0.1);
      await play();
    }
  }

  Future<void> replayLine() async {
    final k = line >= 0 ? line : max(0, _neighbour(-1));
    await playLine(k);
  }

  Future<void> setSpeed(double s) async {
    speed = s;
    try {
      await ctrl?.setPlaybackSpeed(s);
    } catch (_) {}
    _notify();
  }

  Future<void> setMuted(bool v) async {
    muted = v;
    try {
      await ctrl?.setVolume(v ? 0 : 1);
    } catch (_) {}
    _notify();
  }

  void setSubMode(String m) {
    subMode = m;
    TvProgress.subMode = m;
    _notify();
  }

  void setAutoPause(bool v) {
    autoPause = v;
    _pausedFor = -1;
    _notify();
  }

  void setChallenge(bool v) {
    challenge = v;
    if (v) _quizDone.clear();
    _notify();
  }

  void setExamLock(bool v) {
    examLock = v;
    _notify();
  }

  void setFullscreen(bool v) {
    fullscreen = v;
    _notify();
  }

  void closeQuiz() {
    quiz = null;
    _notify();
  }

  void closePauseCard() {
    pausedLine = -1;
    _notify();
  }

  @override
  void dispose() {
    _saveProgress();
    _disposed = true;
    final c = ctrl;
    ctrl = null;
    c?.removeListener(_tick);
    if (c != null) {
      try {
        c.pause();
      } catch (_) {}
      Future.delayed(const Duration(milliseconds: 300), c.dispose);
    }
    super.dispose();
  }
}

String fmtSec(double s) {
  final t = max(0, s.floor());
  return '${(t ~/ 60).toString().padLeft(2, '0')}:${(t % 60).toString().padLeft(2, '0')}';
}

// ------------------------------------------------------------------ screen

const kTvScreen = Color(0xFF060914);
const kTvGlow = [Color(0xFF14213D), Color(0xFF2E4A7A), Color(0xFFB8283B)];

class TvScreen extends StatelessWidget {
  final TvPlayer player;
  final double radius;
  final bool showFullButton;
  const TvScreen({super.key, required this.player, this.radius = 22, this.showFullButton = true});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: player,
      builder: (context, _) {
        final c = player.ctrl;
        final hidden = player.fullscreen && showFullButton;
        return Container(
          decoration: BoxDecoration(
            color: kTvScreen,
            borderRadius: BorderRadius.circular(radius),
            boxShadow: radius == 0
                ? null
                : [
                    BoxShadow(color: kTvGlow.last.withAlpha(90), blurRadius: 36, spreadRadius: -8, offset: const Offset(0, 16)),
                    BoxShadow(color: kTvGlow.first.withAlpha(110), blurRadius: 12),
                  ],
            border: radius == 0 ? null : Border.all(color: Colors.white.withAlpha(26)),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(radius),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: LayoutBuilder(builder: (context, box) {
                final fs = (box.maxWidth / 34).clamp(11.5, 24.0);
                return Stack(fit: StackFit.expand, children: [
                  if (c != null && c.value.isInitialized && !hidden)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: player.toggle,
                      onDoubleTap: player.replayLine,
                      child: ColoredBox(
                        color: Colors.black,
                        child: Center(child: AspectRatio(aspectRatio: c.value.aspectRatio > 0 ? c.value.aspectRatio : 16 / 9, child: VideoPlayer(c))),
                      ),
                    )
                  else
                    _poster(hidden),
                  const IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          stops: [0, 0.2, 0.6, 1],
                          colors: [Color(0x77000000), Color(0x00000000), Color(0x00000000), Color(0xB0000000)],
                        ),
                      ),
                    ),
                  ),
                  if (!hidden && c != null && !player.playing && player.pausedLine < 0 && player.quiz == null && player.oracleLine < 0 && player.blindLine < 0 && player.interpLine < 0 && !player.loading)
                    Center(
                      child: Pressable(
                        onTap: player.play,
                        child: Container(
                          width: 74,
                          height: 74,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white.withAlpha(40),
                            border: Border.all(color: Colors.white.withAlpha(150), width: 2),
                          ),
                          child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 50),
                        ),
                      ),
                    ),
                  if (!hidden && c != null) _Buffer(controller: c),
                  if (player.loading)
                    const Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        SizedBox(width: 42, height: 42, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 3.2)),
                        SizedBox(height: 10),
                        Text('در حال آماده‌سازی صحنه…', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                      ]),
                    ),
                  if (player.error != null)
                    Container(
                      color: Colors.black54,
                      padding: const EdgeInsets.all(16),
                      child: Center(
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(Icons.wifi_off_rounded, color: Colors.white70, size: 38),
                          const SizedBox(height: 8),
                          Text(player.error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, height: 1.6)),
                          const SizedBox(height: 10),
                          FilledButton.icon(onPressed: player.retry, icon: const Icon(Icons.refresh_rounded), label: const Text('تلاش دوباره')),
                        ]),
                      ),
                    ),
                  if (!hidden && player.blind && player.error == null) Positioned.fill(child: IgnorePointer(child: _BlindVeil(playing: player.playing))),
                  if (!hidden && player.error == null && !player.blind) Positioned(left: 12, right: 12, bottom: 10, child: IgnorePointer(child: TvSubtitle(player: player, size: fs))),
                  Positioned(
                    top: 8,
                    left: 10,
                    child: _chip('${player.clip.number.toString().padLeft(2, '0')} • ${player.clip.level}', Icons.movie_rounded),
                  ),
                  if (player.loopLine >= 0) Positioned(top: 8, left: 110, child: _chip('تکرار جمله', Icons.repeat_one_rounded)),
                  if (player.fade > 0 && !hidden) Positioned(top: 8, right: 44, child: _chip('محوشونده ${player.fade}', Icons.blur_on_rounded)),
                  if (showFullButton && !hidden)
                    Positioned(
                      top: 2,
                      right: 4,
                      child: IconButton(
                        tooltip: 'تمام‌صفحه',
                        icon: const Icon(Icons.fullscreen_rounded, color: Colors.white, size: 28),
                        onPressed: () => openTvFullscreen(context, player),
                      ),
                    ),
                  if (!hidden && player.pausedLine >= 0 && player.error == null) Positioned.fill(child: _PauseCard(player: player)),
                  if (!hidden && player.quiz != null && player.error == null) Positioned.fill(child: _PopQuiz(player: player, word: player.quiz!)),
                  if (!hidden && player.oracleLine >= 0 && player.error == null) Positioned.fill(child: _OracleCard(player: player)),
                  if (!hidden && player.hunter && player.error == null) Positioned(top: 34, left: 8, right: 8, child: IgnorePointer(child: _HunterBar(player: player))),
                  if (!hidden && player.hunter && player.error == null && player.blindLine < 0 && player.interpLine < 0) Positioned(right: 10, bottom: 50, child: _HunterButton(player: player)),
                  if (!hidden && player.blindLine >= 0 && player.error == null) Positioned.fill(child: _BlindCard(player: player)),
                  if (!hidden && player.interpLine >= 0 && player.error == null) Positioned.fill(child: _InterpCard(player: player)),
                ]);
              }),
            ),
          ),
        );
      },
    );
  }

  Widget _poster(bool hidden) => Stack(fit: StackFit.expand, children: [
        if (player.clip.thumbnail.startsWith('assets/'))
          Image.asset(player.clip.thumbnail, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox.shrink())
        else if (player.clip.thumbnail.isNotEmpty)
          Image.network(player.clip.thumbnail, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox.shrink())
        else
          const SizedBox.shrink(),
        Container(color: Colors.black.withAlpha(hidden ? 200 : 90)),
        if (hidden)
          const Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.fullscreen_rounded, color: Colors.white54, size: 46),
            Text('در حال پخش تمام‌صفحه', style: TextStyle(color: Colors.white70)),
          ])),
      ]);

  static Widget _chip(String t, IconData ic) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(color: Colors.black.withAlpha(110), borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.white24)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(ic, size: 14, color: Colors.white),
          const SizedBox(width: 4),
          Text(t, style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800)),
        ]),
      );
}

class _Buffer extends StatelessWidget {
  final VideoPlayerController controller;
  const _Buffer({required this.controller});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<VideoPlayerValue>(
        valueListenable: controller,
        builder: (context, v, _) => v.isBuffering && v.isPlaying
            ? const IgnorePointer(child: Center(child: SizedBox(width: 38, height: 38, child: CircularProgressIndicator(color: Colors.white70, strokeWidth: 3))))
            : const SizedBox.shrink(),
      );
}

/// Bilingual subtitle drawn over the film.
class TvSubtitle extends StatelessWidget {
  final TvPlayer player;
  final double size;
  const TvSubtitle({super.key, required this.player, this.size = 18});
  @override
  Widget build(BuildContext context) {
    final l = player.current;
    if (l == null || player.examLock || player.subMode == 'none') return const SizedBox.shrink();
    final showEn = player.subMode == 'both' || player.subMode == 'en';
    final showFa = player.subMode == 'both' || player.subMode == 'fa';
    const sh = [Shadow(color: Colors.black, blurRadius: 6), Shadow(color: Colors.black87, blurRadius: 2, offset: Offset(0, 1))];
    return Column(mainAxisSize: MainAxisSize.min, children: [
      if (showEn)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          decoration: BoxDecoration(color: Colors.black.withAlpha(l.sound ? 40 : 95), borderRadius: BorderRadius.circular(8)),
          child: _fadedEn(player, l,
              TextStyle(color: l.sound ? Colors.white70 : Colors.white, fontSize: size, fontWeight: FontWeight.w800, height: 1.35, shadows: sh, fontStyle: l.sound ? FontStyle.italic : FontStyle.normal)),
        ),
      if (showEn && showFa) const SizedBox(height: 3),
      if (showFa && l.fa.isNotEmpty)
        Text(l.fa,
            textAlign: TextAlign.center,
            textDirection: TextDirection.rtl,
            style: TextStyle(color: const Color(0xFFFFE6A0), fontSize: size * 0.86, fontWeight: FontWeight.w700, height: 1.5, shadows: sh)),
    ]);
  }
}

/// English line; with «زیرنویس محوشونده» known words fade into dots while
/// the film plays (everything is revealed as soon as it is paused).
Widget _fadedEn(TvPlayer player, TvLine l, TextStyle st) {
    if (player.fade <= 0 || !player.playing || l.sound) {
      return Text(l.en, textAlign: TextAlign.center, textDirection: TextDirection.ltr, style: st);
    }
    final spans = <TextSpan>[];
    for (final m in RegExp(r'\S+|\s+').allMatches(l.en)) {
      final tok = m.group(0)!;
      if (tok.trim().isEmpty || !player.hideToken(tok)) {
        spans.add(TextSpan(text: tok));
        continue;
      }
      final letters = tok.replaceAll(RegExp(r"[^A-Za-z']"), '').length;
      final punct = tok.replaceAll(RegExp(r"[A-Za-z']"), '');
      spans.add(TextSpan(text: '•' * letters.clamp(2, 7), style: const TextStyle(color: Colors.white38, letterSpacing: 1.2)));
      if (punct.isNotEmpty) spans.add(TextSpan(text: punct));
    }
    return Text.rich(TextSpan(children: spans), textAlign: TextAlign.center, textDirection: TextDirection.ltr, style: st);
}

/// «پیشگوی دیالوگ»: the film stops; which line comes next?
class _OracleCard extends StatelessWidget {
  final TvPlayer player;
  const _OracleCard({required this.player});
  @override
  Widget build(BuildContext context) {
    final k = player.oracleLine;
    if (k < 0 || k >= player.clip.lines.length) return const SizedBox.shrink();
    final line = player.clip.lines[k];
    final picked = player.oraclePicked;
    final right = player.oracleRightNow;
    return Container(
      color: Colors.black.withAlpha(175),
      padding: const EdgeInsets.all(10),
      child: Center(
        child: SingleChildScrollView(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('🔮 پیشگوی دیالوگ', style: TextStyle(color: Color(0xFFD7B5FF), fontWeight: FontWeight.w900)),
              const Text('جمله بعدی چیست؟ قبل از شنیدن حدس بزن', style: TextStyle(color: Colors.white70, fontSize: 12.5)),
              const SizedBox(height: 8),
              for (var i = 0; i < player.oracleOptions.length; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Pressable(
                    onTap: picked != null ? null : () => player.pickOracle(i),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: picked == null
                            ? Colors.white.withAlpha(30)
                            : (player.oracleOptions[i] == line.en ? kGood.withAlpha(200) : (picked == i ? kBad.withAlpha(200) : Colors.white.withAlpha(16))),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.white.withAlpha(60)),
                      ),
                      child: Text(player.oracleOptions[i],
                          textAlign: TextAlign.center, textDirection: TextDirection.ltr, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                    ),
                  ),
                ),
              if (picked != null) ...[
                const SizedBox(height: 6),
                Text(right ? 'پیش‌بینی درست! +۳ XP — مغزت جمله را قبل از شنیدن ساخت' : 'خطای پیش‌بینی = لحظه طلایی یادگیری؛ حالا با دقت گوش کن',
                    textAlign: TextAlign.center, style: TextStyle(color: right ? const Color(0xFF7BE0A8) : const Color(0xFFFFC2C2), fontWeight: FontWeight.w800)),
                if (line.fa.isNotEmpty) Text(line.fa, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFFFE6A0), fontSize: 13)),
                const SizedBox(height: 6),
                FilledButton.icon(onPressed: player.play, icon: const Icon(Icons.hearing_rounded), label: const Text('بشنو چه گفت')),
                Text('امتیاز پیشگویی: ${TvPlayer.oracleRight} از ${TvPlayer.oracleTotal}', style: const TextStyle(color: Colors.white54, fontSize: 11)),
              ] else
                TextButton(onPressed: player.play, child: const Text('رد شدن', style: TextStyle(color: Colors.white70))),
            ]),
          ),
        ),
      ),
    );
  }
}

/// «جمله‌به‌جمله»: shown after each spoken line when auto pause is on.
class _PauseCard extends StatelessWidget {
  final TvPlayer player;
  const _PauseCard({required this.player});
  @override
  Widget build(BuildContext context) {
    final l = player.clip.lines[player.pausedLine];
    return Container(
      color: Colors.black.withAlpha(150),
      padding: const EdgeInsets.all(12),
      child: Center(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(l.en, textAlign: TextAlign.center, textDirection: TextDirection.ltr, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(l.fa, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFFFE6A0), fontSize: 14)),
            const SizedBox(height: 10),
            Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
              _btn(Icons.replay_rounded, 'دوباره', () => player.playLine(player.pausedLine)),
              _btn(Icons.record_voice_over_rounded, 'آهسته', () => Voice.say(l.en, rate: 0.3)),
              _btn(Icons.play_arrow_rounded, 'ادامه', player.play, main: true),
            ]),
          ]),
        ),
      ),
    );
  }

  static Widget _btn(IconData ic, String t, VoidCallback onTap, {bool main = false}) => Pressable(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            color: main ? const Color(0xFFB8283B) : Colors.white.withAlpha(36),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withAlpha(70)),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(ic, color: Colors.white, size: 18),
            const SizedBox(width: 6),
            Text(t, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
          ]),
        ),
      );
}

/// «چالش حین تماشا»: what does the word you just heard mean?
class _PopQuiz extends StatefulWidget {
  final TvPlayer player;
  final TvWord word;
  const _PopQuiz({required this.player, required this.word});
  @override
  State<_PopQuiz> createState() => _PopQuizState();
}

class _PopQuizState extends State<_PopQuiz> {
  late final List<String> options;
  int? picked;

  @override
  void initState() {
    super.initState();
    final others = widget.player.clip.words.where((w) => w.head != widget.word.head).map((w) => w.fa).toList()..shuffle();
    options = [widget.word.fa, ...others.take(2)]..shuffle();
  }

  @override
  Widget build(BuildContext context) {
    final right = picked != null && options[picked!] == widget.word.fa;
    return Container(
      color: Colors.black.withAlpha(170),
      padding: const EdgeInsets.all(10),
      child: Center(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('⚡ چالش حین تماشا', style: TextStyle(color: Color(0xFFFFD25A), fontWeight: FontWeight.w900)),
            const SizedBox(height: 4),
            Text(widget.word.head, textDirection: TextDirection.ltr, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900)),
            const Text('یعنی چه؟', style: TextStyle(color: Colors.white70)),
            const SizedBox(height: 8),
            for (var k = 0; k < options.length; k++)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Pressable(
                  onTap: picked != null
                      ? null
                      : () {
                          setState(() => picked = k);
                          if (options[k] == widget.word.fa) {
                            Store.addXp(2, skill: 'listening');
                          }
                        },
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 420),
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: picked == null
                          ? Colors.white.withAlpha(30)
                          : (options[k] == widget.word.fa ? kGood.withAlpha(200) : (picked == k ? kBad.withAlpha(200) : Colors.white.withAlpha(20))),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white.withAlpha(60)),
                    ),
                    child: Text(options[k], textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                  ),
                ),
              ),
            if (picked != null) ...[
              const SizedBox(height: 6),
              Text(right ? 'آفرین! +۲ XP' : 'درستش: ${widget.word.fa}', style: TextStyle(color: right ? const Color(0xFF7BE0A8) : const Color(0xFFFFB4B4), fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              FilledButton.icon(onPressed: widget.player.play, icon: const Icon(Icons.play_arrow_rounded), label: const Text('ادامه تماشا')),
            ] else
              TextButton(onPressed: widget.player.play, child: const Text('رد شدن', style: TextStyle(color: Colors.white70))),
          ]),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ controls

class TvControls extends StatelessWidget {
  final TvPlayer player;
  final bool dark;
  const TvControls({super.key, required this.player, this.dark = false});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: player,
      builder: (context, _) {
        final fg = dark ? Colors.white : (isDark(context) ? Colors.white : const Color(0xFF1C2A44));
        final accent = dark ? const Color(0xFFFFD25A) : themedColor(context, kBrand);
        final total = player.dur > 0 ? player.dur : player.clip.duration;
        return Column(mainAxisSize: MainAxisSize.min, children: [
          // scrubber with markers: lines (ticks) and vocabulary (gold dots)
          SizedBox(
            height: 34,
            child: LayoutBuilder(builder: (context, b) {
              final w = b.maxWidth;
              double xOf(double s) => (s / max(1.0, total)).clamp(0.0, 1.0) * w;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => player.seek(d.localPosition.dx / w * total),
                onHorizontalDragUpdate: (d) => player.seek(d.localPosition.dx / w * total),
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: Stack(children: [
                    Positioned(left: 0, right: 0, top: 15, child: Container(height: 5, decoration: BoxDecoration(color: fg.withAlpha(30), borderRadius: BorderRadius.circular(4)))),
                    for (final l in player.clip.lines.where((l) => l.speech))
                      Positioned(left: xOf(l.start), top: 15, child: Container(width: max(1.5, xOf(l.end) - xOf(l.start) - 1), height: 5, color: fg.withAlpha(30))),
                    Positioned(
                      left: 0,
                      top: 15,
                      child: Container(width: xOf(player.pos), height: 5, decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(4))),
                    ),
                    if (player.oracle)
                      for (final k in player.oracleLines)
                        Positioned(
                          left: xOf(player.clip.lines[k].end) - 3,
                          top: 23,
                          child: Container(width: 6, height: 6, decoration: const BoxDecoration(color: Color(0xFFB04DFF), shape: BoxShape.circle)),
                        ),
                    for (final k in player.quizLines)
                      Positioned(
                        left: xOf(player.clip.lines[k].start) - 3,
                        top: 7,
                        child: Container(width: 6, height: 6, decoration: const BoxDecoration(color: Color(0xFFFFC53D), shape: BoxShape.circle)),
                      ),
                    Positioned(
                      left: xOf(player.pos) - 7,
                      top: 10.5,
                      child: Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, border: Border.all(color: accent, width: 3)),
                      ),
                    ),
                  ]),
                ),
              );
            }),
          ),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Row(children: [
              Text(fmtSec(player.pos), style: TextStyle(color: fg.withAlpha(180), fontSize: 11.5, fontWeight: FontWeight.w700)),
              const Spacer(),
              _ib(Icons.skip_previous_rounded, 'جمله قبل', player.prevLine, fg),
              _ib(Icons.replay_5_rounded, '۵ ثانیه عقب', () => player.seekBy(-5), fg),
              Pressable(
                onTap: player.toggle,
                child: Container(
                  width: 46,
                  height: 46,
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(colors: dark ? const [Color(0xFFB8283B), Color(0xFFDDAA3C)] : themed(context, kAurora)),
                  ),
                  child: Icon(player.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: Colors.white, size: 30),
                ),
              ),
              _ib(Icons.forward_5_rounded, '۵ ثانیه جلو', () => player.seekBy(5), fg),
              _ib(Icons.skip_next_rounded, 'جمله بعد', player.nextLine, fg),
              const Spacer(),
              Text(fmtSec(total), style: TextStyle(color: fg.withAlpha(180), fontSize: 11.5, fontWeight: FontWeight.w700)),
            ]),
          ),
          const SizedBox(height: 4),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              _toggle(context, Icons.subtitles_rounded, _subLabel(player.subMode), true, () => _pickSubs(context), fg, accent),
              _toggle(context, Icons.speed_rounded, '×${player.speed}', player.speed != 1.0, () => _pickSpeed(context), fg, accent),
              _toggle(context, Icons.repeat_one_rounded, 'تکرار جمله', player.loopLine >= 0, () {
                final k = player.line >= 0 ? player.line : -1;
                if (player.loopLine >= 0) {
                  player.toggleLoop(player.loopLine);
                } else if (k >= 0) {
                  player.toggleLoop(k);
                } else {
                  toast(context, 'اول یک جمله را پخش کن');
                }
              }, fg, accent),
              _toggle(context, Icons.pause_circle_outline_rounded, 'جمله‌به‌جمله', player.autoPause, () => player.setAutoPause(!player.autoPause), fg, accent),
              _toggle(context, Icons.bolt_rounded, 'چالش حین تماشا', player.challenge, () {
                player.setChallenge(!player.challenge);
                if (player.challenge) toast(context, 'هر جا واژه کلیدی شنیده شود، فیلم می‌ایستد و یک سؤال می‌پرسد ⚡');
              }, fg, accent),
              _toggle(context, Icons.auto_awesome_rounded, 'پیشگوی دیالوگ', player.oracle, () {
                player.setOracle(!player.oracle);
                if (player.oracle) toast(context, 'قبل از چند جمله فیلم می‌ایستد؛ حدس بزن شخصیت چه می‌گوید 🔮');
              }, fg, accent),
              _toggle(context, Icons.gps_fixed_rounded, 'شکارچی واژه', player.hunter, () {
                player.setHunter(!player.hunter);
                if (player.hunter) toast(context, 'واژه‌های هدف بالای تصویرند؛ هر وقت یکی را شنیدی، دکمه \uD83C\uDFAF را بزن!');
              }, fg, accent),
              _toggle(context, Icons.headphones_rounded, 'گوش بی‌تصویر', player.blind, () {
                player.setBlind(!player.blind);
                if (player.blind) toast(context, 'تصویر و زیرنویس خاموش شد؛ بعد از چند جمله باید معنی‌اش را انتخاب کنی \uD83C\uDFA7');
              }, fg, accent),
              _toggle(context, Icons.translate_rounded, 'مترجم همزمان', player.interp, () {
                player.setInterp(!player.interp);
                if (player.interp) toast(context, 'قبل از چند جمله فیلم می‌ایستد؛ فارسی را ببین و انگلیسی‌اش را قبل از بازیگر بگو \uD83C\uDF99');
              }, fg, accent),
              _toggle(context, Icons.blur_on_rounded, player.fade == 0 ? 'زیرنویس محوشونده' : 'محو: ${_fadeName(player.fade)}', player.fade > 0, () => _pickFade(context), fg, accent),
              _toggle(context, player.muted ? Icons.volume_off_rounded : Icons.volume_up_rounded, player.muted ? 'بی‌صدا' : 'صدا', player.muted, () => player.setMuted(!player.muted), fg, accent),
            ]),
          ),
        ]);
      },
    );
  }

  static String _fadeName(int f) => const ['خاموش', 'سبک', 'متوسط', 'فقط کلیدواژه'][f.clamp(0, 3)];

  Future<void> _pickFade(BuildContext context) async {
    final best = TvProgress.examBest(player.clip.key);
    final ot = TvPlayer.oracleTotal;
    final acc = ot == 0 ? 0.0 : TvPlayer.oracleRight / ot;
    final rec = (best >= 85 || (ot >= 10 && acc >= 0.8)) ? 3 : ((best >= 60 || (ot >= 10 && acc >= 0.6)) ? 2 : 1);
    final v = await showModalBottomSheet<int>(
      context: context,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Padding(padding: EdgeInsets.fromLTRB(14, 14, 14, 4), child: Text('زیرنویس محوشونده', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16))),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 18),
              child: Text('هنگام پخش، کلمه‌هایی که بلدی از زیرنویس انگلیسی محو می‌شوند تا گوشت کار کند؛ با مکث، همه‌چیز دوباره نمایان می‌شود.',
                  textAlign: TextAlign.center, style: TextStyle(height: 1.6, fontSize: 12.5)),
            ),
            for (final e in const [
              [0, 'خاموش', 'زیرنویس کامل'],
              [1, 'سبک', 'حروف و کلمه‌های دستوری پرکاربرد محو می‌شوند'],
              [2, 'متوسط', '+ ۴۰۰ واژه پرکاربرد و واژه‌هایی که در بازآموزی/صندوقچه مسلط شده‌ای'],
              [3, 'فقط کلیدواژه', 'فقط واژه‌های کلیدی صحنه دیده می‌شوند؛ بقیه را با گوش بگیر'],
            ])
              ListTile(
                leading: Icon(player.fade == e[0] ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded),
                title: Text('${e[1]}${rec == e[0] ? '  • پیشنهاد هوشمند ✨' : ''}'),
                subtitle: Text('${e[2]}'),
                onTap: () => Navigator.pop(c, e[0] as int),
              ),
            const SizedBox(height: 8),
          ]),
        ),
      ),
    );
    if (v != null) player.setFade(v);
  }

  static String _subLabel(String m) => const {'both': 'دوزبانه', 'en': 'انگلیسی', 'fa': 'فارسی', 'none': 'بدون زیرنویس'}[m] ?? 'دوزبانه';

  Widget _ib(IconData ic, String tip, VoidCallback f, Color fg) => IconButton(tooltip: tip, visualDensity: VisualDensity.compact, onPressed: f, icon: Icon(ic, color: fg));

  Widget _toggle(BuildContext c, IconData ic, String label, bool on, VoidCallback f, Color fg, Color accent) => Padding(
        padding: const EdgeInsets.only(right: 6),
        child: Pressable(
          onTap: f,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: on ? accent.withAlpha(dark ? 70 : 34) : fg.withAlpha(14),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: on ? accent.withAlpha(160) : fg.withAlpha(30)),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(ic, size: 16, color: on ? accent : fg.withAlpha(200)),
              const SizedBox(width: 5),
              Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: on ? accent : fg.withAlpha(210))),
            ]),
          ),
        ),
      );

  Future<void> _pickSubs(BuildContext context) async {
    final v = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(padding: EdgeInsets.all(14), child: Text('زیرنویس', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16))),
          for (final e in const [
            ['both', 'دوزبانه (انگلیسی + فارسی)', 'برای بار اول و فهم کامل'],
            ['en', 'فقط انگلیسی', 'بار دوم: گوش و چشم با هم'],
            ['fa', 'فقط فارسی', 'برای فهم داستان'],
            ['none', 'بدون زیرنویس', 'چالش واقعی شنیداری 🎧'],
          ])
            ListTile(
              leading: Icon(player.subMode == e[0] ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded),
              title: Text(e[1]),
              subtitle: Text(e[2]),
              onTap: () => Navigator.pop(c, e[0]),
            ),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (v != null) player.setSubMode(v);
  }

  Future<void> _pickSpeed(BuildContext context) async {
    final v = await showModalBottomSheet<double>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(padding: EdgeInsets.all(14), child: Text('سرعت پخش', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16))),
          for (final s in const [0.5, 0.75, 0.9, 1.0, 1.25])
            ListTile(
              leading: Icon(player.speed == s ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded),
              title: Text('×$s', textDirection: TextDirection.ltr, textAlign: TextAlign.right),
              subtitle: Text(s < 0.8 ? 'آهسته برای شنیدن جزئیات' : (s == 1.0 ? 'سرعت واقعی' : (s > 1 ? 'تمرین سرعت' : 'کمی آهسته‌تر'))),
              onTap: () => Navigator.pop(c, s),
            ),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (v != null) player.setSpeed(v);
  }
}

// ------------------------------------------------------------------ fullscreen

Future<void> openTvFullscreen(BuildContext context, TvPlayer player) async {
  player.setFullscreen(true);
  if (Plat.isMobile) {
    await SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }
  if (!context.mounted) return;
  await Navigator.of(context).push(PageRouteBuilder<void>(
    opaque: true,
    transitionDuration: const Duration(milliseconds: 250),
    pageBuilder: (_, __, ___) => _TvFullscreen(player: player),
    transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
  ));
  if (Plat.isMobile) {
    await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }
  player.setFullscreen(false);
}

class _TvFullscreen extends StatefulWidget with FullWidthPage {
  final TvPlayer player;
  _TvFullscreen({required this.player});
  @override
  State<_TvFullscreen> createState() => _TvFullscreenState();
}

class _TvFullscreenState extends State<_TvFullscreen> {
  bool showUi = true;
  Timer? _hide;

  void _poke() {
    setState(() => showUi = true);
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 4), () {
      if (mounted && widget.player.playing) setState(() => showUi = false);
    });
  }

  @override
  void initState() {
    super.initState();
    _poke();
  }

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: MouseRegion(
        onHover: (_) => _poke(),
        child: Listener(
          onPointerDown: (_) => _poke(),
          child: Stack(children: [
            Center(child: TvScreen(player: widget.player, radius: 0, showFullButton: false)),
            AnimatedOpacity(
              opacity: showUi ? 1 : 0,
              duration: const Duration(milliseconds: 250),
              child: IgnorePointer(
                ignoring: !showUi,
                child: Column(children: [
                  SafeArea(
                    bottom: false,
                    child: Row(children: [
                      IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.fullscreen_exit_rounded, color: Colors.white, size: 30)),
                      Expanded(
                        child: Text('${widget.player.clip.titleFa} — ${widget.player.clip.titleEn}',
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                      ),
                    ]),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                    decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0xCC000000)])),
                    child: SafeArea(top: false, child: TvControls(player: widget.player, dark: true)),
                  ),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ fading word lists

/// Level 1: the most frequent function words of spoken English.
const kFadeCore = <String>{
  'a', 'an', 'the', 'i', 'you', 'he', 'she', 'it', 'we', 'they', 'me', 'him', 'her', 'us', 'them', 'my', 'your', 'his', 'its', 'our', 'their', 'is',
  'am', 'are', 'was', 'were', 'be', 'been', 'being', 'do', 'does', 'did', 'have', 'has', 'had', 'will', 'would', 'can', 'could', 'should', 'to',
  'of', 'in', 'on', 'at', 'for', 'with', 'from', 'by', 'about', 'as', 'into', 'up', 'out', 'so', 'and', 'or', 'but', 'if', 'that', 'this', 'these',
  'those', 'there', 'here', 'what', 'who', 'how', 'why', 'when', 'where', 'not', "don't", "i'm", "it's", "you're", "that's", "can't", "didn't",
  "i'll", "we're", "he's", "she's", "isn't", "let's", "there's", "what's", "i've", "they're", "won't", "doesn't", "wasn't", 'oh', 'yeah', 'okay',
  'hey', 'no', 'yes', 'just', 'well', 'all', 'very', 'too', 'now', 'then', 'really', 'gonna', 'wanna', 'gotta', 'like', 'some', 'any',
};

/// Level 2: frequent everyday words (in addition to [kFadeCore]).
const kFadeCommon = <String>{
  'go', 'going', 'get', 'got', 'getting', 'know', 'think', 'want', 'see', 'say', 'said', 'tell', 'told', 'come', 'came', 'take', 'make', 'made',
  'look', 'give', 'need', 'mean', 'feel', 'let', 'put', 'keep', 'talk', 'ask', 'try', 'call', 'love', 'like', 'thank', 'thanks', 'sorry', 'please',
  'good', 'great', 'bad', 'big', 'little', 'new', 'old', 'right', 'sure', 'nice', 'fine', 'long', 'first', 'last', 'next', 'other', 'same', 'real',
  'one', 'two', 'three', 'four', 'five', 'six', 'ten', 'time', 'day', 'night', 'way', 'thing', 'things', 'people', 'man', 'guy', 'guys', 'girl',
  'friend', 'friends', 'home', 'place', 'room', 'house', 'life', 'year', 'years', 'minute', 'god', 'something', 'nothing', 'anything', 'everything',
  'someone', 'everybody', 'everyone', 'always', 'never', 'again', 'still', 'even', 'only', 'back', 'away', 'down', 'over', 'more', 'much', 'many',
  'because', "'cause", 'than', 'which', 'were', 'maybe', 'actually', 'probably', 'kind', 'kinda', 'lot', 'whole', 'enough', 'together', 'yet',
  'tonight', 'today', 'tomorrow', 'morning', 'listen', 'wait', 'stop', 'hear', 'happen', 'happened', 'work', 'live', 'move', 'moving', 'stay',
  'leave', 'find', 'found', 'show', 'watch', 'eat', 'sleep', 'play', 'start', 'help', 'believe', 'remember', 'forget', 'understand', 'wrong',
  'happy', 'funny', 'weird', 'crazy', 'okay', 'alright', 'married', 'marry', 'wife', 'husband', 'mom', 'dad', 'baby', 'honey', 'sweetie', "you'll",
  "we'll", "he'll", "she'll", "you've", "we've", "they've", "haven't", "hasn't", "aren't", "weren't", "wouldn't", "couldn't", "shouldn't", "i'd",
  "you'd", "he'd", "she'd", "we'd", "who's", "where's", "how's", 'uh', 'um', 'huh', 'wow', 'whoa', 'hi', 'hello', 'bye', 'anyway', 'though', 'also',
  'every', 'each', 'both', 'few', 'own', 'off', 'around', 'after', 'before', 'while', 'until', 'since', 'without', 'through', 'against', 'between',
  'under', 'once', 'ever', 'soon', 'later', 'already', 'almost', 'pretty', 'better', 'best', 'worse',
};

// =====================================================================
//  v3 watch-mode overlays
// =====================================================================
class _BlindVeil extends StatelessWidget {
  final bool playing;
  const _BlindVeil({required this.playing});
  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(gradient: RadialGradient(colors: [Color(0xFF1B1446), Color(0xFF05040F)], radius: 0.9)),
      child: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(playing ? Icons.graphic_eq_rounded : Icons.headphones_rounded, color: const Color(0xFF22E3FF), size: 46),
          const SizedBox(height: 6),
          const Text('گوش بی‌تصویر', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16)),
          const Text('بدون تصویر و زیرنویس… فقط گوش کن', style: TextStyle(color: Colors.white60, fontSize: 12)),
        ]),
      ),
    );
  }
}

class _BlindCard extends StatelessWidget {
  final TvPlayer player;
  const _BlindCard({required this.player});
  @override
  Widget build(BuildContext context) {
    final k = player.blindLine;
    if (k < 0 || k >= player.clip.lines.length) return const SizedBox.shrink();
    final line = player.clip.lines[k];
    final picked = player.blindPicked;
    final right = player.blindRightNow;
    return Container(
      color: const Color(0xF005040F),
      padding: const EdgeInsets.all(10),
      child: Center(
        child: SingleChildScrollView(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('🎧 گوش بی‌تصویر', style: TextStyle(color: Color(0xFF22E3FF), fontWeight: FontWeight.w900)),
              const Text('این جمله‌ای که شنیدی یعنی چه؟', style: TextStyle(color: Colors.white70, fontSize: 12.5)),
              const SizedBox(height: 8),
              for (var i = 0; i < player.blindOptions.length; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Pressable(
                    onTap: picked != null ? null : () => player.pickBlind(i),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: picked == null
                            ? Colors.white.withAlpha(28)
                            : (player.blindOptions[i] == line.fa ? kGood.withAlpha(200) : (picked == i ? kBad.withAlpha(200) : Colors.white.withAlpha(14))),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.white.withAlpha(60)),
                      ),
                      child: Text(player.blindOptions[i], textAlign: TextAlign.center, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                    ),
                  ),
                ),
              if (picked != null) ...[
                const SizedBox(height: 6),
                Text(right ? 'آفرین! فقط با گوش فهمیدی +۳ XP' : 'اشکالی ندارد؛ دوباره بشنو و این بار به کلمه‌های کلیدی دقت کن', textAlign: TextAlign.center, style: TextStyle(color: right ? const Color(0xFF7BE0A8) : const Color(0xFFFFC2C2), fontWeight: FontWeight.w800)),
                Text(line.en, textAlign: TextAlign.center, textDirection: TextDirection.ltr, style: const TextStyle(color: Color(0xFFFFE6A0), fontSize: 14, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Wrap(spacing: 8, alignment: WrapAlignment.center, children: [
                  FilledButton.tonalIcon(onPressed: player.blindReplay, icon: const Icon(Icons.replay_rounded), label: const Text('دوباره بشنو')),
                  FilledButton.icon(onPressed: player.play, icon: const Icon(Icons.play_arrow_rounded), label: const Text('ادامه')),
                ]),
                Text('امتیاز گوش طلایی: ${TvPlayer.blindRight} از ${TvPlayer.blindTotal}', style: const TextStyle(color: Colors.white54, fontSize: 11)),
              ] else
                TextButton(onPressed: player.play, child: const Text('رد شدن', style: TextStyle(color: Colors.white70))),
            ]),
          ),
        ),
      ),
    );
  }
}

class _InterpCard extends StatefulWidget {
  final TvPlayer player;
  const _InterpCard({required this.player});
  @override
  State<_InterpCard> createState() => _InterpCardState();
}

class _InterpCardState extends State<_InterpCard> {
  String heard = '';
  double score = -1;
  bool hint = false;

  @override
  void dispose() {
    Voice.stopListening();
    super.dispose();
  }

  Future<void> _mic(String target) async {
    if (Voice.listening.value) {
      await Voice.stopListening();
      return;
    }
    final ok = await Voice.listen((w, fin) {
      if (!mounted) return;
      setState(() => heard = w);
      if (fin && w.trim().isNotEmpty) {
        final sc = TextMatch.alignScore(target, w).clamp(0.0, 1.0);
        setState(() => score = sc);
        widget.player.interpScored(sc);
      }
    }, listenFor: const Duration(seconds: 12), pauseFor: const Duration(seconds: 2));
    if (!ok && mounted) toast(context, 'تشخیص گفتار در دسترس نیست؛ جمله را در ذهنت بگو و بعد «بشنو» را بزن.');
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.player;
    final k = p.interpLine;
    if (k < 0 || k >= p.clip.lines.length) return const SizedBox.shrink();
    final line = p.clip.lines[k];
    final hintText = line.en.split(' ').map((w) => w.length <= 2 ? w : '${w[0]}${'•' * (w.length > 6 ? 5 : w.length - 1)}').join(' ');
    final col = score >= 0.8 ? kGood : (score >= 0.5 ? kAccent : kBad);
    return Container(
      color: Colors.black.withAlpha(190),
      padding: const EdgeInsets.all(10),
      child: Center(
        child: SingleChildScrollView(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('🎙 مترجم همزمان', style: TextStyle(color: Color(0xFFFFB547), fontWeight: FontWeight.w900)),
              const Text('شخصیت می‌خواهد این را بگوید؛ قبل از او به انگلیسی بگو!', style: TextStyle(color: Colors.white70, fontSize: 12.5)),
              const SizedBox(height: 8),
              Text(line.fa, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900, height: 1.5)),
              if (hint && score < 0) Text(hintText, textAlign: TextAlign.center, textDirection: TextDirection.ltr, style: const TextStyle(color: Color(0xFFFFE6A0), letterSpacing: 1)),
              const SizedBox(height: 8),
              if (heard.isNotEmpty) Text(heard, textAlign: TextAlign.center, textDirection: TextDirection.ltr, style: const TextStyle(color: Colors.white70, fontStyle: FontStyle.italic)),
              if (score >= 0) ...[
                const SizedBox(height: 4),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  decoration: BoxDecoration(color: col, borderRadius: BorderRadius.circular(14)),
                  child: Text('${(score * 100).round()}٪ نزدیک به جمله اصلی', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
                ),
                const SizedBox(height: 4),
                Text(line.en, textAlign: TextAlign.center, textDirection: TextDirection.ltr, style: const TextStyle(color: Color(0xFF7BE0A8), fontWeight: FontWeight.w800)),
              ],
              const SizedBox(height: 10),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                ValueListenableBuilder<bool>(valueListenable: Voice.listening, builder: (_, on, __) => MicButton(active: on, onTap: () => _mic(line.en), size: 56)),
                const SizedBox(width: 10),
                if (!hint && score < 0) TextButton.icon(onPressed: () => setState(() => hint = true), icon: const Icon(Icons.lightbulb_rounded, color: Colors.white70), label: const Text('راهنما', style: TextStyle(color: Colors.white70))),
              ]),
              const SizedBox(height: 6),
              Wrap(spacing: 8, alignment: WrapAlignment.center, children: [
                FilledButton.icon(onPressed: p.interpHear, icon: const Icon(Icons.hearing_rounded), label: const Text('بشنو بازیگر چه گفت')),
                TextButton(onPressed: p.interpSkip, child: const Text('رد شدن', style: TextStyle(color: Colors.white70))),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}

class _HunterButton extends StatelessWidget {
  final TvPlayer player;
  const _HunterButton({required this.player});
  @override
  Widget build(BuildContext context) {
    final f = player.hunterFlash;
    final col = f == 1 ? kGood : (f == -1 ? kBad : const Color(0xFFFF3DCB));
    return GestureDetector(
      onTap: player.hunterTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        width: f == 0 ? 62 : 72,
        height: f == 0 ? 62 : 72,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(colors: [col.withAlpha(240), col.withAlpha(150)]),
          boxShadow: [BoxShadow(color: col.withAlpha(150), blurRadius: 22, spreadRadius: 2)],
          border: Border.all(color: Colors.white, width: 2),
        ),
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('🎯', style: TextStyle(fontSize: 22)),
            Text('${player.hunterCaught.length}/${player.hunterTargets.length}', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900)),
          ]),
        ),
      ),
    );
  }
}

class _HunterBar extends StatelessWidget {
  final TvPlayer player;
  const _HunterBar({required this.player});
  @override
  Widget build(BuildContext context) {
    if (player.hunterTargets.isEmpty) return const SizedBox.shrink();
    return Wrap(spacing: 4, runSpacing: 4, alignment: WrapAlignment.center, children: [
      for (var i = 0; i < player.hunterTargets.length; i++)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: player.hunterCaught.contains(i) ? kGood.withAlpha(220) : Colors.black.withAlpha(150),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white.withAlpha(70)),
          ),
          child: Text(
            (player.hunterCaught.contains(i) ? '✓ ' : '') + player.hunterTargets[i].head,
            textDirection: TextDirection.ltr,
            style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800),
          ),
        ),
      if (player.hunterMiss > 0)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(color: kBad.withAlpha(180), borderRadius: BorderRadius.circular(12)),
          child: Text('✗ ${player.hunterMiss}', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
        ),
    ]);
  }
}
