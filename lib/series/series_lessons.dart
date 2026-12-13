import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import '../core/match.dart';
import '../core/store.dart';
import '../core/voice.dart';
import '../ui/common.dart';
import 'series_data.dart';
import 'series_player.dart';

// =====================================================================
//  The learning tabs of one clip:
//   TvTranscript – interactive bilingual script (tap a word / a line)
//   TvAbout      – scene, summary, characters, culture
//   TvVocabTab   – key words + flashcards, match game, listen & spell
//   TvGrammarTab – expressions, grammar points, culture notes
//   TvSpeakTab   – shadowing, «دوبله» dubbing mode, free talk
//   TvWriteTab   – guided writing + «ترجمه معکوس» back-translation
// =====================================================================

/// Bottom sheet for a word tapped in the subtitles / script.
Future<void> showTvWordSheet(BuildContext context, TvPlayer player, String token, TvLine line) async {
  final clean = token.replaceAll(RegExp(r"^[^A-Za-z']+|[^A-Za-z']+$"), '');
  if (clean.isEmpty) return;
  final w = player.clip.wordFor(clean);
  final others = player.clip.lines.where((l) => l.speech && l.id != line.id && l.en.toLowerCase().contains(clean.toLowerCase())).take(3).toList();
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        child: StatefulBuilder(
          builder: (c, setSt) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: En(w?.head ?? clean, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900))),
              SpeakButton(w?.head ?? clean),
              SpeakButton(w?.head ?? clean, rate: 0.25),
            ]),
            if (w != null) ...[
              En('${w.pos}   ${w.ipa}', style: TextStyle(color: softText(c))),
              const SizedBox(height: 6),
              Text(w.fa, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              if (w.def.isNotEmpty) En(w.def, style: TextStyle(color: softText(c), fontStyle: FontStyle.italic)),
            ] else
              Text('این واژه جزو واژه‌های کلیدی این کلیپ نیست؛ می‌توانی آن را با جمله‌اش به صندوقچه‌ات اضافه کنی.', style: TextStyle(color: softText(c), height: 1.6)),
            const SizedBox(height: 10),
            SoftCard(
              margin: EdgeInsets.zero,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                En(line.en, style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(line.fa, style: TextStyle(color: softText(c))),
              ]),
            ),
            if (others.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('در جمله‌های دیگر این کلیپ:', style: TextStyle(color: softText(c), fontSize: 12.5)),
              for (final o in others)
                InkWell(
                  onTap: () {
                    Navigator.pop(c);
                    player.playSegment(o.start, o.end, lineIndex: player.clip.lines.indexOf(o));
                  },
                  child: Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: En('▶ ${o.en}', style: const TextStyle(fontSize: 13))),
                ),
            ],
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(c);
                    player.playSegment(line.start, line.end, lineIndex: player.clip.lines.indexOf(line));
                  },
                  icon: const Icon(Icons.movie_rounded),
                  label: const Text('دیدن در صحنه'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Builder(builder: (_) {
                  final key = w?.key ?? 'tv:${clean.toLowerCase()}';
                  final inDeck = TvProgress.words().containsKey(key);
                  return FilledButton.icon(
                    onPressed: inDeck
                        ? null
                        : () {
                            if (w != null) {
                              TvProgress.addWord(w, player.clip);
                            } else {
                              TvProgress.addRaw(clean, '', line.en, player.clip, line.start, line.end);
                            }
                            setSt(() {});
                            toast(context, 'به صندوقچه واژه‌های سریال اضافه شد 🎁');
                          },
                    icon: Icon(inDeck ? Icons.check_rounded : Icons.add_rounded),
                    label: Text(inDeck ? 'در صندوقچه است' : 'به صندوقچه'),
                  );
                }),
              ),
            ]),
          ]),
        ),
      ),
    ),
  );
}

/// An English line whose words can be tapped; key words are highlighted.
class TappableLine extends StatelessWidget {
  final TvPlayer player;
  final TvLine line;
  final double size;
  final bool active;
  const TappableLine({super.key, required this.player, required this.line, this.size = 16, this.active = false});

  @override
  Widget build(BuildContext context) {
    final tokens = line.en.split(' ');
    final hi = themedColor(context, kPink);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Wrap(children: [
        for (final t in tokens)
          Builder(builder: (context) {
            final key = player.clip.wordFor(t) != null;
            return InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: line.speech ? () => showTvWordSheet(context, player, t, line) : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
                child: Text('$t ',
                    style: TextStyle(
                      fontSize: size,
                      height: 1.5,
                      fontWeight: active || key ? FontWeight.w800 : FontWeight.w600,
                      fontStyle: line.sound ? FontStyle.italic : FontStyle.normal,
                      color: key ? hi : (line.sound ? softText(context) : null),
                      decoration: key ? TextDecoration.underline : null,
                      decorationColor: hi.withAlpha(120),
                    )),
              ),
            );
          }),
      ]),
    );
  }
}

// ------------------------------------------------------------------ transcript

class TvTranscript extends StatefulWidget {
  final TvPlayer player;
  final bool showAbout;
  const TvTranscript({super.key, required this.player, this.showAbout = true});
  @override
  State<TvTranscript> createState() => _TvTranscriptState();
}

class _TvTranscriptState extends State<TvTranscript> with AutomaticKeepAliveClientMixin {
  final _keys = <int, GlobalKey>{};
  int _shown = -2;
  bool follow = true;
  bool showFa = true;
  bool hideEn = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    widget.player.addListener(_onTick);
  }

  @override
  void dispose() {
    widget.player.removeListener(_onTick);
    super.dispose();
  }

  void _onTick() {
    final k = widget.player.line;
    if (k == _shown || !mounted) return;
    _shown = k;
    setState(() {});
    if (!follow || k < 0) return;
    final ctx = _keys[k]?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 350), alignment: 0.3, curve: Curves.easeOutCubic);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final p = widget.player;
    final lines = p.clip.lines;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 90),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (widget.showAbout) TvAbout(clip: p.clip, compact: true),
        Wrap(spacing: 6, runSpacing: 6, children: [
          FilterChip(label: const Text('دنبال کردن خودکار'), selected: follow, onSelected: (v) => setState(() => follow = v)),
          FilterChip(label: const Text('ترجمه فارسی'), selected: showFa, onSelected: (v) => setState(() => showFa = v)),
          FilterChip(label: const Text('پنهان کردن انگلیسی'), selected: hideEn, onSelected: (v) => setState(() => hideEn = v)),
        ]),
        const SizedBox(height: 8),
        InfoBox('روی هر کلمه بزن تا معنی، تلفظ و جمله‌های دیگرش را ببینی. واژه‌های کلیدی رنگی‌اند. ▶ هر جمله را جداگانه پخش می‌کند و 🔁 آن را پشت سر هم تکرار می‌کند.',
            icon: Icons.touch_app_rounded, color: kSky),
        for (var k = 0; k < lines.length; k++)
          Container(
            key: _keys.putIfAbsent(k, () => GlobalKey()),
            margin: const EdgeInsets.symmetric(vertical: 3),
            padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
            decoration: BoxDecoration(
              color: k == p.line ? themedColor(context, kBrand).withAlpha(isDark(context) ? 60 : 26) : cardColor(context),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: k == p.line ? themedColor(context, kBrand).withAlpha(140) : softText(context).withAlpha(30), width: k == p.line ? 1.6 : 1),
            ),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Text(fmtSec(lines[k].start), textDirection: TextDirection.ltr, style: TextStyle(fontSize: 11, color: softText(context), fontWeight: FontWeight.w700)),
                    if (lines[k].type == 'song') const Padding(padding: EdgeInsets.only(right: 6), child: Text('🎵', style: TextStyle(fontSize: 11))),
                  ]),
                  if (!hideEn || k == p.line)
                    TappableLine(player: p, line: lines[k], active: k == p.line)
                  else
                    Text('••• ${lines[k].wordCount} کلمه •••', textDirection: TextDirection.rtl, style: TextStyle(color: softText(context))),
                  if (showFa && lines[k].fa.isNotEmpty) Text(lines[k].fa, style: TextStyle(color: softText(context), fontSize: 13.5, height: 1.6)),
                ]),
              ),
              Column(children: [
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'پخش همین جمله',
                  onPressed: () => p.playLine(k),
                  icon: Icon(Icons.play_circle_rounded, color: themedColor(context, kBrand)),
                ),
                if (lines[k].speech)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'تکرار پشت سر هم',
                    onPressed: () => p.toggleLoop(k),
                    icon: Icon(Icons.repeat_one_rounded, color: p.loopLine == k ? themedColor(context, kPink) : softText(context)),
                  ),
              ]),
            ]),
          ),
      ]),
    );
  }
}

class TvAbout extends StatelessWidget {
  final TvClip clip;
  final bool compact;
  const TvAbout({super.key, required this.clip, this.compact = false});
  @override
  Widget build(BuildContext context) {
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: EdgeInsets.zero,
          initiallyExpanded: !compact,
          title: Text(clip.titleFa, style: const TextStyle(fontWeight: FontWeight.w900)),
          subtitle: En(clip.titleEn, style: TextStyle(color: softText(context), fontSize: 12.5)),
          childrenPadding: const EdgeInsets.only(bottom: 10),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(spacing: 6, runSpacing: 6, children: [
              Pill('سطح ${clip.level}', color: kBrand),
              Pill('${clip.duration.round()} ثانیه', color: kSky, solid: false),
              Pill('${clip.wpm} کلمه در دقیقه', color: kTeal, solid: false),
              for (final t in clip.topics) Pill(t, color: kOrange, solid: false),
            ]),
            const SizedBox(height: 10),
            _h(context, '🎬 صحنه'),
            Text(clip.sceneFa, style: const TextStyle(height: 1.8)),
            const SizedBox(height: 8),
            _h(context, '📖 خلاصه'),
            Text(clip.summaryFa, style: const TextStyle(height: 1.8)),
            if (clip.characters.isNotEmpty) ...[
              const SizedBox(height: 8),
              _h(context, '👥 شخصیت‌ها'),
              Directionality(textDirection: TextDirection.ltr, child: Wrap(spacing: 6, runSpacing: 6, children: [for (final c in clip.characters) Pill(c, color: kBrand2, solid: false)])),
            ],
            if (clip.warning.isNotEmpty) InfoBox('هشدار محتوا: ${clip.warning}', icon: Icons.shield_moon_rounded, color: clip.sensitivity >= 2 ? kBad : kAccent),
          ],
        ),
      ),
    );
  }

  static Widget _h(BuildContext c, String t) => Padding(padding: const EdgeInsets.only(bottom: 3), child: Text(t, style: const TextStyle(fontWeight: FontWeight.w900)));
}

// ------------------------------------------------------------------ vocabulary

class TvVocabTab extends StatefulWidget {
  final TvPlayer player;
  const TvVocabTab({super.key, required this.player});
  @override
  State<TvVocabTab> createState() => _TvVocabTabState();
}

class _TvVocabTabState extends State<TvVocabTab> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  TvClip get clip => widget.player.clip;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final words = clip.words;
    final inDeck = words.where(TvProgress.inDeck).length;
    return ListView(padding: const EdgeInsets.fromLTRB(14, 10, 14, 90), children: [
      GradientBox(
        colors: kAurora,
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Text('🎁', style: TextStyle(fontSize: 30)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${words.length} واژه کلیدی این صحنه', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 17)),
                Text('$inDeck واژه در صندوقچه تو', style: const TextStyle(color: Colors.white70)),
              ]),
            ),
            if (inDeck < words.length)
              FilledButton.tonal(
                onPressed: () {
                  for (final w in words) {
                    if (!TvProgress.inDeck(w)) TvProgress.addWord(w, clip);
                  }
                  setState(() {});
                  toast(context, 'همه واژه‌ها به صندوقچه رفتند؛ مرورشان در صفحه سریال است');
                },
                child: const Text('همه به صندوقچه'),
              ),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: _game(context, '🃏', 'کارت‌ها', () => push(context, TvFlashcards(clip: clip, words: words)))),
            const SizedBox(width: 8),
            Expanded(child: _game(context, '🧩', 'جورچین', () => push(context, TvMatchGame(clip: clip, words: words)))),
            const SizedBox(width: 8),
            Expanded(child: _game(context, '🎧', 'بشنو، بنویس', () => push(context, TvSpellGame(clip: clip, words: words)))),
          ]),
        ]),
      ),
      for (var k = 0; k < words.length; k++) FadeIn(index: k, child: _card(context, words[k])),
    ]);
  }

  Widget _game(BuildContext c, String e, String t, VoidCallback f) => Pressable(
        onTap: f,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(color: Colors.white.withAlpha(40), borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.white38)),
          child: Column(children: [
            Text(e, style: const TextStyle(fontSize: 22)),
            Text(t, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12.5)),
          ]),
        ),
      );

  Widget _card(BuildContext context, TvWord w) {
    final deck = TvProgress.inDeck(w);
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              En(w.w, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
              En('${w.pos}   ${w.ipa}', style: TextStyle(color: softText(context), fontSize: 12.5)),
            ]),
          ),
          SpeakButton(w.head),
          IconButton(
            tooltip: deck ? 'در صندوقچه است' : 'افزودن به صندوقچه',
            onPressed: () {
              if (deck) {
                TvProgress.removeWord(w.key);
              } else {
                TvProgress.addWord(w, clip);
              }
              setState(() {});
            },
            icon: Icon(deck ? Icons.bookmark_rounded : Icons.bookmark_add_outlined, color: themedColor(context, kPink)),
          ),
        ]),
        Text(w.fa, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        if (w.def.isNotEmpty) En(w.def, style: TextStyle(color: softText(context), fontStyle: FontStyle.italic, fontSize: 13)),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: themedColor(context, kSky).withAlpha(22), borderRadius: BorderRadius.circular(12)),
          child: Row(children: [
            Expanded(child: HighlightEn(w.ex, w.head)),
            if (w.start != null)
              TextButton.icon(
                onPressed: () => widget.player.playSegment(w.start!, w.end ?? w.start! + 3),
                icon: const Icon(Icons.movie_rounded, size: 18),
                label: const Text('در صحنه'),
              ),
          ]),
        ),
      ]),
    );
  }
}

/// English sentence with [word] (and simple inflections) highlighted.
class HighlightEn extends StatelessWidget {
  final String text, word;
  final double size;
  const HighlightEn(this.text, this.word, {super.key, this.size = 14});
  @override
  Widget build(BuildContext context) {
    final hi = themedColor(context, kPink);
    final first = word.toLowerCase().split(' ').first;
    final stem = first.length > 4 ? first.substring(0, first.length - 1) : first;
    final spans = <InlineSpan>[];
    for (final t in text.split(' ')) {
      final on = stem.length >= 2 && t.toLowerCase().replaceAll(RegExp(r"[^a-z']"), '').startsWith(stem);
      spans.add(TextSpan(text: '$t ', style: on ? TextStyle(color: hi, fontWeight: FontWeight.w900) : null));
    }
    return Text.rich(TextSpan(style: TextStyle(fontSize: size, height: 1.5, fontWeight: FontWeight.w600, color: Theme.of(context).textTheme.bodyMedium?.color), children: spans),
        textDirection: TextDirection.ltr);
  }
}

// ---- vocabulary games (also used by the series word deck) ----

class TvFlashcards extends StatefulWidget {
  final TvClip? clip;
  final List<TvWord> words;
  final String title;
  const TvFlashcards({super.key, this.clip, required this.words, this.title = 'کارت‌های واژه'});
  @override
  State<TvFlashcards> createState() => _TvFlashcardsState();
}

class _TvFlashcardsState extends State<TvFlashcards> {
  int i = 0;
  bool back = false;
  int good = 0;
  late final List<TvWord> list = List<TvWord>.from(widget.words)..shuffle();

  void _grade(int g) {
    final w = list[i];
    final key = w.key;
    if (TvProgress.words().containsKey(key)) {
      Store.card(key).review(g);
      Store.saveSrs();
    }
    if (g >= 2) good++;
    if (i + 1 < list.length) {
      setState(() {
        i++;
        back = false;
      });
    } else {
      if (widget.clip != null) TvProgress.award(widget.clip!.key, 'vocab');
      showResult(context, correct: good, total: list.length, skill: 'vocab', note: 'کارت‌هایی که «بلدم» زدی، دیرتر برای مرور برمی‌گردند').then((_) {
        if (mounted) Navigator.pop(context);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (list.isEmpty) return Scaffold(appBar: AppBar(title: Text(widget.title)), body: const EmptyState(Icons.style_rounded, 'واژه‌ای برای مرور نیست'));
    final w = list[i];
    return Scaffold(
      appBar: AppBar(title: Text(widget.title), bottom: PreferredSize(preferredSize: const Size.fromHeight(6), child: LinearProgressIndicator(value: (i + 1) / list.length))),
      body: SafeArea(
        child: MaxWidth(
          620,
          child: ListView(padding: const EdgeInsets.all(18), children: [
            Text('کارت ${i + 1} از ${list.length}', textAlign: TextAlign.center, style: TextStyle(color: softText(context))),
            const SizedBox(height: 10),
            Pressable(
              onTap: () {
                setState(() => back = !back);
                if (back) Voice.say(w.head);
              },
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: back ? pi : 0),
                duration: const Duration(milliseconds: 450),
                curve: Curves.easeOutBack,
                builder: (context, a, _) {
                  final showBack = a > pi / 2;
                  return Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.identity()
                      ..setEntry(3, 2, 0.0012)
                      ..rotateY(a),
                    child: Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.identity()..rotateY(showBack ? pi : 0),
                      child: GradientBox(
                        colors: showBack ? kNight : kAurora,
                        child: SizedBox(
                          height: 240,
                          width: double.infinity,
                          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                            if (!showBack) ...[
                              En(w.head, align: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 34, fontWeight: FontWeight.w900)),
                              const SizedBox(height: 8),
                              En(w.ipa, align: TextAlign.center, style: const TextStyle(color: Colors.white70)),
                              const SizedBox(height: 14),
                              const Text('لمس کن تا برگردد', style: TextStyle(color: Colors.white60, fontSize: 12)),
                            ] else ...[
                              Text(w.fa, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900)),
                              const SizedBox(height: 10),
                              Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: En(w.ex, align: TextAlign.center, style: const TextStyle(color: Colors.white70, height: 1.5))),
                            ],
                          ]),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 18),
            if (!back)
              FilledButton.icon(onPressed: () => setState(() => back = true), icon: const Icon(Icons.flip_rounded), label: const Text('نشانم بده'))
            else
              Row(children: [
                for (final g in const [
                  [0, 'یادم نبود', kBad],
                  [1, 'سخت', kOrange],
                  [2, 'بلدم', kGood],
                  [3, 'آسان', kSky],
                ])
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: FilledButton(
                        style: FilledButton.styleFrom(backgroundColor: themedColor(context, g[2] as Color), padding: const EdgeInsets.symmetric(vertical: 14)),
                        onPressed: () => _grade(g[0] as int),
                        child: Text(g[1] as String, style: const TextStyle(fontSize: 13)),
                      ),
                    ),
                  ),
              ]),
          ]),
        ),
      ),
    );
  }
}

class TvMatchGame extends StatefulWidget {
  final TvClip clip;
  final List<TvWord> words;
  const TvMatchGame({super.key, required this.clip, required this.words});
  @override
  State<TvMatchGame> createState() => _TvMatchGameState();
}

class _TvMatchGameState extends State<TvMatchGame> {
  late List<TvWord> round;
  late List<TvWord> left, right;
  TvWord? pickL;
  final done = <String>{};
  String? wrong;
  int mistakes = 0;
  final sw = Stopwatch()..start();

  @override
  void initState() {
    super.initState();
    round = (List<TvWord>.from(widget.words)..shuffle()).take(6).toList();
    left = List<TvWord>.from(round)..shuffle();
    right = List<TvWord>.from(round)..shuffle();
  }

  void _tapRight(TvWord r) async {
    final l = pickL;
    if (l == null || done.contains(r.head)) return;
    if (l.head == r.head) {
      setState(() {
        done.add(r.head);
        pickL = null;
      });
      Voice.say(r.head);
      if (done.length == round.length) {
        sw.stop();
        TvProgress.award(widget.clip.key, 'vocab');
        await showResult(context,
            correct: max(0, round.length - mistakes), total: round.length, skill: 'vocab', note: 'زمان: ${sw.elapsed.inSeconds} ثانیه • اشتباه: $mistakes');
        if (mounted) Navigator.pop(context);
      }
    } else {
      setState(() {
        wrong = r.head;
        mistakes++;
      });
      Future.delayed(const Duration(milliseconds: 500), () {
        if (mounted) setState(() => wrong = null);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget tile(String text, bool en, bool sel, bool ok, bool bad, VoidCallback f) => Pressable(
          onTap: ok ? null : f,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            margin: const EdgeInsets.symmetric(vertical: 5),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
            decoration: BoxDecoration(
              color: ok ? kGood.withAlpha(50) : (bad ? kBad.withAlpha(60) : (sel ? themedColor(context, kBrand).withAlpha(50) : cardColor(context))),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: ok ? kGood : (sel ? themedColor(context, kBrand) : softText(context).withAlpha(50)), width: sel ? 2 : 1),
            ),
            child: en
                ? En(text, align: TextAlign.center, maxLines: 2, style: const TextStyle(fontWeight: FontWeight.w800))
                : Text(text, textAlign: TextAlign.center, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
          ),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('جورچین واژه‌ها')),
      body: SafeArea(
        child: MaxWidth(
          720,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            const InfoBox('اول یک واژه انگلیسی را انتخاب کن، بعد معنی فارسی‌اش را.', icon: Icons.extension_rounded),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(children: [
                  for (final w in left) tile(w.head, true, pickL?.head == w.head, done.contains(w.head), false, () => setState(() => pickL = w)),
                ]),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(children: [
                  for (final w in right) tile(w.fa, false, false, done.contains(w.head), wrong == w.head, () => _tapRight(w)),
                ]),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}

class TvSpellGame extends StatefulWidget {
  final TvClip clip;
  final List<TvWord> words;
  const TvSpellGame({super.key, required this.clip, required this.words});
  @override
  State<TvSpellGame> createState() => _TvSpellGameState();
}

class _TvSpellGameState extends State<TvSpellGame> {
  late final List<TvWord> list = (List<TvWord>.from(widget.words)..shuffle()).take(8).toList();
  int i = 0, good = 0;
  bool? ok;
  final c = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => Voice.say(list[i].head));
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  void _check() {
    final r = TextMatch.normalize(c.text) == TextMatch.normalize(list[i].head);
    setState(() => ok = r);
    if (r) good++;
  }

  Future<void> _next() async {
    if (i + 1 < list.length) {
      setState(() {
        i++;
        ok = null;
        c.clear();
      });
      Voice.say(list[i].head);
    } else {
      TvProgress.award(widget.clip.key, 'vocab');
      await showResult(context, correct: good, total: list.length, skill: 'listening');
      if (mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = list[i];
    return Scaffold(
      appBar: AppBar(title: const Text('بشنو و بنویس'), bottom: PreferredSize(preferredSize: const Size.fromHeight(6), child: LinearProgressIndicator(value: (i + 1) / list.length))),
      body: SafeArea(
        child: MaxWidth(
          600,
          child: ListView(padding: const EdgeInsets.all(18), children: [
            Center(child: MiclessSpeaker(onTap: () => Voice.say(w.head), onSlow: () => Voice.say(w.head, rate: 0.2))),
            const SizedBox(height: 12),
            Text('راهنما: ${w.fa}', textAlign: TextAlign.center, style: TextStyle(color: softText(context))),
            const SizedBox(height: 12),
            TextField(
              controller: c,
              autofocus: true,
              textDirection: TextDirection.ltr,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
              decoration: const InputDecoration(hintText: 'type the word…'),
              onSubmitted: (_) {
                if (ok == null) {
                  _check();
                } else {
                  _next();
                }
              },
            ),
            const SizedBox(height: 12),
            if (ok != null)
              Text(ok! ? 'درست! 🌟' : 'درستش: ${w.head}', textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: ok! ? kGood : kBad)),
            const SizedBox(height: 12),
            FilledButton(onPressed: ok == null ? _check : _next, child: Text(ok == null ? 'بررسی' : (i + 1 < list.length ? 'بعدی' : 'پایان'))),
          ]),
        ),
      ),
    );
  }
}

class MiclessSpeaker extends StatelessWidget {
  final VoidCallback onTap, onSlow;
  const MiclessSpeaker({super.key, required this.onTap, required this.onSlow});
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Pressable(
          onTap: onTap,
          child: Container(
            width: 86,
            height: 86,
            decoration: BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: themed(context, kOcean))),
            child: const Icon(Icons.volume_up_rounded, color: Colors.white, size: 42),
          ),
        ),
        const SizedBox(width: 14),
        Pressable(
          onTap: onSlow,
          child: Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(shape: BoxShape.circle, color: themedColor(context, kSky).withAlpha(40)),
            child: Icon(Icons.slow_motion_video_rounded, color: themedColor(context, kSky)),
          ),
        ),
      ]);
}

// ------------------------------------------------------------------ grammar & expressions

class TvGrammarTab extends StatelessWidget {
  final TvClip clip;
  const TvGrammarTab({super.key, required this.clip});
  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.fromLTRB(14, 6, 14, 90), children: [
      const SectionTitle('💬 اصطلاحات و عبارت‌های کاربردی'),
      for (final e in clip.expressions)
        SoftCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: En(e.phrase, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900))),
              SpeakButton(e.phrase),
            ]),
            Text(e.fa, style: TextStyle(fontWeight: FontWeight.w800, color: themedColor(context, kPink))),
            const SizedBox(height: 4),
            Text(e.note, style: const TextStyle(height: 1.7, fontSize: 13.5)),
            if (e.ex.isNotEmpty) ...[
              const SizedBox(height: 6),
              Row(children: [
                Expanded(child: En('e.g. ${e.ex}', style: TextStyle(color: softText(context), fontStyle: FontStyle.italic))),
                SpeakButton(e.ex, size: 20),
              ]),
            ],
          ]),
        ),
      const SectionTitle('🧠 نکته‌های گرامری'),
      for (final g in clip.grammar)
        GradientBox(
          colors: const [Color(0xFF9B5CFF), Color(0xFF6C4DFF)],
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(g.title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16)),
            const SizedBox(height: 6),
            Text(g.point, style: const TextStyle(color: Colors.white, height: 1.8, fontSize: 13.5)),
            const SizedBox(height: 8),
            for (final x in g.examples)
              Container(
                margin: const EdgeInsets.only(top: 6),
                padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
                decoration: BoxDecoration(color: Colors.white.withAlpha(34), borderRadius: BorderRadius.circular(12)),
                child: Row(children: [
                  Expanded(child: En(x, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700))),
                  IconButton(visualDensity: VisualDensity.compact, onPressed: () => Voice.say(x), icon: const Icon(Icons.volume_up_rounded, color: Colors.white)),
                ]),
              ),
          ]),
        ),
      if (clip.culture.isNotEmpty) ...[
        const SectionTitle('🌍 نکته‌های فرهنگی'),
        for (final n in clip.culture) InfoBox(n, icon: Icons.public_rounded, color: kTeal),
      ],
    ]);
  }
}

// ------------------------------------------------------------------ speaking

class TvSpeakTab extends StatefulWidget {
  final TvPlayer player;
  const TvSpeakTab({super.key, required this.player});
  @override
  State<TvSpeakTab> createState() => _TvSpeakTabState();
}

class _TvSpeakTabState extends State<TvSpeakTab> with AutomaticKeepAliveClientMixin {
  late final List<int> idx = [
    for (var k = 0; k < widget.player.clip.lines.length; k++)
      if (widget.player.clip.lines[k].speech && widget.player.clip.lines[k].wordCount >= 2) k
  ];
  int cur = 0;
  bool dub = false;
  bool hide = false;
  String heard = '';
  bool sttMissing = false;
  final scores = <int, double>{};
  // free talk
  bool talking = false;
  String talk = '';
  Timer? _timer;
  int secs = 0;

  @override
  bool get wantKeepAlive => true;

  TvPlayer get p => widget.player;
  TvLine get line => p.clip.lines[idx[cur]];

  @override
  void initState() {
    super.initState();
    Voice.listening.addListener(_onListen);
  }

  @override
  void dispose() {
    Voice.listening.removeListener(_onListen);
    _timer?.cancel();
    Voice.stopListening();
    if (dub) Future.microtask(() => p.setMuted(false));
    super.dispose();
  }

  void _onListen() {
    if (!mounted) return;
    if (!Voice.listening.value && talking) {
      _timer?.cancel();
      talking = false;
    }
    setState(() {});
  }

  Future<void> _mic() async {
    if (Voice.listening.value) {
      await Voice.stopListening();
      return;
    }
    setState(() => heard = '');
    if (dub) {
      await p.setMuted(true);
      p.onSegmentEnd = () {
        p.setMuted(false);
        p.onSegmentEnd = null;
      };
      await p.playLine(idx[cur]);
    } else {
      await p.pause();
    }
    final ok = await Voice.listen((w, fin) {
      if (!mounted) return;
      setState(() {
        heard = w;
        if (fin) _score();
      });
    }, listenFor: const Duration(seconds: 15), pauseFor: const Duration(seconds: 3));
    if (!ok && mounted) setState(() => sttMissing = true);
  }

  void _score() {
    final s = TextMatch.alignScore(line.en, heard);
    scores[idx[cur]] = max(scores[idx[cur]] ?? 0, s);
    _maybeAward();
  }

  void _maybeAward() {
    if (scores.length >= min(5, idx.length)) {
      final avg = scores.values.fold<double>(0, (a, b) => a + b) / scores.length;
      final pct = (avg * 100).round();
      if (pct > TvProgress.speakBest(p.clip.key)) Store.addXp(5 + scores.length, skill: 'speaking');
      TvProgress.saveSpeak(p.clip.key, pct);
    }
  }

  void _go(int d) {
    final n = max(0, min(idx.length - 1, cur + d));
    setState(() {
      cur = n;
      heard = '';
    });
    p.playLine(idx[cur]);
  }

  Future<void> _talk() async {
    if (talking) {
      await Voice.stopListening();
      return;
    }
    await p.pause();
    setState(() {
      talking = true;
      talk = '';
      secs = 0;
    });
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => secs++);
    });
    final ok = await Voice.listen((w, fin) {
      if (mounted) setState(() => talk = w);
    }, listenFor: const Duration(seconds: 60), pauseFor: const Duration(seconds: 6));
    if (!ok && mounted) {
      _timer?.cancel();
      setState(() {
        talking = false;
        sttMissing = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (idx.isEmpty) return const EmptyState(Icons.mic_off_rounded, 'این صحنه جمله گفتاری ندارد');
    final s = scores[idx[cur]];
    final avg = scores.isEmpty ? 0 : (scores.values.fold<double>(0, (a, b) => a + b) * 100 / scores.length).round();
    final used = p.clip.words.where((w) => talk.toLowerCase().contains(w.head.toLowerCase().split(' ').first)).map((w) => w.head).toList();
    final talkWords = TextMatch.words(talk).length;
    return ListView(padding: const EdgeInsets.fromLTRB(14, 8, 14, 90), children: [
      GradientBox(
        colors: kSunset,
        padding: const EdgeInsets.all(14),
        child: Row(children: [
          ProgressRing(
            value: scores.length / idx.length,
            size: 64,
            stroke: 7,
            colors: const [Colors.white, Color(0xFFFFE08A)],
            child: Text('${scores.length}/${idx.length}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 12)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('سایه‌خوانی صحنه 🎙', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 17)),
              Text('میانگین دقت: $avg٪ • بهترین: ${TvProgress.speakBest(p.clip.key)}٪', style: const TextStyle(color: Colors.white70)),
            ]),
          ),
        ]),
      ),
      Wrap(spacing: 6, runSpacing: 6, children: [
        FilterChip(
          avatar: const Text('🎬'),
          label: const Text('حالت دوبله'),
          selected: dub,
          onSelected: (v) {
            setState(() => dub = v);
            if (v) toast(context, 'حالت دوبله: فیلم بی‌صدا پخش می‌شود و تو جای شخصیت حرف می‌زنی!');
          },
        ),
        FilterChip(label: const Text('پنهان کردن متن'), selected: hide, onSelected: (v) => setState(() => hide = v)),
      ]),
      SoftCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Text('جمله ${cur + 1} از ${idx.length}', style: TextStyle(color: softText(context), fontWeight: FontWeight.w700)),
            const Spacer(),
            IconButton(onPressed: cur > 0 ? () => _go(-1) : null, icon: const Icon(Icons.chevron_right_rounded)),
            IconButton(onPressed: cur + 1 < idx.length ? () => _go(1) : null, icon: const Icon(Icons.chevron_left_rounded)),
          ]),
          if (!hide) En(line.en, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800)) else const Text('••• فقط با گوش تکرار کن •••', textAlign: TextAlign.center),
          const SizedBox(height: 4),
          Text(line.fa, style: TextStyle(color: softText(context))),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton.icon(onPressed: () => p.playLine(idx[cur]), icon: const Icon(Icons.movie_rounded), label: const Text('صدای اصلی')),
            OutlinedButton.icon(onPressed: () => Voice.say(line.en, rate: 0.3), icon: const Icon(Icons.slow_motion_video_rounded), label: const Text('آهسته')),
          ]),
          const SizedBox(height: 12),
          Center(child: MicButton(active: Voice.listening.value && !talking, onTap: _mic)),
          const SizedBox(height: 6),
          Text(Voice.listening.value && !talking ? (dub ? 'همراه فیلم بگو…' : 'در حال شنیدن… بگو') : 'میکروفون را بزن و جمله را بگو',
              textAlign: TextAlign.center, style: TextStyle(color: softText(context))),
          if (heard.isNotEmpty) ...[
            const SizedBox(height: 10),
            En(heard, style: const TextStyle(fontStyle: FontStyle.italic)),
            const SizedBox(height: 8),
            WordDiff(TextMatch.words(line.en), TextMatch.align(line.en, heard)),
          ],
          if (s != null) ...[
            const SizedBox(height: 8),
            Text('دقت: ${(s * 100).round()}٪ ${s >= 0.9 ? '🌟 عالی' : (s >= 0.7 ? '👍 خوب' : '🔁 دوباره')}',
                textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17, color: s >= 0.7 ? kGood : kBad)),
          ],
          if (sttMissing) ...[
            const InfoBox('تشخیص گفتار روی این دستگاه در دسترس نیست؛ خودت را ارزیابی کن:', icon: Icons.info_outline_rounded, color: kBad),
            Row(children: [
              Expanded(
                  child: OutlinedButton(
                      onPressed: () => setState(() {
                            scores[idx[cur]] = 0.4;
                            _maybeAward();
                          }),
                      child: const Text('هنوز نه'))),
              const SizedBox(width: 8),
              Expanded(
                  child: FilledButton(
                      onPressed: () => setState(() {
                            scores[idx[cur]] = 0.9;
                            _maybeAward();
                          }),
                      child: const Text('درست گفتم'))),
            ]),
          ],
          if (s != null && cur + 1 < idx.length) ...[
            const SizedBox(height: 8),
            FilledButton.icon(onPressed: () => _go(1), icon: const Icon(Icons.arrow_back_rounded), label: const Text('جمله بعد')),
          ],
        ]),
      ),
      if (p.clip.exam.speakFa.isNotEmpty) ...[
        const SectionTitle('🎤 صحبت آزاد درباره صحنه'),
        SoftCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(p.clip.exam.speakFa, style: const TextStyle(fontWeight: FontWeight.w800, height: 1.7)),
            En(p.clip.exam.speakEn, style: TextStyle(color: softText(context), fontStyle: FontStyle.italic)),
            const SizedBox(height: 8),
            Text('از این واژه‌ها استفاده کن:', style: TextStyle(color: softText(context), fontSize: 12.5)),
            const SizedBox(height: 4),
            Directionality(
              textDirection: TextDirection.ltr,
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                for (final w in p.clip.words.take(8)) Pill(w.head, color: used.contains(w.head) ? kGood : kBrand, solid: used.contains(w.head)),
              ]),
            ),
            const SizedBox(height: 12),
            Center(child: MicButton(active: talking, onTap: _talk, size: 66)),
            const SizedBox(height: 6),
            Text(talking ? 'در حال ضبط… ${secs}s (تا ۶۰ ثانیه)' : 'برای شروع صحبت، میکروفون را بزن', textAlign: TextAlign.center, style: TextStyle(color: softText(context))),
            if (talk.isNotEmpty) ...[
              const SizedBox(height: 8),
              En(talk, style: const TextStyle(height: 1.6)),
              const SizedBox(height: 6),
              Text('$talkWords کلمه • ${used.length} واژه کلیدی', style: const TextStyle(fontWeight: FontWeight.w800)),
              if (!talking)
                FilledButton(
                  onPressed: talkWords < 15
                      ? null
                      : () {
                          Store.addXp(8 + used.length * 2, skill: 'speaking');
                          TvProgress.saveSpeak(p.clip.key, max(TvProgress.speakBest(p.clip.key), 60 + min(40, used.length * 8)));
                          toast(context, 'عالی! صحبت آزادت ثبت شد ✅');
                        },
                  child: Text(talkWords < 15 ? 'حداقل ۱۵ کلمه بگو' : 'ثبت و دریافت XP'),
                ),
            ],
          ]),
        ),
      ],
    ]);
  }
}

// ------------------------------------------------------------------ writing

class TvWriteTab extends StatefulWidget {
  final TvPlayer player;
  const TvWriteTab({super.key, required this.player});
  @override
  State<TvWriteTab> createState() => _TvWriteTabState();
}

class _TvWriteTabState extends State<TvWriteTab> with AutomaticKeepAliveClientMixin {
  late final TextEditingController c = TextEditingController(text: TvProgress.draft(widget.player.clip.key));
  // back translation
  late final List<TvLine> pool = (widget.player.clip.lines.where((l) => l.speech && l.wordCount >= 4).toList()..shuffle()).take(5).toList();
  int bt = 0;
  final bc = TextEditingController();
  double? btScore;
  final btScores = <double>[];

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    TvProgress.saveDraft(widget.player.clip.key, c.text);
    c.dispose();
    bc.dispose();
    super.dispose();
  }

  List<String> _tips(String t) {
    final tips = <String>[];
    final s = t.trim();
    if (s.isEmpty) return tips;
    if (RegExp(r'[\u0600-\u06FF]').hasMatch(s)) tips.add('متن فارسی دارد؛ فقط انگلیسی بنویس.');
    if (RegExp(r'(^|\s)i(\s|$|\x27)').hasMatch(s)) tips.add('ضمیر I همیشه با حرف بزرگ نوشته می‌شود.');
    final sentences = s.split(RegExp(r'(?<=[.!?])\s+'));
    if (sentences.any((x) => x.isNotEmpty && x[0] != x[0].toUpperCase())) tips.add('هر جمله را با حرف بزرگ شروع کن.');
    if (!RegExp(r'[.!?]$').hasMatch(s)) tips.add('آخر جمله نقطه، علامت سؤال یا تعجب بگذار.');
    if (RegExp(r'\b(very very|more better|didn\x27t went|he go|she go)\b', caseSensitive: false).hasMatch(s)) tips.add('یک خطای رایج دیدم (مثل more better یا didn\'t went)؛ دوباره نگاه کن.');
    return tips;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final clip = widget.player.clip;
    final text = c.text;
    final words = TextMatch.words(text).length;
    final sentences = text.trim().isEmpty ? 0 : text.trim().split(RegExp(r'[.!?]+')).where((x) => x.trim().isNotEmpty).length;
    final used = clip.words.where((w) => text.toLowerCase().contains(w.head.toLowerCase().split(' ').first)).toList();
    final tips = _tips(text);
    final done = TvProgress.has(clip.key, 'write');
    final line = pool.isEmpty ? null : pool[bt];
    return ListView(padding: const EdgeInsets.fromLTRB(14, 8, 14, 90), children: [
      const SectionTitle('✍️ نوشتن درباره صحنه'),
      SoftCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(clip.exam.writeFa, style: const TextStyle(fontWeight: FontWeight.w800, height: 1.7)),
          En(clip.exam.writeEn, style: TextStyle(color: softText(context), fontStyle: FontStyle.italic)),
          const SizedBox(height: 10),
          TextField(
            controller: c,
            minLines: 6,
            maxLines: 14,
            textDirection: TextDirection.ltr,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(hintText: 'Write here in English…'),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            Pill('$words کلمه', color: words >= 40 ? kGood : kBrand, solid: false),
            Pill('$sentences جمله', color: sentences >= 3 ? kGood : kBrand, solid: false),
            Pill('${used.length} واژه کلیدی', color: used.isNotEmpty ? kGood : kOrange, solid: false),
          ]),
          const SizedBox(height: 8),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Wrap(spacing: 6, runSpacing: 6, children: [
              for (final w in clip.words)
                ActionChip(
                  label: Text(w.head),
                  avatar: Icon(used.contains(w) ? Icons.check_circle_rounded : Icons.add_circle_outline_rounded, size: 18, color: used.contains(w) ? kGood : softText(context)),
                  onPressed: () {
                    final sel = c.selection;
                    final t = c.text;
                    final at = sel.isValid ? sel.start : t.length;
                    final ins = '${at > 0 && !t.substring(0, at).endsWith(' ') ? ' ' : ''}${w.head} ';
                    c.value = TextEditingValue(text: t.replaceRange(at, at, ins), selection: TextSelection.collapsed(offset: at + ins.length));
                    setState(() {});
                  },
                ),
            ]),
          ),
          for (final t in tips) InfoBox(t, icon: Icons.tips_and_updates_rounded, color: kOrange),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: words < 25 || sentences < 2
                ? null
                : () {
                    TvProgress.saveDraft(clip.key, c.text);
                    final first = !TvProgress.has(clip.key, 'write');
                    TvProgress.award(clip.key, 'write');
                    Store.addXp(first ? 10 + used.length * 2 : 3, skill: 'writing');
                    setState(() {});
                    toast(context, first ? 'نوشته‌ات ثبت شد! +${10 + used.length * 2} XP ✍️' : 'نسخه جدید ذخیره شد');
                  },
            icon: Icon(done ? Icons.check_circle_rounded : Icons.send_rounded),
            label: Text(words < 25 || sentences < 2 ? 'حداقل ۲ جمله و ۲۵ کلمه' : (done ? 'ذخیره نسخه جدید' : 'ثبت نوشته')),
          ),
        ]),
      ),
      if (line != null) ...[
        const SectionTitle('🔁 ترجمه معکوس'),
        SoftCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('جمله ${bt + 1} از ${pool.length}: این جمله فارسی را به انگلیسیِ همان صحنه برگردان', style: TextStyle(color: softText(context), fontSize: 12.5)),
            const SizedBox(height: 6),
            Text(line.fa, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, height: 1.7)),
            const SizedBox(height: 8),
            TextField(controller: bc, textDirection: TextDirection.ltr, decoration: const InputDecoration(hintText: 'Your English…'), onSubmitted: (_) => _btCheck(line)),
            const SizedBox(height: 8),
            if (btScore != null) ...[
              WordDiff(TextMatch.words(line.en), TextMatch.align(line.en, bc.text)),
              const SizedBox(height: 6),
              En(line.en, style: const TextStyle(fontWeight: FontWeight.w800)),
              Text('شباهت: ${(btScore! * 100).round()}٪', style: TextStyle(fontWeight: FontWeight.w900, color: btScore! >= 0.7 ? kGood : kOrange)),
              TextButton.icon(onPressed: () => widget.player.playLine(clip.lines.indexOf(line)), icon: const Icon(Icons.movie_rounded), label: const Text('شنیدن در صحنه')),
            ],
            Row(children: [
              Expanded(child: OutlinedButton(onPressed: () => _btCheck(line), child: const Text('بررسی'))),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  onPressed: btScore == null
                      ? null
                      : () {
                          if (bt + 1 < pool.length) {
                            setState(() {
                              bt++;
                              btScore = null;
                              bc.clear();
                            });
                          } else {
                            final good = btScores.where((x) => x >= 0.7).length;
                            showResult(context, correct: good, total: btScores.length, skill: 'writing');
                            setState(() {
                              bt = 0;
                              btScore = null;
                              btScores.clear();
                              bc.clear();
                              pool.shuffle();
                            });
                          }
                        },
                  child: Text(bt + 1 < pool.length ? 'بعدی' : 'پایان'),
                ),
              ),
            ]),
          ]),
        ),
      ],
    ]);
  }

  void _btCheck(TvLine line) {
    if (bc.text.trim().isEmpty) return;
    final s = max(TextMatch.alignScore(line.en, bc.text), TextMatch.similarity(line.en, bc.text));
    setState(() => btScore = s);
    btScores.add(s);
  }
}
