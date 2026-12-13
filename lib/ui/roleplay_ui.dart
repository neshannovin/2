import '../groups/share.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import '../core/match.dart';
import '../core/store.dart';
import '../core/voice.dart';
import '../data/roleplay_data.dart';
import 'common.dart';

// =====================================================================
//  v3 «نقش‌آفرینی حرفه‌ای» – 40 real conversations in 8 worlds.
//   RoleplayHub   – category chips + mission cards with best score
//   RoleplayPage  – briefing → chat with the partner (TTS) → your turn
//                   (voice / typing / hint / reveal) → score per turn →
//                   final report with stars and coaching tips.
//   Modes: «تمرینی» (Persian of the answer visible, no timer) and
//          «واقعی» (no Persian, 25-second timer like a real conversation).
// =====================================================================

class RoleplayHub extends StatefulWidget {
  const RoleplayHub({super.key});
  @override
  State<RoleplayHub> createState() => _RoleplayHubState();
}

class _RoleplayHubState extends State<RoleplayHub> {
  String cat = 'all';

  static int best(String id) => Store.p.getInt('rp3_best_$id') ?? -1;

  @override
  Widget build(BuildContext context) {
    final list = kRoleplays.where((r) => cat == 'all' || r.cat == cat).toList();
    final done = kRoleplays.where((r) => best(r.id) >= 0).length;
    return Scaffold(
      appBar: AppBar(title: const Text('نقش‌آفرینی حرفه‌ای'), actions: [ShareToClassButton(item: ShareItem.hub('roleplay', 'نقش‌آفرینی حرفه‌ای'))]),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 110), children: [
        HeroHeader(
          title: '۴۰ مأموریت واقعی',
          subtitle: 'فرودگاه، مصاحبه، مذاکره حقوق، اورژانس، سفارت، قرار اول… طرف مقابل حرف می‌زند، غافلگیرت می‌کند و تو باید جواب بدهی.',
          icon: Icons.theater_comedy_rounded,
          colors: const [Color(0xFF3A1C71), Color(0xFFD76D77), Color(0xFFFFAF7B)],
          bottom: Row(children: [
            Pill('$done / ${kRoleplays.length} مأموریت انجام‌شده', color: Colors.white, solid: false),
          ]),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 44,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            _chip('all', 'همه', '🌍'),
            for (final c in kRpCats) _chip(c[0], c[1], c[2]),
          ]),
        ),
        const SizedBox(height: 8),
        for (var i = 0; i < list.length; i++)
          FadeIn(
            index: i % 8,
            child: SoftCard(
              onTap: () => push(context, RoleplayPage(scene: list[i])).then((_) => setState(() {})),
              child: Row(children: [
                Container(
                  width: 52,
                  height: 52,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [kBrand.withAlpha(200), kPink.withAlpha(200)]),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(list[i].emoji, style: const TextStyle(fontSize: 26)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(list[i].titleFa, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                    En(list[i].title, style: TextStyle(fontSize: 12, color: softText(context))),
                    const SizedBox(height: 4),
                    Text(list[i].goalFa, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: softText(context))),
                  ]),
                ),
                const SizedBox(width: 8),
                Column(children: [
                  Pill(list[i].level, color: kSky),
                  const SizedBox(height: 6),
                  if (best(list[i].id) >= 0) Text('${best(list[i].id)}٪', style: const TextStyle(fontWeight: FontWeight.w900, color: kGood)),
                ]),
              ]),
            ),
          ),
      ]),
    );
  }

  Widget _chip(String id, String label, String emoji) => Padding(
        padding: const EdgeInsetsDirectional.only(end: 8),
        child: ChoiceChip(
          selected: cat == id,
          label: Text('$emoji $label'),
          onSelected: (_) => setState(() => cat = id),
        ),
      );
}

class _Msg {
  final bool me;
  final String en, fa;
  final double? score;
  _Msg(this.me, this.en, this.fa, [this.score]);
}

class RoleplayPage extends StatefulWidget {
  final RpScene scene;
  const RoleplayPage({super.key, required this.scene});
  @override
  State<RoleplayPage> createState() => _RoleplayPageState();
}

class _RoleplayPageState extends State<RoleplayPage> {
  bool started = false;
  bool real = false; // «واقعی» mode
  bool slow = false;
  int turn = 0;
  final msgs = <_Msg>[];
  final scores = <double>[];
  final input = TextEditingController();
  final scroll = ScrollController();
  bool hint = false;
  bool revealed = false;
  bool finished = false;
  String heard = '';
  Timer? timer;
  int left = 25;

  RpScene get s => widget.scene;
  RpLine get line => s.lines[turn];

  @override
  void dispose() {
    timer?.cancel();
    Voice.stopListening();
    Voice.stop();
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  void _start(bool realMode) {
    setState(() {
      real = realMode;
      started = true;
      turn = 0;
      msgs.clear();
      scores.clear();
      finished = false;
    });
    _partner();
  }

  void _partner() {
    msgs.add(_Msg(false, line.them, line.themFa));
    hint = false;
    revealed = false;
    heard = '';
    input.clear();
    setState(() {});
    _toEnd();
    Voice.say(line.them, rate: slow ? 0.38 : null);
    timer?.cancel();
    if (real) {
      left = 25;
      timer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) return;
        setState(() => left--);
        if (left <= 0) {
          t.cancel();
          _submit(timeout: true);
        }
      });
    }
  }

  void _toEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (scroll.hasClients) scroll.animateTo(scroll.position.maxScrollExtent + 200, duration: const Duration(milliseconds: 350), curve: Curves.easeOut);
    });
  }

  Future<void> _mic() async {
    if (Voice.listening.value) {
      await Voice.stopListening();
      return;
    }
    final ok = await Voice.listen((w, fin) {
      if (!mounted) return;
      setState(() {
        heard = w;
        input.text = w;
      });
      if (fin && w.trim().isNotEmpty) _submit();
    }, listenFor: const Duration(seconds: 25), pauseFor: const Duration(seconds: 3));
    if (!ok && mounted) toast(context, 'تشخیص گفتار در دسترس نیست؛ جوابت را تایپ کن.');
  }

  /// Score = best similarity with the model answer or any accepted answer,
  /// with a bonus when the learner uses one of the scene's key phrases.
  double _score(String said) {
    if (said.trim().isEmpty) return 0;
    final accepted = [line.you, ...line.alts];
    var sc = TextMatch.best(said, accepted);
    final words = TextMatch.words(said);
    if (words.length >= 3) sc = sc < 0.45 ? 0.45 + sc * 0.3 : sc; // a full, different sentence is still communication
    for (final p in s.phrases) {
      final core = TextMatch.normalize(p[0].replaceAll('…', ''));
      if (core.length > 6 && TextMatch.normalize(said).contains(core.split(' ').take(3).join(' '))) sc += 0.1;
    }
    if (revealed) sc *= 0.5;
    if (hint) sc *= 0.85;
    return sc.clamp(0.0, 1.0);
  }

  void _submit({bool timeout = false}) {
    if (finished || msgs.isEmpty || msgs.last.me) return;
    timer?.cancel();
    Voice.stopListening();
    final said = input.text.trim();
    final sc = timeout && said.isEmpty ? 0.0 : _score(said);
    scores.add(sc);
    msgs.add(_Msg(true, said.isEmpty ? '(سکوت… وقت تمام شد)' : said, '', sc));
    setState(() {});
    _toEnd();
    Future.delayed(const Duration(milliseconds: 1500), () {
      if (!mounted) return;
      if (turn + 1 >= s.lines.length) {
        _finish();
      } else {
        turn++;
        _partner();
      }
    });
  }

  void _finish() {
    final pct = scores.isEmpty ? 0 : (scores.reduce((a, b) => a + b) * 100 / scores.length).round();
    final prev = Store.p.getInt('rp3_best_${s.id}') ?? -1;
    if (pct > prev) Store.p.setInt('rp3_best_${s.id}', pct);
    Store.addXp(10 + pct ~/ 5, skill: 'speaking');
    setState(() => finished = true);
    _toEnd();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(s.titleFa),
        actions: [
          ShareToClassButton(item: ShareItem.roleplay(s)),
          IconButton(
            tooltip: slow ? 'سرعت عادی' : 'آهسته‌تر',
            onPressed: () => setState(() => slow = !slow),
            icon: Icon(slow ? Icons.slow_motion_video_rounded : Icons.speed_rounded),
          ),
        ],
      ),
      body: started ? _chat(context) : _briefing(context),
    );
  }

  Widget _briefing(BuildContext context) {
    return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 40), children: [
      GradientBox(
        colors: const [Color(0xFF141E30), Color(0xFF243B55)],
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text(s.emoji, style: const TextStyle(fontSize: 40)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('پرونده مأموریت', style: TextStyle(color: Colors.white70, fontSize: 12)),
                Text(s.titleFa, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 19)),
                En(s.title, style: const TextStyle(color: Colors.white70)),
              ]),
            ),
            Pill(s.level, color: kAccent),
          ]),
          const SizedBox(height: 14),
          _brief(Icons.place_rounded, 'صحنه', s.settingFa),
          _brief(Icons.person_rounded, 'نقش تو', s.roleFa),
          _brief(Icons.record_voice_over_rounded, 'طرف مقابل', s.partnerFa),
          _brief(Icons.flag_rounded, 'مأموریت', s.goalFa),
        ]),
      ),
      const SectionTitle('جعبه‌ابزار عبارت‌ها'),
      for (final p in s.phrases)
        SoftCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [En(p[0], style: const TextStyle(fontWeight: FontWeight.w800)), Text(p[1], style: TextStyle(color: softText(context), fontSize: 13))])),
            SpeakButton(p[0]),
          ]),
        ),
      const SizedBox(height: 12),
      const InfoBox('در حالت «واقعی» ترجمه نمی‌بینی و برای هر جواب ۲۵ ثانیه وقت داری؛ درست مثل یک مکالمه واقعی. لازم نیست جوابت دقیقاً مثل نمونه باشد؛ هر جواب طبیعی که مأموریت را جلو ببرد امتیاز می‌گیرد.', icon: Icons.psychology_rounded, color: kSky),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: FilledButton.icon(onPressed: () => _start(false), icon: const Icon(Icons.school_rounded), label: const Text('حالت تمرینی'))),
        const SizedBox(width: 10),
        Expanded(
          child: FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: kPink),
            onPressed: () => _start(true),
            icon: const Icon(Icons.local_fire_department_rounded),
            label: const Text('حالت واقعی ⏱'),
          ),
        ),
      ]),
    ]);
  }

  Widget _brief(IconData ic, String t, String v) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(ic, color: kAccent, size: 18),
          const SizedBox(width: 8),
          Text('$t: ', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
          Expanded(child: Text(v, style: const TextStyle(color: Colors.white, height: 1.5))),
        ]),
      );

  Widget _chat(BuildContext context) {
    final waiting = !finished && msgs.isNotEmpty && !msgs.last.me;
    return Column(children: [
      LinearProgressIndicator(value: (turn + (finished ? 1 : 0)) / s.lines.length, minHeight: 4),
      Expanded(
        child: ListView(controller: scroll, padding: const EdgeInsets.fromLTRB(14, 12, 14, 20), children: [
          for (var i = 0; i < msgs.length; i++) _bubble(context, msgs[i], i),
          if (finished) _report(context),
        ]),
      ),
      if (waiting) _composer(context),
    ]);
  }

  Widget _bubble(BuildContext context, _Msg m, int i) {
    final turnIdx = msgs.sublist(0, i + 1).where((e) => !e.me).length - 1;
    final ln = s.lines[turnIdx.clamp(0, s.lines.length - 1)];
    if (!m.me) {
      return Align(
        alignment: AlignmentDirectional.centerEnd,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.all(12),
          constraints: const BoxConstraints(maxWidth: 520),
          decoration: BoxDecoration(color: cardColor(context), borderRadius: BorderRadius.circular(18), boxShadow: softShadow(context)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              Text(s.partnerFa, style: const TextStyle(fontSize: 11, color: kSky, fontWeight: FontWeight.w800)),
              const SizedBox(width: 6),
              SpeakButton(m.en, size: 18, rate: slow ? 0.38 : null),
            ]),
            En(m.en, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            if (!real || finished) Text(m.fa, style: TextStyle(color: softText(context), fontSize: 13)),
          ]),
        ),
      );
    }
    final sc = m.score ?? 0;
    final color = sc >= 0.75 ? kGood : (sc >= 0.45 ? kAccent : kBad);
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.all(12),
        constraints: const BoxConstraints(maxWidth: 520),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [kBrand.withAlpha(230), kPink.withAlpha(210)]),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Text('تو', style: TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w800)),
            const Spacer(),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(10)),
              child: Text('${(sc * 100).round()}٪', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 12)),
            ),
          ]),
          En(m.en, style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700)),
          const Divider(color: Colors.white24),
          Row(children: [
            const Icon(Icons.auto_awesome_rounded, color: Colors.white, size: 16),
            const SizedBox(width: 6),
            Expanded(child: En(ln.you, style: const TextStyle(color: Colors.white, fontSize: 13))),
            SpeakButton(ln.you, size: 18, color: Colors.white),
          ]),
          if (ln.tipFa.isNotEmpty) Text('💡 ${ln.tipFa}', style: const TextStyle(color: Colors.white, fontSize: 12, height: 1.5)),
        ]),
      ),
    );
  }

  Widget _composer(BuildContext context) {
    final words = line.you.split(' ');
    final hintText = words.map((w) => w.length <= 2 ? w : '${w[0]}${'_' * (w.length - 1 > 6 ? 6 : (w.length - 1 < 1 ? 1 : w.length - 1))}').join(' ');
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
        decoration: BoxDecoration(color: cardColor(context), boxShadow: softShadow(context)),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Text('نوبت تو${real ? ' • $left ثانیه' : ''}', style: TextStyle(fontWeight: FontWeight.w900, color: real && left <= 7 ? kBad : null)),
            const Spacer(),
            TextButton.icon(onPressed: () => setState(() => hint = true), icon: const Icon(Icons.lightbulb_rounded, size: 18), label: const Text('راهنما')),
            TextButton.icon(onPressed: () => setState(() => revealed = true), icon: const Icon(Icons.visibility_rounded, size: 18), label: const Text('جواب نمونه')),
          ]),
          if (!real) Align(alignment: AlignmentDirectional.centerStart, child: Text('بگو: ${line.youFa}', style: TextStyle(color: softText(context), fontSize: 13))),
          if (hint && !revealed) Align(alignment: AlignmentDirectional.centerStart, child: En(hintText, style: const TextStyle(fontWeight: FontWeight.w800, letterSpacing: 1))),
          if (revealed) Align(alignment: AlignmentDirectional.centerStart, child: En(line.you, style: const TextStyle(fontWeight: FontWeight.w800, color: kGood))),
          const SizedBox(height: 6),
          Row(children: [
            ValueListenableBuilder<bool>(
              valueListenable: Voice.listening,
              builder: (_, on, __) => MicButton(active: on, onTap: _mic, size: 54),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: input,
                textDirection: TextDirection.ltr,
                onSubmitted: (_) => _submit(),
                decoration: const InputDecoration(hintText: 'Speak or type your answer…'),
              ),
            ),
            IconButton.filled(onPressed: () => _submit(), icon: const Icon(Icons.send_rounded)),
          ]),
        ]),
      ),
    );
  }

  Widget _report(BuildContext context) {
    final pct = scores.isEmpty ? 0 : (scores.reduce((a, b) => a + b) * 100 / scores.length).round();
    final stars = pct >= 85 ? 3 : (pct >= 60 ? 2 : (pct >= 35 ? 1 : 0));
    final weak = <int>[for (var i = 0; i < scores.length; i++) if (scores[i] < 0.6) i];
    return GradientBox(
      colors: const [Color(0xFF0F2027), Color(0xFF2C5364)],
      child: Column(children: [
        Text('★' * stars + '☆' * (3 - stars), style: const TextStyle(color: kAccent, fontSize: 36)),
        Text('مأموریت ${pct >= 35 ? 'انجام شد' : 'نیمه‌تمام ماند'} • $pct٪', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 18)),
        const SizedBox(height: 8),
        Text(
          weak.isEmpty ? 'عالی! همه نوبت‌ها را طبیعی و درست جواب دادی. حالا حالت «واقعی» را امتحان کن.' : 'این نوبت‌ها را دوباره تمرین کن: ${weak.map((i) => '«${s.lines[i].you}»').join('  ')}',
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white, height: 1.6),
        ),
        const SizedBox(height: 12),
        Wrap(spacing: 10, runSpacing: 8, alignment: WrapAlignment.center, children: [
          FilledButton.icon(onPressed: () => _start(real), icon: const Icon(Icons.replay_rounded), label: const Text('دوباره')),
          FilledButton.tonalIcon(onPressed: () => _start(!real), icon: const Icon(Icons.swap_horiz_rounded), label: Text(real ? 'حالت تمرینی' : 'حالت واقعی')),
        ]),
      ]),
    );
  }
}
