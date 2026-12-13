import 'dart:math';
import 'package:flutter/material.dart';
import '../core/match.dart';
import '../core/store.dart';
import '../ui/common.dart';
import 'series_data.dart';
import 'series_player.dart';

// =====================================================================
//  آزمون کلیپ: comprehension MCQ, vocabulary MCQ, listening cloze
//  (plays the exact moment of the clip), true/false, ordering and
//  dictation. Subtitles are hidden while the exam runs. Also the
//  «آزمون جامع فصل» (season exam) built from many clips without video.
// =====================================================================

class TvQ {
  final String kind; // mcq | vmcq | cloze | tf | order | dict
  final TvClip clip;
  final TvMcq? mcq;
  final TvSeg? seg;
  final TvTf? tf;
  final TvOrder? order;
  TvQ(this.kind, this.clip, {this.mcq, this.seg, this.tf, this.order});

  String get label => const {
        'mcq': 'درک مطلب',
        'vmcq': 'واژگان',
        'cloze': 'جای خالی شنیداری',
        'tf': 'درست یا نادرست',
        'order': 'ترتیب جمله‌ها',
        'dict': 'دیکته',
      }[kind]!;
  bool get needsVideo => kind == 'cloze' || kind == 'dict' || kind == 'order';
}

List<TvQ> clipExam(TvClip c) => [
      for (final m in c.exam.comprehension) TvQ('mcq', c, mcq: m),
      for (final m in c.exam.vocabulary) TvQ('vmcq', c, mcq: m),
      for (final s in c.exam.cloze) TvQ('cloze', c, seg: s),
      for (final t in c.exam.trueFalse) TvQ('tf', c, tf: t),
      if (c.exam.ordering != null && c.exam.ordering!.items.length >= 2) TvQ('order', c, order: c.exam.ordering),
      for (final s in c.exam.dictation) TvQ('dict', c, seg: s),
    ];

/// Season exam: questions that do not need the video, from [clips].
List<TvQ> seasonExam(List<TvClip> clips, {int n = 20}) {
  final r = Random();
  final all = <TvQ>[
    for (final c in clips) ...[
      for (final m in c.exam.comprehension) TvQ('mcq', c, mcq: m),
      for (final m in c.exam.vocabulary) TvQ('vmcq', c, mcq: m),
      for (final t in c.exam.trueFalse) TvQ('tf', c, tf: t),
    ]
  ]..shuffle(r);
  return all.take(n).toList();
}

class TvExamRunner extends StatefulWidget {
  final List<TvQ> questions;
  final TvPlayer? player;
  final String title;
  final String? progressKey; // clip key to save the best score
  final VoidCallback? onExit;
  const TvExamRunner({super.key, required this.questions, this.player, this.title = 'آزمون', this.progressKey, this.onExit});
  @override
  State<TvExamRunner> createState() => _TvExamRunnerState();
}

class _TvExamRunnerState extends State<TvExamRunner> {
  int i = 0;
  bool checked = false;
  bool ok = false;
  int? pick;
  final input = TextEditingController();
  List<String> ordered = [];
  late List<String> orderPool;
  final results = <bool>[];
  final given = <String>[];
  bool finished = false;
  double dictScore = 0;

  TvQ get q => widget.questions[i];

  @override
  void initState() {
    super.initState();
    if (widget.questions.isEmpty) return;
    widget.player?.setExamLock(true);
    _prepare();
  }

  @override
  void dispose() {
    final p = widget.player;
    if (p != null) Future.microtask(() => p.setExamLock(false));
    input.dispose();
    super.dispose();
  }

  void _prepare() {
    checked = false;
    ok = false;
    pick = null;
    input.clear();
    ordered = [];
    orderPool = q.order == null ? [] : List<String>.from(q.order!.items);
    WidgetsBinding.instance.addPostFrameCallback((_) => _autoPlay());
  }

  void _autoPlay() {
    final p = widget.player;
    if (p == null || !mounted) return;
    final s = q.seg;
    if (s != null && (q.kind == 'cloze' || q.kind == 'dict')) p.playSegment(s.start, s.end);
  }

  void _playOrder() {
    final p = widget.player;
    final o = q.order;
    if (p == null || o == null) return;
    // play the whole stretch that contains the sentences
    var a = 1e9, b = 0.0;
    for (final t in o.items) {
      for (final l in q.clip.lines) {
        if (l.en == t) {
          a = min(a, l.start);
          b = max(b, l.end);
        }
      }
    }
    if (a < b) p.playSegment(a, b);
  }

  void _check() {
    var r = false;
    var g = '';
    switch (q.kind) {
      case 'mcq':
      case 'vmcq':
        if (pick == null) return;
        r = pick == q.mcq!.answer;
        g = q.mcq!.options[pick!];
        break;
      case 'tf':
        if (pick == null) return;
        r = (pick == 0) == q.tf!.answer;
        g = pick == 0 ? 'True' : 'False';
        break;
      case 'cloze':
        if (input.text.trim().isEmpty) return;
        final a = TextMatch.normalize(input.text), b = TextMatch.normalize(q.seg!.answer);
        r = a == b || (b.length > 4 && TextMatch.levenshtein(a, b) <= 1);
        g = input.text.trim();
        break;
      case 'dict':
        if (input.text.trim().isEmpty) return;
        dictScore = TextMatch.alignScore(q.seg!.answer, input.text);
        r = dictScore >= 0.8;
        g = input.text.trim();
        break;
      case 'order':
        if (orderPool.isNotEmpty) return;
        r = ordered.join('|') == q.order!.correct.join('|');
        g = ordered.join(' / ');
        break;
    }
    setState(() {
      checked = true;
      ok = r;
    });
    results.add(r);
    given.add(g);
  }

  Future<void> _next() async {
    if (i + 1 < widget.questions.length) {
      setState(() {
        i++;
        _prepare();
      });
      return;
    }
    final correct = results.where((e) => e).length;
    final pct = (correct * 100 / max(1, results.length)).round();
    final k = widget.progressKey;
    final firstPass = k != null && !TvProgress.has(k, 'exam') && pct >= 70;
    if (k != null) TvProgress.saveExam(k, pct);
    widget.player?.setExamLock(false);
    setState(() => finished = true);
    await showResult(context,
        correct: correct,
        total: results.length,
        skill: 'exam',
        note: pct >= 70 ? (firstPass ? 'نشان «آزمون» این صحنه را گرفتی 🏅' : 'آفرین! نمره قبولی') : 'برای گرفتن نشان، حداقل ۷۰٪ لازم است. دوباره صحنه را ببین و امتحان کن.');
  }

  @override
  Widget build(BuildContext context) {
    if (widget.questions.isEmpty) return const EmptyState(Icons.quiz_rounded, 'برای این بخش هنوز سؤالی ثبت نشده است');
    if (finished) return _review(context);
    final total = widget.questions.length;
    return ListView(padding: const EdgeInsets.fromLTRB(14, 8, 14, 90), children: [
      Row(children: [
        Pill('${q.label}', color: kBrand),
        const SizedBox(width: 8),
        Text('سؤال ${i + 1} از $total', style: TextStyle(color: softText(context), fontWeight: FontWeight.w700)),
        const Spacer(),
        if (widget.onExit != null) TextButton(onPressed: widget.onExit, child: const Text('خروج')),
      ]),
      const SizedBox(height: 6),
      ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: LinearProgressIndicator(value: (i + (checked ? 1 : 0)) / total, minHeight: 7),
      ),
      if (widget.player == null) ...[
        const SizedBox(height: 6),
        Text('از صحنه ${q.clip.number}: ${q.clip.titleFa}', style: TextStyle(color: softText(context), fontSize: 12.5)),
      ],
      const SizedBox(height: 10),
      SoftCard(child: _body(context)),
      const SizedBox(height: 8),
      if (checked) _feedback(context),
      const SizedBox(height: 8),
      FilledButton(
        onPressed: checked ? _next : _check,
        style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
        child: Text(checked ? (i + 1 < total ? 'ادامه' : 'پایان و نمره') : 'بررسی', style: const TextStyle(fontSize: 16)),
      ),
    ]);
  }

  Widget _playBtn(VoidCallback f, String t) => Align(
        alignment: AlignmentDirectional.centerStart,
        child: OutlinedButton.icon(onPressed: f, icon: const Icon(Icons.play_circle_rounded), label: Text(t)),
      );

  Widget _options(BuildContext context, List<String> opts, int? answer, {bool en = true}) => Column(children: [
        for (var k = 0; k < opts.length; k++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Pressable(
              onTap: checked ? null : () => setState(() => pick = k),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                decoration: BoxDecoration(
                  color: checked && k == answer
                      ? kGood.withAlpha(45)
                      : (checked && k == pick ? kBad.withAlpha(45) : (pick == k ? themedColor(context, kBrand).withAlpha(36) : cardColor(context))),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                      color: checked && k == answer ? kGood : (pick == k ? themedColor(context, kBrand) : softText(context).withAlpha(50)), width: pick == k ? 2 : 1),
                ),
                child: Row(children: [
                  CircleAvatar(
                    radius: 13,
                    backgroundColor: themedColor(context, kBrand).withAlpha(pick == k ? 255 : 30),
                    child: Text('ABCD'[k % 4], style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: pick == k ? Colors.white : themedColor(context, kBrand))),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: en ? En(opts[k], style: const TextStyle(fontWeight: FontWeight.w700)) : Text(opts[k], style: const TextStyle(fontWeight: FontWeight.w700))),
                ]),
              ),
            ),
          ),
      ]);

  Widget _body(BuildContext context) {
    switch (q.kind) {
      case 'mcq':
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          En(q.mcq!.q, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          if (q.mcq!.qFa.isNotEmpty) Text(q.mcq!.qFa, style: TextStyle(color: softText(context))),
          const SizedBox(height: 8),
          _options(context, q.mcq!.options, q.mcq!.answer),
        ]);
      case 'vmcq':
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          En(q.mcq!.q, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          _options(context, q.mcq!.options, q.mcq!.answer),
        ]);
      case 'tf':
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          En(q.tf!.s, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          _options(context, const ['True — درست', 'False — نادرست'], q.tf!.answer ? 0 : 1),
        ]);
      case 'cloze':
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('این بخش از صحنه را گوش کن و کلمه گمشده را بنویس:', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          if (widget.player != null) _playBtn(() => widget.player!.playSegment(q.seg!.start, q.seg!.end), 'پخش دوباره'),
          const SizedBox(height: 6),
          En(q.seg!.sentence, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, height: 1.6)),
          const SizedBox(height: 8),
          TextField(
            controller: input,
            enabled: !checked,
            textDirection: TextDirection.ltr,
            textAlign: TextAlign.center,
            decoration: const InputDecoration(hintText: 'missing word'),
            onSubmitted: (_) {
              if (!checked) _check();
            },
          ),
        ]);
      case 'dict':
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('دیکته: جمله را بشنو و کامل بنویس.', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          if (widget.player != null) _playBtn(() => widget.player!.playSegment(q.seg!.start, q.seg!.end), 'پخش دوباره'),
          const SizedBox(height: 8),
          TextField(
            controller: input,
            enabled: !checked,
            minLines: 2,
            maxLines: 4,
            textDirection: TextDirection.ltr,
            decoration: const InputDecoration(hintText: 'Type what you hear…'),
          ),
        ]);
      case 'order':
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(q.order!.instructionFa, style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          if (widget.player != null) _playBtn(_playOrder, 'پخش این بخش از صحنه'),
          const SizedBox(height: 8),
          for (var k = 0; k < ordered.length; k++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Pressable(
                onTap: checked
                    ? null
                    : () => setState(() {
                          orderPool.add(ordered[k]);
                          ordered.removeAt(k);
                        }),
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: themedColor(context, kBrand).withAlpha(30), borderRadius: BorderRadius.circular(12)),
                  child: Row(children: [
                    CircleAvatar(radius: 12, backgroundColor: themedColor(context, kBrand), child: Text('${k + 1}', style: const TextStyle(color: Colors.white, fontSize: 12))),
                    const SizedBox(width: 8),
                    Expanded(child: En(ordered[k], style: const TextStyle(fontWeight: FontWeight.w700))),
                  ]),
                ),
              ),
            ),
          if (orderPool.isNotEmpty) ...[
            const Divider(),
            Text('به ترتیب شنیدن، روی جمله‌ها بزن:', style: TextStyle(color: softText(context), fontSize: 12.5)),
            for (final t in List<String>.from(orderPool))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Pressable(
                  onTap: () => setState(() {
                    orderPool.remove(t);
                    ordered.add(t);
                  }),
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: cardColor(context), borderRadius: BorderRadius.circular(12), border: Border.all(color: softText(context).withAlpha(50))),
                    child: En(t),
                  ),
                ),
              ),
          ],
        ]);
    }
    return const SizedBox.shrink();
  }

  Widget _feedback(BuildContext context) {
    String? right;
    String? why;
    switch (q.kind) {
      case 'mcq':
      case 'vmcq':
        right = q.mcq!.options[q.mcq!.answer];
        why = q.mcq!.explain;
        break;
      case 'tf':
        right = q.tf!.answer ? 'True' : 'False';
        why = q.tf!.fa;
        break;
      case 'cloze':
        right = q.seg!.full;
        why = q.seg!.fa;
        break;
      case 'dict':
        right = q.seg!.answer;
        why = '${q.seg!.fa}\nدقت تو: ${(dictScore * 100).round()}٪ (برای قبولی ۸۰٪)';
        break;
      case 'order':
        right = q.order!.correct.join('\n');
        break;
    }
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: (ok ? kGood : kBad).withAlpha(30), borderRadius: BorderRadius.circular(16), border: Border.all(color: (ok ? kGood : kBad).withAlpha(120))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(ok ? '✅ درست!' : '❌ پاسخ درست:', style: TextStyle(fontWeight: FontWeight.w900, color: ok ? kGood : kBad, fontSize: 16)),
        if (!ok && right != null) En(right, style: const TextStyle(fontWeight: FontWeight.w800)),
        if (q.kind == 'dict') ...[
          const SizedBox(height: 6),
          WordDiff(TextMatch.words(q.seg!.answer), TextMatch.align(q.seg!.answer, input.text)),
        ],
        if (why != null && why.isNotEmpty) ...[const SizedBox(height: 4), Text(why, style: TextStyle(color: softText(context), height: 1.6))],
      ]),
    );
  }

  Widget _review(BuildContext context) {
    final correct = results.where((e) => e).length;
    final pct = (correct * 100 / max(1, results.length)).round();
    return ListView(padding: const EdgeInsets.fromLTRB(14, 8, 14, 90), children: [
      GradientBox(
        colors: pct >= 70 ? kMint : kSunset,
        child: Row(children: [
          ProgressRing(
            value: pct / 100,
            size: 80,
            colors: const [Colors.white, Color(0xFFFFE08A)],
            child: Text('$pct٪', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 18)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(pct >= 70 ? 'قبول شدی! 🏅' : 'یک بار دیگر!', style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900)),
              Text('$correct از ${results.length} پاسخ درست', style: const TextStyle(color: Colors.white70)),
            ]),
          ),
        ]),
      ),
      const SectionTitle('مرور پاسخ‌ها'),
      for (var k = 0; k < results.length; k++)
        SoftCard(
          padding: const EdgeInsets.all(12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(results[k] ? Icons.check_circle_rounded : Icons.cancel_rounded, color: results[k] ? kGood : kBad),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('${k + 1}. ${widget.questions[k].label}', style: const TextStyle(fontWeight: FontWeight.w800)),
                En(_qText(widget.questions[k]), style: TextStyle(color: softText(context), fontSize: 13)),
                if (!results[k]) En('پاسخ تو: ${given[k]}', style: const TextStyle(color: kBad, fontSize: 13)),
                if (!results[k]) En('درست: ${_answer(widget.questions[k])}', style: const TextStyle(color: kGood, fontSize: 13, fontWeight: FontWeight.w700)),
              ]),
            ),
          ]),
        ),
      const SizedBox(height: 8),
      FilledButton.icon(
        onPressed: () => setState(() {
          finished = false;
          i = 0;
          results.clear();
          given.clear();
          widget.player?.setExamLock(true);
          _prepare();
        }),
        icon: const Icon(Icons.refresh_rounded),
        label: const Text('آزمون دوباره'),
      ),
      if (widget.onExit != null) TextButton(onPressed: widget.onExit, child: const Text('بازگشت')),
    ]);
  }

  static String _qText(TvQ q) {
    switch (q.kind) {
      case 'mcq':
      case 'vmcq':
        return q.mcq!.q;
      case 'tf':
        return q.tf!.s;
      case 'cloze':
        return q.seg!.sentence;
      case 'dict':
        return '(dictation)';
      case 'order':
        return '(ordering)';
    }
    return '';
  }

  static String _answer(TvQ q) {
    switch (q.kind) {
      case 'mcq':
      case 'vmcq':
        return q.mcq!.options[q.mcq!.answer];
      case 'tf':
        return q.tf!.answer ? 'True' : 'False';
      case 'cloze':
        return q.seg!.answer;
      case 'dict':
        return q.seg!.answer;
      case 'order':
        return q.order!.correct.join(' / ');
    }
    return '';
  }
}

/// Exam tab of the clip page: intro card -> runner.
class TvExamTab extends StatefulWidget {
  final TvPlayer player;
  const TvExamTab({super.key, required this.player});
  @override
  State<TvExamTab> createState() => _TvExamTabState();
}

class _TvExamTabState extends State<TvExamTab> with AutomaticKeepAliveClientMixin {
  bool running = false;
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final c = widget.player.clip;
    final qs = clipExam(c);
    if (running) {
      return TvExamRunner(
        questions: qs,
        player: widget.player,
        progressKey: c.key,
        title: 'آزمون صحنه ${c.number}',
        onExit: () => setState(() => running = false),
      );
    }
    final best = TvProgress.examBest(c.key);
    final kinds = <String, int>{};
    for (final q in qs) {
      kinds[q.label] = (kinds[q.label] ?? 0) + 1;
    }
    return ListView(padding: const EdgeInsets.fromLTRB(14, 8, 14, 90), children: [
      GradientBox(
        colors: const [Color(0xFF12B5A6), Color(0xFF6C4DFF)],
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('📝 آزمون صحنه', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900)),
          const SizedBox(height: 4),
          Text('${qs.length} سؤال • بهترین نمره: ${best == 0 ? '—' : '$best٪'}', style: const TextStyle(color: Colors.white70)),
          const SizedBox(height: 10),
          Wrap(spacing: 6, runSpacing: 6, children: [for (final e in kinds.entries) Pill('${e.key} × ${e.value}', color: Colors.white24)]),
          const SizedBox(height: 12),
          FilledButton.tonalIcon(onPressed: () => setState(() => running = true), icon: const Icon(Icons.play_arrow_rounded), label: const Text('شروع آزمون')),
        ]),
      ),
      const InfoBox('در طول آزمون زیرنویس فیلم پنهان می‌شود. سؤال‌های شنیداری همان لحظه از صحنه را خودکار پخش می‌کنند. با ۷۰٪ نشان «آزمون» این صحنه را می‌گیری.',
          icon: Icons.info_outline_rounded, color: kSky),
      if (Store.p.getBool('tv_exam_tip') != true)
        const InfoBox('پیشنهاد: اول صحنه را با زیرنویس دوزبانه ببین، بعد فقط انگلیسی، و در آخر آزمون بده.', icon: Icons.tips_and_updates_rounded),
    ]);
  }
}
