import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import '../core/match.dart';
import '../core/store.dart';
import '../core/voice.dart';
import '../data/vocab.dart';
import '../series/series_data.dart';
import 'common.dart';
import '../cosmos/cosmos_ui.dart';

// =====================================================================
//  v3 – three stand-alone labs
//   1) MemoryGalaxyPage   «کهکشان حافظه»: every word you study is a star in
//      a spiral galaxy. Brightness = memory strength, red pulsing stars are
//      due for review, golden supernovas are mastered. Tap a star to review.
//   2) FluencyCapsulePage «کپسول زمان روان‌صحبتی»: speak 60 seconds a day on
//      a new prompt; the app measures words/min, vocabulary richness, filler
//      words and linking words, stores a capsule and charts your growth.
//   3) DebateArenaPage    «میدان مناظره»: argue against an opponent in three
//      timed rounds; scored on length, linking language and how directly you
//      answer the opponent's points. A model rebuttal follows every round.
// =====================================================================

class LabsV3Section extends StatelessWidget {
  const LabsV3Section({super.key});
  @override
  Widget build(BuildContext context) {
    Widget card(String emoji, String title, String sub, List<Color> colors, Widget page) => Expanded(
          child: GradientBox(
            colors: colors,
            padding: const EdgeInsets.all(14),
            margin: const EdgeInsets.all(4),
            onTap: () => push(context, page),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(emoji, style: const TextStyle(fontSize: 30)),
              const SizedBox(height: 6),
              Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 14)),
              const SizedBox(height: 4),
              Text(sub, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 11, height: 1.4)),
            ]),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SectionTitle('آزمایشگاه‌های ویژه نسخه ۴'),
      GradientBox(
        colors: const [Color(0xFF05060F), Color(0xFF1B2A6B), Color(0xFF6B3BD0)],
        padding: const EdgeInsets.all(16),
        margin: const EdgeInsets.all(4),
        onTap: () => push(context, const CosmosExplorer()),
        child: const Row(children: [
          Text('\u{1F52D}', style: TextStyle(fontSize: 34)),
          SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('اطلس کیهان', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16)),
              SizedBox(height: 4),
              Text('۲۶ جرم واقعی آسمان با اطلاعات نجومی، منظومه‌ی زنده، گذرنامه‌ی کیهانی و واژه‌های انگلیسی هر جهان.', style: TextStyle(color: Colors.white70, fontSize: 11.5, height: 1.5)),
            ]),
          ),
        ]),
      ),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        card('🌌', 'کهکشان حافظه', 'هر واژه یک ستاره؛ ستاره‌های قرمز منتظر مرورند.', const [Color(0xFF1A0B3D), Color(0xFF5B2BD9)], const MemoryGalaxyPage()),
        card('⏳', 'کپسول زمان', 'هر روز ۶۰ ثانیه حرف بزن و رشد روانی‌ات را ببین.', const [Color(0xFF0B3D3A), Color(0xFF12B5A6)], const FluencyCapsulePage()),
        card('⚔️', 'میدان مناظره', 'با حریف بحث کن؛ داور استدلالت را می‌سنجد.', const [Color(0xFF3D0B1F), Color(0xFFFF4F8B)], const DebateArenaPage()),
      ]),
    ]);
  }
}

// ------------------------------------------------------------ 1) galaxy
class _GStar {
  final String id, en, fa;
  final SrsCard card;
  _GStar(this.id, this.en, this.fa, this.card);
}

class MemoryGalaxyPage extends StatefulWidget {
  const MemoryGalaxyPage({super.key});
  @override
  State<MemoryGalaxyPage> createState() => _MemoryGalaxyPageState();
}

class _MemoryGalaxyPageState extends State<MemoryGalaxyPage> with SingleTickerProviderStateMixin {
  late final AnimationController ctrl = AnimationController(vsync: this, duration: const Duration(seconds: 40))..repeat();
  List<_GStar> stars = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final tv = TvProgress.words();
    final out = <_GStar>[];
    Store.srs.forEach((id, c) {
      String? en, fa;
      if (id.startsWith('tv:')) {
        final m = tv[id];
        if (m is Map) {
          en = '${m['w'] ?? ''}';
          fa = '${m['fa'] ?? ''}';
        }
      } else {
        final w = Vocab.byId[id];
        if (w != null) {
          en = w.en;
          fa = w.fa;
        }
      }
      if (en != null && en.isNotEmpty) out.add(_GStar(id, en, fa ?? '', c));
    });
    out.sort((a, b) => a.id.compareTo(b.id));
    stars = out;
  }

  @override
  void dispose() {
    ctrl.dispose();
    super.dispose();
  }

  bool _due(_GStar s) => s.card.due <= Store.today();

  Offset _pos(int i, Size size) {
    final n = max(1, stars.length);
    final k = i / n;
    final arm = i % 3;
    final ang = arm * 2 * pi / 3 + k * 5.5 + sin(i * 7.13) * 0.18;
    final r = (0.08 + 0.88 * sqrt(k)) * min(size.width, size.height) * 0.48;
    final jitter = sin(i * 12.9898) * 10;
    return Offset(size.width / 2 + cos(ang) * (r + jitter), size.height / 2 + sin(ang) * (r + jitter) * 0.62);
  }

  void _tap(Offset p, Size size) {
    if (stars.isEmpty) return;
    var best = -1;
    var bd = 1e9;
    for (var i = 0; i < stars.length; i++) {
      final d = (_pos(i, size) - p).distance;
      if (d < bd) {
        bd = d;
        best = i;
      }
    }
    if (best >= 0 && bd < 34) _review([stars[best]]);
  }

  Future<void> _review(List<_GStar> queue) async {
    for (final s in queue) {
      if (!mounted) return;
      Voice.say(s.en);
      final g = await showModalBottomSheet<int>(
        context: context,
        showDragHandle: true,
        builder: (ctx) => _ReviewSheet(star: s),
      );
      if (g == null) break;
      s.card.review(g);
      Store.saveSrs();
      Store.addXp(1, skill: 'vocab');
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final due = stars.where(_due).toList();
    final mastered = stars.where((s) => s.card.mastered).length;
    return Scaffold(
      backgroundColor: const Color(0xFF04030D),
      appBar: AppBar(title: const Text('کهکشان حافظه'), foregroundColor: Colors.white),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            _stat('⭐', '${stars.length}', 'ستاره'),
            _stat('🔴', '${due.length}', 'منتظر مرور'),
            _stat('💥', '$mastered', 'ابرنواختر'),
          ]),
        ),
        Expanded(
          child: stars.isEmpty
              ? const Center(
                  child: Padding(
                  padding: EdgeInsets.all(30),
                  child: Text('کهکشانت هنوز خالی است.\nاز بخش واژگان یا «صندوقچه واژه‌های سریال» واژه یاد بگیر تا اولین ستاره‌هایت متولد شوند.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white70, height: 1.8)),
                ))
              : LayoutBuilder(builder: (context, cons) {
                  final size = Size(cons.maxWidth, cons.maxHeight);
                  return GestureDetector(
                    onTapUp: (d) => _tap(d.localPosition, size),
                    child: AnimatedBuilder(
                      animation: ctrl,
                      builder: (_, __) => CustomPaint(size: size, painter: _GalaxyPainter(this, size, ctrl.value)),
                    ),
                  );
                }),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(children: [
              const Text('ستاره را لمس کن تا مرورش کنی • قرمزِ تپنده = وقت مرور • طلایی = تسلط کامل', textAlign: TextAlign.center, style: TextStyle(color: Colors.white60, fontSize: 12)),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: due.isEmpty ? null : () => _review(due.take(20).toList()),
                  icon: const Icon(Icons.rocket_launch_rounded),
                  label: Text(due.isEmpty ? 'امروز همه ستاره‌ها روشن‌اند ✨' : 'سفر مرور: ${min(20, due.length)} ستاره'),
                ),
              ),
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _stat(String e, String v, String l) => Expanded(
        child: Container(
          margin: const EdgeInsets.all(4),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(color: Colors.white.withAlpha(18), borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.white.withAlpha(30))),
          child: Column(children: [
            Text('$e $v', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 17)),
            Text(l, style: const TextStyle(color: Colors.white60, fontSize: 11)),
          ]),
        ),
      );
}

class _GalaxyPainter extends CustomPainter {
  final _MemoryGalaxyPageState st;
  final Size sz;
  final double v;
  _GalaxyPainter(this.st, this.sz, this.v);

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final core = min(size.width, size.height) * 0.22;
    canvas.drawCircle(c, core, Paint()..shader = RadialGradient(colors: [const Color(0xFFFFF1C9).withAlpha(170), const Color(0xFF7B3CFF).withAlpha(60), const Color(0x00000000)]).createShader(Rect.fromCircle(center: c, radius: core)));
    final t = v * 40;
    final p = Paint();
    for (var i = 0; i < st.stars.length; i++) {
      final s = st.stars[i];
      final o = st._pos(i, size);
      final strength = s.card.strength;
      final due = st._due(s);
      Color col;
      double r;
      if (s.card.mastered) {
        col = const Color(0xFFFFD166);
        r = 4.2;
      } else if (due) {
        col = const Color(0xFFFF4D6D);
        r = 2.6 + 1.4 * (0.5 + 0.5 * sin(t * 3 + i));
      } else {
        col = Color.lerp(const Color(0xFF7FA7FF), const Color(0xFF22E3FF), strength / 5)!;
        r = 2 + strength * 0.5;
      }
      p.shader = RadialGradient(colors: [col.withAlpha(120), col.withAlpha(0)]).createShader(Rect.fromCircle(center: o, radius: r * 4));
      canvas.drawCircle(o, r * 4, p);
      p.shader = null;
      p.color = col;
      canvas.drawCircle(o, r, p);
      if (st.stars.length <= 60 || s.card.mastered) {
        final tp = TextPainter(text: TextSpan(text: s.en, style: TextStyle(color: Colors.white.withAlpha(170), fontSize: 9)), textDirection: TextDirection.ltr)..layout();
        tp.paint(canvas, o + Offset(-tp.width / 2, r + 3));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _GalaxyPainter old) => true;
}

class _ReviewSheet extends StatefulWidget {
  final _GStar star;
  const _ReviewSheet({required this.star});
  @override
  State<_ReviewSheet> createState() => _ReviewSheetState();
}

class _ReviewSheetState extends State<_ReviewSheet> {
  bool show = false;
  @override
  Widget build(BuildContext context) {
    final s = widget.star;
    Widget g(int v, String l, Color c) => Expanded(
          child: Padding(
            padding: const EdgeInsets.all(3),
            child: FilledButton(style: FilledButton.styleFrom(backgroundColor: c, padding: const EdgeInsets.symmetric(vertical: 12)), onPressed: () => Navigator.pop(context, v), child: Text(l)),
          ),
        );
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [En(s.en, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900)), SpeakButton(s.en)]),
          const SizedBox(height: 10),
          if (show) Text(s.fa, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)) else OutlinedButton(onPressed: () => setState(() => show = true), child: const Text('نشان بده')),
          const SizedBox(height: 16),
          Row(children: [g(0, 'یادم رفت', kBad), g(1, 'سخت', kOrange), g(2, 'خوب', kSky), g(3, 'آسان', kGood)]),
        ]),
      ),
    );
  }
}

// ------------------------------------------------------------ 2) fluency capsule
const kCapsulePrompts = <List<String>>[
  ['Describe your perfect weekend.', 'آخر هفته ایده‌آلت را توصیف کن.'],
  ['Talk about a person who changed your life.', 'از کسی بگو که زندگی‌ات را تغییر داد.'],
  ['What would you do if you could not use your phone for a month?', 'اگر یک ماه نمی‌توانستی از گوشی استفاده کنی چه می‌کردی؟'],
  ['Describe the city you live in to a tourist.', 'شهرت را برای یک گردشگر توصیف کن.'],
  ['Tell the story of the best day of your life.', 'داستان بهترین روز زندگی‌ات را تعریف کن.'],
  ['Is it better to study abroad or at home? Why?', 'تحصیل در خارج بهتر است یا داخل؟ چرا؟'],
  ['Explain how to cook your favorite dish.', 'طرز پخت غذای محبوبت را توضیح بده.'],
  ['What are you most proud of?', 'به چه چیزی بیشتر از همه افتخار می‌کنی؟'],
  ['Describe a movie or series you love without saying its name.', 'فیلم یا سریالی را که دوست داری بدون گفتن اسمش توصیف کن.'],
  ['What will the world look like in 2050?', 'دنیا در سال ۲۰۵۰ چه شکلی خواهد بود؟'],
  ['Talk about a challenge you overcame.', 'از چالشی بگو که پشت سر گذاشتی.'],
  ['What is the most useful app on your phone and why?', 'مفیدترین اپ گوشی‌ات چیست و چرا؟'],
  ['Describe your dream house.', 'خانه رؤیایی‌ات را توصیف کن.'],
  ['Should homework be banned? Give your opinion.', 'آیا تکلیف مدرسه باید ممنوع شود؟ نظرت را بگو.'],
];
const _fillers = ['um', 'uh', 'er', 'like', 'you know', 'i mean', 'basically', 'actually', 'literally', 'kind of', 'sort of'];
const _links = ['because', 'so', 'but', 'however', 'although', 'also', 'then', 'finally', 'first', 'for example', 'for instance', 'on the other hand', 'in my opinion', 'that is why', 'which', 'while', 'besides', 'moreover', 'in addition', 'as a result', 'instead'];

int _countPhrases(String text, List<String> ps) {
  final t = ' ${TextMatch.normalize(text)} ';
  var n = 0;
  for (final p in ps) {
    n += RegExp(' ${RegExp.escape(p)} ').allMatches(t).length;
  }
  return n;
}

class FluencyCapsulePage extends StatefulWidget {
  const FluencyCapsulePage({super.key});
  @override
  State<FluencyCapsulePage> createState() => _FluencyCapsulePageState();
}

class _FluencyCapsulePageState extends State<FluencyCapsulePage> {
  String text = '';
  String base = '';
  bool running = false;
  int sec = 0;
  Timer? timer;
  Map<String, dynamic>? result;
  late int promptIdx = Store.today() % kCapsulePrompts.length;

  List<Map<String, dynamic>> get history {
    try {
      final l = jsonDecode(Store.p.getString('fluency_caps') ?? '[]') as List;
      return l.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    } catch (_) {
      return [];
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    Voice.stopListening();
    super.dispose();
  }

  Future<void> _listen() async {
    base = text;
    final ok = await Voice.listen((w, fin) {
      if (!mounted) return;
      setState(() => text = base.isEmpty ? w : '$base $w');
      if (fin && running && sec < 60) {
        Future.delayed(const Duration(milliseconds: 300), () {
          if (mounted && running && sec < 60) _listen();
        });
      }
    }, listenFor: const Duration(seconds: 60), pauseFor: const Duration(seconds: 6));
    if (!ok && mounted) toast(context, 'تشخیص گفتار در دسترس نیست.');
  }

  void _start() {
    setState(() {
      text = '';
      base = '';
      sec = 0;
      running = true;
      result = null;
    });
    _listen();
    timer?.cancel();
    timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      setState(() => sec++);
      if (sec >= 60) _stop();
    });
  }

  void _stop() {
    timer?.cancel();
    Voice.stopListening();
    final words = TextMatch.words(text);
    final secs = max(10, sec);
    final wpm = (words.length * 60 / secs).round();
    final uniq = words.isEmpty ? 0.0 : words.toSet().length / words.length;
    final fill = _countPhrases(text, _fillers);
    final links = _countPhrases(text, _links);
    final score = (min(1.0, wpm / 130) * 40 + uniq * 25 + min(1.0, links / 6) * 25 + max(0.0, 10 - fill * 2.0)).round().clamp(0, 100);
    final r = {'d': Store.today(), 'p': kCapsulePrompts[promptIdx][0], 'w': words.length, 'wpm': wpm, 'u': (uniq * 100).round(), 'f': fill, 'l': links, 's': score, 't': text};
    final h = history..add(r);
    Store.p.setString('fluency_caps', jsonEncode(h.length > 120 ? h.sublist(h.length - 120) : h));
    Store.addXp(8 + score ~/ 10, skill: 'speaking');
    setState(() {
      running = false;
      result = r;
    });
  }

  @override
  Widget build(BuildContext context) {
    final h = history;
    final pr = kCapsulePrompts[promptIdx];
    return Scaffold(
      appBar: AppBar(title: const Text('کپسول زمان روان‌صحبتی')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 40), children: [
        GradientBox(
          colors: const [Color(0xFF0B3D3A), Color(0xFF12B5A6)],
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Text('موضوع امروز', style: TextStyle(color: Colors.white70)),
              const Spacer(),
              IconButton(onPressed: running ? null : () => setState(() => promptIdx = (promptIdx + 1) % kCapsulePrompts.length), icon: const Icon(Icons.shuffle_rounded, color: Colors.white)),
            ]),
            En(pr[0], style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900)),
            Text(pr[1], style: const TextStyle(color: Colors.white70)),
            const SizedBox(height: 16),
            Center(
              child: ProgressRing(
                value: sec / 60,
                size: 130,
                colors: const [Colors.white, Color(0xFFB8FFF4)],
                child: Text(running ? '${60 - sec}' : '۶۰ ثانیه', style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w900)),
              ),
            ),
            const SizedBox(height: 12),
            Center(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: const Color(0xFF0B3D3A)),
                onPressed: running ? _stop : _start,
                icon: Icon(running ? Icons.stop_rounded : Icons.mic_rounded),
                label: Text(running ? 'پایان و ثبت کپسول' : 'شروع ضبط کپسول امروز'),
              ),
            ),
          ]),
        ),
        if (running || text.isNotEmpty) SoftCard(child: En(text.isEmpty ? '…' : text, style: const TextStyle(height: 1.6))),
        if (result != null) _resultCard(context, result!, h.length > 1 ? h.first : null),
        if (h.length >= 2) ...[
          const SectionTitle('نمودار رشد'),
          SoftCard(child: SizedBox(height: 160, child: CustomPaint(painter: _ChartPainter([for (final e in h) ((e['s'] as num?) ?? 0).toDouble()], kTeal), size: Size.infinite))),
        ],
        if (h.isNotEmpty) ...[
          const SectionTitle('کپسول‌های قبلی'),
          for (final e in h.reversed.take(10))
            SoftCard(
              child: Row(children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [En('${e['p']}', maxLines: 1), Text('${e['wpm']} واژه در دقیقه • تنوع ${e['u']}٪ • پرکننده ${e['f']} • پیوند ${e['l']}', style: TextStyle(fontSize: 12, color: softText(context)))])),
                Pill('${e['s']}', color: kTeal),
              ]),
            ),
        ],
        const SizedBox(height: 8),
        const InfoBox('کپسول زمان هر روز یک «عکس» از صحبت کردنت می‌گیرد: سرعت (واژه در دقیقه)، تنوع واژگان، تعداد پرکننده‌ها (um, like…) و واژه‌های پیوندی (because, however…). یک ماه بعد کپسول اولت را با امروز مقایسه کن!', icon: Icons.hourglass_top_rounded, color: kTeal),
      ]),
    );
  }

  Widget _resultCard(BuildContext context, Map<String, dynamic> r, Map<String, dynamic>? first) {
    Widget m(String l, String v, String tip) => Expanded(
          child: Column(children: [
            Text(v, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 20)),
            Text(l, style: const TextStyle(fontSize: 11)),
            Text(tip, textAlign: TextAlign.center, style: TextStyle(fontSize: 10, color: softText(context))),
          ]),
        );
    return SoftCard(
      child: Column(children: [
        Text('امتیاز روانی امروز: ${r['s']}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
        const SizedBox(height: 10),
        Row(children: [
          m('واژه/دقیقه', '${r['wpm']}', 'بومی: ۱۲۰–۱۶۰'),
          m('تنوع واژگان', '${r['u']}٪', 'بالای ۵۰٪ عالی'),
          m('پرکننده', '${r['f']}', 'هرچه کمتر بهتر'),
          m('پیوندی', '${r['l']}', 'دست‌کم ۴'),
        ]),
        if (first != null) ...[
          const Divider(),
          Text('نسبت به اولین کپسولت: سرعت ${(r['wpm'] as int) - ((first['wpm'] as num?)?.toInt() ?? 0)} + و امتیاز ${(r['s'] as int) - ((first['s'] as num?)?.toInt() ?? 0)} +', style: const TextStyle(fontWeight: FontWeight.w800, color: kTeal)),
        ],
      ]),
    );
  }
}

class _ChartPainter extends CustomPainter {
  final List<double> v;
  final Color color;
  _ChartPainter(this.v, this.color);
  @override
  void paint(Canvas canvas, Size size) {
    if (v.length < 2) return;
    final path = Path();
    for (var i = 0; i < v.length; i++) {
      final x = size.width * i / (v.length - 1);
      final y = size.height - size.height * (v[i].clamp(0, 100) / 100);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    final fill = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(fill, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [color.withAlpha(110), color.withAlpha(0)]).createShader(Offset.zero & size));
    canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = color);
  }

  @override
  bool shouldRepaint(covariant _ChartPainter old) => true;
}

// ------------------------------------------------------------ 3) debate arena
class _Round {
  final String claim, claimFa, rebuttal;
  final List<String> keys; // words a good answer should address
  const _Round(this.claim, this.claimFa, this.rebuttal, this.keys);
}

class _Debate {
  final String emoji, title, titleFa;
  final List<_Round> rounds;
  const _Debate(this.emoji, this.title, this.titleFa, this.rounds);
}

const _kDebates = <_Debate>[
  _Debate('🤖', 'AI will take most of our jobs.', 'هوش مصنوعی بیشتر شغل‌های ما را می‌گیرد.', [
    _Round('AI can already write, draw and code. Soon companies will not need people.', 'هوش مصنوعی همین حالا می‌نویسد، نقاشی می‌کند و کد می‌زند؛ به‌زودی شرکت‌ها به آدم نیاز ندارند.', 'I see your point, but AI mostly automates tasks, not whole jobs. People who use AI will replace people who don\'t.', ['tasks', 'jobs', 'people', 'companies']),
    _Round('History shows that machines always destroy jobs.', 'تاریخ نشان می‌دهد ماشین‌ها همیشه شغل‌ها را نابود می‌کنند.', 'Actually, history shows the opposite: machines destroyed some jobs but created many new ones, like web designers and app developers.', ['history', 'new', 'created', 'machines']),
    _Round('Even if new jobs appear, older workers can\'t learn them.', 'حتی اگر شغل جدید بیاید، کارگران مسن نمی‌توانند یادشان بگیرند.', 'That\'s a fair concern. That is why governments and companies should invest in training, and many older people learn new skills online.', ['training', 'learn', 'older', 'skills']),
  ]),
  _Debate('📱', 'Social media does more harm than good.', 'شبکه‌های اجتماعی بیشتر ضرر دارند تا فایده.', [
    _Round('Social media makes young people anxious and lonely.', 'شبکه‌های اجتماعی جوانان را مضطرب و تنها می‌کند.', 'It can, but it also helps lonely people find communities and support. The problem is how we use it, not the tool itself.', ['anxious', 'lonely', 'young', 'use']),
    _Round('Fake news spreads faster than the truth online.', 'اخبار جعلی آنلاین سریع‌تر از حقیقت پخش می‌شود.', 'True, but social media also lets journalists and ordinary people report the truth instantly. Media literacy is the solution.', ['fake', 'news', 'truth', 'spread']),
    _Round('People waste hours every day scrolling.', 'مردم هر روز ساعت‌ها وقتشان را با اسکرول کردن هدر می‌دهند.', 'Some do, but many people learn languages, start businesses and find jobs through social media. Time limits can fix the scrolling problem.', ['waste', 'hours', 'scrolling', 'time']),
  ]),
  _Debate('🏙', 'Living in a big city is better than living in a village.', 'زندگی در شهر بزرگ از روستا بهتر است.', [
    _Round('Cities have better jobs, hospitals and universities.', 'شهرها شغل، بیمارستان و دانشگاه بهتری دارند.', 'That\'s true, but villages offer cleaner air, lower costs and a stronger sense of community, and remote work now brings jobs anywhere.', ['jobs', 'hospitals', 'universities', 'cities']),
    _Round('Villages are boring for young people.', 'روستاها برای جوان‌ها خسته‌کننده‌اند.', 'Boring is subjective. Many young people enjoy nature, sports and a slower life, and the internet connects them to everything.', ['boring', 'young', 'people']),
    _Round('In cities you meet more interesting people.', 'در شهر آدم‌های جالب‌تری می‌بینی.', 'You meet more people, but often less deeply. In small towns relationships are stronger and neighbors actually know each other.', ['meet', 'people', 'interesting']),
  ]),
  _Debate('🎓', 'University degrees are no longer necessary.', 'مدرک دانشگاهی دیگر لازم نیست.', [
    _Round('You can learn everything online for free.', 'همه‌چیز را می‌شود رایگان آنلاین یاد گرفت.', 'You can learn a lot online, but universities give structure, feedback, research labs and a network that free videos can\'t.', ['online', 'free', 'learn']),
    _Round('Many billionaires dropped out of college.', 'خیلی از میلیاردرها ترک تحصیل کردند.', 'Those are rare exceptions. Statistically, graduates earn more and are unemployed less often than non-graduates.', ['billionaires', 'dropped', 'college']),
    _Round('University is too expensive and puts students in debt.', 'دانشگاه خیلی گران است و دانشجو را بدهکار می‌کند.', 'That\'s a real problem, but the solution is scholarships and cheaper education, not getting rid of degrees.', ['expensive', 'debt', 'students']),
  ]),
  _Debate('🏠', 'Working from home is better than working in an office.', 'دورکاری از کار در دفتر بهتر است.', [
    _Round('At home there are no commutes and you save hours every week.', 'در خانه رفت‌وآمد نیست و هر هفته ساعت‌ها صرفه‌جویی می‌کنی.', 'Saving time is great, but many people lose the line between work and life, so they end up working longer hours.', ['commutes', 'save', 'hours']),
    _Round('People are more productive at home.', 'آدم‌ها در خانه بهره‌وری بیشتری دارند.', 'Some are, but studies also show that creativity and mentoring suffer without face-to-face contact, especially for junior employees.', ['productive', 'home', 'people']),
    _Round('Offices are expensive and bad for the environment.', 'دفترها گران و برای محیط‌زیست مضرند.', 'That is a strong point. Maybe the best answer is a hybrid model: fewer office days and smaller, greener offices.', ['expensive', 'environment', 'offices']),
  ]),
  _Debate('🥩', 'Everyone should become vegetarian.', 'همه باید گیاه‌خوار شوند.', [
    _Round('Meat production is destroying the planet.', 'تولید گوشت سیاره را نابود می‌کند.', 'It has a big impact, but eating less meat and choosing local farms can reduce it without forcing everyone to quit completely.', ['meat', 'planet', 'production']),
    _Round('A vegetarian diet is healthier.', 'رژیم گیاهی سالم‌تر است.', 'It can be, but only if it is balanced. A bad vegetarian diet full of sugar is not healthier than a balanced diet with some meat.', ['healthier', 'diet', 'vegetarian']),
    _Round('Killing animals for food is unethical.', 'کشتن حیوانات برای غذا غیراخلاقی است.', 'I respect that view, but food is also cultural and personal. Better animal welfare laws are a realistic first step.', ['animals', 'unethical', 'killing']),
  ]),
  _Debate('🎮', 'Video games are bad for children.', 'بازی‌های ویدیویی برای کودکان مضرند.', [
    _Round('Games make children violent.', 'بازی‌ها بچه‌ها را خشن می‌کنند.', 'Most research has found no strong link between games and real violence. Many games actually teach teamwork and problem-solving.', ['violent', 'children', 'games']),
    _Round('Kids who play games don\'t do sports.', 'بچه‌هایی که بازی می‌کنند ورزش نمی‌کنند.', 'Balance is the key. Parents can set limits, and some games even get kids moving, like dance and VR games.', ['sports', 'kids', 'play']),
    _Round('Games are a waste of time compared to reading.', 'بازی در مقایسه با کتاب خواندن اتلاف وقت است.', 'Reading is valuable, but games can tell stories too, and many kids learn English thanks to games.', ['waste', 'time', 'reading']),
  ]),
  _Debate('✈️', 'Tourism does more harm than good to cities.', 'گردشگری بیشتر به شهرها ضرر می‌زند تا سود.', [
    _Round('Tourists make rent too expensive for locals.', 'گردشگرها اجاره را برای مردم محلی گران می‌کنند.', 'Short-term rentals can raise prices, but cities can regulate them, like Barcelona and Amsterdam did.', ['rent', 'expensive', 'locals', 'tourists']),
    _Round('Tourism destroys local culture.', 'گردشگری فرهنگ محلی را نابود می‌کند.', 'Actually, tourism often helps preserve culture, because traditional crafts, music and food become a source of income.', ['culture', 'local', 'destroys']),
    _Round('Tourists create pollution and crowds.', 'گردشگرها آلودگی و شلوغی ایجاد می‌کنند.', 'That\'s true in some places, but tourist taxes can fund clean-up and public transport, so the benefits can outweigh the costs.', ['pollution', 'crowds', 'tourists']),
  ]),
];

const _debateLinks = ['i see your point', 'that is a fair point', 'that\'s a fair point', 'however', 'on the other hand', 'actually', 'in fact', 'for example', 'for instance', 'because', 'therefore', 'although', 'research shows', 'studies show', 'i disagree', 'let me push back', 'the problem is', 'that is why', 'that\'s why', 'it depends', 'in my opinion', 'but'];

class DebateArenaPage extends StatefulWidget {
  const DebateArenaPage({super.key});
  @override
  State<DebateArenaPage> createState() => _DebateArenaPageState();
}

class _DebateArenaPageState extends State<DebateArenaPage> {
  _Debate? d;
  int round = 0;
  final input = TextEditingController();
  final scores = <int>[];
  bool judged = false;
  Timer? timer;
  int left = 45;

  @override
  void dispose() {
    timer?.cancel();
    Voice.stopListening();
    Voice.stop();
    input.dispose();
    super.dispose();
  }

  void _open(_Debate x) {
    setState(() {
      d = x;
      round = 0;
      scores.clear();
    });
    _newRound();
  }

  void _newRound() {
    judged = false;
    input.clear();
    left = 45;
    Voice.say(d!.rounds[round].claim);
    timer?.cancel();
    timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      setState(() => left--);
      if (left <= 0) {
        t.cancel();
        _judge();
      }
    });
    setState(() {});
  }

  Future<void> _mic() async {
    if (Voice.listening.value) {
      await Voice.stopListening();
      return;
    }
    final base = input.text;
    final ok = await Voice.listen((w, fin) {
      if (mounted) setState(() => input.text = base.isEmpty ? w : '$base $w');
    }, listenFor: const Duration(seconds: 45), pauseFor: const Duration(seconds: 5));
    if (!ok && mounted) toast(context, 'تشخیص گفتار در دسترس نیست؛ استدلالت را تایپ کن.');
  }

  int _scoreOf(String text, _Round r) {
    final words = TextMatch.words(text);
    if (words.isEmpty) return 0;
    final lenPts = min(35, words.length * 35 ~/ 30);
    final linkPts = min(30, _countPhrases(text, _debateLinks) * 10);
    final norm = TextMatch.normalize(text);
    final hit = r.keys.where((k) => norm.contains(k.toLowerCase())).length;
    final addrPts = min(25, hit * 25 ~/ max(1, min(2, r.keys.length)));
    final exPts = RegExp(r'\b(for example|for instance|like|such as|research|studies|percent|\d+)\b').hasMatch(norm) ? 10 : 0;
    return (lenPts + linkPts + addrPts + exPts).clamp(0, 100);
  }

  void _judge() {
    if (judged || d == null) return;
    timer?.cancel();
    Voice.stopListening();
    final sc = _scoreOf(input.text, d!.rounds[round]);
    scores.add(sc);
    Store.addXp(3 + sc ~/ 20, skill: 'speaking');
    setState(() => judged = true);
  }

  @override
  Widget build(BuildContext context) {
    final x = d;
    return Scaffold(
      appBar: AppBar(title: Text(x == null ? 'میدان مناظره' : x.titleFa, maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: x == null ? _lobby(context) : _arena(context, x),
    );
  }

  Widget _lobby(BuildContext context) => ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 40), children: [
        const HeroHeader(
          title: 'Debate Arena',
          subtitle: 'حریف ادعایی مطرح می‌کند؛ تو ۴۵ ثانیه وقت داری مخالفت کنی. داور به طول استدلال، واژه‌های پیوندی، پاسخ مستقیم به حرف حریف و آوردن مثال امتیاز می‌دهد.',
          icon: Icons.gavel_rounded,
          colors: [Color(0xFF3D0B1F), Color(0xFFFF4F8B)],
        ),
        for (final e in _kDebates)
          MenuTile(icon: Icons.forum_rounded, color: kPink, title: '${e.emoji} ${e.titleFa}', subtitle: e.title, trailing: Text('${Store.p.getInt('deb_${e.title.hashCode}') ?? '–'}'), onTap: () => _open(e)),
        const SizedBox(height: 8),
        const InfoBox('عبارت‌های طلایی مناظره: I see your point, but… / That\'s a fair point, however… / Actually, research shows… / For example… / Let me push back on that.', icon: Icons.tips_and_updates_rounded, color: kPink),
      ]);

  Widget _arena(BuildContext context, _Debate x) {
    final r = x.rounds[round];
    final done = judged && round == x.rounds.length - 1;
    final total = scores.isEmpty ? 0 : scores.reduce((a, b) => a + b) ~/ scores.length;
    return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 40), children: [
      Row(children: [
        Pill('راند ${round + 1} از ${x.rounds.length}', color: kPink),
        const Spacer(),
        if (!judged) Text('⏱ $left', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18, color: left <= 10 ? kBad : null)),
      ]),
      const SizedBox(height: 8),
      GradientBox(
        colors: const [Color(0xFF2B0A16), Color(0xFF7A1238)],
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [const Text('🧑‍⚖️ حریف می‌گوید:', style: TextStyle(color: Colors.white70)), const Spacer(), SpeakButton(r.claim, color: Colors.white)]),
          En(r.claim, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
          Text(r.claimFa, style: const TextStyle(color: Colors.white70)),
        ]),
      ),
      const SizedBox(height: 8),
      TextField(controller: input, enabled: !judged, minLines: 3, maxLines: 6, textDirection: TextDirection.ltr, decoration: const InputDecoration(hintText: 'I see your point, but…')),
      const SizedBox(height: 8),
      if (!judged)
        Row(children: [
          ValueListenableBuilder<bool>(valueListenable: Voice.listening, builder: (_, on, __) => MicButton(active: on, onTap: _mic, size: 56)),
          const SizedBox(width: 12),
          Expanded(child: FilledButton.icon(onPressed: _judge, icon: const Icon(Icons.gavel_rounded), label: const Text('تحویل به داور'))),
        ]),
      if (judged) ...[
        SoftCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('رأی داور: ${scores.last} از ۱۰۰', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17, color: scores.last >= 70 ? kGood : (scores.last >= 40 ? kAccent : kBad))),
            const SizedBox(height: 6),
            Text('نکته‌هایی که حریف گفت و بهتر است جوابشان را بدهی: ${r.keys.join('، ')}', style: TextStyle(color: softText(context), fontSize: 12)),
            const Divider(),
            const Text('پاسخ نمونه یک مناظره‌گر حرفه‌ای:', style: TextStyle(fontWeight: FontWeight.w800)),
            Row(children: [Expanded(child: En(r.rebuttal, style: const TextStyle(height: 1.5))), SpeakButton(r.rebuttal)]),
          ]),
        ),
        if (!done)
          FilledButton.icon(
              onPressed: () {
                round++;
                _newRound();
              },
              icon: const Icon(Icons.arrow_back_rounded),
              label: const Text('راند بعد')),
        if (done)
          GradientBox(
            colors: total >= 60 ? const [Color(0xFF0B3D2E), Color(0xFF19C39C)] : const [Color(0xFF3D2A0B), Color(0xFFFFB547)],
            child: Column(children: [
              Text(total >= 60 ? '🏆 برنده مناظره شدی!' : '🤝 مناظره نزدیک بود!', style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900)),
              Text('میانگین امتیاز: $total', style: const TextStyle(color: Colors.white)),
              const SizedBox(height: 8),
              FilledButton.tonal(
                  onPressed: () {
                    final k = 'deb_${x.title.hashCode}';
                    if (total > (Store.p.getInt(k) ?? -1)) Store.p.setInt(k, total);
                    setState(() => d = null);
                  },
                  child: const Text('بازگشت به میدان')),
            ]),
          ),
      ],
    ]);
  }
}
