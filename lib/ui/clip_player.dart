import 'dart:async';
import 'dart:math';
import 'dart:ui' show FontFeature, ImageFilter;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';
import '../core/applog.dart';
import '../core/platform.dart';
import '../core/store.dart';
import '../core/voice.dart';
import '../data/clips.dart';
import '../data/types.dart';
import '../data/vocab.dart';
import '../data/watermark.dart';
import 'autumn.dart' show AutumnWind;
import 'common.dart';
import 'mask_editor.dart';
import 'speak.dart';

// =====================================================================
//  Picture words (لغات تصویری): real movie / TV clips for each word.
//  ClipEngine   – loads, preloads and plays clips (video_player on Android,
//                 video_player_win / Media Foundation on Windows)
//  ClipStage    – the cinematic 16:9 screen with subtitles and overlays
//  ClipPlayerPage – full player with playlist, word panel and shortcuts
//  ClipQuizPage – "watch the clip and fill the gap" test
// =====================================================================

const kCinema = [Color(0xFF14102E), Color(0xFF2A1F6B), Color(0xFF6C2BD9)];
const kScreenBg = Color(0xFF07051A);

/// One item of a playlist: a word and one of its clips.
class ClipEntry {
  final Word word;
  final Clip clip;
  final int nth; // 1-based clip number of this word
  final int ofN;
  const ClipEntry(this.word, this.clip, this.nth, this.ofN);
}

List<ClipEntry> clipPlaylist(List<Word> words) {
  final out = <ClipEntry>[];
  for (final w in words) {
    final cl = w.clips;
    for (var k = 0; k < cl.length; k++) {
      out.add(ClipEntry(w, cl[k], k + 1, cl.length));
    }
  }
  return out;
}

/// Opens the player for [words], starting at [word] (and its clip number [clip]).
Future<void> openClips(BuildContext context, List<Word> words, {Word? word, int clip = 0, String? title}) {
  final list = clipPlaylist(words);
  if (list.isEmpty) {
    toast(context, 'برای این واژه کلیپی وجود ندارد');
    return Future.value();
  }
  var start = 0;
  if (word != null) {
    final k = list.indexWhere((e) => e.word.id == word.id && e.nth == clip + 1);
    final k2 = k >= 0 ? k : list.indexWhere((e) => e.word.id == word.id);
    if (k2 >= 0) start = k2;
  }
  return push(context, ClipPlayerPage(items: list, start: start, title: title ?? (word != null && words.length == 1 ? word.en : 'لغات تصویری')));
}

/// Plays only the clips of one word.
Future<void> openWordClips(BuildContext context, Word w, {int clip = 0}) => openClips(context, [w], word: w, clip: clip, title: w.en);

String _fmt(Duration d) {
  final s = d.inSeconds.clamp(0, 359999);
  return '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
}

/// Regex that finds [word] (and simple inflections) inside a subtitle line.
RegExp wordPattern(String word) {
  final w = word.toLowerCase().replaceAll(RegExp(r'\(.*?\)'), '').trim();
  final parts = w.split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
  String stem(String s) {
    if (s.length > 4 && (s.endsWith('e') || s.endsWith('y'))) return s.substring(0, s.length - 1);
    return s;
  }

  final body = parts.map((p) => '${RegExp.escape(stem(p))}[a-z\u2019\']*').join(r'\s+');
  return RegExp('(?<![A-Za-z])$body', caseSensitive: false);
}

/// Subtitle text with the target word highlighted.
class CaptionText extends StatelessWidget {
  final String text;
  final String word;
  final double size;
  final bool blank; // replace the word with a gap (quiz)
  final Color color;
  final Color highlight;
  final TextAlign align;
  final int? maxLines;
  const CaptionText(this.text, this.word,
      {super.key, this.size = 18, this.blank = false, this.color = Colors.white, this.highlight = const Color(0xFFFFD25A), this.align = TextAlign.center, this.maxLines});

  @override
  Widget build(BuildContext context) {
    final base = TextStyle(color: color, fontSize: size, fontWeight: FontWeight.w700, height: 1.45);
    final spans = <InlineSpan>[];
    var last = 0;
    for (final m in wordPattern(word).allMatches(text)) {
      if (m.start > last) spans.add(TextSpan(text: text.substring(last, m.start)));
      if (blank) {
        spans.add(TextSpan(text: ' ${'_' * max(5, m.group(0)!.length)} ', style: TextStyle(color: highlight, fontWeight: FontWeight.w900, letterSpacing: 1)));
      } else {
        spans.add(TextSpan(
          text: m.group(0),
          style: TextStyle(color: highlight, fontWeight: FontWeight.w900, decoration: TextDecoration.underline, decorationColor: highlight.withAlpha(150), decorationThickness: 2),
        ));
      }
      last = m.end;
    }
    if (last < text.length) spans.add(TextSpan(text: text.substring(last)));
    return Text.rich(
      TextSpan(style: base, children: spans),
      textAlign: align,
      textDirection: TextDirection.ltr,
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
    );
  }
}

// ------------------------------------------------------------------ engine

class ClipEngine extends ChangeNotifier {
  final List<String> urls;
  ClipEngine(this.urls) {
    speed = Store.p.getDouble('clip_speed') ?? 1.0;
    loop = Store.p.getBool('clip_loop') ?? false;
    muted = Store.p.getBool('clip_mute') ?? false;
  }

  int index = -1;
  VideoPlayerController? ctrl;
  bool loading = false;
  String? error;
  bool ended = false;
  double speed = 1.0;
  bool loop = false;
  bool muted = false;
  bool _disposed = false;
  int _gen = 0;
  final Map<int, Future<VideoPlayerController?>> _loads = {};

  /// Called once each time a clip plays to its end.
  void Function()? onEnded;

  static bool get unavailable => Plat.isWindows && AppLog.pluginFailed('VideoPlayerWin');

  Future<VideoPlayerController?> _load(int k) => _loads.putIfAbsent(k, () async {
        final c = VideoPlayerController.networkUrl(Uri.parse(urls[k]), videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true));
        try {
          await c.initialize().timeout(const Duration(seconds: 35));
          return c;
        } catch (e) {
          AppLog.w('clip load failed ($k): $e');
          try {
            await c.dispose();
          } catch (_) {}
          return null;
        }
      });

  void _trim(int keep) {
    for (final k in _loads.keys.toList()) {
      if (k == keep || k == keep + 1) continue;
      final f = _loads.remove(k);
      // dispose a little later: the old frame may still be on screen
      f?.then((c) => Future.delayed(const Duration(milliseconds: 1500), () => c?.dispose()));
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> open(int k, {bool play = true}) async {
    if (k < 0 || k >= urls.length || _disposed) return;
    final gen = ++_gen;
    final old = ctrl;
    old?.removeListener(_tick);
    try {
      old?.pause();
    } catch (_) {}
    index = k;
    ctrl = null;
    loading = true;
    error = null;
    ended = false;
    _notify();
    if (unavailable) {
      loading = false;
      error = 'پخش‌کننده ویدیو روی این سیستم بارگذاری نشد (گزارش: plugins_failed.txt).';
      _notify();
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _trim(k));
    final c = await _load(k);
    if (_disposed || gen != _gen) return;
    if (c == null) {
      _loads.remove(k);
      loading = false;
      error = 'کلیپ بارگذاری نشد. اتصال اینترنت را بررسی کن و دوباره تلاش کن.';
      _notify();
      return;
    }
    ctrl = c;
    c.addListener(_tick);
    try {
      await c.setLooping(loop);
      await c.setVolume(muted ? 0 : 1);
      await c.setPlaybackSpeed(speed);
      if (c.value.position > Duration.zero) await c.seekTo(Duration.zero);
      if (play) {
        await Voice.stop();
        await c.play();
      }
    } catch (e) {
      AppLog.w('clip start: $e');
    }
    if (_disposed || gen != _gen) return;
    loading = false;
    _notify();
    // warm up the next clip so the playlist feels instant
    if (k + 1 < urls.length) {
      Future.delayed(const Duration(milliseconds: 900), () {
        if (!_disposed && gen == _gen) _load(k + 1);
      });
    }
  }

  void _tick() {
    final c = ctrl;
    if (c == null) return;
    final v = c.value;
    if (v.hasError && error == null) {
      error = 'پخش کلیپ با خطا روبه‌رو شد. دوباره تلاش کن.';
      AppLog.w('clip error: ${v.errorDescription}');
      _notify();
      return;
    }
    final atEnd = v.isInitialized && v.duration > Duration.zero && v.position >= v.duration - const Duration(milliseconds: 300);
    if (atEnd && (!v.isPlaying || v.position >= v.duration) && !v.isLooping && !ended) {
      ended = true;
      _notify();
      onEnded?.call();
    } else if (ended && !atEnd) {
      ended = false;
      _notify();
    }
  }

  Future<void> retry() async {
    final bad = _loads.remove(index);
    final c = ctrl;
    c?.removeListener(_tick);
    ctrl = null;
    _notify();
    bad?.then((x) => Future.delayed(const Duration(milliseconds: 1500), () => x?.dispose()));
    await open(index);
  }

  Future<void> play() async {
    final c = ctrl;
    if (c == null) return;
    await Voice.stop();
    if (ended || c.value.position >= c.value.duration) await c.seekTo(Duration.zero);
    ended = false;
    await c.play();
    _notify();
  }

  Future<void> pause() async {
    await ctrl?.pause();
    _notify();
  }

  Future<void> toggle() async {
    final c = ctrl;
    if (c == null) return;
    if (c.value.isPlaying) {
      await pause();
    } else {
      await play();
    }
  }

  Future<void> replay() async {
    final c = ctrl;
    if (c == null) return;
    await c.seekTo(Duration.zero);
    await play();
  }

  Future<void> seekBy(int seconds) async {
    final c = ctrl;
    if (c == null) return;
    final d = c.value.duration;
    var p = c.value.position + Duration(seconds: seconds);
    if (p < Duration.zero) p = Duration.zero;
    if (p > d) p = d;
    await c.seekTo(p);
  }

  Future<void> setSpeed(double s) async {
    speed = s;
    Store.p.setDouble('clip_speed', s);
    try {
      await ctrl?.setPlaybackSpeed(s);
    } catch (_) {}
    _notify();
  }

  Future<void> setLoop(bool v) async {
    loop = v;
    Store.p.setBool('clip_loop', v);
    try {
      await ctrl?.setLooping(v);
    } catch (_) {}
    _notify();
  }

  Future<void> setMuted(bool v) async {
    muted = v;
    Store.p.setBool('clip_mute', v);
    try {
      await ctrl?.setVolume(v ? 0 : 1);
    } catch (_) {}
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    _gen++;
    ctrl?.removeListener(_tick);
    final all = _loads.values.toList();
    _loads.clear();
    ctrl = null;
    for (final f in all) {
      f.then((c) {
        try {
          c?.pause();
        } catch (_) {}
        Future.delayed(const Duration(milliseconds: 300), () => c?.dispose());
      });
    }
    super.dispose();
  }
}

// ------------------------------------------------------------------ stage

/// The cinematic screen: video, loading / error / end states, subtitles.
class ClipStage extends StatelessWidget {
  final ClipEngine engine;
  final Clip? clip; // used to pick the watermark mask of its set
  final Widget? subtitle;
  final Widget? topLeft;
  final Widget? topRight;
  final Widget? endOverlay;
  final double radius;
  final List<Color> glow;
  const ClipStage({super.key, required this.engine, this.clip, this.subtitle, this.topLeft, this.topRight, this.endOverlay, this.radius = 22, this.glow = kCinema});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: engine,
      builder: (context, _) {
        final c = engine.ctrl;
        return Container(
          decoration: BoxDecoration(
            color: kScreenBg,
            borderRadius: BorderRadius.circular(radius),
            boxShadow: [
              BoxShadow(color: glow.last.withAlpha(110), blurRadius: 40, spreadRadius: -6, offset: const Offset(0, 16)),
              BoxShadow(color: glow.first.withAlpha(90), blurRadius: 12),
            ],
            border: Border.all(color: Colors.white.withAlpha(22)),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(radius),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(fit: StackFit.expand, children: [
                // the film
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 380),
                  child: c == null
                      ? const _Curtain(key: ValueKey('curtain'))
                      : GestureDetector(
                          key: ValueKey(c),
                          behavior: HitTestBehavior.opaque,
                          onTap: engine.toggle,
                          onDoubleTap: engine.replay,
                          child: ColoredBox(
                            color: Colors.black,
                            child: Center(
                              child: AspectRatio(
                                aspectRatio: c.value.aspectRatio > 0 ? c.value.aspectRatio : 16 / 9,
                                child: MaskedVideo(controller: c, clip: clip),
                              ),
                            ),
                          ),
                        ),
                ),
                // vignette for readable subtitles
                const IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: [0, 0.22, 0.62, 1],
                        colors: [Color(0x88000000), Color(0x00000000), Color(0x00000000), Color(0xAA000000)],
                      ),
                    ),
                  ),
                ),
                if (c != null) _PlayPulse(controller: c, onTap: engine.toggle),
                if (c != null) _Buffering(controller: c),
                if (engine.loading) const _Loading(),
                if (engine.error != null) _ErrorView(message: engine.error!, onRetry: engine.retry),
                if (subtitle != null && engine.error == null)
                  Positioned(left: 14, right: 14, bottom: 14, child: IgnorePointer(child: Center(child: subtitle!))),
                if (topLeft != null) Positioned(top: 10, left: 12, child: topLeft!),
                if (topRight != null) Positioned(top: 10, right: 12, child: topRight!),
                if (engine.ended && endOverlay != null && engine.error == null) Positioned.fill(child: endOverlay!),
              ]),
            ),
          ),
        );
      },
    );
  }
}

/// The video with burned-in watermark / promo text hidden (zoom-crop or patches).
class MaskedVideo extends StatelessWidget {
  final VideoPlayerController controller;
  final Clip? clip;
  final WmSpec? specOverride; // used by the mask editor preview
  const MaskedVideo({super.key, required this.controller, this.clip, this.specOverride});

  static WmSpec specFor(VideoPlayerController c, Clip? clip) {
    final ar = c.value.aspectRatio > 0 ? c.value.aspectRatio : 16 / 9;
    return Watermark.forClip(clip?.url, clip == null ? null : Clips.setFor(clip.book)?.id, ar);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
        valueListenable: Watermark.version,
        builder: (context, _, __) {
          final view = WmView.plan(specOverride ?? specFor(controller, clip));
          return LayoutBuilder(builder: (context, c) {
            final w = c.maxWidth, h = c.maxHeight;
            final z = view.z;
            return ClipRect(
              child: Stack(children: [
                Positioned(left: -view.x0 * z * w, top: -view.y0 * z * h, width: z * w, height: z * h, child: VideoPlayer(controller)),
                for (final b in view.patches)
                  Positioned(
                    left: (b.left - view.x0) * z * w,
                    top: (b.top - view.y0) * z * h,
                    width: b.width * z * w,
                    height: b.height * z * h,
                    child: IgnorePointer(child: _patch(view.patchStyle, b.height * z * h)),
                  ),
              ]),
            );
          });
        },
      );

  static Widget _patch(String style, double ph) {
    final r = BorderRadius.circular((ph * 0.3).clamp(3.0, 12.0));
    if (style == 'solid') {
      return DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: r,
          gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xF0141018), Color(0xF00A080E)]),
        ),
      );
    }
    final strong = style == 'cover';
    final sigma = max(Watermark.blur, ph * (strong ? 0.5 : 0.32));
    return ClipRRect(
      borderRadius: r,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma * 0.8),
        // the fill also hides the text where a platform renders blur weakly
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: strong ? [Colors.black.withAlpha(150), Colors.black.withAlpha(120)] : [Colors.black.withAlpha(40), Colors.black.withAlpha(30)],
            ),
          ),
        ),
      ),
    );
  }
}

class _Curtain extends StatelessWidget {
  const _Curtain({super.key});
  @override
  Widget build(BuildContext context) => const DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(colors: [Color(0xFF2A1F6B), kScreenBg], radius: 0.9),
        ),
        child: Center(child: Icon(Icons.movie_filter_rounded, color: Colors.white24, size: 64)),
      );
}

class _Loading extends StatelessWidget {
  const _Loading();
  @override
  Widget build(BuildContext context) => Container(
        color: Colors.black38,
        child: const Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(width: 46, height: 46, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 3.5)),
            SizedBox(height: 12),
            Text('در حال آماده‌سازی کلیپ…', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
          ]),
        ),
      );
}

class _Buffering extends StatelessWidget {
  final VideoPlayerController controller;
  const _Buffering({required this.controller});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<VideoPlayerValue>(
        valueListenable: controller,
        builder: (context, v, _) => v.isBuffering && v.isPlaying
            ? const IgnorePointer(child: Center(child: SizedBox(width: 40, height: 40, child: CircularProgressIndicator(color: Colors.white70, strokeWidth: 3))))
            : const SizedBox.shrink(),
      );
}

/// Big translucent play button while paused.
class _PlayPulse extends StatelessWidget {
  final VideoPlayerController controller;
  final VoidCallback onTap;
  const _PlayPulse({required this.controller, required this.onTap});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<VideoPlayerValue>(
        valueListenable: controller,
        builder: (context, v, _) {
          final show = v.isInitialized && !v.isPlaying && !v.isBuffering;
          return IgnorePointer(
            ignoring: !show,
            child: AnimatedOpacity(
              opacity: show ? 1 : 0,
              duration: const Duration(milliseconds: 220),
              child: Center(
                child: Pressable(
                  onTap: onTap,
                  child: Container(
                    width: 78,
                    height: 78,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withAlpha(40),
                      border: Border.all(color: Colors.white.withAlpha(140), width: 2),
                      boxShadow: [BoxShadow(color: Colors.black.withAlpha(90), blurRadius: 20)],
                    ),
                    child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 52),
                  ),
                ),
              ),
            ),
          );
        },
      );
}

class _ErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const _ErrorView({required this.message, required this.onRetry});
  @override
  Widget build(BuildContext context) => Container(
        color: Colors.black54,
        padding: const EdgeInsets.all(18),
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.wifi_off_rounded, color: Colors.white70, size: 40),
            const SizedBox(height: 8),
            Text(message, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, height: 1.6)),
            const SizedBox(height: 10),
            FilledButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh_rounded), label: const Text('تلاش دوباره')),
          ]),
        ),
      );
}

/// Subtitle box drawn on the video, like a real film subtitle.
class SubtitleBox extends StatelessWidget {
  final Widget child;
  const SubtitleBox({super.key, required this.child});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(color: Colors.black.withAlpha(150), borderRadius: BorderRadius.circular(12)),
        child: child,
      );
}

// ------------------------------------------------------------------ controls

class ClipProgress extends StatelessWidget {
  final ClipEngine engine;
  final Color color;
  const ClipProgress({super.key, required this.engine, this.color = const Color(0xFFB04DFF)});
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: engine,
        builder: (context, _) {
          final c = engine.ctrl;
          if (c == null) return _bar(context, 0, 0, Duration.zero, Duration.zero, null);
          return ValueListenableBuilder<VideoPlayerValue>(
            valueListenable: c,
            builder: (context, v, _) {
              final total = v.duration.inMilliseconds.toDouble();
              final pos = v.position.inMilliseconds.toDouble().clamp(0.0, total <= 0 ? 0.0 : total);
              var buf = 0.0;
              for (final r in v.buffered) {
                buf = max(buf, r.end.inMilliseconds.toDouble());
              }
              return _bar(context, pos, total, v.position, v.duration, (x) => c.seekTo(Duration(milliseconds: x.round())), buffered: buf);
            },
          );
        },
      );

  Widget _bar(BuildContext context, double pos, double total, Duration p, Duration d, ValueChanged<double>? seek, {double buffered = 0}) {
    final t = total <= 0 ? 1.0 : total;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Row(children: [
        SizedBox(width: 46, child: Text(_fmt(p), style: const TextStyle(color: Colors.white70, fontSize: 12, fontFeatures: [FontFeature.tabularFigures()]))),
        Expanded(
          child: Stack(alignment: Alignment.center, children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: (buffered / t).clamp(0.0, 1.0),
                  minHeight: 4,
                  backgroundColor: Colors.white12,
                  valueColor: const AlwaysStoppedAnimation(Colors.white24),
                ),
              ),
            ),
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 4,
                activeTrackColor: color,
                inactiveTrackColor: Colors.transparent,
                thumbColor: Colors.white,
                overlayColor: color.withAlpha(50),
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
              ),
              child: Slider(value: pos.clamp(0.0, t), max: t, onChanged: seek),
            ),
          ]),
        ),
        SizedBox(width: 46, child: Text(_fmt(d), textAlign: TextAlign.right, style: const TextStyle(color: Colors.white70, fontSize: 12, fontFeatures: [FontFeature.tabularFigures()]))),
      ]),
    );
  }
}

class _RoundBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final String tip;
  final double size;
  final bool active;
  const _RoundBtn(this.icon, this.tip, this.onTap, {this.size = 26, this.active = false});
  @override
  Widget build(BuildContext context) => Tooltip(
        message: tip,
        child: Pressable(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            width: size + 20,
            height: size + 20,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: active ? const Color(0xFFB04DFF).withAlpha(90) : Colors.white.withAlpha(onTap == null ? 8 : 20),
              border: Border.all(color: active ? const Color(0xFFD7B5FF) : Colors.white12),
            ),
            child: Icon(icon, size: size, color: onTap == null ? Colors.white24 : Colors.white),
          ),
        ),
      );
}

/// Transport bar: prev, -5s, play/pause, +5s, next, speed, loop, auto, mute.
class ClipControls extends StatelessWidget {
  final ClipEngine engine;
  final VoidCallback? onPrev, onNext;
  final bool autoNext;
  final ValueChanged<bool>? onAutoNext;
  final bool compact;
  const ClipControls({super.key, required this.engine, this.onPrev, this.onNext, this.autoNext = true, this.onAutoNext, this.compact = false});

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: engine,
        builder: (context, _) {
          final c = engine.ctrl;
          final main = Directionality(
            textDirection: TextDirection.ltr,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              if (onPrev != null || onNext != null) _RoundBtn(Icons.skip_previous_rounded, 'کلیپ قبلی (P)', onPrev),
              const SizedBox(width: 8),
              _RoundBtn(Icons.replay_5_rounded, '۵ ثانیه عقب (←)', c == null ? null : () => engine.seekBy(-5)),
              const SizedBox(width: 12),
              if (c == null)
                _bigPlay(false, null)
              else
                ValueListenableBuilder<VideoPlayerValue>(
                  valueListenable: c,
                  builder: (context, v, _) => _bigPlay(v.isPlaying, engine.toggle),
                ),
              const SizedBox(width: 12),
              _RoundBtn(Icons.forward_5_rounded, '۵ ثانیه جلو (→)', c == null ? null : () => engine.seekBy(5)),
              const SizedBox(width: 8),
              if (onPrev != null || onNext != null) _RoundBtn(Icons.skip_next_rounded, 'کلیپ بعدی (N)', onNext),
            ]),
          );
          final extras = Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 8, children: [
            Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(color: Colors.white.withAlpha(16), borderRadius: BorderRadius.circular(30)),
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  for (final s in const [0.5, 0.75, 1.0, 1.25])
                    Pressable(
                      onTap: () => engine.setSpeed(s),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                        decoration: BoxDecoration(
                          gradient: engine.speed == s ? const LinearGradient(colors: [Color(0xFF6C4DFF), Color(0xFFB04DFF)]) : null,
                          borderRadius: BorderRadius.circular(30),
                        ),
                        child: Text('${s == 1.0 ? '1' : s}×', style: TextStyle(color: engine.speed == s ? Colors.white : Colors.white60, fontWeight: FontWeight.w800, fontSize: 12.5)),
                      ),
                    ),
                ]),
              ),
            ),
            _RoundBtn(Icons.repeat_one_rounded, engine.loop ? 'تکرار کلیپ: روشن' : 'تکرار کلیپ: خاموش', () => engine.setLoop(!engine.loop), size: 20, active: engine.loop),
            if (onAutoNext != null) _RoundBtn(Icons.playlist_play_rounded, autoNext ? 'پخش خودکار بعدی: روشن' : 'پخش خودکار بعدی: خاموش', () => onAutoNext!(!autoNext), size: 20, active: autoNext),
            _RoundBtn(engine.muted ? Icons.volume_off_rounded : Icons.volume_up_rounded, engine.muted ? 'صدا: قطع' : 'صدا: وصل (M)', () => engine.setMuted(!engine.muted), size: 20, active: engine.muted),
          ]);
          return Column(mainAxisSize: MainAxisSize.min, children: [
            ClipProgress(engine: engine),
            const SizedBox(height: 4),
            main,
            if (!compact) ...[const SizedBox(height: 12), extras],
          ]);
        },
      );

  Widget _bigPlay(bool playing, VoidCallback? onTap) => Pressable(
        onTap: onTap,
        child: Container(
          width: 66,
          height: 66,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const LinearGradient(colors: [Color(0xFF6C4DFF), Color(0xFFB04DFF), Color(0xFFFF5FA2)], begin: Alignment.topLeft, end: Alignment.bottomRight),
            boxShadow: [BoxShadow(color: const Color(0xFFB04DFF).withAlpha(120), blurRadius: 22, offset: const Offset(0, 6))],
          ),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
            child: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded, key: ValueKey(playing), color: Colors.white, size: 38),
          ),
        ),
      );
}

// ------------------------------------------------------------------ player page

class ClipPlayerPage extends StatefulWidget with FullWidthPage {
  final List<ClipEntry> items;
  final int start;
  final String title;
  const ClipPlayerPage({super.key, required this.items, this.start = 0, this.title = 'لغات تصویری'});
  @override
  State<ClipPlayerPage> createState() => _ClipPlayerPageState();
}

class _ClipPlayerPageState extends State<ClipPlayerPage> {
  late final ClipEngine engine;
  final listCtrl = ScrollController();
  final watched = <int>{};
  bool autoNext = true;
  bool subs = true;
  bool showFa = true;
  bool cinema = false;
  int? countdown;
  Timer? _cd;
  static const double _itemH = 74;

  List<ClipEntry> get items => widget.items;
  int get i => max(0, engine.index);
  ClipEntry get cur => items[i];

  @override
  void initState() {
    super.initState();
    autoNext = Store.p.getBool('clip_auto') ?? true;
    subs = Store.p.getBool('clip_sub') ?? true;
    showFa = Store.p.getBool('clip_fa') ?? true;
    engine = ClipEngine([for (final e in items) e.clip.url]);
    engine.onEnded = _ended;
    engine.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      AutumnWind.calm.value++;
      _go(widget.start.clamp(0, items.length - 1));
    });
  }

  @override
  void dispose() {
    Future.microtask(() => AutumnWind.calm.value = max(0, AutumnWind.calm.value - 1));
    _cd?.cancel();
    engine.removeListener(_changed);
    engine.dispose();
    listCtrl.dispose();
    Store.refresh();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _go(int k) {
    if (k < 0 || k >= items.length) return;
    _cd?.cancel();
    countdown = null;
    engine.open(k);
    _scrollTo(k);
  }

  void _scrollTo(int k) {
    if (!listCtrl.hasClients) return;
    final pos = listCtrl.position;
    final target = (k * _itemH - pos.viewportDimension / 2 + _itemH / 2).clamp(0.0, pos.maxScrollExtent);
    listCtrl.animateTo(target, duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic);
  }

  void _ended() {
    if (watched.add(i)) {
      Store.bump('clips');
      Store.addXp(1, skill: 'listening');
    }
    if (autoNext && i < items.length - 1 && !engine.loop) {
      setState(() => countdown = 3);
      _cd?.cancel();
      _cd = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) {
          t.cancel();
          return;
        }
        if ((countdown ?? 0) <= 1) {
          t.cancel();
          _go(i + 1);
        } else {
          setState(() => countdown = countdown! - 1);
        }
      });
    }
  }

  void _cancelCountdown() {
    _cd?.cancel();
    setState(() => countdown = null);
  }

  Future<void> _say(String text, {double? rate}) async {
    await engine.pause();
    await Voice.say(text, rate: rate);
  }

  Future<void> _openMaskEditor() async {
    final c = engine.ctrl;
    if (c == null || !c.value.isInitialized) {
      toast(context, 'صبر کن کلیپ بارگذاری شود');
      return;
    }
    if (!await ensureTeacher(context)) return;
    await engine.pause();
    if (!mounted) return;
    await push(context, MaskEditorPage(controller: c, clip: cur.clip));
    if (mounted) setState(() {});
  }

  void _setAuto(bool v) {
    setState(() => autoNext = v);
    Store.p.setBool('clip_auto', v);
    if (!v) _cancelCountdown();
  }

  void _setSubs(bool v) {
    setState(() => subs = v);
    Store.p.setBool('clip_sub', v);
  }

  void _grade(int g) {
    final w = cur.word;
    Store.card(w.id).review(g);
    Store.saveSrs();
    Store.refresh();
    toast(context, g == 0 ? '«${w.en}» برای مرور زودتر برنامه‌ریزی شد' : '👏 «${w.en}» ثبت شد — ${strengthLabelFa(Store.strength(w.id))}');
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final shortcuts = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.space): engine.toggle,
      const SingleActivator(LogicalKeyboardKey.keyK): engine.toggle,
      const SingleActivator(LogicalKeyboardKey.arrowLeft): () => engine.seekBy(-5),
      const SingleActivator(LogicalKeyboardKey.arrowRight): () => engine.seekBy(5),
      const SingleActivator(LogicalKeyboardKey.keyN): () => _go(i + 1),
      const SingleActivator(LogicalKeyboardKey.keyP): () => _go(i - 1),
      const SingleActivator(LogicalKeyboardKey.keyR): engine.replay,
      const SingleActivator(LogicalKeyboardKey.keyM): () => engine.setMuted(!engine.muted),
      const SingleActivator(LogicalKeyboardKey.keyS): () => _setSubs(!subs),
      const SingleActivator(LogicalKeyboardKey.keyL): () => engine.setLoop(!engine.loop),
      const SingleActivator(LogicalKeyboardKey.keyF): () => setState(() => cinema = !cinema),
      const SingleActivator(LogicalKeyboardKey.escape): () {
        if (cinema) {
          setState(() => cinema = false);
        } else {
          Navigator.maybePop(context);
        }
      },
    };
    return CallbackShortcuts(
      bindings: shortcuts,
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: kScreenBg,
          appBar: cinema
              ? null
              : AppBar(
                  backgroundColor: Colors.transparent,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  title: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('🎬 ${widget.title}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 17)),
                    Text('کلیپ ${i + 1} از ${items.length} • ${Vocab.where(cur.word)}', style: const TextStyle(color: Colors.white60, fontSize: 11.5)),
                  ]),
                  actions: [
                    IconButton(tooltip: subs ? 'زیرنویس: روشن (S)' : 'زیرنویس: خاموش (S)', onPressed: () => _setSubs(!subs), icon: Icon(subs ? Icons.closed_caption_rounded : Icons.closed_caption_off_rounded)),
                    IconButton(tooltip: 'حالت سینما (F)', onPressed: () => setState(() => cinema = true), icon: const Icon(Icons.fit_screen_rounded)),
                    IconButton(
                      tooltip: 'پاک کردن متن روی ویدیو (ویژه استاد)',
                      onPressed: _openMaskEditor,
                      icon: const Icon(Icons.auto_fix_high_rounded),
                    ),
                  ],
                ),
          body: Container(
            decoration: const BoxDecoration(
              gradient: RadialGradient(center: Alignment(0, -1.1), radius: 1.4, colors: [Color(0xFF2A1F6B), kScreenBg]),
            ),
            child: SafeArea(child: cinema ? _cinema() : _layout()),
          ),
        ),
      ),
    );
  }

  Widget _stage({double radius = 22}) => ClipStage(
        engine: engine,
        clip: cur.clip,
        radius: radius,
        subtitle: subs ? SubtitleBox(child: CaptionText(cur.clip.title, cur.word.en, size: cinema ? 24 : 17)) : null,
        topLeft: Pill('🎬 ${i + 1}/${items.length}', color: Colors.black54),
        topRight: _wordChip(),
        endOverlay: _endCard(),
      );

  Widget _wordChip() => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFF6C4DFF), Color(0xFFFF5FA2)]), borderRadius: BorderRadius.circular(20)),
        child: En(cur.word.en, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13)),
      );

  Widget _endCard() => Container(
        color: Colors.black.withAlpha(150),
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (countdown != null) ...[
              Text('کلیپ بعدی در $countdown…', style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
              const SizedBox(height: 6),
              if (i + 1 < items.length) En(items[i + 1].word.en, style: const TextStyle(color: Color(0xFFFFD25A), fontSize: 22, fontWeight: FontWeight.w900)),
              const SizedBox(height: 10),
            ],
            Wrap(spacing: 10, runSpacing: 10, alignment: WrapAlignment.center, children: [
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: Colors.white24),
                onPressed: () {
                  _cancelCountdown();
                  engine.replay();
                },
                icon: const Icon(Icons.replay_rounded),
                label: const Text('دوباره'),
              ),
              if (countdown != null) OutlinedButton(style: OutlinedButton.styleFrom(foregroundColor: Colors.white), onPressed: _cancelCountdown, child: const Text('بمان')),
              if (i + 1 < items.length) FilledButton.icon(onPressed: () => _go(i + 1), icon: const Icon(Icons.skip_next_rounded), label: const Text('بعدی')),
            ]),
          ]),
        ),
      );

  Widget _controls({bool compact = false}) => ClipControls(
        engine: engine,
        onPrev: i > 0 ? () => _go(i - 1) : null,
        onNext: i < items.length - 1 ? () => _go(i + 1) : null,
        autoNext: autoNext,
        onAutoNext: items.length > 1 ? _setAuto : null,
        compact: compact,
      );

  Widget _cinema() => Stack(children: [
        Column(children: [
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: LayoutBuilder(builder: (context, c) {
                  final w = min(c.maxWidth, c.maxHeight * 16 / 9);
                  return SizedBox(width: w, child: _stage(radius: 14));
                }),
              ),
            ),
          ),
          Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 12), child: MaxWidth(900, child: _controls(compact: true))),
        ]),
        Positioned(
          top: 8,
          right: 8,
          child: IconButton(
            tooltip: 'خروج از حالت سینما (Esc)',
            onPressed: () => setState(() => cinema = false),
            icon: const Icon(Icons.close_fullscreen_rounded, color: Colors.white70),
          ),
        ),
      ]);

  Widget _layout() => LayoutBuilder(builder: (context, cons) {
        final wide = cons.maxWidth >= 1000;
        if (wide) {
          return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: ListView(padding: const EdgeInsets.fromLTRB(20, 6, 20, 30), children: [
                MaxWidth(980, child: _stage()),
                const SizedBox(height: 14),
                MaxWidth(980, child: _controls()),
                const SizedBox(height: 16),
                MaxWidth(980, child: _wordPanel()),
              ]),
            ),
            Container(
              width: 360,
              margin: const EdgeInsets.fromLTRB(0, 6, 16, 16),
              decoration: BoxDecoration(color: Colors.white.withAlpha(10), borderRadius: BorderRadius.circular(22), border: Border.all(color: Colors.white10)),
              child: Column(children: [
                _playlistHeader(),
                Expanded(child: _playlist()),
              ]),
            ),
          ]);
        }
        return CustomScrollView(controller: null, slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                _stage(radius: 18),
                const SizedBox(height: 12),
                _controls(),
                const SizedBox(height: 14),
                _wordPanel(),
                const SizedBox(height: 8),
                if (items.length > 1) _playlistHeader(),
              ]),
            ),
          ),
          if (items.length > 1)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 30),
              sliver: SliverFixedExtentList(
                itemExtent: _itemH,
                delegate: SliverChildBuilderDelegate((c, k) => _plItem(k), childCount: items.length),
              ),
            ),
        ]);
      });

  Widget _playlistHeader() => Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
        child: Row(children: [
          const Icon(Icons.video_library_rounded, color: Color(0xFFD7B5FF)),
          const SizedBox(width: 8),
          const Expanded(child: Text('فهرست پخش', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16))),
          Pill('${watched.length}/${items.length} دیده‌شده', color: Colors.white12),
        ]),
      );

  Widget _playlist() => ListView.builder(
        controller: listCtrl,
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
        itemExtent: _itemH,
        itemCount: items.length,
        itemBuilder: (c, k) => _plItem(k),
      );

  Widget _plItem(int k) {
    final e = items[k];
    final now = k == i;
    final seen = watched.contains(k);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Pressable(
        onTap: () => _go(k),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            gradient: now ? const LinearGradient(colors: [Color(0xFF3B2A8C), Color(0xFF6C2BD9)]) : null,
            color: now ? null : Colors.white.withAlpha(8),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: now ? const Color(0xFFB98CFF) : Colors.transparent),
          ),
          child: Row(children: [
            Container(
              width: 52,
              height: 40,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                gradient: LinearGradient(colors: [Color.lerp(const Color(0xFF2A1F6B), const Color(0xFFFF5FA2), (k % 7) / 7)!, const Color(0xFF14102E)]),
              ),
              child: Icon(now ? Icons.graphic_eq_rounded : (seen ? Icons.check_rounded : Icons.play_arrow_rounded), color: now ? const Color(0xFFFFD25A) : Colors.white70),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Flexible(child: En(e.word.en, maxLines: 1, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 14.5))),
                  if (e.ofN > 1) Text('  ${e.nth}/${e.ofN}', style: const TextStyle(color: Colors.white38, fontSize: 11)),
                ]),
                const SizedBox(height: 2),
                En(e.clip.title, maxLines: 1, style: const TextStyle(color: Colors.white60, fontSize: 12)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _wordPanel() {
    final w = cur.word;
    final st = Store.strength(w.id);
    final siblings = [for (var k = 0; k < items.length; k++) if (items[k].word.id == w.id) k];
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [Colors.white.withAlpha(20), Colors.white.withAlpha(8)], begin: Alignment.topRight, end: Alignment.bottomLeft),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              En(w.en, style: const TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.w900)),
              const SizedBox(height: 2),
              AnimatedCrossFade(
                duration: const Duration(milliseconds: 250),
                crossFadeState: showFa ? CrossFadeState.showFirst : CrossFadeState.showSecond,
                firstChild: Text(w.fa, style: const TextStyle(color: Color(0xFFFFD25A), fontSize: 18, fontWeight: FontWeight.w800, height: 1.6)),
                secondChild: Pressable(
                  onTap: () => setState(() => showFa = true),
                  child: const Text('••••••  (لمس کن تا معنی را ببینی)', style: TextStyle(color: Colors.white38, fontSize: 14)),
                ),
              ),
            ]),
          ),
          Column(children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(tooltip: 'تلفظ', onPressed: () => _say(w.en), icon: const Icon(Icons.volume_up_rounded, color: Colors.white, size: 30)),
              IconButton(tooltip: 'تلفظ آهسته', onPressed: () => _say(w.en, rate: 0.22), icon: const Icon(Icons.slow_motion_video_rounded, color: Colors.white, size: 30)),
            ]),
            Row(mainAxisSize: MainAxisSize.min, children: [
              _dots(st),
              const SizedBox(width: 6),
              Text(strengthLabelFa(st), style: const TextStyle(color: Colors.white54, fontSize: 11)),
            ]),
          ]),
        ]),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: Colors.black.withAlpha(60), borderRadius: BorderRadius.circular(16)),
          child: Row(children: [
            const Icon(Icons.format_quote_rounded, color: Colors.white38),
            const SizedBox(width: 8),
            Expanded(child: CaptionText(cur.clip.title, w.en, size: 16, align: TextAlign.left)),
            IconButton(tooltip: 'خواندن جمله', onPressed: () => _say(cur.clip.title), icon: const Icon(Icons.record_voice_over_rounded, color: Colors.white70)),
          ]),
        ),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          _chip(Icons.mic_rounded, 'تکرار جمله با صدای خودت', () async {
            await engine.pause();
            if (!mounted) return;
            push(context, SpeakDrill(title: 'تکرار جمله فیلم', items: [SpeakItem(cur.clip.title, w.fa), SpeakItem(w.en, w.fa)]));
          }),
          _chip(showFa ? Icons.visibility_off_rounded : Icons.visibility_rounded, showFa ? 'پنهان کردن معنی' : 'نمایش معنی', () {
            setState(() => showFa = !showFa);
            Store.p.setBool('clip_fa', showFa);
          }),
          _chip(Icons.add_task_rounded, 'افزودن به مرور', () {
            Store.card(w.id);
            Store.saveSrs();
            Store.refresh();
            toast(context, '«${w.en}» به جعبه مرور اضافه شد');
          }),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          const Text('خودسنجی:', style: TextStyle(color: Colors.white60, fontSize: 12.5)),
          const SizedBox(width: 8),
          Expanded(child: _gradeBtn('یادم نبود', kBad, 0)),
          const SizedBox(width: 6),
          Expanded(child: _gradeBtn('بلد بودم', kGood, 2)),
          const SizedBox(width: 6),
          Expanded(child: _gradeBtn('خیلی آسان', kSky, 3)),
        ]),
        if (siblings.length > 1) ...[
          const SizedBox(height: 14),
          Text('کلیپ‌های دیگر «${w.en}»', style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final k in siblings)
              ChoiceChip(
                selected: k == i,
                onSelected: (_) => _go(k),
                label: Text('کلیپ ${items[k].nth}'),
                avatar: Icon(Icons.play_circle_rounded, size: 18, color: k == i ? Colors.white : const Color(0xFFD7B5FF)),
                labelStyle: TextStyle(color: k == i ? Colors.white : Colors.white70, fontWeight: FontWeight.w700),
                selectedColor: const Color(0xFF6C4DFF),
                backgroundColor: Colors.white.withAlpha(16),
                side: BorderSide.none,
                showCheckmark: false,
              ),
          ]),
        ],
        if (isWide(context)) ...[
          const SizedBox(height: 14),
          const Text('میان‌برها: Space پخش/توقف • ← → پنج ثانیه • N/P بعدی/قبلی • R تکرار • L حلقه • S زیرنویس • M صدا • F سینما',
              style: TextStyle(color: Colors.white38, fontSize: 11.5)),
        ],
      ]),
    );
  }

  Widget _dots(int s) => Row(mainAxisSize: MainAxisSize.min, children: [
        for (var k = 1; k <= 5; k++)
          Container(
            width: 7,
            height: 7,
            margin: const EdgeInsets.symmetric(horizontal: 1.5),
            decoration: BoxDecoration(shape: BoxShape.circle, color: k <= s ? const Color(0xFF19C39C) : Colors.white24),
          ),
      ]);

  Widget _chip(IconData ic, String t, VoidCallback f) => Pressable(
        onTap: f,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(color: Colors.white.withAlpha(18), borderRadius: BorderRadius.circular(30), border: Border.all(color: Colors.white12)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(ic, size: 18, color: const Color(0xFFD7B5FF)),
            const SizedBox(width: 6),
            Text(t, style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700)),
          ]),
        ),
      );

  Widget _gradeBtn(String t, Color c, int g) => FilledButton(
        style: FilledButton.styleFrom(backgroundColor: c.withAlpha(200), padding: const EdgeInsets.symmetric(vertical: 10), minimumSize: const Size(0, 40)),
        onPressed: () => _grade(g),
        child: Text(t, maxLines: 1, style: const TextStyle(fontSize: 12.5)),
      );
}

String strengthLabelFa(int s) => const ['جدید', 'تازه دیده', 'در حال یادگیری', 'آشنا', 'قوی', 'تسلط کامل'][s.clamp(0, 5)];

// ------------------------------------------------------------------ small reusable pieces

/// Poster-like tile used in word sheets and lists.
class ClipTile extends StatelessWidget {
  final Word word;
  final Clip clip;
  final int n;
  final VoidCallback onTap;
  final double width;
  const ClipTile({super.key, required this.word, required this.clip, required this.n, required this.onTap, this.width = 220});
  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: Container(
          width: width,
          margin: const EdgeInsets.only(left: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: LinearGradient(
              colors: [Color.lerp(const Color(0xFF2A1F6B), const Color(0xFF6C2BD9), (n % 3) / 3)!, const Color(0xFF0E0A26)],
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
            ),
            boxShadow: [BoxShadow(color: const Color(0xFF6C2BD9).withAlpha(70), blurRadius: 14, offset: const Offset(0, 6))],
          ),
          child: Stack(children: [
            // film perforations
            Positioned(
              top: 6,
              left: 10,
              right: 10,
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                for (var k = 0; k < 9; k++) Container(width: 9, height: 5, decoration: BoxDecoration(color: Colors.white12, borderRadius: BorderRadius.circular(2))),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 18, 12, 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Container(
                    padding: const EdgeInsets.all(5),
                    decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: [Color(0xFF6C4DFF), Color(0xFFFF5FA2)])),
                    child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 20),
                  ),
                  const SizedBox(width: 8),
                  Text('کلیپ $n', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
                ]),
                const Spacer(),
                CaptionText(clip.title, word.en, size: 13, align: TextAlign.left, maxLines: 3),
              ]),
            ),
          ]),
        ),
      );
}

/// Horizontal strip of all clips of a word.
class WordClipStrip extends StatelessWidget {
  final Word word;
  final double height;
  const WordClipStrip({super.key, required this.word, this.height = 118});
  @override
  Widget build(BuildContext context) {
    final cl = word.clips;
    if (cl.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        const Icon(Icons.movie_filter_rounded, color: Color(0xFF8E5CFF)),
        const SizedBox(width: 6),
        Expanded(child: Text('کلیپ‌های فیلم و سریال (${cl.length})', style: const TextStyle(fontWeight: FontWeight.w900))),
        TextButton.icon(onPressed: () => openWordClips(context, word), icon: const Icon(Icons.play_circle_fill_rounded), label: const Text('پخش همه')),
      ]),
      const SizedBox(height: 6),
      SizedBox(
        height: height,
        child: ListView.builder(
          scrollDirection: Axis.horizontal,
          itemCount: cl.length,
          itemBuilder: (c, k) => ClipTile(word: word, clip: cl[k], n: k + 1, onTap: () => openWordClips(context, word, clip: k)),
        ),
      ),
    ]);
  }
}

/// Small "🎬 n" badge for word cards.
class ClipBadge extends StatelessWidget {
  final int n;
  final bool light;
  const ClipBadge(this.n, {super.key, this.light = false});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: light ? Colors.white24 : null,
          gradient: light ? null : const LinearGradient(colors: [Color(0xFF6C4DFF), Color(0xFFFF5FA2)]),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.movie_rounded, size: 13, color: Colors.white),
          const SizedBox(width: 4),
          Text('$n', style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800)),
        ]),
      );
}

// ------------------------------------------------------------------ quiz

class _ClipQ {
  final Word word;
  final Clip clip;
  final List<String> options;
  final int answer;
  _ClipQ(this.word, this.clip, this.options, this.answer);
}

/// Watch the clip (subtitle has a gap) and pick the missing word.
class ClipQuizPage extends StatefulWidget with FullWidthPage {
  final List<Word> words;
  final String title;
  final int count;
  const ClipQuizPage({super.key, required this.words, this.title = 'آزمون تصویری', this.count = 10});
  @override
  State<ClipQuizPage> createState() => _ClipQuizPageState();
}

class _ClipQuizPageState extends State<ClipQuizPage> {
  final r = Random();
  late final List<_ClipQ> qs;
  late final ClipEngine engine;
  int i = 0;
  int? sel;
  int good = 0;

  @override
  void initState() {
    super.initState();
    final pool = widget.words.where((w) => w.hasClips).toList()..shuffle(r);
    qs = [];
    for (final w in pool) {
      if (qs.length >= widget.count) break;
      final usable = w.clips.where((c) => wordPattern(w.en).hasMatch(c.title)).toList();
      if (usable.isEmpty) continue;
      final clip = usable[r.nextInt(usable.length)];
      final others = <String>{};
      final cand = List<Word>.from(widget.words)..shuffle(r);
      for (final x in cand) {
        if (others.length >= 3) break;
        if (x.id != w.id) others.add(x.en);
      }
      if (others.length < 3) others.addAll(Vocab.distractorsEn(w, 3 - others.length, r));
      final opts = [w.en, ...others.take(3)]..shuffle(r);
      qs.add(_ClipQ(w, clip, opts, opts.indexOf(w.en)));
    }
    engine = ClipEngine([for (final q in qs) q.clip.url]);
    engine.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      AutumnWind.calm.value++;
      if (qs.isNotEmpty) engine.open(0);
    });
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    Future.microtask(() => AutumnWind.calm.value = max(0, AutumnWind.calm.value - 1));
    engine.removeListener(_changed);
    engine.dispose();
    super.dispose();
  }

  void _pick(int k) {
    if (sel != null) return;
    final q = qs[i];
    final ok = k == q.answer;
    setState(() => sel = k);
    if (ok) good++;
    Store.card(q.word.id).review(ok ? 2 : 0);
    Store.saveSrs();
    engine.replay();
  }

  Future<void> _next() async {
    if (i + 1 >= qs.length) {
      await engine.pause();
      if (!mounted) return;
      Store.refresh();
      await showResult(context, correct: good, total: qs.length, skill: 'listening', note: 'آزمون تصویری: کلمه گم‌شده را از دل فیلم شنیدی و پیدا کردی 🎬');
      if (mounted) Navigator.pop(context);
      return;
    }
    setState(() {
      i++;
      sel = null;
    });
    engine.open(i);
  }

  @override
  Widget build(BuildContext context) {
    if (qs.isEmpty) {
      return Scaffold(appBar: AppBar(title: Text(widget.title)), body: const EmptyState(Icons.movie_filter_rounded, 'برای این درس کلیپ مناسب آزمون پیدا نشد'));
    }
    final q = qs[i];
    final answered = sel != null;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.space): engine.toggle,
        const SingleActivator(LogicalKeyboardKey.keyR): engine.replay,
        const SingleActivator(LogicalKeyboardKey.digit1): () => _pick(0),
        const SingleActivator(LogicalKeyboardKey.digit2): () => _pick(1),
        const SingleActivator(LogicalKeyboardKey.digit3): () => _pick(2),
        const SingleActivator(LogicalKeyboardKey.digit4): () => _pick(3),
        const SingleActivator(LogicalKeyboardKey.enter): () {
          if (answered) _next();
        },
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: kScreenBg,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            foregroundColor: Colors.white,
            title: Text('🎬 ${widget.title} • ${i + 1} از ${qs.length}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
          ),
          body: Container(
            decoration: const BoxDecoration(gradient: RadialGradient(center: Alignment(0, -1.1), radius: 1.4, colors: [Color(0xFF2A1F6B), kScreenBg])),
            child: SafeArea(
              child: ListView(padding: const EdgeInsets.fromLTRB(14, 4, 14, 30), children: [
                MaxWidth(
                  900,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(value: (i + (answered ? 1 : 0)) / qs.length, minHeight: 6, backgroundColor: Colors.white12, valueColor: const AlwaysStoppedAnimation(Color(0xFFB04DFF))),
                    ),
                    const SizedBox(height: 12),
                    ClipStage(
                      engine: engine,
                      clip: q.clip,
                      subtitle: SubtitleBox(child: CaptionText(q.clip.title, q.word.en, size: 17, blank: !answered)),
                      topLeft: Pill('✔ $good', color: Colors.black54),
                    ),
                    const SizedBox(height: 10),
                    ClipControls(engine: engine, compact: true),
                    const SizedBox(height: 10),
                    const Text('کلیپ را ببین و بشنو؛ کدام کلمه جای خالی زیرنویس است؟', textAlign: TextAlign.center, style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 12),
                    LayoutBuilder(builder: (context, c) {
                      final cols = c.maxWidth >= 560 ? 2 : 1;
                      final w = (c.maxWidth - 10 * (cols - 1)) / cols;
                      return Wrap(spacing: 10, runSpacing: 10, children: [
                        for (var k = 0; k < q.options.length; k++) SizedBox(width: w, child: _opt(q, k)),
                      ]);
                    }),
                    if (answered) ...[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: (sel == q.answer ? kGood : kBad).withAlpha(40),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: (sel == q.answer ? kGood : kBad).withAlpha(140)),
                        ),
                        child: Row(children: [
                          Text(sel == q.answer ? '🎉' : '💡', style: const TextStyle(fontSize: 28)),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              En(q.word.en, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900)),
                              Text(q.word.fa, style: const TextStyle(color: Color(0xFFFFD25A), fontWeight: FontWeight.w700)),
                            ]),
                          ),
                          IconButton(onPressed: () => Voice.say(q.word.en), icon: const Icon(Icons.volume_up_rounded, color: Colors.white)),
                        ]),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 52,
                        child: FilledButton.icon(
                          onPressed: _next,
                          icon: const Icon(Icons.arrow_back_rounded),
                          label: Text(i + 1 >= qs.length ? 'دیدن نتیجه' : 'سؤال بعدی'),
                        ),
                      ),
                    ],
                  ]),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _opt(_ClipQ q, int k) {
    final answered = sel != null;
    final right = k == q.answer;
    final picked = k == sel;
    final Color border = !answered ? Colors.white24 : (right ? kGood : (picked ? kBad : Colors.white12));
    final Color fill = !answered ? Colors.white.withAlpha(14) : (right ? kGood.withAlpha(60) : (picked ? kBad.withAlpha(60) : Colors.white.withAlpha(8)));
    return Pressable(
      onTap: answered ? null : () => _pick(k),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        height: 56,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(16), border: Border.all(color: border, width: 1.6)),
        child: Row(children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withAlpha(20)),
            child: Text('${k + 1}', style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w800, fontSize: 12)),
          ),
          const SizedBox(width: 10),
          Expanded(child: En(q.options[k], maxLines: 1, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800))),
          if (answered && right) const Icon(Icons.check_circle_rounded, color: kGood),
          if (answered && picked && !right) const Icon(Icons.cancel_rounded, color: kBad),
        ]),
      ),
    );
  }
}
