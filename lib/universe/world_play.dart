import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import '../core/store.dart';
import '../core/voice.dart';
import '../cosmos/cosmos_data.dart';
import '../cosmos/cosmos_ui.dart';
import '../cosmos/galaxy_map.dart';
import '../ui/common.dart';
import '../ui/space.dart';
import 'uni_ideas.dart';
import 'uni_social.dart';
import 'uni_state.dart';
import 'world_scene.dart';
import 'world_social_ui.dart';

// =====================================================================
//  Shavix 5.0 – the engines behind every WorldIdea
//   quiz · listen · spell · ghost · duel · event  → QuizPage
//   rain → WordRainPage   say → SayPage   write → WritePage
//   capsule → CapsulePage focus → FocusPage flag → showFlagSheet
//   fact → BodyPage       mission → showMissionsSheet
//   postcard → showPostcard   beacon / pod → world_social_ui.dart
//   travel / open → callbacks of the world page
// =====================================================================

const _ink = Color(0xFFF1F0FF);
const _soft = Color(0xFFB9B8D8);
const _glass = Color(0xD90A0C1C);

Future<void> runIdea(
  BuildContext context,
  WorldPack pack,
  WorldIdea idea, {
  required VoidCallback openSection,
  required void Function(String worldId) travel,
  int spot = 0,
}) async {
  HapticFeedback.selectionClick();
  switch (idea.action) {
    case 'open':
      openSection();
      return;
    case 'quiz':
    case 'listen':
    case 'spell':
    case 'ghost':
      await push(context, QuizPage(pack: pack, mode: idea.action, title: idea.fa));
      return;
    case 'duel':
      await showDuelSheet(context, pack);
      return;
    case 'rain':
      await push(context, WordRainPage(pack: pack));
      return;
    case 'say':
      await push(context, SayPage(pack: pack, title: idea.fa, lines: idea.arg.split('|').where((e) => e.trim().isNotEmpty).toList()));
      return;
    case 'write':
      await push(context, WritePage(pack: pack, title: idea.fa, prompt: idea.arg));
      return;
    case 'capsule':
      await push(context, CapsulePage(pack: pack, spot: spot));
      return;
    case 'focus':
      await push(context, FocusPage(pack: pack, minutes: int.tryParse(idea.arg) ?? 25));
      return;
    case 'flag':
      await showFlagSheet(context, pack);
      return;
    case 'fact':
      final w = worldById(pack.id);
      if (w != null) {
        await Uni.countToday('fact');
        if (context.mounted) openBody(context, w.body);
      }
      return;
    case 'mission':
      await showMissionsSheet(context);
      return;
    case 'postcard':
      await showPostcard(context, pack);
      return;
    case 'beacon':
      await openBeacon(context, pack);
      return;
    case 'pod':
      await showRoomsSheet(context, pack, kind: idea.arg.isEmpty ? 'pod' : idea.arg);
      return;
    case 'travel':
      if (idea.arg.isNotEmpty) travel(idea.arg);
      return;
  }
}

// ------------------------------------------------------------------ word pools
List<WWord> wordsOf(WorldPack pack) {
  final out = <WWord>[...pack.words];
  final w = worldById(pack.id);
  if (w != null) {
    for (final c in w.body.words) {
      if (!out.any((e) => e.en.toLowerCase() == c.en.toLowerCase())) out.add(WWord(c.en, c.fa));
    }
  }
  return out;
}

List<String> _allFa() => {for (final p in kPacks.values) for (final w in p.words) w.fa}.toList();

class _Q {
  final WWord w;
  final List<String> options;
  const _Q(this.w, this.options);
}

List<_Q> _makeQuestions(WorldPack pack, int seed, int n) {
  final r = Random(seed);
  final pool = List<WWord>.from(wordsOf(pack))..shuffle(r);
  final fa = _allFa();
  final out = <_Q>[];
  for (final w in pool.take(n)) {
    final opts = <String>{w.fa};
    final local = [for (final x in pack.words) x.fa]..shuffle(r);
    for (final o in local) {
      if (opts.length >= 3) break;
      opts.add(o);
    }
    while (opts.length < 4) {
      opts.add(fa[r.nextInt(fa.length)]);
    }
    final l = opts.toList()..shuffle(r);
    out.add(_Q(w, l));
  }
  return out;
}

String _norm(String s) => s.toLowerCase().replaceAll(RegExp(r"[^a-z' ]"), '').replaceAll(RegExp(r'\s+'), ' ').trim();

// =====================================================================
//  QuizPage – quiz / listen / spell / ghost / duel / event
// =====================================================================
class QuizPage extends StatefulWidget {
  final WorldPack pack;
  final String mode;
  final String title;
  final int? seed;
  final int count;
  final double xpFactor;

  /// called with a 0..100 score (duels)
  final Future<void> Function(int score)? onScore;
  const QuizPage({super.key, required this.pack, required this.mode, required this.title, this.seed, this.count = 7, this.xpFactor = 1, this.onScore});
  @override
  State<QuizPage> createState() => _QuizPageState();
}

class _QuizPageState extends State<QuizPage> {
  late final List<_Q> qs = _makeQuestions(widget.pack, widget.seed ?? DateTime.now().microsecondsSinceEpoch, widget.count);
  int i = 0, correct = 0;
  String? picked;
  bool revealed = false, finished = false;
  final input = TextEditingController();
  final sw = Stopwatch()..start();
  int xp = 0, score = 0;
  bool record = false;

  bool get spell => widget.mode == 'spell';
  bool get listen => widget.mode == 'listen' || spell;
  bool get ghost => widget.mode == 'ghost';
  Color get acc => widget.pack.theme.glow;

  @override
  void initState() {
    super.initState();
    if (listen) WidgetsBinding.instance.addPostFrameCallback((_) => _say());
  }

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  void _say() {
    if (i < qs.length) Voice.say(qs[i].w.en);
  }

  void _answer(String a) {
    if (revealed) return;
    final q = qs[i];
    final ok = spell ? _norm(a) == _norm(q.w.en) : a == q.w.fa;
    HapticFeedback.lightImpact();
    setState(() {
      picked = a;
      revealed = true;
      if (ok) correct++;
    });
    if (!listen) Voice.say(q.w.en);
    Future.delayed(Duration(milliseconds: ok ? 750 : 1500), _next);
  }

  Future<void> _next() async {
    if (!mounted) return;
    if (i + 1 < qs.length) {
      setState(() {
        i++;
        picked = null;
        revealed = false;
        input.clear();
      });
      if (listen) _say();
      return;
    }
    sw.stop();
    final secs = sw.elapsed.inSeconds;
    score = (correct * 100 / qs.length).round();
    if (ghost) {
      final s = correct * 10 + max(0, 60 - secs) ~/ 3;
      record = await Uni.saveBest(widget.pack.id, s);
      score = s;
    }
    xp = ((correct * 2 + (correct == qs.length ? 4 : 0)) * widget.xpFactor).round();
    final counter = {'quiz': 'quiz', 'listen': 'listen', 'spell': 'spell', 'ghost': 'ghost', 'duel': 'duel', 'event': 'quiz'}[widget.mode] ?? 'quiz';
    await Uni.reward(widget.pack.id, xp, counter: counter);
    if (widget.mode == 'ghost') await Uni.countWeek('duel');
    if (widget.mode != 'quiz' && widget.mode != 'event') await Uni.countToday('quiz');
    if (widget.onScore != null) await widget.onScore!((correct * 100 / qs.length).round());
    if (mounted) setState(() => finished = true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF05060F),
      appBar: AppBar(backgroundColor: Colors.transparent, foregroundColor: _ink, title: Text(widget.title)),
      body: Container(
        decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [widget.pack.theme.sky[0], widget.pack.theme.sky[1].withAlpha(200), const Color(0xFF05060F)])),
        child: SafeArea(child: finished ? _result() : _question()),
      ),
    );
  }

  Widget _question() {
    final q = qs[i];
    final best = Uni.best(widget.pack.id);
    return ListView(padding: const EdgeInsets.all(18), children: [
      Row(children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(value: (i + (revealed ? 1 : 0)) / qs.length, minHeight: 8, backgroundColor: Colors.white12, color: acc),
          ),
        ),
        const SizedBox(width: 10),
        Text('${i + 1}/${qs.length}', style: const TextStyle(color: _ink, fontWeight: FontWeight.w800)),
      ]),
      if (ghost) ...[
        const SizedBox(height: 8),
        Text(best > 0 ? '👻 رکورد شبح تو: $best امتیاز – سرعت هم حساب می‌شود!' : '👻 اولین دور؛ رکوردی که بسازی شبح دور بعد می‌شود.', style: const TextStyle(color: _soft, fontSize: 12.5)),
      ],
      const SizedBox(height: 28),
      Container(
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(color: _glass, borderRadius: BorderRadius.circular(24), border: Border.all(color: acc.withAlpha(120))),
        child: Column(children: [
          if (listen)
            IconButton.filled(
              iconSize: 42,
              style: IconButton.styleFrom(backgroundColor: acc, foregroundColor: Colors.black),
              onPressed: _say,
              icon: const Icon(Icons.volume_up_rounded),
            )
          else
            InkWell(
              onTap: () => Voice.say(q.w.en),
              child: Text(q.w.en, textDirection: TextDirection.ltr, textAlign: TextAlign.center, style: const TextStyle(color: _ink, fontSize: 30, fontWeight: FontWeight.w900)),
            ),
          if (spell) ...[
            const SizedBox(height: 10),
            Text('معنی: ${q.w.fa}', style: const TextStyle(color: _soft)),
          ],
          if (revealed && listen) ...[
            const SizedBox(height: 10),
            Text(q.w.en, textDirection: TextDirection.ltr, style: TextStyle(color: acc, fontSize: 22, fontWeight: FontWeight.w900)),
          ],
        ]),
      ),
      const SizedBox(height: 22),
      if (spell) ...[
        TextField(
          controller: input,
          autofocus: true,
          enabled: !revealed,
          textDirection: TextDirection.ltr,
          style: const TextStyle(color: _ink, fontSize: 20),
          decoration: InputDecoration(filled: true, fillColor: Colors.white10, hintText: 'type what you hear…', hintStyle: const TextStyle(color: _soft), border: OutlineInputBorder(borderRadius: BorderRadius.circular(16))),
          onSubmitted: _answer,
        ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: FilledButton(style: FilledButton.styleFrom(backgroundColor: acc, foregroundColor: Colors.black, minimumSize: const Size.fromHeight(48)), onPressed: revealed ? null : () => _answer(input.text), child: const Text('بررسی'))),
          const SizedBox(width: 8),
          OutlinedButton(onPressed: revealed ? null : () => _answer(''), child: const Text('نمی‌دانم')),
        ]),
        if (revealed) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_norm(input.text) == _norm(q.w.en) ? 'آفرین! ✓' : 'درست: ${q.w.en}', textAlign: TextAlign.center, style: TextStyle(color: _norm(input.text) == _norm(q.w.en) ? kGood : kBad, fontWeight: FontWeight.w800))),
      ] else
        for (final o in q.options)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Material(
              color: !revealed ? Colors.white10 : (o == q.w.fa ? kGood.withAlpha(90) : (o == picked ? kBad.withAlpha(90) : Colors.white10)),
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => _answer(o),
                child: Padding(padding: const EdgeInsets.all(16), child: Text(o, textAlign: TextAlign.center, style: const TextStyle(color: _ink, fontSize: 16.5, fontWeight: FontWeight.w700))),
              ),
            ),
          ),
    ]);
  }

  Widget _result() {
    final perfect = correct == qs.length;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(perfect ? '🌟' : (correct >= qs.length / 2 ? '🚀' : '🌱'), style: const TextStyle(fontSize: 64)),
          const SizedBox(height: 10),
          Text('$correct از ${qs.length} درست', style: const TextStyle(color: _ink, fontSize: 24, fontWeight: FontWeight.w900)),
          if (ghost) Text(record ? 'رکورد تازه: $score امتیاز! شبح جدید ساخته شد 👻' : 'امتیاز: $score (رکورد: ${Uni.best(widget.pack.id)})', style: TextStyle(color: acc, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Text('+$xp XP', style: TextStyle(color: acc, fontSize: 18, fontWeight: FontWeight.w900)),
          const SizedBox(height: 22),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: acc, foregroundColor: Colors.black, minimumSize: const Size(220, 48)),
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.check_rounded),
            label: const Text('برگشت به جهان'),
          ),
          if (widget.onScore == null)
            TextButton(
              onPressed: () => Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => QuizPage(pack: widget.pack, mode: widget.mode, title: widget.title, xpFactor: widget.xpFactor))),
              child: const Text('یک دور دیگر'),
            ),
        ]),
      ),
    );
  }
}

// =====================================================================
//  WordRainPage – catch the falling words before they hit the ground
// =====================================================================
class WordRainPage extends StatefulWidget {
  final WorldPack pack;
  const WordRainPage({super.key, required this.pack});
  @override
  State<WordRainPage> createState() => _WordRainPageState();
}

class _WordRainPageState extends State<WordRainPage> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  final r = Random();
  late final List<WWord> pool = wordsOf(widget.pack);
  late final List<String> fa = _allFa();
  WWord? cur;
  List<String> options = const [];
  double y = 0, x = 0.5, speed = 0.18, elapsed = 0, t = 0;
  int score = 0, lives = 3, streak = 0;
  bool over = false;
  String? flash;
  Duration _last = Duration.zero;

  @override
  void initState() {
    super.initState();
    _spawn();
    _ticker.start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _spawn() {
    final w = pool[r.nextInt(pool.length)];
    final o = <String>{w.fa};
    while (o.length < 4) {
      o.add(fa[r.nextInt(fa.length)]);
    }
    cur = w;
    options = o.toList()..shuffle(r);
    y = 0;
    x = 0.2 + r.nextDouble() * 0.6;
  }

  void _tick(Duration now) {
    final dt = _last == Duration.zero ? 0.016 : ((now - _last).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _last = now;
    if (over) return;
    setState(() {
      t += dt;
      elapsed += dt;
      y += speed * dt;
      if (y >= 1) {
        lives--;
        streak = 0;
        flash = '💥 ${cur?.en} = ${cur?.fa}';
        HapticFeedback.mediumImpact();
        if (lives <= 0) {
          _end();
        } else {
          _spawn();
        }
      }
      if (elapsed >= 75) _end();
    });
  }

  void _pick(String o) {
    if (over || cur == null) return;
    if (o == cur!.fa) {
      score++;
      streak++;
      speed = min(0.55, speed + 0.015);
      flash = '✨ ${cur!.en}';
      Voice.say(cur!.en);
    } else {
      lives--;
      streak = 0;
      flash = '✗ ${cur!.en} = ${cur!.fa}';
      HapticFeedback.mediumImpact();
      if (lives <= 0) {
        _end();
        return;
      }
    }
    _spawn();
  }

  Future<void> _end() async {
    if (over) return;
    over = true;
    _ticker.stop();
    final xp = min(30, score * 2);
    await Uni.reward(widget.pack.id, xp, counter: 'rain');
    await Uni.saveBest('rain_${widget.pack.id}', score);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final acc = widget.pack.theme.glow;
    return Scaffold(
      backgroundColor: Colors.black,
      body: LayoutBuilder(builder: (context, c) {
        final h = c.maxHeight, w = c.maxWidth;
        return Stack(children: [
          Positioned.fill(child: CustomPaint(painter: WorldScenePainter(pack: widget.pack, t: t, fx: const {'rain', 'stars'}, calm: true))),
          if (!over && cur != null)
            Positioned(
              left: (x * w - 90).clamp(8.0, w - 188),
              top: 90 + y * (h - 360),
              child: Container(
                width: 180,
                padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                decoration: BoxDecoration(color: _glass, borderRadius: BorderRadius.circular(20), border: Border.all(color: acc), boxShadow: [BoxShadow(color: acc.withAlpha(90), blurRadius: 18)]),
                child: Text(cur!.en, textAlign: TextAlign.center, textDirection: TextDirection.ltr, style: const TextStyle(color: _ink, fontSize: 20, fontWeight: FontWeight.w900)),
              ),
            ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded, color: _ink)),
                Text('🌧️ باران واژه', style: const TextStyle(color: _ink, fontWeight: FontWeight.w900)),
                const Spacer(),
                Text('${'❤️' * max(0, lives)}  ⭐ $score  ⏱ ${max(0, 75 - elapsed.round())}', style: const TextStyle(color: _ink, fontWeight: FontWeight.w800)),
              ]),
            ),
          ),
          if (flash != null && !over) Positioned(left: 0, right: 0, top: 120, child: Text(flash!, textAlign: TextAlign.center, style: TextStyle(color: acc, fontWeight: FontWeight.w800))),
          Positioned(
            left: 12,
            right: 12,
            bottom: 24,
            child: SafeArea(
              top: false,
              child: over
                  ? Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(color: _glass, borderRadius: BorderRadius.circular(24)),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text('$score واژه نجات دادی!', style: const TextStyle(color: _ink, fontSize: 22, fontWeight: FontWeight.w900)),
                        Text('رکورد: ${Uni.best('rain_${widget.pack.id}')} • +${min(30, score * 2)} XP', style: TextStyle(color: acc)),
                        const SizedBox(height: 12),
                        FilledButton(style: FilledButton.styleFrom(backgroundColor: acc, foregroundColor: Colors.black), onPressed: () => Navigator.pop(context), child: const Text('برگشت')),
                      ]),
                    )
                  : GridView.count(
                      shrinkWrap: true,
                      crossAxisCount: 2,
                      childAspectRatio: 3.2,
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                      physics: const NeverScrollableScrollPhysics(),
                      children: [
                        for (final o in options)
                          FilledButton.tonal(
                            style: FilledButton.styleFrom(backgroundColor: Colors.white12, foregroundColor: _ink),
                            onPressed: () => _pick(o),
                            child: Text(o, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
                          ),
                      ],
                    ),
            ),
          ),
        ]);
      }),
    );
  }
}

// =====================================================================
//  SayPage – hear a line, repeat it out loud, tick it
// =====================================================================
class SayPage extends StatefulWidget {
  final WorldPack pack;
  final String title;
  final List<String> lines;
  const SayPage({super.key, required this.pack, required this.title, required this.lines});
  @override
  State<SayPage> createState() => _SayPageState();
}

class _SayPageState extends State<SayPage> {
  final done = <int>{};
  bool rewarded = false;

  Future<void> _tick(int i) async {
    setState(() => done.contains(i) ? done.remove(i) : done.add(i));
    if (!rewarded && done.length >= min(3, widget.lines.length)) {
      rewarded = true;
      await Uni.reward(widget.pack.id, 8, counter: 'say');
      if (mounted) toast(context, 'عالی بود! +۸ XP 🎤');
    }
  }

  @override
  Widget build(BuildContext context) {
    final acc = widget.pack.theme.glow;
    final lines = widget.lines.isEmpty ? [widget.pack.greetingEn] : widget.lines;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const InfoBox('هر جمله را بشنو، بعد بلند و با همان ریتم تکرار کن (سایه‌خوانی). وقتی راحت گفتی، تیکش را بزن.'),
        const SizedBox(height: 10),
        for (var i = 0; i < lines.length; i++)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(lines[i], textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                Row(children: [
                  IconButton.filledTonal(onPressed: () => Voice.say(lines[i]), icon: const Icon(Icons.volume_up_rounded)),
                  IconButton.filledTonal(tooltip: 'آهسته', onPressed: () => Voice.say(lines[i], rate: max(0.2, Store.rate * 0.65)), icon: const Icon(Icons.slow_motion_video_rounded)),
                  const Spacer(),
                  FilterChip(
                    selected: done.contains(i),
                    selectedColor: acc.withAlpha(120),
                    label: const Text('گفتم ✓'),
                    onSelected: (_) => _tick(i),
                  ),
                ]),
              ]),
            ),
          ),
      ]),
    );
  }
}

// =====================================================================
//  WritePage – a prompt of the world + word chips + journal
// =====================================================================
class WritePage extends StatefulWidget {
  final WorldPack pack;
  final String title, prompt;
  const WritePage({super.key, required this.pack, required this.title, required this.prompt});
  @override
  State<WritePage> createState() => _WritePageState();
}

class _WritePageState extends State<WritePage> {
  final c = TextEditingController();
  bool saved = false;

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  int get words => c.text.trim().isEmpty ? 0 : c.text.trim().split(RegExp(r'\s+')).length;
  List<WWord> get used => widget.pack.words.where((w) => c.text.toLowerCase().contains(w.en.toLowerCase())).toList();

  Future<void> _save() async {
    if (words < 5) {
      toast(context, 'حداقل ۵ واژه بنویس 🙂');
      return;
    }
    final bonus = min(6, used.length * 2);
    final xp = (words ~/ 4).clamp(3, 20) + bonus;
    await Uni.addJournal(widget.pack.id, widget.prompt, c.text.trim());
    await Uni.reward(widget.pack.id, xp, counter: 'write');
    if (!mounted) return;
    setState(() => saved = true);
    toast(context, 'در دفترچه‌ات ذخیره شد. +$xp XP ✍️');
  }

  @override
  Widget build(BuildContext context) {
    final mine = Uni.journal.where((e) => e['w'] == widget.pack.id).take(10).toList();
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        SoftCard(child: Text(widget.prompt.isEmpty ? widget.pack.greetingEn : widget.prompt, textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, height: 1.5))),
        const SizedBox(height: 10),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final w in widget.pack.words)
            ActionChip(
              label: Text(w.en, textDirection: TextDirection.ltr),
              avatar: used.contains(w) ? const Icon(Icons.check_circle_rounded, size: 16, color: kGood) : null,
              onPressed: () {
                final sel = c.selection;
                final pos = sel.isValid ? sel.baseOffset : c.text.length;
                final ins = '${pos > 0 && !c.text.substring(0, pos).endsWith(' ') ? ' ' : ''}${w.en} ';
                c.text = c.text.replaceRange(pos, pos, ins);
                c.selection = TextSelection.collapsed(offset: pos + ins.length);
                setState(() {});
              },
            ),
        ]),
        const SizedBox(height: 10),
        TextField(
          controller: c,
          minLines: 6,
          maxLines: 14,
          textDirection: TextDirection.ltr,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(border: OutlineInputBorder(), hintText: 'Write in English…'),
        ),
        const SizedBox(height: 6),
        Text('$words واژه • ${used.length} واژه‌ی این جهان (هر کدام +۲ XP)', style: TextStyle(color: softText(context), fontSize: 12.5)),
        const SizedBox(height: 10),
        FilledButton.icon(onPressed: saved ? null : _save, icon: const Icon(Icons.save_rounded), label: Text(saved ? 'ذخیره شد ✓' : 'ذخیره در دفترچه')),
        if (mine.isNotEmpty) ...[
          const SizedBox(height: 20),
          const SectionTitle('دفترچه‌ی من در این جهان'),
          for (final e in mine)
            Card(
              child: ListTile(
                title: Text('${e['t']}', textDirection: TextDirection.ltr, maxLines: 4, overflow: TextOverflow.ellipsis),
                subtitle: Text(ago(e['at'] is int ? e['at'] as int : 0)),
              ),
            ),
        ],
      ]),
    );
  }
}

// =====================================================================
//  CapsulePage – time capsules (server; local when offline)
// =====================================================================
class CapsulePage extends StatefulWidget {
  final WorldPack pack;
  final int spot;
  const CapsulePage({super.key, required this.pack, this.spot = 0});
  @override
  State<CapsulePage> createState() => _CapsulePageState();
}

class _CapsulePageState extends State<CapsulePage> {
  List<WorldNote>? notes;
  String? err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!Social.online) {
      setState(() => notes = const []);
      return;
    }
    try {
      final n = await Social.notes(widget.pack.id);
      if (mounted) setState(() => notes = n);
    } catch (e) {
      if (mounted) {
        setState(() {
          notes = const [];
          err = Social.errorFa(e);
        });
      }
    }
  }

  Future<void> _add() async {
    final c = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('کپسول زمان 💌'),
        content: TextField(controller: c, maxLength: 280, maxLines: 4, decoration: const InputDecoration(hintText: 'یک نکته، ترفند یا جمله‌ی انگلیسی برای مسافران بعدی…')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('بگذار')),
        ],
      ),
    );
    c.dispose();
    if (text == null || text.length < 3) return;
    try {
      if (Social.online && Social.serverReady) {
        await Social.addNote(widget.pack.id, widget.spot, text);
      } else {
        await Uni.addLocalCapsule(widget.pack.id, text);
      }
      await Uni.reward(widget.pack.id, 3, counter: 'capsule');
      if (mounted) toast(context, 'کپسول گذاشته شد ✨ +۳ XP');
      _load();
    } catch (e) {
      if (mounted) toast(context, Social.errorFa(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final local = Uni.localCapsules(widget.pack.id);
    return Scaffold(
      appBar: AppBar(title: const Text('کپسول‌های زمان')),
      floatingActionButton: FloatingActionButton.extended(onPressed: _add, icon: const Icon(Icons.add_rounded), label: const Text('کپسول تازه')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 90), children: [
          InfoBox(Social.online ? 'نکته‌هایی که مسافران این جهان برای بعدی‌ها گذاشته‌اند. محبوب‌ترها بالاترند.' : 'بدون حساب، کپسول‌ها فقط روی همین دستگاه می‌مانند. با ورود، کپسول‌های بقیه را هم می‌بینی.'),
          if (err != null) InfoBox(err!, color: kOrange),
          if (notes == null) const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator())),
          for (final n in notes ?? const <WorldNote>[])
            Card(
              child: ListTile(
                leading: Text(n.avatar, style: const TextStyle(fontSize: 26)),
                title: Text(n.text),
                subtitle: Text('${n.name} • ${ago(n.created.millisecondsSinceEpoch)}'),
                trailing: TextButton.icon(
                  onPressed: () async {
                    try {
                      await Social.likeNote(n.id);
                      _load();
                    } catch (e) {
                      if (context.mounted) toast(context, Social.errorFa(e));
                    }
                  },
                  icon: Icon(n.liked ? Icons.favorite_rounded : Icons.favorite_border_rounded, color: kPink),
                  label: Text('${n.likes}'),
                ),
              ),
            ),
          for (final l in local)
            Card(child: ListTile(leading: const Text('📦', style: TextStyle(fontSize: 24)), title: Text('${l['t']}'), subtitle: Text('روی همین دستگاه • ${ago(l['at'] is int ? l['at'] as int : 0)}'))),
          if ((notes ?? const []).isEmpty && local.isEmpty && notes != null) const EmptyState(Icons.mark_email_unread_rounded, 'هنوز کپسولی این‌جا نیست؛ اولین نفر باش!'),
        ]),
      ),
    );
  }
}

// =====================================================================
//  FocusPage – a calm sky + a timer
// =====================================================================
class FocusPage extends StatefulWidget {
  final WorldPack pack;
  final int minutes;
  const FocusPage({super.key, required this.pack, this.minutes = 25});
  @override
  State<FocusPage> createState() => _FocusPageState();
}

class _FocusPageState extends State<FocusPage> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  late int total = widget.minutes * 60;
  double left = 0, t = 0;
  bool running = false, done = false;
  Duration _last = Duration.zero;

  @override
  void initState() {
    super.initState();
    left = total.toDouble();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _tick(Duration now) {
    final dt = _last == Duration.zero ? 0.016 : ((now - _last).inMicroseconds / 1e6).clamp(0.0, 0.2);
    _last = now;
    setState(() {
      t += dt * (Space.animate.value ? 1 : 0);
      if (running) left -= dt;
    });
    if (left <= 0 && !done) _finish();
  }

  void _toggle() {
    setState(() => running = !running);
    if (running && !_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  Future<void> _finish() async {
    done = true;
    running = false;
    _ticker.stop();
    HapticFeedback.heavyImpact();
    final xp = 10 + widget.minutes ~/ 2;
    await Uni.reward(widget.pack.id, xp, counter: 'focus');
    if (mounted) {
      setState(() {});
      toast(context, 'جلسه‌ی تمرکز تمام شد! +$xp XP 🧘');
    }
  }

  @override
  Widget build(BuildContext context) {
    final acc = widget.pack.theme.glow;
    final mm = (max(0, left) ~/ 60).toString().padLeft(2, '0');
    final ss = (max(0, left).round() % 60).toString().padLeft(2, '0');
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(children: [
        Positioned.fill(child: CustomPaint(painter: WorldScenePainter(pack: widget.pack, t: t, fx: const {'fireflies', 'aurora'}, calm: true))),
        SafeArea(
          child: Column(children: [
            Row(children: [
              IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded, color: _ink)),
              const Text('🧘 حالت تمرکز', style: TextStyle(color: _ink, fontWeight: FontWeight.w900)),
            ]),
            const Spacer(),
            SizedBox(
              width: 220,
              height: 220,
              child: Stack(alignment: Alignment.center, children: [
                SizedBox.expand(child: CircularProgressIndicator(value: 1 - max(0, left) / total, strokeWidth: 8, backgroundColor: Colors.white12, color: acc)),
                Text(done ? '✓' : '$mm:$ss', textDirection: TextDirection.ltr, style: const TextStyle(color: _ink, fontSize: 46, fontWeight: FontWeight.w900)),
              ]),
            ),
            const SizedBox(height: 20),
            Text(done ? 'آفرین! استراحت کوتاه بکن.' : (running ? 'گوشی را کنار بگذار و فقط درس بخوان…' : 'آماده‌ای؟'), style: const TextStyle(color: _soft)),
            const SizedBox(height: 20),
            if (!done)
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: acc, foregroundColor: Colors.black, minimumSize: const Size(200, 52)),
                onPressed: _toggle,
                icon: Icon(running ? Icons.pause_rounded : Icons.play_arrow_rounded),
                label: Text(running ? 'مکث' : 'شروع ${widget.minutes} دقیقه'),
              ),
            const Spacer(flex: 2),
          ]),
        ),
      ]),
    );
  }
}

// =====================================================================
//  Flags · Postcard · Missions · Duel
// =====================================================================
Future<void> showFlagSheet(BuildContext context, WorldPack pack) async {
  final stat = computeWorldStats()[pack.id] ?? const WorldStat(0, 1, '');
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
      final planted = Uni.flags(pack.id);
      final next = [for (var l = 1; l <= stat.level; l++) l].where((l) => !planted.contains(l)).toList();
      return Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('🏳️ پرچم‌های این جهان', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
          const SizedBox(height: 6),
          Text('برای هر سطحی که در این جهان می‌گیری یک پرچم بکار. سطح فعلی: ${stat.level}', style: TextStyle(color: softText(ctx))),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (var l = 1; l <= max(stat.level, 6); l++)
              Chip(
                avatar: Text(planted.contains(l) ? '🏳️' : (l <= stat.level ? '📍' : '🔒')),
                label: Text('سطح $l'),
              ),
          ]),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: next.isEmpty
                ? null
                : () async {
                    final ok = await Uni.plantFlag(pack.id, next.first);
                    if (ok) await Uni.reward(pack.id, 5);
                    setS(() {});
                    if (ctx.mounted) toast(ctx, 'پرچم سطح ${next.first} کاشته شد! +۵ XP');
                  },
            icon: const Icon(Icons.flag_rounded),
            label: Text(next.isEmpty ? 'برای پرچم بعدی سطحت را بالا ببر' : 'کاشت پرچم سطح ${next.first}'),
          ),
        ]),
      );
    }),
  );
}

Future<void> showPostcard(BuildContext context, WorldPack pack) async {
  final w = worldById(pack.id);
  final stat = computeWorldStats()[pack.id] ?? const WorldStat(0, 1, '');
  final name = Store.name.isEmpty ? 'یک مسافر شاوکس' : Store.name;
  final text = '🪐 $name از ${w?.fa ?? pack.id} (${w?.body.en ?? ''})\n'
      'سطح ${stat.level} • ${stat.text}\n'
      '🔥 ${Store.streak} روز پیاپی • ${Store.xp} XP • 🛂 ${Uni.passport.length} جهان • 🏳️ ${Uni.totalFlags} پرچم\n'
      '"${pack.greetingEn}"\n— Shavix';
  await showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(26),
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [pack.theme.sky[0], pack.theme.sky[1], pack.theme.sky[2]]),
          border: Border.all(color: Colors.white24, width: 1.5),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (w != null) SizedBox(width: 110, height: 110, child: BodyThumb(w.body, size: 110)),
          const SizedBox(height: 8),
          Text('کارت‌پستال از ${w?.fa ?? ''}', style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
          const SizedBox(height: 8),
          Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, height: 1.6)),
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Colors.black),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: text));
              await Uni.countToday('postcard');
              if (ctx.mounted) {
                Navigator.pop(ctx);
                toast(context, 'متن کارت‌پستال کپی شد؛ هرجا خواستی بفرست 💌');
              }
            },
            icon: const Icon(Icons.copy_rounded),
            label: const Text('کپی برای فرستادن'),
          ),
        ]),
      ),
    ),
  );
}

Future<void> showMissionsSheet(BuildContext context) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.72,
      maxChildSize: 0.95,
      builder: (ctx, sc) => ValueListenableBuilder<int>(
        valueListenable: Uni.changed,
        builder: (ctx, _, __) {
          final ms = Uni.missionsToday();
          return ListView(controller: sc, padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
            const Text('🎯 مأموریت‌های امروز', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
            const SizedBox(height: 6),
            for (final m in ms) _MissionTile(emoji: m.emoji, fa: m.fa, have: Uni.todayCount(m.counter), goal: m.goal, xp: m.xp, claimed: Uni.missionClaimed(m), onClaim: () => Uni.claimMission(m)),
            const SizedBox(height: 18),
            const Text('🏅 چالش‌های این هفته', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
            const SizedBox(height: 6),
            for (final c in Uni.kChallenges) _MissionTile(emoji: c.emoji, fa: c.fa, have: Uni.weekCount(c.counter), goal: c.goal, xp: c.xp, claimed: Uni.challengeClaimed(c), onClaim: () => Uni.claimChallenge(c)),
            const SizedBox(height: 18),
            Builder(builder: (ctx) {
              final e = Uni.nextEvent;
              final w = worldById(e.worldId);
              return SoftCard(
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Text('🌠', style: TextStyle(fontSize: 30)),
                  title: Text(e.live ? 'همین الان: ${e.fa}' : 'رویداد بعدی: ${e.fa}'),
                  subtitle: Text(e.live ? 'تا ${e.end.hour}:${e.end.minute.toString().padLeft(2, '0')} در ${w?.fa ?? ''}' : 'ساعت ${e.start.hour}:۰۰ ${e.start.day == DateTime.now().day ? 'امشب' : 'فردا شب'} در ${w?.fa ?? ''}'),
                ),
              );
            }),
          ]);
        },
      ),
    ),
  );
}

class _MissionTile extends StatelessWidget {
  final String emoji, fa;
  final int have, goal, xp;
  final bool claimed;
  final Future<bool> Function() onClaim;
  const _MissionTile({required this.emoji, required this.fa, required this.have, required this.goal, required this.xp, required this.claimed, required this.onClaim});
  @override
  Widget build(BuildContext context) {
    final done = have >= goal;
    return Card(
      child: ListTile(
        leading: Text(emoji, style: const TextStyle(fontSize: 26)),
        title: Text(fa),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 6),
          child: ClipRRect(borderRadius: BorderRadius.circular(6), child: LinearProgressIndicator(value: (have / goal).clamp(0.0, 1.0), minHeight: 6)),
        ),
        trailing: claimed
            ? const Icon(Icons.check_circle_rounded, color: kGood)
            : FilledButton(
                onPressed: done
                    ? () async {
                        if (await onClaim() && context.mounted) toast(context, '+$xp XP 🎉');
                      }
                    : null,
                child: Text(done ? 'دریافت $xp' : '$have/$goal'),
              ),
      ),
    );
  }
}

/// Duel: against your own ghost or a traveller of this world.
Future<void> showDuelSheet(BuildContext context, WorldPack pack) async {
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('⚔️ دوئل', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
        const SizedBox(height: 6),
        Text('هر دو نفر همان ۷ سؤال را جواب می‌دهند؛ نتیجه بعد از بازی هر دو مقایسه می‌شود.', style: TextStyle(color: softText(ctx), height: 1.6)),
        const SizedBox(height: 12),
        FilledButton.tonalIcon(
          onPressed: () {
            Navigator.pop(ctx);
            push(context, QuizPage(pack: pack, mode: 'ghost', title: 'مسابقه با شبح'));
          },
          icon: const Text('👻'),
          label: const Text('مسابقه با شبح خودم'),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: () async {
            Navigator.pop(ctx);
            final t = await pickTraveller(context, pack.id, title: 'با چه کسی دوئل می‌کنی؟');
            if (t == null || !context.mounted) return;
            await startDuel(context, pack, t.user, t.name);
          },
          icon: const Icon(Icons.sports_kabaddi_rounded),
          label: const Text('دوئل با یک هم‌سفر'),
        ),
      ]),
    ),
  );
}

/// Plays first, then sends the challenge with the same seed.
Future<void> startDuel(BuildContext context, WorldPack pack, String userId, String name) async {
  final seed = Random().nextInt(900000) + 1000;
  var mine = -1;
  await push(context, QuizPage(pack: pack, mode: 'duel', title: 'دوئل با $name', seed: seed, onScore: (s) async {
    mine = s;
  }));
  if (mine < 0 || !context.mounted) return;
  try {
    await Social.request(userId, 'duel', pack.id, note: 'امتیاز من: $mine', payload: {'seed': seed, 'score': mine});
    await Uni.countWeek('duel');
    if (context.mounted) toast(context, 'دعوت دوئل برای $name رفت ⚔️ نتیجه بعد از بازی او می‌آید.');
  } catch (e) {
    if (context.mounted) toast(context, Social.errorFa(e));
  }
}

/// Bodies used for the texture warm-up of a world.
List<Body> bodiesOf(WorldPack pack) => [for (final id in pack.theme.skyBodies) Cosmos.body(id)];

/// For the countdown labels.
String two(int n) => n.toString().padLeft(2, '0');

