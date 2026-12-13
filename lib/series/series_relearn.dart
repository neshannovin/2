import 'dart:math';
import 'package:flutter/material.dart';
import '../core/match.dart';
import '../core/store.dart';
import '../core/voice.dart';
import '../ui/common.dart';
import 'series_data.dart';

// =====================================================================
//  v2.8 — «مسیر علمی»: Pretesting + Successive Relearning
//
//  1) TvPretestBanner / sheet  – «پیش‌آزمون ۶۰ ثانیه‌ای» before the first
//     watch: guess 4 key words, get instant corrective feedback
//     (pretesting effect / errorful generation).
//  2) TvRelearn + TvRelearnPage – «بازآموزی پیاپی» (successive relearning,
//     Rawson & Dunlosky): typed recall from memory until a criterion is met
//     (3 correct recalls in the first session, 1 in every later session),
//     repeated in spaced sessions after 1 → 3 → 7 → 21 days.
//  3) TvRelearnCard – the lobby card with today's due items.
// =====================================================================

Map<String, dynamic> _mm(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
int _ii(dynamic v) => v is num ? v.toInt() : (int.tryParse('$v') ?? 0);

class RlItem {
  final String key;
  final Map<String, dynamic> m;
  RlItem(this.key, this.m);
  String get word => '${m['w'] ?? ''}';
  String get fa => '${m['fa'] ?? ''}';
  String get def => '${m['def'] ?? ''}';
  String get ex => '${m['ex'] ?? ''}';
  String get title => '${m['title'] ?? ''}';
  int get stage => _ii(m['st']);
  int get due => _ii(m['due']);
  bool get isNew => stage == 0;
}

class TvRelearn {
  /// Rawson & Dunlosky (2011): 3 correct recalls first, then relearn to 1 correct recall.
  static const initialCriterion = 3;
  static const relearnCriterion = 1;

  /// Days until the next relearning session after finishing stage 0, 1, 2, 3.
  static const gaps = [1, 3, 7, 21];
  static const doneStage = 4;
  static const maxPerSession = 16;
  static const maxNewPerSession = 8;

  static final ValueNotifier<int> changed = ValueNotifier<int>(0);

  static Map<String, dynamic> _all() => Store.jmap('tv_rl');
  static void _save(Map<String, dynamic> m) {
    Store.setJmap('tv_rl', m);
    Future.microtask(() => changed.value++);
  }

  static List<RlItem> items() => [for (final e in _all().entries) RlItem(e.key, _mm(e.value))];

  static bool enrolled(TvClip c) => Store.p.getBool('tv_rl_in_${c.key}') ?? false;

  /// Adds the key words of a clip to the relearning schedule (due today).
  static int enroll(TvClip c) {
    final all = _all();
    var n = 0;
    for (final w in c.words) {
      final head = w.head.trim();
      if (head.isEmpty) continue;
      final k = '${c.key}|${head.toLowerCase()}';
      if (all.containsKey(k)) continue;
      all[k] = {
        'w': head,
        'fa': w.fa,
        'def': w.def,
        'ex': w.ex,
        'clip': c.key,
        'title': c.titleFa,
        'st': 0,
        'due': Store.today(),
        'sess': 0,
        'err': 0,
      };
      n++;
    }
    Store.p.setBool('tv_rl_in_${c.key}', true);
    _save(all);
    return n;
  }

  /// Every clip that was watched (badge) joins the schedule automatically.
  static void syncWatched(List<TvClip> clips) {
    var any = false;
    for (final c in clips) {
      if (!enrolled(c) && TvProgress.has(c.key, 'watch')) {
        enroll(c);
        any = true;
      }
    }
    if (any) Future.microtask(() => changed.value++);
  }

  static List<RlItem> due() {
    final t = Store.today();
    final all = items().where((i) => i.stage < doneStage && i.due <= t).toList();
    final old = all.where((i) => !i.isNew).toList()..sort((a, b) => a.due.compareTo(b.due));
    final fresh = all.where((i) => i.isNew).take(maxNewPerSession).toList();
    return [...old, ...fresh].take(maxPerSession).toList();
  }

  static int dueCount() => due().length;
  static int mastered() => items().where((i) => i.stage >= doneStage).length;
  static int total() => items().length;

  /// Days until the next session (0 = today, -1 = nothing scheduled).
  static int nextIn() {
    final t = Store.today();
    final open = items().where((i) => i.stage < doneStage).toList();
    if (open.isEmpty) return -1;
    return max(0, open.map((i) => i.due).reduce(min) - t);
  }

  /// Called when an item reached its criterion in today's session.
  static void complete(String key, {required int errors}) {
    final all = _all();
    final m = _mm(all[key]);
    if (m.isEmpty) return;
    final st = _ii(m['st']);
    final next = min(doneStage, st + 1);
    // many errors -> keep the shorter gap of the previous step (relearn sooner)
    final g = errors >= 2 ? gaps[max(0, st - 1)] : gaps[min(st, gaps.length - 1)];
    m['st'] = next;
    m['due'] = Store.today() + g;
    m['sess'] = _ii(m['sess']) + 1;
    m['err'] = _ii(m['err']) + errors;
    m['last'] = Store.today();
    all[key] = m;
    _save(all);
  }

  static void reset(String key) {
    final all = _all();
    final m = _mm(all[key]);
    if (m.isEmpty) return;
    m['st'] = 0;
    m['due'] = Store.today();
    all[key] = m;
    _save(all);
  }

  /// Words the learner has clearly mastered (used by the fading subtitles).
  static Set<String> masteredWords() => {
        for (final i in items())
          if (i.stage >= 2) i.word.toLowerCase()
      };

  static String stageFa(int st) => const ['تازه', 'روز ۱', 'روز ۳', 'روز ۷', 'تسلط کامل'][st.clamp(0, 4)];
}

// ------------------------------------------------------------------ info

Future<void> showRelearnInfo(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              const Text('🧠 مسیر علمی شاویکس', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
              const SizedBox(height: 8),
              Text(
                'این بخش بر پایه دو یافته پژوهشی قوی ساخته شده است:\n\n'
                '۱) اثر پیش‌آزمون (Pretesting): اگر قبل از تماشا معنی چند واژه را حدس بزنی — حتی اگر اشتباه کنی — و بلافاصله جواب درست را ببینی، بهتر از وقتی یاد می‌گیری که فقط بخوانی.\n\n'
                '۲) بازآموزی پیاپی (Successive Relearning): واژه‌ها را از حافظه بازیابی می‌کنی تا به معیار برسی (جلسه اول ۳ بار درست، جلسه‌های بعد ۱ بار درست) و این کار را در جلسه‌های فاصله‌دار تکرار می‌کنی: ۱ روز، ۳ روز، ۷ روز و ۲۱ روز بعد. این روش، تمرین بازیابی و تکرار فاصله‌دار را با هم ترکیب می‌کند.\n\n'
                'نکته: پاسخ را تایپ کن، نه انتخاب. یادآوری فعال از حافظه، مؤثرترین بخش این روش است.',
                style: TextStyle(height: 1.8, color: softText(c)),
              ),
              const SizedBox(height: 12),
              Align(alignment: AlignmentDirectional.centerEnd, child: FilledButton(onPressed: () => Navigator.pop(c), child: const Text('فهمیدم'))),
            ]),
          ),
        ),
      ),
    );

// ------------------------------------------------------------------ lobby card

class TvRelearnCard extends StatelessWidget {
  const TvRelearnCard({super.key});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
        valueListenable: TvRelearn.changed,
        builder: (context, _, __) {
          final due = TvRelearn.dueCount();
          final total = TvRelearn.total();
          final done = TvRelearn.mastered();
          final next = TvRelearn.nextIn();
          final sub = total == 0
              ? 'قبل از تماشای هر صحنه پیش‌آزمون بده؛ واژه‌هایش خودکار وارد برنامه بازآموزی می‌شوند'
              : (due > 0 ? '$due مورد برای جلسه امروز آماده است' : (next > 0 ? 'جلسه بعدی $next روز دیگر' : 'همه موارد به تسلط رسیده‌اند 🎉'));
          return GradientBox(
            colors: themed(context, kNight),
            onTap: () => due > 0 ? push(context, const TvRelearnPage()) : showRelearnInfo(context),
            child: Row(children: [
              const Text('🧠', style: TextStyle(fontSize: 38)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('بازآموزی پیاپی (مسیر علمی)', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900)),
                  Text(sub, style: const TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.5)),
                  if (total > 0) ...[
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(value: total == 0 ? 0 : done / total, minHeight: 5, backgroundColor: Colors.white24, color: const Color(0xFFFFD25A)),
                    ),
                    const SizedBox(height: 3),
                    Text('$done از $total واژه به تسلط کامل رسیده', style: const TextStyle(color: Colors.white60, fontSize: 11)),
                  ],
                ]),
              ),
              IconButton(onPressed: () => showRelearnInfo(context), icon: const Icon(Icons.info_outline_rounded, color: Colors.white70)),
              if (due > 0) Pill('$due', color: Colors.white24),
            ]),
          );
        },
      );
}

// ------------------------------------------------------------------ session

class _RlCard {
  final RlItem item;
  int need;
  int errors = 0;
  _RlCard(this.item) : need = item.isNew ? TvRelearn.initialCriterion : TvRelearn.relearnCriterion;
}

class TvRelearnPage extends StatefulWidget {
  const TvRelearnPage({super.key});
  @override
  State<TvRelearnPage> createState() => _TvRelearnPageState();
}

class _TvRelearnPageState extends State<TvRelearnPage> {
  late final List<_RlCard> queue;
  late final int startCount;
  final ctl = TextEditingController();
  final focus = FocusNode();
  bool? right;
  bool hint = false;
  int trials = 0, correct = 0, finished = 0;

  @override
  void initState() {
    super.initState();
    queue = [for (final i in TvRelearn.due()) _RlCard(i)];
    startCount = queue.length;
  }

  @override
  void dispose() {
    ctl.dispose();
    focus.dispose();
    Voice.stop();
    super.dispose();
  }

  String _norm(String s) => TextMatch.normalize(s);

  bool _ok(String typed, String target) {
    final a = _norm(typed), b = _norm(target);
    if (a.isEmpty) return false;
    if (a == b || TextMatch.close(a, b)) return true;
    return b.contains(' ') && TextMatch.similarity(a, b) >= 0.85;
  }

  /// The example sentence with the target word(s) blanked.
  String _cloze(RlItem i) {
    final ex = i.ex;
    final first = i.word.split(' ').first.toLowerCase();
    if (first.length < 2) return ex;
    final stem = first.length > 4 ? first.substring(0, first.length - 1) : first;
    final re = RegExp('\\b${RegExp.escape(stem)}[a-z\']*', caseSensitive: false);
    return ex.replaceFirst(re, '_____');
  }

  void _check({bool giveUp = false}) {
    if (queue.isEmpty || right != null) return;
    final card = queue.first;
    final ok = !giveUp && _ok(ctl.text, card.item.word);
    trials++;
    setState(() {
      right = ok;
      if (ok) {
        correct++;
        card.need--;
      } else {
        card.errors++;
      }
    });
    if (ok) Store.addXp(2, skill: 'vocab');
    Voice.say(card.item.word);
  }

  void _next() {
    if (queue.isEmpty) return;
    final card = queue.removeAt(0);
    if (card.need > 0) {
      // not at criterion yet: comes back a few cards later
      queue.insert(min(queue.length, 3), card);
    } else {
      TvRelearn.complete(card.item.key, errors: card.errors);
      finished++;
    }
    ctl.clear();
    setState(() {
      right = null;
      hint = false;
    });
    if (queue.isEmpty) {
      Store.addXp(10, skill: 'vocab');
    } else {
      focus.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('بازآموزی پیاپی 🧠'), actions: [IconButton(onPressed: () => showRelearnInfo(context), icon: const Icon(Icons.info_outline_rounded))]),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: queue.isEmpty ? _summary(context) : _card(context, queue.first),
          ),
        ),
      ),
    );
  }

  Widget _summary(BuildContext context) => ListView(padding: const EdgeInsets.all(20), children: [
        const SizedBox(height: 20),
        const Center(child: Text('🎉', style: TextStyle(fontSize: 64))),
        const SizedBox(height: 8),
        Center(child: Text(startCount == 0 ? 'برای امروز چیزی نمانده!' : 'جلسه امروز تمام شد!', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900))),
        const SizedBox(height: 8),
        if (startCount > 0)
          Center(
            child: Text('$finished واژه به معیار رسید • $correct پاسخ درست از $trials تلاش',
                style: TextStyle(color: softText(context)), textAlign: TextAlign.center),
          ),
        const SizedBox(height: 14),
        SoftCard(
          child: Text(
            TvRelearn.nextIn() >= 0
                ? 'هر واژه حالا در زمان مناسب دوباره سراغت می‌آید (۱ ← ۳ ← ۷ ← ۲۱ روز). جلسه بعدی: ${TvRelearn.nextIn() == 0 ? 'امروز' : '${TvRelearn.nextIn()} روز دیگر'}.'
                : 'همه واژه‌ها به تسلط کامل رسیده‌اند. صحنه‌های تازه ببین تا واژه‌های جدید اضافه شوند.',
            style: const TextStyle(height: 1.8),
          ),
        ),
        const SizedBox(height: 14),
        FilledButton.icon(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.check_rounded), label: const Text('بازگشت به سینما')),
      ]);

  Widget _card(BuildContext context, _RlCard card) {
    final i = card.item;
    final cloze = _cloze(i);
    final crit = i.isNew ? TvRelearn.initialCriterion : TvRelearn.relearnCriterion;
    final doneNow = finished / max(1, startCount);
    return ListView(padding: const EdgeInsets.all(16), children: [
      Row(children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(value: doneNow, minHeight: 8),
          ),
        ),
        const SizedBox(width: 10),
        Text('$finished/$startCount', style: const TextStyle(fontWeight: FontWeight.w900)),
      ]),
      const SizedBox(height: 10),
      Wrap(spacing: 6, runSpacing: 6, children: [
        Pill(i.isNew ? 'جلسه اول' : 'بازآموزی • ${TvRelearn.stageFa(i.stage)}', color: themedColor(context, kBrand)),
        Pill('معیار: ${crit - card.need}/$crit', color: kTeal),
        if (card.errors > 0) Pill('خطا: ${card.errors}', color: kBad),
        Pill(i.title, color: kSky),
      ]),
      const SizedBox(height: 14),
      SoftCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('این واژه چیست؟ از حافظه بنویس', style: TextStyle(color: softText(context), fontSize: 12.5)),
          const SizedBox(height: 6),
          Text(i.fa, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
          if (i.def.isNotEmpty) ...[
            const SizedBox(height: 4),
            En(i.def, style: TextStyle(color: softText(context), fontSize: 13.5)),
          ],
          if (cloze.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: themedColor(context, kBrand).withAlpha(18), borderRadius: BorderRadius.circular(12)),
              child: En('“$cloze”', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, height: 1.5)),
            ),
          ],
          if (hint && right == null) ...[
            const SizedBox(height: 8),
            Text('راهنما: با «${i.word.substring(0, min(2, i.word.length))}» شروع می‌شود • ${i.word.length} حرف',
                style: TextStyle(color: themedColor(context, kOrange), fontWeight: FontWeight.w800)),
          ],
        ]),
      ),
      const SizedBox(height: 12),
      Directionality(
        textDirection: TextDirection.ltr,
        child: TextField(
          controller: ctl,
          focusNode: focus,
          autofocus: true,
          enabled: right == null,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => right == null ? _check() : _next(),
          decoration: InputDecoration(
            hintText: 'type the English word…',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
            prefixIcon: const Icon(Icons.keyboard_rounded),
          ),
        ),
      ),
      const SizedBox(height: 10),
      if (right == null)
        Row(children: [
          Expanded(child: FilledButton.icon(onPressed: _check, icon: const Icon(Icons.check_rounded), label: const Text('بررسی'))),
          const SizedBox(width: 8),
          OutlinedButton(onPressed: hint ? null : () => setState(() => hint = true), child: const Text('راهنما')),
          const SizedBox(width: 8),
          TextButton(onPressed: () => _check(giveUp: true), child: const Text('نمی‌دانم')),
        ])
      else ...[
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: (right! ? kGood : kBad).withAlpha(30), borderRadius: BorderRadius.circular(14), border: Border.all(color: (right! ? kGood : kBad).withAlpha(120))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(right! ? (card.need > 0 ? 'درست! برای رسیدن به معیار ${card.need} بار دیگر می‌آید' : 'درست! به معیار رسید ✅') : 'جواب درست:',
                style: TextStyle(fontWeight: FontWeight.w900, color: right! ? kGood : kBad)),
            const SizedBox(height: 4),
            Row(children: [
              Expanded(child: En(i.word, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900))),
              IconButton(onPressed: () => Voice.say(i.word), icon: const Icon(Icons.volume_up_rounded)),
              if (i.ex.isNotEmpty) IconButton(onPressed: () => Voice.say(i.ex, rate: 0.45), icon: const Icon(Icons.record_voice_over_rounded)),
            ]),
            if (!right!) Text('اشکالی ندارد؛ چند کارت بعد دوباره می‌آید. بازیابی بعد از خطا، حافظه را قوی‌تر می‌کند.', style: TextStyle(color: softText(context), fontSize: 12.5, height: 1.6)),
          ]),
        ),
        const SizedBox(height: 10),
        FilledButton.icon(onPressed: _next, icon: const Icon(Icons.arrow_back_rounded), label: const Text('بعدی')),
      ],
    ]);
  }
}

// ------------------------------------------------------------------ pretest

class TvPretestBanner extends StatefulWidget {
  final TvClip clip;
  final VoidCallback? onDone;
  const TvPretestBanner({super.key, required this.clip, this.onDone});
  @override
  State<TvPretestBanner> createState() => _TvPretestBannerState();
}

class _TvPretestBannerState extends State<TvPretestBanner> {
  bool get _show =>
      widget.clip.words.length >= 4 && !(Store.p.getBool('tv_pre_${widget.clip.key}') ?? false) && TvProgress.watched(widget.clip.key) < 0.3;

  @override
  Widget build(BuildContext context) {
    if (!_show) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
      child: Pressable(
        onTap: () async {
          final done = await showModalBottomSheet<bool>(
            context: context,
            isScrollControlled: true,
            builder: (c) => _PretestSheet(clip: widget.clip),
          );
          if (!mounted) return;
          setState(() {});
          if (done == true) widget.onDone?.call();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: themed(context, kSunset)),
            borderRadius: BorderRadius.circular(16),
          ),
          child: const Row(children: [
            Text('🎯', style: TextStyle(fontSize: 22)),
            SizedBox(width: 8),
            Expanded(
              child: Text('پیش‌آزمون ۶۰ ثانیه‌ای قبل از تماشا — حدس بزن، حتی اشتباه! یادگیری‌ات قوی‌تر می‌شود',
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12.5, height: 1.5)),
            ),
            Icon(Icons.chevron_left_rounded, color: Colors.white),
          ]),
        ),
      ),
    );
  }
}

class _PretestSheet extends StatefulWidget {
  final TvClip clip;
  const _PretestSheet({required this.clip});
  @override
  State<_PretestSheet> createState() => _PretestSheetState();
}

class _PretestSheetState extends State<_PretestSheet> {
  late final List<TvWord> words;
  late final List<List<String>> options;
  int k = 0, score = 0;
  int? picked;

  @override
  void initState() {
    super.initState();
    final rnd = Random(widget.clip.key.hashCode);
    final all = [...widget.clip.words]..shuffle(rnd);
    words = all.take(4).toList();
    options = [
      for (final w in words) ([w.fa, ...(widget.clip.words.where((o) => o.fa != w.fa).map((o) => o.fa).toList()..shuffle(rnd)).take(3)]..shuffle(rnd))
    ];
  }

  void _finish() {
    Store.p.setBool('tv_pre_${widget.clip.key}', true);
    Store.p.setInt('tv_pre_score_${widget.clip.key}', score);
    TvRelearn.enroll(widget.clip);
    Store.addXp(3, skill: 'vocab');
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final done = k >= words.length;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(18, 14, 18, 18 + MediaQuery.of(context).viewInsets.bottom),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const Text('🎯 پیش‌آزمون', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
              const Spacer(),
              if (!done) Text('${k + 1} / ${words.length}', style: const TextStyle(fontWeight: FontWeight.w900)),
            ]),
            const SizedBox(height: 4),
            Text('هنوز صحنه را ندیده‌ای؛ فقط حدس بزن. پژوهش‌ها نشان می‌دهند حدس زدن قبل از یادگیری + دیدن فوری جواب درست، یادگیری را تقویت می‌کند.',
                style: TextStyle(color: softText(context), fontSize: 12.5, height: 1.6)),
            const SizedBox(height: 14),
            if (!done) ..._question(context) else ..._result(context),
          ]),
        ),
      ),
    );
  }

  List<Widget> _question(BuildContext context) {
    final w = words[k];
    final opts = options[k];
    return [
      Center(child: En(w.head, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900))),
      if (w.pos.isNotEmpty) Center(child: Text(w.pos, style: TextStyle(color: softText(context)))),
      const SizedBox(height: 10),
      for (var j = 0; j < opts.length; j++)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Pressable(
            onTap: picked != null
                ? null
                : () {
                    setState(() {
                      picked = j;
                      if (opts[j] == w.fa) score++;
                    });
                    Voice.say(w.head);
                  },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: picked == null
                    ? themedColor(context, kBrand).withAlpha(16)
                    : (opts[j] == w.fa ? kGood.withAlpha(60) : (picked == j ? kBad.withAlpha(60) : Colors.transparent)),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: themedColor(context, kBrand).withAlpha(50)),
              ),
              child: Text(opts[j], style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
          ),
        ),
      if (picked != null) ...[
        const SizedBox(height: 6),
        if (w.ex.isNotEmpty) En('“${w.ex}”', style: TextStyle(color: softText(context), fontSize: 13)),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: () => setState(() {
            k++;
            picked = null;
          }),
          child: Text(k + 1 < words.length ? 'بعدی' : 'نتیجه'),
        ),
      ],
    ];
  }

  List<Widget> _result(BuildContext context) => [
        Center(child: Text('$score از ${words.length}', style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900))),
        const SizedBox(height: 6),
        Text(
          score == words.length
              ? 'عالی! حالا ببین این واژه‌ها در صحنه چطور به کار می‌روند.'
              : 'اشتباه‌ها کاملاً طبیعی‌اند؛ حالا مغزت دنبال این واژه‌ها در صحنه می‌گردد و آن‌ها را بهتر به خاطر می‌سپارد.',
          textAlign: TextAlign.center,
          style: const TextStyle(height: 1.7),
        ),
        const SizedBox(height: 6),
        Text('واژه‌های این صحنه به «بازآموزی پیاپی» اضافه شدند.', textAlign: TextAlign.center, style: TextStyle(color: softText(context), fontSize: 12.5)),
        const SizedBox(height: 12),
        FilledButton.icon(onPressed: _finish, icon: const Icon(Icons.play_arrow_rounded), label: const Text('شروع تماشا')),
      ];
}

/// Small helper used by the stats line of the lobby.
double relearnProgress() {
  final t = TvRelearn.total();
  return t == 0 ? 0 : TvRelearn.mastered() / t;
}
