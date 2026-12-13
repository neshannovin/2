import 'dart:async';
import 'package:flutter/material.dart';
import '../classroom/sync.dart' show asgType;
import '../core/cloud.dart';
import '../core/match.dart';
import '../core/store.dart';
import '../core/voice.dart';
import '../data/types.dart';
import '../ui/common.dart';
import '../ui/mailbox.dart' show AssignmentPage;
import '../ui/speak.dart';
import '../ui/voice_widgets.dart';
import 'group_service.dart';
import 'share.dart';

// =====================================================================
//  Special language-class cards (Shavix 4.2 ideas)
//   💎 Word Drop        teacher drops a word → one tap adds it to my SRS deck
//   📊 Quick Poll/Quiz  live vote, teacher reveals the right answer later
//   ✍️ Error Clinic     teacher corrects a student sentence: word diff + tip
//   🔗 Story Chain      everyone adds one sentence, the app reads it aloud
//   🎤 Echo Challenge   repeat a sentence, scored pronunciation leaderboard
//   🎧 Class Dictation  listen & type, instant word-level feedback
//   🗓 Next Session     topic + live countdown in the class header
//   🔴 Live class       one tap into the existing live class system
//   📝 Assignment       existing homework system inside the class
//   📚 Lesson card      opens the very same page of the app
//   (+ 🇬🇧 English-only zone and 🏆 class board, see group_ui.dart)
// =====================================================================

typedef ReplyLookup = List<SxMsg> Function(String parentId);
typedef PostFn = Future<void> Function(String kind, {String text, Map<String, dynamic>? payload, String? replyTo, String replyPreview});

class CardCtx {
  final SxClass cls;
  final ReplyLookup replies;
  final PostFn post;
  final void Function(SxMsg m) updated;
  final VoidCallback? startLive;
  final VoidCallback? joinLive;
  const CardCtx({required this.cls, required this.replies, required this.post, required this.updated, this.startLive, this.joinLive});
}

/// Body of a special message (null → not a special kind).
Widget? specialBody(BuildContext context, SxMsg m, CardCtx x) {
  switch (m.kind) {
    case 'word':
      return _WordCard(m: m);
    case 'poll':
      return _PollCard(m: m, x: x);
    case 'fix':
      return _FixCard(m: m);
    case 'chain':
      return _ChainCard(m: m, x: x);
    case 'echo':
      return _EchoCard(m: m, x: x);
    case 'dictation':
      return _DictationCard(m: m, x: x);
    case 'schedule':
      return _ScheduleCard(m: m);
    case 'live':
      return _LiveCard(m: m, x: x);
    case 'assignment':
      return _AssignmentCard(m: m, x: x);
    case 'lesson':
      return _LessonCard(m: m);
  }
  return null;
}

String _p(SxMsg m, String k) => '${m.payload[k] ?? ''}';

class _Frame extends StatelessWidget {
  final String emoji, title;
  final List<Color> colors;
  final Widget child;
  const _Frame({required this.emoji, required this.title, required this.colors, required this.child});
  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minWidth: 240),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [colors.first.withAlpha(isDark(context) ? 70 : 34), colors.last.withAlpha(isDark(context) ? 40 : 18)], begin: Alignment.topRight, end: Alignment.bottomLeft),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: colors.first.withAlpha(110)),
        ),
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Text(emoji, style: const TextStyle(fontSize: 18)),
            const SizedBox(width: 6),
            Expanded(child: Text(title, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5, color: themedColor(context, colors.first)))),
          ]),
          const SizedBox(height: 8),
          child,
        ]),
      );
}

// ---------------------------------------------------------------- 💎 word
class _WordCard extends StatefulWidget {
  final SxMsg m;
  const _WordCard({required this.m});
  @override
  State<_WordCard> createState() => _WordCardState();
}

class _WordCardState extends State<_WordCard> {
  @override
  Widget build(BuildContext context) {
    final en = _p(widget.m, 'en'), fa = _p(widget.m, 'fa'), ex = _p(widget.m, 'ex');
    final have = Groups.hasWord(en);
    return _Frame(
      emoji: '💎',
      title: 'واژه‌ی کلاس',
      colors: const [Color(0xFF6C4DFF), Color(0xFFFF5FA2)],
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: En(en, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900))),
          SpeakButton(en),
        ]),
        if (fa.isNotEmpty) Text(fa, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        if (ex.isNotEmpty) ...[
          const SizedBox(height: 6),
          Row(children: [
            Expanded(child: En(ex, style: TextStyle(fontStyle: FontStyle.italic, color: softText(context)))),
            SpeakButton(ex, size: 18, rate: 0.32),
          ]),
        ],
        const SizedBox(height: 6),
        FilledButton.tonalIcon(
          onPressed: have
              ? null
              : () {
                  Groups.addWord(en, fa, ex);
                  setState(() {});
                  toast(context, '«$en» به جعبه‌ی مرور تو اضافه شد 💎');
                },
          icon: Icon(have ? Icons.check_circle_rounded : Icons.add_circle_rounded),
          label: Text(have ? 'در واژه‌های من است' : 'به واژه‌های من (مرور فاصله‌دار)'),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------- 📊 poll
class _PollCard extends StatefulWidget {
  final SxMsg m;
  final CardCtx x;
  const _PollCard({required this.m, required this.x});
  @override
  State<_PollCard> createState() => _PollCardState();
}

class _PollCardState extends State<_PollCard> {
  Map<String, dynamic>? votes;
  bool busy = false;

  Future<void> _vote(int i) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final v = await Groups.vote(widget.m.id, i);
      if (mounted) setState(() => votes = v);
    } catch (e) {
      if (mounted) toast(context, Groups.errorFa(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _teacher(String what) async {
    final p = Map<String, dynamic>.from(widget.m.payload);
    if (what == 'close') p['closed'] = !(p['closed'] == true);
    if (what == 'reveal') {
      final opts = List<String>.from((p['options'] as List?)?.map((e) => '$e') ?? const <String>[]);
      final pick = await showDialog<int>(
        context: context,
        builder: (c) => SimpleDialog(title: const Text('پاسخ درست کدام است؟'), children: [
          for (var i = 0; i < opts.length; i++) SimpleDialogOption(onPressed: () => Navigator.pop(c, i), child: Text(opts[i])),
          SimpleDialogOption(onPressed: () => Navigator.pop(c, -1), child: const Text('فقط نتیجه (بدون پاسخ درست)')),
        ]),
      );
      if (pick == null) return;
      p['answer'] = pick;
      p['reveal'] = true;
      p['closed'] = true;
    }
    try {
      widget.x.updated(await Groups.setPayload(widget.m.id, p));
    } catch (e) {
      if (mounted) toast(context, Groups.errorFa(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.m.payload;
    final opts = List<String>.from((p['options'] as List?)?.map((e) => '$e') ?? const <String>[]);
    final v = votes ?? widget.m.votes;
    final counts = List<int>.filled(opts.length, 0);
    v.forEach((_, o) {
      final i = o is num ? o.toInt() : -1;
      if (i >= 0 && i < counts.length) counts[i]++;
    });
    final total = counts.fold<int>(0, (a, b) => a + b);
    final my = v[Cloud.userId];
    final myI = my is num ? my.toInt() : -1;
    final reveal = p['reveal'] == true;
    final ans = p['answer'] is num ? (p['answer'] as num).toInt() : -1;
    final closed = p['closed'] == true;
    final showBars = myI >= 0 || reveal || closed || widget.x.cls.iAmTeacher;
    return _Frame(
      emoji: '📊',
      title: closed ? 'نظرسنجی (بسته شد)' : 'نظرسنجی / کوییز سریع',
      colors: const [Color(0xFF12B5A6), Color(0xFF4F8BFF)],
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(_p(widget.m, 'q'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
        const SizedBox(height: 8),
        for (var i = 0; i < opts.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: closed || widget.x.cls.iAmTeacher ? null : () => _vote(i),
              child: Stack(children: [
                Positioned.fill(
                  child: FractionallySizedBox(
                    alignment: AlignmentDirectional.centerStart,
                    widthFactor: showBars && total > 0 ? counts[i] / total : 0,
                    child: Container(decoration: BoxDecoration(color: (reveal && i == ans ? kGood : kSky).withAlpha(60), borderRadius: BorderRadius.circular(12))),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: i == myI ? kBrand : (reveal && i == ans ? kGood : Colors.grey.withAlpha(90)), width: i == myI ? 2 : 1),
                  ),
                  child: Row(children: [
                    if (reveal && i == ans) const Icon(Icons.check_circle_rounded, color: kGood, size: 18) else if (i == myI) const Icon(Icons.radio_button_checked, color: kBrand, size: 18) else const Icon(Icons.radio_button_off, size: 18),
                    const SizedBox(width: 8),
                    Expanded(child: Text(opts[i], textDirection: isEnglish(opts[i]) ? TextDirection.ltr : TextDirection.rtl)),
                    if (showBars) Text(total == 0 ? '0' : '${(counts[i] * 100 / total).round()}٪', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                  ]),
                ),
              ]),
            ),
          ),
        Text('$total رأی${reveal && myI >= 0 ? (myI == ans ? ' • ✅ درست گفتی!' : ' • ❌ این بار نه') : ''}', style: TextStyle(color: softText(context), fontSize: 11.5)),
        if (widget.x.cls.iAmTeacher)
          Wrap(spacing: 6, children: [
            if (!reveal) TextButton.icon(onPressed: () => _teacher('reveal'), icon: const Icon(Icons.visibility_rounded, size: 18), label: const Text('اعلام پاسخ')),
            TextButton.icon(onPressed: () => _teacher('close'), icon: Icon(closed ? Icons.lock_open_rounded : Icons.lock_rounded, size: 18), label: Text(closed ? 'باز کردن' : 'بستن')),
          ]),
      ]),
    );
  }
}

String initialOf(String s) => s.trim().isEmpty ? '?' : s.trim().characters.first;

bool isEnglish(String s) => s.trim().isNotEmpty && RegExp(r'^[\x00-\x7F]*$').hasMatch(s);

// ---------------------------------------------------------------- ✍️ fix
/// Word-level diff: words of [a] missing from [b] are struck through.
List<InlineSpan> diffSpans(String from, String to, {required bool showRemoved}) {
  final a = from.split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
  final b = to.split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
  String n(String w) => w.toLowerCase().replaceAll(RegExp(r"[^a-z0-9']"), '');
  // longest common subsequence on normalised words
  final dp = List.generate(a.length + 1, (_) => List<int>.filled(b.length + 1, 0));
  for (var i = a.length - 1; i >= 0; i--) {
    for (var j = b.length - 1; j >= 0; j--) {
      dp[i][j] = n(a[i]) == n(b[j]) ? dp[i + 1][j + 1] + 1 : (dp[i + 1][j] > dp[i][j + 1] ? dp[i + 1][j] : dp[i][j + 1]);
    }
  }
  final out = <InlineSpan>[];
  var i = 0, j = 0;
  void add(String w, Color? c, {bool strike = false}) => out.add(TextSpan(
        text: '$w ',
        style: TextStyle(color: c, fontWeight: c == null ? null : FontWeight.w800, decoration: strike ? TextDecoration.lineThrough : null, backgroundColor: c?.withAlpha(30)),
      ));
  while (i < a.length || j < b.length) {
    if (i < a.length && j < b.length && n(a[i]) == n(b[j])) {
      add(showRemoved ? a[i] : b[j], null);
      i++;
      j++;
    } else if (j < b.length && (i >= a.length || dp[i][j + 1] >= dp[i + 1][j])) {
      if (!showRemoved) add(b[j], kGood);
      j++;
    } else {
      if (showRemoved) add(a[i], kBad, strike: true);
      i++;
    }
  }
  return out;
}

class _FixCard extends StatelessWidget {
  final SxMsg m;
  const _FixCard({required this.m});
  @override
  Widget build(BuildContext context) {
    final orig = _p(m, 'orig'), fixed = _p(m, 'fixed'), tip = _p(m, 'tip'), who = _p(m, 'who');
    final base = DefaultTextStyle.of(context).style.copyWith(fontSize: 15, height: 1.6);
    return _Frame(
      emoji: '✍️',
      title: who.isEmpty ? 'کلینیک غلط‌ها' : 'کلینیک غلط‌ها • جمله‌ی $who',
      colors: const [Color(0xFFFF7A45), Color(0xFFFFB547)],
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Directionality(textDirection: TextDirection.ltr, child: RichText(text: TextSpan(style: base, children: diffSpans(orig, fixed, showRemoved: true)))),
        const Icon(Icons.arrow_downward_rounded, size: 18),
        Row(children: [
          Expanded(child: Directionality(textDirection: TextDirection.ltr, child: RichText(text: TextSpan(style: base, children: diffSpans(orig, fixed, showRemoved: false))))),
          SpeakButton(fixed, size: 20),
        ]),
        if (tip.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text('💡 $tip', style: const TextStyle(fontSize: 12.5, height: 1.6)),
        ],
      ]),
    );
  }
}

// ---------------------------------------------------------------- 🔗 chain
class _ChainCard extends StatefulWidget {
  final SxMsg m;
  final CardCtx x;
  const _ChainCard({required this.m, required this.x});
  @override
  State<_ChainCard> createState() => _ChainCardState();
}

class _ChainCardState extends State<_ChainCard> {
  List<SxMsg>? all;
  bool reading = false;

  List<SxMsg> get lines {
    final l = all ?? widget.x.replies(widget.m.id).where((r) => r.kind == 'chain_line').toList();
    l.sort((a, b) => a.created.compareTo(b.created));
    return l;
  }

  Future<void> _readAll() async {
    if (reading) {
      reading = false;
      await Voice.stop();
      setState(() {});
      return;
    }
    setState(() => reading = true);
    final parts = [_p(widget.m, 'starter'), ...lines.map((l) => l.text)].where((e) => e.trim().isNotEmpty).toList();
    for (final s in parts) {
      if (!mounted || !reading) break;
      await Voice.say(s);
    }
    if (mounted) setState(() => reading = false);
  }

  Future<void> _add() async {
    final c = TextEditingController();
    final t = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('جمله‌ی بعدی داستان'),
        content: TextField(controller: c, autofocus: true, textDirection: TextDirection.ltr, maxLines: 3, decoration: const InputDecoration(hintText: 'Then suddenly...')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: const Text('افزودن')),
        ],
      ),
    );
    if (t == null || t.isEmpty) return;
    await widget.x.post('chain_line', text: t, replyTo: widget.m.id, replyPreview: _p(widget.m, 'title'));
    all = null;
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l = lines;
    return _Frame(
      emoji: '🔗',
      title: 'داستان زنجیره‌ای • ${_p(widget.m, 'title')}',
      colors: const [Color(0xFF9B5CFF), Color(0xFF6C4DFF)],
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        En(_p(widget.m, 'starter'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
        for (final s in l.length > 12 ? l.sublist(l.length - 12) : l)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${s.senderName.split(' ').first}: ', style: TextStyle(color: softText(context), fontSize: 11.5)),
              Expanded(child: En(s.text)),
            ]),
          ),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 4, children: [
          if (widget.x.cls.canWrite) FilledButton.tonalIcon(onPressed: _add, icon: const Icon(Icons.add_rounded), label: const Text('جمله‌ی بعدی')),
          OutlinedButton.icon(onPressed: _readAll, icon: Icon(reading ? Icons.stop_rounded : Icons.play_arrow_rounded), label: Text(reading ? 'توقف' : 'خواندن کل داستان')),
          TextButton(
            onPressed: () async {
              try {
                final r = await Groups.replies(widget.m.id);
                if (mounted) setState(() => all = r.where((x) => x.kind == 'chain_line').toList());
              } catch (e) {
                if (mounted) toast(context, Groups.errorFa(e));
              }
            },
            child: Text('همه (${l.length})'),
          ),
        ]),
      ]),
    );
  }
}

// ---------------------------------------------------------------- 🎤 echo
class _EchoCard extends StatelessWidget {
  final SxMsg m;
  final CardCtx x;
  const _EchoCard({required this.m, required this.x});

  Future<void> _try(BuildContext context) async {
    final sentence = _p(m, 'sentence');
    double? best;
    String heard = '';
    await push(
      context,
      SpeakDrill(
        title: 'چالش تلفظ کلاس',
        items: [SpeakItem(sentence, _p(m, 'fa'))],
        onComplete: (avg, scores, h) {
          best = avg;
          heard = h.isEmpty ? '' : h.first;
        },
      ),
    );
    final b = best;
    if (b == null) return;
    final pct = (b * 100).round();
    await x.post('echo_result', text: heard, payload: {'score': pct}, replyTo: m.id, replyPreview: sentence);
  }

  @override
  Widget build(BuildContext context) {
    final results = x.replies(m.id).where((r) => r.kind == 'echo_result').toList();
    final best = <String, SxMsg>{};
    for (final r in results) {
      final s = (r.payload['score'] as num?)?.toInt() ?? 0;
      final old = best[r.senderId];
      if (old == null || ((old.payload['score'] as num?)?.toInt() ?? 0) < s) best[r.senderId] = r;
    }
    final top = best.values.toList()..sort((a, b) => ((b.payload['score'] as num?) ?? 0).compareTo((a.payload['score'] as num?) ?? 0));
    final mine = best[Cloud.userId];
    return _Frame(
      emoji: '🎤',
      title: 'چالش تلفظ',
      colors: const [Color(0xFFFF5FA2), Color(0xFFFF7A45)],
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: En(_p(m, 'sentence'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16))),
          SpeakButton(_p(m, 'sentence')),
        ]),
        if (_p(m, 'fa').isNotEmpty) Text(_p(m, 'fa'), style: TextStyle(color: softText(context), fontSize: 12.5)),
        const SizedBox(height: 6),
        if (!x.cls.iAmTeacher && x.cls.canWrite)
          FilledButton.icon(
            onPressed: () => _try(context),
            icon: const Icon(Icons.mic_rounded),
            label: Text(mine == null ? 'تکرار کن و امتیاز بگیر' : 'دوباره (بهترین: ${mine.payload['score']}٪)'),
          ),
        if (top.isNotEmpty) ...[
          const SizedBox(height: 6),
          for (var i = 0; i < top.length && i < 5; i++)
            Text('${['🥇', '🥈', '🥉', '④', '⑤'][i]} ${top[i].senderName} — ${top[i].payload['score']}٪', style: const TextStyle(fontSize: 12.5)),
        ],
      ]),
    );
  }
}

// ---------------------------------------------------------------- 🎧 dictation
class _DictationCard extends StatelessWidget {
  final SxMsg m;
  final CardCtx x;
  const _DictationCard({required this.m, required this.x});

  Future<void> _try(BuildContext context) async {
    final sentence = _p(m, 'sentence');
    final c = TextEditingController();
    double? score;
    await showDialog<void>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, setD) => AlertDialog(
          title: const Text('🎧 دیکته‌ی کلاسی'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              FilledButton.tonalIcon(onPressed: () => Voice.say(sentence), icon: const Icon(Icons.volume_up_rounded), label: const Text('پخش')),
              const SizedBox(width: 8),
              OutlinedButton.icon(onPressed: () => Voice.say(sentence, rate: 0.3), icon: const Icon(Icons.slow_motion_video_rounded), label: const Text('آهسته')),
            ]),
            const SizedBox(height: 10),
            TextField(controller: c, autofocus: true, textDirection: TextDirection.ltr, maxLines: 3, enabled: score == null, decoration: const InputDecoration(hintText: 'Type what you hear…')),
            if (score != null) ...[
              const SizedBox(height: 10),
              Text('دقت: ${(score! * 100).round()}٪', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w900, color: score! >= 0.8 ? kGood : kOrange)),
              const SizedBox(height: 4),
              Directionality(
                textDirection: TextDirection.ltr,
                child: RichText(text: TextSpan(style: DefaultTextStyle.of(d).style.copyWith(fontSize: 15), children: diffSpans(c.text, sentence, showRemoved: false))),
              ),
            ],
          ]),
          actions: [
            if (score == null)
              FilledButton(
                onPressed: () {
                  if (c.text.trim().isEmpty) return;
                  setD(() => score = TextMatch.alignScore(sentence, c.text));
                },
                child: const Text('بررسی'),
              )
            else
              FilledButton(onPressed: () => Navigator.pop(d), child: const Text('ثبت نتیجه')),
          ],
        ),
      ),
    );
    final s = score;
    if (s == null) return;
    await x.post('dictation_result', payload: {'score': (s * 100).round()}, replyTo: m.id, replyPreview: '🎧 دیکته');
  }

  @override
  Widget build(BuildContext context) {
    final results = x.replies(m.id).where((r) => r.kind == 'dictation_result').toList();
    final scores = [for (final r in results) (r.payload['score'] as num?)?.toInt() ?? 0];
    final avg = scores.isEmpty ? 0 : (scores.fold<int>(0, (a, b) => a + b) / scores.length).round();
    final mine = results.where((r) => r.mine).toList();
    return _Frame(
      emoji: '🎧',
      title: 'دیکته‌ی کلاسی',
      colors: const [Color(0xFF4F8BFF), Color(0xFF12B5A6)],
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(x.cls.iAmTeacher ? 'جمله: ${_p(m, 'sentence')}' : 'جمله را بشنو و دقیق بنویس؛ اشتباه‌هایت کلمه‌به‌کلمه نشان داده می‌شود.', style: const TextStyle(fontSize: 13, height: 1.6)),
        const SizedBox(height: 6),
        if (!x.cls.iAmTeacher && x.cls.canWrite)
          FilledButton.icon(
            onPressed: () => _try(context),
            icon: const Icon(Icons.hearing_rounded),
            label: Text(mine.isEmpty ? 'گوش کن و بنویس' : 'دوباره (آخرین: ${mine.last.payload['score']}٪)'),
          ),
        Text('${results.length} شرکت‌کننده • میانگین کلاس $avg٪', style: TextStyle(color: softText(context), fontSize: 11.5)),
      ]),
    );
  }
}

// ---------------------------------------------------------------- 🗓 schedule
class _ScheduleCard extends StatefulWidget {
  final SxMsg m;
  const _ScheduleCard({required this.m});
  @override
  State<_ScheduleCard> createState() => _ScheduleCardState();
}

class _ScheduleCardState extends State<_ScheduleCard> {
  Timer? t;
  @override
  void initState() {
    super.initState();
    t = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final at = DateTime.tryParse(_p(widget.m, 'at'))?.toLocal();
    return _Frame(
      emoji: '🗓',
      title: 'جلسه‌ی بعدی کلاس',
      colors: const [Color(0xFF19C39C), Color(0xFF12B5A6)],
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(_p(widget.m, 'topic'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
        if (at != null) Text('${faDate(at)} • ${countdownFa(at)}', style: TextStyle(color: softText(context), fontSize: 12.5)),
      ]),
    );
  }
}

String faDate(DateTime d) {
  const days = ['دوشنبه', 'سه‌شنبه', 'چهارشنبه', 'پنجشنبه', 'جمعه', 'شنبه', 'یکشنبه'];
  String two(int v) => v.toString().padLeft(2, '0');
  return '${days[d.weekday - 1]} ${d.year}/${two(d.month)}/${two(d.day)} ساعت ${two(d.hour)}:${two(d.minute)}';
}

String countdownFa(DateTime at) {
  final d = at.difference(DateTime.now());
  if (d.isNegative) return d.inHours > -3 ? 'در حال برگزاری' : 'برگزار شد';
  if (d.inMinutes < 60) return '${d.inMinutes} دقیقه مانده';
  if (d.inHours < 24) return '${d.inHours} ساعت و ${d.inMinutes % 60} دقیقه مانده';
  return '${d.inDays} روز و ${d.inHours % 24} ساعت مانده';
}

// ---------------------------------------------------------------- 🔴 live
class _LiveCard extends StatelessWidget {
  final SxMsg m;
  final CardCtx x;
  const _LiveCard({required this.m, required this.x});
  @override
  Widget build(BuildContext context) {
    final live = x.cls.liveNow && DateTime.now().difference(m.created).inHours < 3;
    return _Frame(
      emoji: '🔴',
      title: 'کلاس زنده',
      colors: const [Color(0xFFFF5C6C), Color(0xFFFF5FA2)],
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(live ? 'استاد کلاس زنده را شروع کرده است.' : 'این جلسه‌ی زنده تمام شده است.', style: const TextStyle(height: 1.6)),
        if (live && !x.cls.iAmTeacher && x.joinLive != null) FilledButton.icon(onPressed: x.joinLive, icon: const Icon(Icons.video_call_rounded), label: const Text('پیوستن به کلاس زنده')),
      ]),
    );
  }
}

// ---------------------------------------------------------------- 📝 assignment
class _AssignmentCard extends StatefulWidget {
  final SxMsg m;
  final CardCtx x;
  const _AssignmentCard({required this.m, required this.x});
  @override
  State<_AssignmentCard> createState() => _AssignmentCardState();
}

class _AssignmentCardState extends State<_AssignmentCard> {
  int count = -2;

  Map<String, dynamic> get asg {
    final a = Map<String, dynamic>.from((widget.m.payload['asg'] as Map?) ?? const {});
    a['id'] = '${a['id'] ?? 'c${widget.m.id}'}';
    a['class'] = widget.m.classId;
    a['msg'] = widget.m.id;
    a['className'] = widget.x.cls.name;
    return a;
  }

  @override
  void initState() {
    super.initState();
    if (widget.x.cls.iAmTeacher) {
      Groups.submissionCount(widget.m.id).then((n) {
        if (mounted) setState(() => count = n);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = asg;
    final t = asgType('${a['type']}');
    final due = (a['due'] as num?)?.toInt() ?? 0;
    final sub = Store.mySubs[a['id']];
    final fb = Store.feedback[a['id']];
    return _Frame(
      emoji: '📝',
      title: 'تکلیف • ${t.title}',
      colors: t.colors,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('${a['title'] ?? t.title}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
        const SizedBox(height: 4),
        Wrap(spacing: 6, runSpacing: 4, children: [
          Pill(dueLabel(due), color: due > 0 && due < DateTime.now().millisecondsSinceEpoch ? kBad : kBrand, solid: false),
          if ((a['xp'] as num? ?? 0) > 0) Pill('+${a['xp']} XP', color: kPink, solid: false),
          if (sub != null) const Pill('تحویل شد ✓', color: kGood, solid: false),
          if (fb is Map) Pill('${'★' * ((fb['stars'] as num?)?.toInt() ?? 0)} بازخورد', color: kAccent),
        ]),
        const SizedBox(height: 6),
        if (widget.x.cls.iAmTeacher)
          FilledButton.tonalIcon(
            onPressed: () => push(context, SubmissionsPage(m: widget.m, title: '${a['title'] ?? t.title}')).then((_) {
              Groups.submissionCount(widget.m.id).then((n) {
                if (mounted) setState(() => count = n);
              });
            }),
            icon: const Icon(Icons.fact_check_rounded),
            label: Text(count >= 0 ? 'تحویل‌ها ($count)' : 'تحویل‌ها'),
          )
        else
          FilledButton.icon(
            onPressed: () => push(context, AssignmentPage(asg: a)).then((_) {
              if (mounted) setState(() {});
            }),
            icon: Icon(sub == null ? Icons.play_arrow_rounded : Icons.visibility_rounded),
            label: Text(sub == null ? 'انجام تکلیف' : 'مشاهده'),
          ),
      ]),
    );
  }
}

// ---------------------------------------------------------------- 📚 lesson
class _LessonCard extends StatelessWidget {
  final SxMsg m;
  const _LessonCard({required this.m});
  @override
  Widget build(BuildContext context) {
    const icons = {'unit': '📚', 'grammar': '🧩', 'story': '📖', 'read': '📰', 'roleplay': '🎭', 'clip': '🎬', 'speak': '🗣', 'hub': '🪐'};
    final type = _p(m, 'type');
    return _Frame(
      emoji: icons[type] ?? '📚',
      title: 'درس پیشنهادی',
      colors: const [Color(0xFF6C4DFF), Color(0xFF4F8BFF)],
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(_p(m, 'title'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
        Text(_p(m, 'sub'), style: TextStyle(color: softText(context), fontSize: 12)),
        const SizedBox(height: 6),
        FilledButton.tonalIcon(onPressed: () => openShared(context, m.payload), icon: const Icon(Icons.open_in_new_rounded), label: const Text('باز کن')),
      ]),
    );
  }
}

// =====================================================================
//  Teacher composers for the special cards
// =====================================================================
Future<void> composeSpecial(BuildContext context, String kind, CardCtx x) async {
  final a = TextEditingController(), b = TextEditingController(), c = TextEditingController();
  final opts = List.generate(4, (_) => TextEditingController());
  DateTime? at;
  final titles = {
    'word': '💎 واژه‌ی کلاس',
    'poll': '📊 نظرسنجی / کوییز سریع',
    'echo': '🎤 چالش تلفظ',
    'dictation': '🎧 دیکته‌ی کلاسی',
    'chain': '🔗 داستان زنجیره‌ای',
    'schedule': '🗓 جلسه‌ی بعدی',
  };
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, setD) => AlertDialog(
        title: Text(titles[kind] ?? ''),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (kind == 'word') ...[
              TextField(controller: a, textDirection: TextDirection.ltr, decoration: const InputDecoration(labelText: 'English word / phrase')),
              const SizedBox(height: 8),
              TextField(controller: b, decoration: const InputDecoration(labelText: 'معنی فارسی')),
              const SizedBox(height: 8),
              TextField(controller: c, textDirection: TextDirection.ltr, maxLines: 2, decoration: const InputDecoration(labelText: 'Example sentence (optional)')),
            ],
            if (kind == 'poll') ...[
              TextField(controller: a, maxLines: 2, decoration: const InputDecoration(labelText: 'سؤال')),
              for (var i = 0; i < 4; i++) ...[const SizedBox(height: 6), TextField(controller: opts[i], decoration: InputDecoration(labelText: 'گزینه ${i + 1}${i > 1 ? ' (اختیاری)' : ''}'))],
            ],
            if (kind == 'echo') ...[
              TextField(controller: a, textDirection: TextDirection.ltr, maxLines: 2, decoration: const InputDecoration(labelText: 'Sentence to repeat')),
              const SizedBox(height: 8),
              TextField(controller: b, decoration: const InputDecoration(labelText: 'ترجمه (اختیاری)')),
            ],
            if (kind == 'dictation') TextField(controller: a, textDirection: TextDirection.ltr, maxLines: 2, decoration: const InputDecoration(labelText: 'Sentence (students only hear it)')),
            if (kind == 'chain') ...[
              TextField(controller: a, decoration: const InputDecoration(labelText: 'عنوان داستان')),
              const SizedBox(height: 8),
              TextField(controller: b, textDirection: TextDirection.ltr, maxLines: 2, decoration: const InputDecoration(labelText: 'First sentence', hintText: 'Once upon a time…')),
            ],
            if (kind == 'schedule') ...[
              TextField(controller: a, decoration: const InputDecoration(labelText: 'موضوع جلسه (مثلاً Past Simple)')),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () async {
                  final now = DateTime.now();
                  final day = await showDatePicker(context: d, firstDate: now, lastDate: now.add(const Duration(days: 120)), initialDate: now.add(const Duration(days: 1)));
                  if (day == null || !d.mounted) return;
                  final tm = await showTimePicker(context: d, initialTime: const TimeOfDay(hour: 18, minute: 0));
                  if (tm == null) return;
                  setD(() => at = DateTime(day.year, day.month, day.day, tm.hour, tm.minute));
                },
                icon: const Icon(Icons.event_rounded),
                label: Text(at == null ? 'انتخاب روز و ساعت' : faDate(at!)),
              ),
            ],
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('ارسال')),
        ],
      ),
    ),
  );
  if (ok != true) return;
  final t1 = a.text.trim(), t2 = b.text.trim(), t3 = c.text.trim();
  switch (kind) {
    case 'word':
      if (t1.isEmpty) return;
      await x.post('word', text: t1, payload: {'en': t1, 'fa': t2, 'ex': t3});
      break;
    case 'poll':
      final o = [for (final e in opts) e.text.trim()].where((e) => e.isNotEmpty).toList();
      if (t1.isEmpty || o.length < 2) {
        if (context.mounted) toast(context, 'سؤال و حداقل دو گزینه لازم است');
        return;
      }
      await x.post('poll', text: t1, payload: {'q': t1, 'options': o, 'answer': -1, 'reveal': false, 'closed': false});
      break;
    case 'echo':
      if (t1.isEmpty) return;
      await x.post('echo', text: t1, payload: {'sentence': t1, 'fa': t2});
      break;
    case 'dictation':
      if (t1.isEmpty) return;
      await x.post('dictation', payload: {'sentence': t1});
      break;
    case 'chain':
      if (t2.isEmpty) return;
      await x.post('chain', text: t1, payload: {'title': t1.isEmpty ? 'Our story' : t1, 'starter': t2});
      break;
    case 'schedule':
      final when = at;
      if (when == null || t1.isEmpty) {
        if (context.mounted) toast(context, 'موضوع و زمان جلسه را مشخص کن');
        return;
      }
      await x.post('schedule', text: t1, payload: {'topic': t1, 'at': when.toUtc().toIso8601String()});
      try {
        await Groups.updateClass(x.cls.id, {'next_session': when.toUtc().toIso8601String(), 'next_topic': t1});
      } catch (_) {}
      break;
  }
}

/// Teacher: correct a student's sentence (Error Clinic).
Future<void> composeFix(BuildContext context, SxMsg target, CardCtx x) async {
  final fixed = TextEditingController(text: target.text);
  final tip = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: const Text('✍️ اصلاح جمله'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Align(alignment: Alignment.centerLeft, child: En(target.text, style: TextStyle(color: softText(context)))),
        const SizedBox(height: 8),
        TextField(controller: fixed, autofocus: true, textDirection: TextDirection.ltr, maxLines: 3, decoration: const InputDecoration(labelText: 'Correct sentence')),
        const SizedBox(height: 8),
        TextField(controller: tip, maxLines: 2, decoration: const InputDecoration(labelText: 'نکته (اختیاری) مثلاً: بعد از yesterday فعل گذشته')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('انصراف')),
        FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('ارسال اصلاح')),
      ],
    ),
  );
  if (ok != true || fixed.text.trim().isEmpty) return;
  await x.post('fix',
      text: fixed.text.trim(),
      payload: {'orig': target.text, 'fixed': fixed.text.trim(), 'tip': tip.text.trim(), 'who': target.senderName},
      replyTo: target.id,
      replyPreview: target.text);
}


// =====================================================================
//  Teacher: submissions of one class assignment + grading
// =====================================================================
class SubmissionsPage extends StatefulWidget {
  final SxMsg m;
  final String title;
  const SubmissionsPage({super.key, required this.m, required this.title});
  @override
  State<SubmissionsPage> createState() => _SubmissionsPageState();
}

class _SubmissionsPageState extends State<SubmissionsPage> {
  List<Map<String, dynamic>>? items;
  String? err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final l = await Groups.submissions(widget.m.id);
      if (mounted) setState(() => items = l);
    } catch (e) {
      if (mounted) setState(() => err = Groups.errorFa(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = items;
    return Scaffold(
      appBar: AppBar(title: Text('تحویل‌ها • ${widget.title}')),
      body: err != null
          ? Center(child: Text(err!))
          : l == null
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(padding: const EdgeInsets.all(16), children: [
                    if (l.isEmpty) const EmptyState(Icons.inbox_rounded, 'هنوز کسی تحویل نداده.'),
                    for (final s in l)
                      SoftCard(
                        onTap: () async {
                          await push(context, _GradePage(sub: s));
                          _load();
                        },
                        child: Row(children: [
                          CircleAvatar(child: Text(initialOf('${s['student_name'] ?? ''}'))),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('${s['student_name'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w900)),
                              Text(((s['total'] as num?) ?? 0) > 0 ? 'نمره: ${s['score']}/${s['total']}' : 'پاسخ تشریحی/صوتی', style: TextStyle(color: softText(context), fontSize: 12)),
                            ]),
                          ),
                          if (s['graded'] == true) const Pill('بررسی شد', color: kGood) else const Pill('منتظر بازخورد', color: kOrange, solid: false),
                        ]),
                      ),
                  ]),
                ),
    );
  }
}

class _GradePage extends StatefulWidget {
  final Map<String, dynamic> sub;
  const _GradePage({required this.sub});
  @override
  State<_GradePage> createState() => _GradePageState();
}

class _GradePageState extends State<_GradePage> {
  late int stars = ((widget.sub['feedback'] as Map?)?['stars'] as num?)?.toInt() ?? 4;
  late final text = TextEditingController(text: '${(widget.sub['feedback'] as Map?)?['text'] ?? ''}');
  String? voice;
  bool sending = false;

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => sending = true);
    try {
      await Groups.grade('${widget.sub['id']}', {'stars': stars, 'text': text.text.trim(), if (voice != null) 'voice': voice});
      if (!mounted) return;
      toast(context, 'بازخورد ارسال شد ✓');
      Navigator.pop(context);
    } catch (e) {
      if (mounted) toast(context, Groups.errorFa(e));
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = Map<String, dynamic>.from((widget.sub['result'] as Map?) ?? const {});
    final answers = (r['answers'] as List?) ?? const [];
    return Scaffold(
      appBar: AppBar(title: Text('${widget.sub['student_name'] ?? ''}')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (((widget.sub['total'] as num?) ?? 0) > 0) InfoBox('نمره‌ی خودکار: ${widget.sub['score']} از ${widget.sub['total']}', icon: Icons.grading_rounded, color: kSky),
        if ('${r['text'] ?? ''}'.trim().isNotEmpty) SoftCard(child: SelectableText('${r['text']}', textDirection: isEnglish('${r['text']}') ? TextDirection.ltr : TextDirection.rtl)),
        if (r['voice'] is String) VoiceBubble(b64: r['voice'] as String, id: 'sub_${widget.sub['id']}', label: 'پاسخ صوتی'),
        for (final a in answers)
          if (a is Map)
            ListTile(
              dense: true,
              leading: Icon(a['ok'] == true ? Icons.check_circle_rounded : Icons.cancel_rounded, color: a['ok'] == true ? kGood : kBad),
              title: Text('${a['q'] ?? ''}'),
              subtitle: Text('پاسخ: ${a['given'] ?? ''}${a['ok'] == true ? '' : '  •  درست: ${a['correct'] ?? ''}'}'),
            ),
        const SectionTitle('بازخورد استاد'),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var i = 1; i <= 5; i++) IconButton(onPressed: () => setState(() => stars = i), icon: Icon(i <= stars ? Icons.star_rounded : Icons.star_border_rounded, color: kAccent, size: 34)),
        ]),
        TextField(controller: text, maxLines: 3, decoration: const InputDecoration(labelText: 'توضیح برای دانش‌آموز')),
        const SizedBox(height: 8),
        VoiceRecorder(onChanged: (v) => voice = v, hint: 'بازخورد صوتی (اختیاری)'),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: sending ? null : _send,
          icon: sending ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send_rounded),
          label: const Text('ثبت بازخورد'),
        ),
      ]),
    );
  }
}
