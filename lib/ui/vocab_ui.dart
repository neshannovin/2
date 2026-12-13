import '../groups/share.dart';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/store.dart';
import '../core/voice.dart';
import '../data/clips.dart';
import '../data/content.dart';
import '../data/vocab.dart';
import 'clip_player.dart';
import 'book_page.dart';
import 'common.dart';
import 'picture_words.dart';
import 'quiz.dart';
import 'speak.dart';

/// Mixed vocabulary questions (meaning, reverse meaning, listening, spelling).
List<QItem> wordQuiz(List<Word> words, int n, {Random? rnd}) {
  final r = rnd ?? Random();
  final pool = List<Word>.from(words)..shuffle(r);
  final out = <QItem>[];
  for (var k = 0; k < n; k++) {
    final w = pool[k % pool.length];
    switch (k % 4) {
      case 0:
        out.add(QItem.mcq(sub: 'معنی این کلمه چیست؟', prompt: w.en, opts: [w.fa, ...Vocab.distractorsFa(w, 3, r)], optionsEn: false, r: r));
        break;
      case 1:
        out.add(QItem.mcq(sub: 'معادل انگلیسی کدام است؟', prompt: w.fa, promptEn: false, opts: [w.en, ...Vocab.distractorsEn(w, 3, r)], r: r));
        break;
      case 2:
        out.add(QItem.mcq(sub: 'بشنو و معنی را انتخاب کن', audio: w.en, opts: [w.fa, ...Vocab.distractorsFa(w, 3, r)], optionsEn: false, r: r));
        break;
      default:
        out.add(QItem(sub: 'بشنو و بنویس (معنی: ${w.fa})', audio: w.en, accept: [w.en]));
    }
  }
  out.shuffle(r);
  return out;
}

const _bookColors = <List<Color>>[
  kAurora,
  kOcean,
  [Color(0xFF12B5A6), Color(0xFF19C39C)],
  kSunset,
  kRose,
  kNight,
  // picture-word (video) books
  [Color(0xFF3A1C71), Color(0xFFB0306A), Color(0xFFFF8A5C)],
  [Color(0xFF0B1F4D), Color(0xFF3B2A8C), Color(0xFF00A6D6)],
  [Color(0xFF1B0F3B), Color(0xFF6C2BD9), Color(0xFF12B5A6)],
];

List<Color> bookColors(int b) => _bookColors[b.clamp(0, _bookColors.length - 1)];

Color strengthColor(int s) => const [Color(0xFFB8B3D6), Color(0xFFFF8A80), Color(0xFFFFB547), Color(0xFF7BC6FF), Color(0xFF6C4DFF), Color(0xFF19C39C)][s.clamp(0, 5)];
String strengthLabel(int s) => const ['جدید', 'تازه دیده', 'در حال یادگیری', 'آشنا', 'قوی', 'تسلط کامل'][s.clamp(0, 5)];

class StrengthDots extends StatelessWidget {
  final int s;
  const StrengthDots(this.s, {super.key});
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        for (var k = 1; k <= 5; k++)
          Container(
            width: 7,
            height: 7,
            margin: const EdgeInsets.symmetric(horizontal: 1.5),
            decoration: BoxDecoration(shape: BoxShape.circle, color: k <= s ? strengthColor(s) : strengthColor(0).withAlpha(90)),
          ),
      ]);
}

/// Beautiful bottom sheet with every detail of a word.
Future<void> showWordSheet(BuildContext context, Word w) {
  Voice.say(w.en);
  final hook = TextEditingController(text: Store.hook(w.id));
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (c) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(c).viewInsets.bottom),
      child: Container(
        decoration: BoxDecoration(color: cardColor(c), borderRadius: const BorderRadius.vertical(top: Radius.circular(30))),
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
        constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.92),
        child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Center(child: Container(width: 44, height: 5, decoration: BoxDecoration(color: Colors.grey.withAlpha(90), borderRadius: BorderRadius.circular(4)))),
          const SizedBox(height: 14),
          GradientBox(
            colors: bookColors(w.book),
            child: Column(children: [
              En(w.en, align: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 36, fontWeight: FontWeight.w900)),
              const SizedBox(height: 6),
              Text(w.fa, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                SpeakButton(w.en, color: Colors.white, size: 30),
                SpeakButton(w.en, rate: 0.22, color: Colors.white, size: 30),
              ]),
              Text('${Vocab.where(w)} • ${strengthLabel(Store.strength(w.id))}', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontSize: 12)),
              if (w.hasClips) ...[
                const SizedBox(height: 10),
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: const Color(0xFF3B2A8C)),
                  onPressed: () => openWordClips(c, w),
                  icon: const Icon(Icons.play_circle_fill_rounded),
                  label: Text('تماشای ${w.clips.length} کلیپ از فیلم و سریال'),
                ),
              ],
            ]),
          ),
          const SizedBox(height: 10),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Wrap(alignment: WrapAlignment.center, spacing: 4, children: [
              for (final ch in w.en.toUpperCase().split(''))
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                  decoration: BoxDecoration(color: kBrand.withAlpha(22), borderRadius: BorderRadius.circular(6)),
                  child: Text(ch, style: const TextStyle(fontWeight: FontWeight.w900, color: kBrand)),
                ),
            ]),
          ),
          if (w.hasClips) ...[const SizedBox(height: 14), WordClipStrip(word: w)],
          const SizedBox(height: 12),
          TextField(
            controller: hook,
            decoration: const InputDecoration(labelText: '🧠 تصویر ذهنی / جمله خودت با این کلمه', isDense: true),
            onChanged: (v) => Store.setHook(w.id, v.trim()),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: () {
                  Store.card(w.id);
                  Store.saveSrs();
                  Store.refresh();
                  Navigator.pop(c);
                  toast(context, '«${w.en}» به جعبه مرور اضافه شد');
                },
                icon: const Icon(Icons.add_task_rounded),
                label: const Text('افزودن به مرور'),
              ),
            ),
          ]),
        ])),
      ),
    ),
  ).whenComplete(() => Store.refresh());
}

class VocabHome extends StatefulWidget {
  const VocabHome({super.key});
  @override
  State<VocabHome> createState() => _VocabHomeState();
}

class _VocabHomeState extends State<VocabHome> {
  String q = '';

  List<Word> _search() {
    final t = q.trim().toLowerCase();
    if (t.isEmpty) return [];
    final out = <Word>[];
    final seen = <String>{};
    for (final b in Vocab.books) {
      for (final w in b) {
        if ((w.id.startsWith(t) || w.fa.contains(t)) && seen.add(w.id)) out.add(w);
        if (out.length >= 40) return out;
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: Store.tick,
      builder: (context, _, __) {
        final due = Store.dueIds().where((id) => Vocab.byId.containsKey(id)).toList();
        final stub = Store.stubborn().where((id) => Vocab.byId.containsKey(id)).toList();
        final total = Vocab.byId.length;
        final res = _search();
        return Scaffold(
          body: SafeArea(
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 100), children: [
              HeroHeader(
                title: 'واژگان',
                subtitle: '$total واژه با معنی فارسی • ${Vocab.mainBooks} کتاب و ${Vocab.mainBookIds.fold<int>(0, (a, b) => a + Vocab.unitCount(b))} درس • ${Clips.totalClips} کلیپ تصویری',
                icon: Icons.style_rounded,
                colors: kAurora,
                bottom: Row(children: [
                  _stat('${Store.learnedCount}', 'یادگرفته'),
                  _stat('${Store.masteredCount}', 'تسلط'),
                  _stat('${due.length}', 'مرور امروز'),
                ]),
              ),
              TextField(
                onChanged: (v) => setState(() => q = v),
                decoration: InputDecoration(prefixIcon: const Icon(Icons.search_rounded), hintText: 'جستجو در $total واژه (انگلیسی یا فارسی)...'),
              ),
              if (res.isNotEmpty) ...[
                const SizedBox(height: 8),
                for (final w in res)
                  SoftCard(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    onTap: () => showWordSheet(context, w),
                    child: Row(children: [
                      Expanded(child: En(w.en, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
                      Flexible(child: Text(w.fa, overflow: TextOverflow.ellipsis)),
                      const SizedBox(width: 8),
                      if (w.hasClips) ...[ClipBadge(w.clips.length), const SizedBox(width: 6)],
                      StrengthDots(Store.strength(w.id)),
                    ]),
                  ),
              ] else if (q.trim().isNotEmpty)
                const EmptyState(Icons.search_off_rounded, 'واژه‌ای پیدا نشد'),
              if (q.trim().isEmpty) ...[
                const SizedBox(height: 6),
                Row(children: [
                  Expanded(
                    child: _action(
                      context,
                      due.isEmpty ? '🎉 مروری نمانده' : 'مرور ${due.length} کارت',
                      'جعبه لایتنر هوشمند',
                      Icons.replay_circle_filled_rounded,
                      due.isEmpty ? kMint : kRose,
                      due.isEmpty ? null : () => push(context, FlashcardsPage(title: 'مرور امروز', words: due.take(60).map((e) => Vocab.byId[e]!).toList())),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _action(
                      context,
                      'کلمات سرسخت (${stub.length})',
                      'کلماتی که بارها فراموش شده‌اند',
                      Icons.local_fire_department_rounded,
                      kSunset,
                      stub.isEmpty ? null : () => push(context, FlashcardsPage(title: 'کلمات سرسخت', words: stub.take(30).map((e) => Vocab.byId[e]!).toList())),
                    ),
                  ),
                ]),
                if (Vocab.clipBookIds.isNotEmpty) ...[
                  const SectionTitle('🎬 لغات تصویری'),
                  const PictureWordsSection(),
                ],
                const SectionTitle('کتاب‌ها'),
                LayoutBuilder(builder: (context, cons) {
                  final ids = Vocab.mainBookIds;
                  final cols = cons.maxWidth >= 1000 ? 3 : (cons.maxWidth >= 700 ? 2 : 1);
                  if (cols == 1) {
                    return Column(children: [for (final b in ids) FadeIn(index: b, child: _bookCard(context, b))]);
                  }
                  final w = (cons.maxWidth - 12 * (cols - 1)) / cols;
                  return Wrap(spacing: 12, runSpacing: 0, children: [
                    for (final b in ids) SizedBox(width: w, child: FadeIn(index: b, child: _bookCard(context, b))),
                  ]);
                }),
              ],
            ]),
          ),
        );
      },
    );
  }

  Widget _stat(String v, String l) => Expanded(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 3),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(color: Colors.white.withAlpha(40), borderRadius: BorderRadius.circular(14)),
          child: Column(children: [
            Text(v, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
            Text(l, style: const TextStyle(color: Colors.white70, fontSize: 11)),
          ]),
        ),
      );

  Widget _action(BuildContext c, String t, String s, IconData ic, List<Color> cols, VoidCallback? f) => GradientBox(
        colors: f == null ? [Colors.blueGrey, Colors.blueGrey.shade300] : cols,
        padding: const EdgeInsets.all(14),
        onTap: f,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(ic, color: Colors.white, size: 28),
          const SizedBox(height: 8),
          Text(t, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
          Text(s, style: const TextStyle(color: Colors.white70, fontSize: 11)),
        ]),
      );

  Widget _bookCard(BuildContext context, int b) {
    final total = Vocab.books[b].length;
    final learned = Vocab.books[b].where((w) => Store.known(w.id)).length;
    final title = Vocab.bookTitles[b];
    return GradientBox(
      colors: bookColors(b),
      padding: const EdgeInsets.all(16),
      onTap: () => push(context, BookPage(book: b)),
      child: Row(children: [
        ProgressRing(
          value: total == 0 ? 0 : learned / total,
          size: 64,
          stroke: 7,
          colors: const [Colors.white, Color(0xFFFFF0B3)],
          child: Text('${b + 1}', style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900)),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(color: Colors.white, fontSize: 16.5, fontWeight: FontWeight.w900)),
            const SizedBox(height: 4),
            Text('$learned از $total کلمه • ${Vocab.unitCount(b)} درس', style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
            const SizedBox(height: 8),
            En(Vocab.books[b].take(4).map((w) => w.en).join(' · '), maxLines: 1, style: const TextStyle(color: Colors.white, fontSize: 12)),
          ]),
        ),
        const Icon(Icons.chevron_left_rounded, color: Colors.white),
      ]),
    );
  }
}

class UnitPage extends StatefulWidget {
  final int book, unit;
  const UnitPage({super.key, required this.book, required this.unit});
  @override
  State<UnitPage> createState() => _UnitPageState();
}

class _UnitPageState extends State<UnitPage> {
  int mode = 0; // 0 cards, 1 list, 2 grid
  int page = 0;
  final flipped = <String>{};
  final pc = PageController(viewportFraction: 0.84);

  int get book => widget.book;
  int get unit => widget.unit;
  List<Color> get cols => bookColors(book);

  @override
  void dispose() {
    pc.dispose();
    _wideCtrl?.dispose();
    for (final c in _oldCtrls) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _exam(List<Word> words) async {
    final res = await push<List<bool>>(context, QuizRunner(title: 'آزمون ${Vocab.unitLabel(book, unit)}', items: wordQuiz(words, 12), skill: 'exam'));
    if (res == null || res.isEmpty) return;
    final pct = res.where((e) => e).length / res.length;
    Store.setUnitStars(book, unit, pct >= 0.95 ? 3 : (pct >= 0.8 ? 2 : (pct >= 0.6 ? 1 : 0)));
    Store.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final words = Vocab.unit(book, unit);
    return ValueListenableBuilder<int>(
      valueListenable: Store.tick,
      builder: (context, _, __) {
        final learned = words.where((w) => Store.known(w.id)).length;
        final stars = Store.unitStars(book, unit);
        final hasClips = words.any((w) => w.hasClips);
        final clipCount = words.fold<int>(0, (a, w) => a + w.clips.length);
        final acts = <List<dynamic>>[
          if (hasClips) ['کلیپ‌ها', Icons.movie_filter_rounded, const [Color(0xFF3B2A8C), Color(0xFFB04DFF)], () => openClips(context, words, title: '${Vocab.shortTitle(book)} • ${Vocab.unitLabel(book, unit)}')],
          if (hasClips) ['آزمون تصویری', Icons.live_tv_rounded, const [Color(0xFF6C2BD9), Color(0xFFFF5FA2)], () => push(context, ClipQuizPage(words: words, title: 'آزمون تصویری ${Vocab.unitLabel(book, unit)}'))],
          ['فلش‌کارت', Icons.style_rounded, kAurora, () => push(context, FlashcardsPage(title: Vocab.unitLabel(book, unit), words: words))],
          ['جفت‌سازی', Icons.extension_rounded, kOcean, () => push(context, MatchGame(words: words))],
          ['پادکست', Icons.podcasts_rounded, kNight, () => push(context, PodcastPage(words: words, title: Vocab.unitLabel(book, unit)))],
          ['بشنو و بزن', Icons.hearing_rounded, [kTeal, kGood], () {
            final r = Random();
            push(context, QuizRunner(title: 'شنیداری لغات', skill: 'listening', items: [
              for (final w in (List<Word>.from(words)..shuffle(r)).take(10))
                QItem.mcq(sub: 'بشنو و معنی را انتخاب کن', audio: w.en, opts: [w.fa, ...Vocab.distractorsFa(w, 3, r)], optionsEn: false, r: r),
            ]));
          }],
          ['تلفظ', Icons.mic_rounded, kSunset, () => push(context, SpeakDrill(title: 'تلفظ لغات', items: [for (final w in words) SpeakItem(w.en, w.fa)]))],
          ['املا', Icons.spellcheck_rounded, kRose, () => push(context, QuizRunner(title: 'املا', skill: 'writing', items: [
                for (final w in (List<Word>.from(words)..shuffle()).take(10)) QItem(sub: 'بشنو و بنویس (معنی: ${w.fa})', audio: w.en, accept: [w.en]),
              ]))],
          ['آزمون', Icons.workspace_premium_rounded, [kAccent, kOrange], () => _exam(words)],
        ];
        return Scaffold(
          appBar: AppBar(title: Text('${Vocab.shortTitle(book)} • ${Vocab.unitLabel(book, unit)}'), actions: [ShareToClassButton(item: ShareItem.unit(book, unit))]),
          body: ListView(padding: const EdgeInsets.symmetric(vertical: 8), children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: GradientBox(
                colors: cols,
                child: Row(children: [
                  ProgressRing(
                    value: learned / max(1, words.length),
                    size: 78,
                    colors: const [Colors.white, Color(0xFFFFF0B3)],
                    child: Text('$learned/${words.length}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(Vocab.unitLabel(book, unit), style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900)),
                      Text(Vocab.bookTitles[book], style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
                      const SizedBox(height: 6),
                      Row(children: [
                        for (var s = 0; s < 3; s++) Icon(s < stars ? Icons.star_rounded : Icons.star_border_rounded, color: const Color(0xFFFFE08A)),
                        if (hasClips) ...[const SizedBox(width: 8), Pill('🎬 $clipCount کلیپ', color: Colors.white24)],
                      ]),
                    ]),
                  ),
                  if (hasClips)
                    Pressable(
                      onTap: () => openClips(context, words, title: '${Vocab.shortTitle(book)} • ${Vocab.unitLabel(book, unit)}'),
                      child: Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white,
                          boxShadow: [BoxShadow(color: Colors.black.withAlpha(50), blurRadius: 16, offset: const Offset(0, 6))],
                        ),
                        child: Icon(Icons.play_arrow_rounded, size: 42, color: cols.first),
                      ),
                    ),
                ]),
              ),
            ),
            LayoutBuilder(builder: (context, cons) {
              if (cons.maxWidth >= 720) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                  child: Row(children: [
                    for (var k = 0; k < acts.length; k++)
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(left: k == acts.length - 1 ? 0 : 10),
                          child: _actTile(acts[k], height: 96),
                        ),
                      ),
                  ]),
                );
              }
              return SizedBox(
              height: 104,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                itemCount: acts.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (c, k) => SizedBox(width: 92, child: _actTile(acts[k])),
              ),
            );
            }),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: MaxWidth(520, child: SegmentedButton<int>(
                segments: [
                  const ButtonSegment(value: 0, icon: Icon(Icons.view_carousel_rounded), label: Text('کارت')),
                  const ButtonSegment(value: 1, icon: Icon(Icons.view_list_rounded), label: Text('فهرست')),
                  const ButtonSegment(value: 2, icon: Icon(Icons.grid_view_rounded), label: Text('شبکه')),
                  if (hasClips) const ButtonSegment(value: 3, icon: Icon(Icons.movie_rounded), label: Text('سینما')),
                ],
                selected: {mode},
                onSelectionChanged: (v) => setState(() => mode = v.first),
              )),
            ),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              child: mode == 3 && hasClips ? _cinema(words) : (mode == 0 ? _cards(words) : (mode == 1 ? _list(words) : _grid(words))),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: hasClips
                  ? const InfoBox('روش «لغات تصویری»: اول کلیپ را با زیرنویس ببین، بعد بدون زیرنویس گوش بده و در آخر جمله فیلم را با صدای خودت تکرار کن. دیدن واژه در یک صحنه واقعی، آن را در حافظه بلندمدت ماندگار می‌کند. 🎬', icon: Icons.movie_filter_rounded, color: Color(0xFF8E5CFF))
                  : const InfoBox('روش «کلیدواژه»: برای هر کلمه یک تصویر ذهنی خنده‌دار با یک کلمه فارسیِ هم‌صدا بساز. مثال: pale (رنگ‌پریده) ← «پیل» (فیل) رنگ‌پریده‌ای که ترسیده! روی هر کلمه بزن و تصویرت را بنویس.'),
            ),
          ]),
        );
      },
    );
  }

  Widget _actTile(List<dynamic> a, {double? height}) => Pressable(
        onTap: a[3] as VoidCallback,
        child: Container(
          height: height,
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: themed(context, a[2] as List<Color>), begin: Alignment.topRight, end: Alignment.bottomLeft),
            borderRadius: BorderRadius.circular(20),
            boxShadow: [BoxShadow(color: (a[2] as List<Color>).first.withAlpha(70), blurRadius: 10, offset: const Offset(0, 5))],
          ),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(a[1] as IconData, color: Colors.white, size: 30),
            const SizedBox(height: 6),
            Text(a[0] as String, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12.5)),
          ]),
        ),
      );

  PageController? _wideCtrl;
  final List<PageController> _oldCtrls = [];
  double _wideFrac = 0;

  PageController _ctrlFor(double width) {
    if (width < 720) return pc;
    final frac = (440 / width).clamp(0.3, 0.84);
    if (_wideCtrl == null || (frac - _wideFrac).abs() > 0.02) {
      final old = _wideCtrl;
      if (old != null) _oldCtrls.add(old); // disposed later, it may still be attached this frame
      _wideFrac = frac;
      _wideCtrl = PageController(viewportFraction: frac, initialPage: page);
    }
    return _wideCtrl!;
  }

  void _go(PageController c, int to, int n) {
    if (to < 0 || to >= n) return;
    c.animateToPage(to, duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic);
  }

  Widget _cards(List<Word> words) => LayoutBuilder(key: const ValueKey('cards'), builder: (context, cons) {
        final wide = cons.maxWidth >= 720;
        final ctrl = _ctrlFor(cons.maxWidth);
        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _go(ctrl, page + 1, words.length),
            const SingleActivator(LogicalKeyboardKey.arrowRight): () => _go(ctrl, page - 1, words.length),
            const SingleActivator(LogicalKeyboardKey.space): () => Voice.say(words[page].en),
          },
          child: Focus(autofocus: wide, child: _cardsBody(words, ctrl, wide)),
        );
      });

  Widget _cardsBody(List<Word> words, PageController ctrl, bool wide) => Column(children: [
        Row(children: [
          if (wide)
            IconButton.filledTonal(
              tooltip: 'قبلی',
              onPressed: page > 0 ? () => _go(ctrl, page - 1, words.length) : null,
              icon: const Icon(Icons.chevron_right_rounded),
            ),
          Expanded(
            child: SizedBox(
          height: wide ? 360 : 330,
          child: PageView.builder(
            controller: ctrl,
            itemCount: words.length,
            onPageChanged: (p) {
              setState(() => page = p);
              Voice.say(words[p].en);
            },
            itemBuilder: (c, k) {
              final w = words[k];
              final f = flipped.contains(w.id);
              final hook = Store.hook(w.id);
              return AnimatedPadding(
                duration: const Duration(milliseconds: 250),
                padding: EdgeInsets.symmetric(horizontal: 6, vertical: k == page ? 4 : 22),
                child: Pressable(
                  onTap: () => setState(() => f ? flipped.remove(w.id) : flipped.add(w.id)),
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 520),
                    switchInCurve: Curves.easeOutBack,
                    switchOutCurve: Curves.easeInCubic,
                    layoutBuilder: (cur, prev) => Stack(alignment: Alignment.center, children: [...prev, if (cur != null) cur]),
                    transitionBuilder: (child, a) => _flip(child, a, ValueKey('${w.id}$f')),
                    child: Container(
                      key: ValueKey('${w.id}$f'),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: f ? kSunset : cols, begin: Alignment.topRight, end: Alignment.bottomLeft),
                        borderRadius: BorderRadius.circular(30),
                        boxShadow: [BoxShadow(color: (f ? kOrange : cols.first).withAlpha(80), blurRadius: 22, offset: const Offset(0, 10))],
                      ),
                      padding: const EdgeInsets.all(20),
                      child: Column(children: [
                        Row(children: [
                          Pill('${k + 1}/${words.length}', color: Colors.white24),
                          const Spacer(),
                          if (w.hasClips) ...[ClipBadge(w.clips.length, light: true), const SizedBox(width: 8)],
                          StrengthDots(Store.strength(w.id)),
                        ]),
                        const Spacer(),
                        if (!f) ...[
                          FittedBox(fit: BoxFit.scaleDown, child: En(w.en, align: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 42, fontWeight: FontWeight.w900, letterSpacing: 0.5))),
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                            decoration: BoxDecoration(color: Colors.white.withAlpha(30), borderRadius: BorderRadius.circular(20)),
                            child: Text('${w.en.replaceAll(' ', '').length} حرف • ${strengthLabel(Store.strength(w.id))}', style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700)),
                          ),
                          if (w.hasClips) ...[
                            const SizedBox(height: 12),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                              child: Text.rich(
                                TextSpan(children: [
                                  const TextSpan(text: '🎬  '),
                                  TextSpan(text: '“${w.clips.first.title}”', style: const TextStyle(fontStyle: FontStyle.italic)),
                                ]),
                                textAlign: TextAlign.center,
                                textDirection: TextDirection.ltr,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.white70, fontSize: 13.5, height: 1.5),
                              ),
                            ),
                          ],
                          const SizedBox(height: 10),
                          const Text('لمس کن تا کارت بچرخد ↺', style: TextStyle(color: Colors.white60, fontSize: 12)),
                        ] else ...[
                          Text(w.fa, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w900)),
                          const SizedBox(height: 8),
                          En(w.en, style: const TextStyle(color: Colors.white70, fontSize: 18)),
                          if (hook.isNotEmpty) ...[const SizedBox(height: 10), Text('🧠 $hook', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white))],
                        ],
                        const Spacer(),
                        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                          SpeakButton(w.en, color: Colors.white, size: 30),
                          SpeakButton(w.en, rate: 0.22, color: Colors.white, size: 30),
                          if (w.hasClips) IconButton(tooltip: 'کلیپ‌ها', onPressed: () => openClips(context, words, word: w), icon: const Icon(Icons.smart_display_rounded, color: Colors.white, size: 30)),
                          IconButton(onPressed: () => showWordSheet(context, w), icon: const Icon(Icons.more_horiz_rounded, color: Colors.white, size: 30)),
                        ]),
                      ]),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
          ),
          if (wide)
            IconButton.filledTonal(
              tooltip: 'بعدی',
              onPressed: page < words.length - 1 ? () => _go(ctrl, page + 1, words.length) : null,
              icon: const Icon(Icons.chevron_left_rounded),
            ),
        ]),
        const SizedBox(height: 8),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var k = 0; k < words.length; k++)
            AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              width: k == page ? 18 : 6,
              height: 6,
              margin: const EdgeInsets.symmetric(horizontal: 2),
              decoration: BoxDecoration(color: k == page ? cols.first : cols.first.withAlpha(60), borderRadius: BorderRadius.circular(4)),
            ),
        ]),
      ]);

  /// 3D card flip used by the word cards.
  Widget _flip(Widget child, Animation<double> anim, Key front) {
    final rot = Tween<double>(begin: pi, end: 0).animate(anim);
    return AnimatedBuilder(
      animation: rot,
      child: child,
      builder: (context, w) {
        final under = w!.key != front;
        var tilt = ((anim.value - 0.5).abs() - 0.5) * 0.0025;
        tilt *= under ? -1.0 : 1.0;
        final v = under ? min(rot.value, pi / 2) : rot.value;
        return Transform(
          alignment: Alignment.center,
          transform: Matrix4.rotationY(v)..setEntry(3, 0, tilt),
          child: v > pi / 2 ? const SizedBox.shrink() : w,
        );
      },
    );
  }

  Widget _list(List<Word> words) => Padding(
        key: const ValueKey('list'),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: LayoutBuilder(builder: (context, cons) {
          final nCols = cons.maxWidth >= 720 ? 2 : 1;
          final w = (cons.maxWidth - 12 * (nCols - 1)) / nCols;
          return Wrap(spacing: 12, children: [
          for (var k = 0; k < words.length; k++)
            SizedBox(width: w, child: FadeIn(
              index: k,
              child: SoftCard(
                padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
                onTap: () => showWordSheet(context, words[k]),
                child: Row(children: [
                  Container(
                    width: 36,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(gradient: LinearGradient(colors: cols), borderRadius: BorderRadius.circular(12)),
                    child: Text('${k + 1}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      En(words[k].en, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                      Text(words[k].fa, style: TextStyle(color: softText(context), fontSize: 13)),
                      if (Store.hook(words[k].id).isNotEmpty) Text('🧠 ${Store.hook(words[k].id)}', style: const TextStyle(fontSize: 12, color: kBrand)),
                    ]),
                  ),
                  StrengthDots(Store.strength(words[k].id)),
                  SpeakButton(words[k].en),
                  if (words[k].hasClips) IconButton(tooltip: 'کلیپ‌ها', color: const Color(0xFF8E5CFF), onPressed: () => openClips(context, words, word: words[k]), icon: const Icon(Icons.smart_display_rounded)),
                ]),
              ),
            )),
        ]);
        }),
      );

  Widget _cinema(List<Word> words) => Padding(
        key: const ValueKey('cinema'),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(children: [
          for (var k = 0; k < words.length; k++)
            if (words[k].hasClips)
              FadeIn(
                index: k,
                child: SoftCard(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Container(
                        width: 34,
                        height: 34,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(gradient: LinearGradient(colors: cols), borderRadius: BorderRadius.circular(11)),
                        child: Text('${k + 1}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          En(words[k].en, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
                          Text(words[k].fa, style: TextStyle(color: softText(context), fontSize: 13)),
                        ]),
                      ),
                      StrengthDots(Store.strength(words[k].id)),
                      SpeakButton(words[k].en),
                      SpeakButton(words[k].en, rate: 0.22),
                    ]),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 112,
                      child: ListView.builder(
                        scrollDirection: Axis.horizontal,
                        itemCount: words[k].clips.length,
                        itemBuilder: (c, n) => ClipTile(
                          word: words[k],
                          clip: words[k].clips[n],
                          n: n + 1,
                          width: 230,
                          onTap: () => openClips(context, words, word: words[k], clip: n),
                        ),
                      ),
                    ),
                  ]),
                ),
              ),
        ]),
      );

  Widget _grid(List<Word> words) => Padding(
        key: const ValueKey('grid'),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: GridView.extent(
          maxCrossAxisExtent: 230,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.55,
          children: [
            for (final w in words)
              Pressable(
                onTap: () => showWordSheet(context, w),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: strengthColor(Store.strength(w.id)).withAlpha(isDark(context) ? 60 : 38),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: strengthColor(Store.strength(w.id)).withAlpha(120), width: 1.5),
                  ),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    En(w.en, align: TextAlign.center, maxLines: 1, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 4),
                    Text(w.fa, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: softText(context))),
                    const SizedBox(height: 4),
                    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      StrengthDots(Store.strength(w.id)),
                      SpeakButton(w.en, size: 20),
                      if (w.hasClips) IconButton(iconSize: 20, tooltip: 'کلیپ‌ها', color: const Color(0xFF8E5CFF), onPressed: () => openClips(context, words, word: w), icon: const Icon(Icons.smart_display_rounded)),
                    ]),
                  ]),
                ),
              ),
          ],
        ),
      );
}


/// Hands-free "podcast" mode: listens through the unit automatically.
class PodcastPage extends StatefulWidget {
  final List<Word> words;
  final String title;
  const PodcastPage({super.key, required this.words, required this.title});
  @override
  State<PodcastPage> createState() => _PodcastPageState();
}

class _PodcastPageState extends State<PodcastPage> {
  int i = 0;
  bool playing = false;
  bool showFa = false;
  int session = 0;

  @override
  void dispose() {
    session++;
    Voice.stop();
    super.dispose();
  }

  Future<void> _loop() async {
    final my = ++session;
    setState(() => playing = true);
    while (mounted && my == session) {
      final w = widget.words[i];
      setState(() => showFa = false);
      await Voice.say(w.en);
      if (!mounted || my != session) return;
      await Future.delayed(const Duration(milliseconds: 700));
      if (!mounted || my != session) return;
      await Voice.say(w.en, rate: 0.25);
      if (!mounted || my != session) return;
      setState(() => showFa = true);
      await Future.delayed(const Duration(milliseconds: 1800));
      if (!mounted || my != session) return;
      setState(() => i = (i + 1) % widget.words.length);
    }
  }

  void _stop() {
    session++;
    Voice.stop();
    setState(() => playing = false);
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.words[i];
    return Scaffold(
      appBar: AppBar(title: Text('پادکست ${widget.title}')),
      body: MaxWidth(720, child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(children: [
          const InfoBox('حالت دست‌آزاد: گوشی را کنار بگذار؛ هر کلمه دو بار (عادی و آهسته) خوانده می‌شود و معنی‌اش نمایش داده می‌شود. برای پیاده‌روی و رفت‌وآمد عالی است.', icon: Icons.headphones_rounded, color: kBrand),
          const Spacer(),
          ProgressRing(
            value: (i + 1) / widget.words.length,
            size: 230,
            stroke: 12,
            track: kBrand.withAlpha(25),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                En(w.en, align: TextAlign.center, style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w900)),
                const SizedBox(height: 8),
                AnimatedOpacity(
                  opacity: showFa ? 1 : 0,
                  duration: const Duration(milliseconds: 300),
                  child: Text(w.fa, textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, color: kBrand, fontWeight: FontWeight.w700)),
                ),
              ]),
            ),
          ),
          const SizedBox(height: 10),
          Text('${i + 1} از ${widget.words.length}'),
          const Spacer(),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            IconButton(iconSize: 40, onPressed: () => setState(() => i = (i - 1 + widget.words.length) % widget.words.length), icon: const Icon(Icons.skip_next_rounded)),
            const SizedBox(width: 16),
            Pressable(
              onTap: playing ? _stop : _loop,
              child: Container(
                width: 84,
                height: 84,
                decoration: BoxDecoration(shape: BoxShape.circle, gradient: const LinearGradient(colors: kAurora), boxShadow: [BoxShadow(color: kBrand.withAlpha(90), blurRadius: 20)]),
                child: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: Colors.white, size: 46),
              ),
            ),
            const SizedBox(width: 16),
            IconButton(iconSize: 40, onPressed: () => setState(() => i = (i + 1) % widget.words.length), icon: const Icon(Icons.skip_previous_rounded)),
          ]),
          const SizedBox(height: 20),
        ]),
      )),
    );
  }
}

/// Flashcards with spaced repetition (forgot / hard / good / easy).
class FlashcardsPage extends StatefulWidget {
  final String title;
  final List<Word> words;
  const FlashcardsPage({super.key, required this.title, required this.words});
  @override
  State<FlashcardsPage> createState() => _FlashcardsPageState();
}

class _FlashcardsPageState extends State<FlashcardsPage> {
  late List<Word> queue;
  bool flipped = false;
  bool reverse = false; // Persian -> English
  int done = 0, good = 0;

  @override
  void initState() {
    super.initState();
    queue = List<Word>.from(widget.words);
    WidgetsBinding.instance.addPostFrameCallback((_) => _speakFront());
  }

  @override
  void dispose() {
    Store.saveSrs();
    super.dispose();
  }

  void _speakFront() {
    if (queue.isNotEmpty && !reverse) Voice.say(queue.first.en);
  }

  Future<void> _grade(int g) async {
    final w = queue.removeAt(0);
    Store.card(w.id).review(g);
    done++;
    if (g >= 2) good++;
    Store.refresh();
    if (g == 0) queue.add(w); // see it again in this session
    if (queue.isEmpty) {
      Store.saveSrs();
      await showResult(context, correct: good, total: done, skill: 'vocab');
      if (mounted) Navigator.pop(context);
      return;
    }
    setState(() => flipped = false);
    _speakFront();
  }

  @override
  Widget build(BuildContext context) {
    if (queue.isEmpty) return Scaffold(appBar: AppBar(title: Text(widget.title)), body: const Center(child: Text('کارتی نیست')));
    final w = queue.first;
    final hook = Store.hook(w.id);
    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.title} • ${queue.length} مانده'),
        actions: [
          IconButton(
            tooltip: 'جهت کارت',
            icon: const Icon(Icons.swap_horiz_rounded),
            onPressed: () => setState(() {
              reverse = !reverse;
              flipped = false;
            }),
          ),
        ],
      ),
      body: SafeArea(
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.space): () {
              setState(() => flipped = !flipped);
              if (flipped && reverse) Voice.say(w.en);
            },
            const SingleActivator(LogicalKeyboardKey.digit1): () { if (flipped) _grade(0); },
            const SingleActivator(LogicalKeyboardKey.digit2): () { if (flipped) _grade(1); },
            const SingleActivator(LogicalKeyboardKey.digit3): () { if (flipped) _grade(2); },
            const SingleActivator(LogicalKeyboardKey.digit4): () { if (flipped) _grade(3); },
            const SingleActivator(LogicalKeyboardKey.keyP): () => Voice.say(w.en),
          },
          child: Focus(
            autofocus: true,
            child: MaxWidth(
              680,
              child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(children: [
            Expanded(
              child: GestureDetector(
                onTap: () {
                  setState(() => flipped = !flipped);
                  if (flipped && reverse) Voice.say(w.en);
                },
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  transitionBuilder: (child, anim) => ScaleTransition(scale: anim, child: child),
                  child: Container(
                    key: ValueKey('${w.id}$flipped$reverse'),
                    width: double.infinity,
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: flipped ? [kAccent.withAlpha(200), Colors.orange] : [kBrand, kBrand2],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(28),
                    ),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      if (!flipped && !reverse || flipped && reverse) ...[
                        En(w.en, align: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 40, fontWeight: FontWeight.w900)),
                        SpeakButton(w.en, color: Colors.white, size: 34),
                      ],
                      if (flipped && !reverse || !flipped && reverse)
                        Text(w.fa, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.bold)),
                      if (flipped && hook.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        Text('🧠 $hook', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 16)),
                      ],
                      if (flipped && w.hasClips) ...[
                        const SizedBox(height: 14),
                        CaptionText(w.clips.first.title, w.en, size: 15),
                        const SizedBox(height: 8),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(backgroundColor: Colors.white24),
                          onPressed: () => openWordClips(context, w),
                          icon: const Icon(Icons.smart_display_rounded),
                          label: Text('دیدن ${w.clips.length} کلیپ'),
                        ),
                      ],
                      const SizedBox(height: 18),
                      if (!flipped) const Text('برای دیدن پاسخ لمس کن', style: TextStyle(color: Colors.white70)),
                    ]),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            if (flipped)
              Row(children: [
                _g('یادم نبود', kBad, 0),
                _g('سخت', Colors.orange, 1),
                _g('خوب', kGood, 2),
                _g('آسان', Colors.blue, 3),
              ])
            else
              SizedBox(
                width: double.infinity,
                height: 54,
                child: FilledButton(onPressed: () {
                  setState(() => flipped = true);
                  if (reverse) Voice.say(w.en);
                }, child: const Text('نمایش پاسخ')),
              ),
            if (isWide(context))
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('میان‌بر: Space برگرداندن کارت • P تلفظ • ۱ تا ۴ امتیاز', style: TextStyle(fontSize: 11.5, color: softText(context))),
              ),
          ]),
        ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _g(String t, Color c, int g) => Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: c, minimumSize: const Size.fromHeight(54), padding: EdgeInsets.zero),
            onPressed: () => _grade(g),
            child: Text(t),
          ),
        ),
      );
}

/// Tap-to-match game, 5 pairs per round.
class MatchGame extends StatefulWidget {
  final List<Word> words;
  const MatchGame({super.key, required this.words});
  @override
  State<MatchGame> createState() => _MatchGameState();
}

class _MatchGameState extends State<MatchGame> {
  final r = Random();
  late List<Word> all;
  int round = 0;
  List<Word> cur = [];
  List<Word> left = [], right = [];
  final matched = <String>{};
  Word? selL, selR;
  int mistakes = 0;
  String? flashBad;
  final sw = Stopwatch()..start();

  @override
  void initState() {
    super.initState();
    all = List<Word>.from(widget.words)..shuffle(r);
    _setup();
  }

  int get rounds => (all.length / 5).ceil();

  void _setup() {
    cur = all.skip(round * 5).take(5).toList();
    left = List<Word>.from(cur)..shuffle(r);
    right = List<Word>.from(cur)..shuffle(r);
    matched.clear();
    selL = selR = null;
  }

  Future<void> _try() async {
    if (selL == null || selR == null) return;
    if (selL!.id == selR!.id) {
      matched.add(selL!.id);
      Voice.say(selL!.en);
      selL = selR = null;
      setState(() {});
      if (matched.length == cur.length) {
        if (round + 1 < rounds) {
          await Future.delayed(const Duration(milliseconds: 400));
          setState(() {
            round++;
            _setup();
          });
        } else {
          final total = all.length;
          final secs = sw.elapsed.inSeconds;
          await showResult(context, correct: max(0, total - mistakes), total: total, skill: 'vocab', note: 'زمان: $secs ثانیه • اشتباه: $mistakes');
          if (mounted) Navigator.pop(context);
        }
      }
    } else {
      mistakes++;
      setState(() => flashBad = '${selL!.id}|${selR!.id}');
      await Future.delayed(const Duration(milliseconds: 450));
      if (!mounted) return;
      setState(() {
        flashBad = null;
        selL = selR = null;
      });
    }
  }

  Widget _cell(Word w, bool isLeft) {
    final done = matched.contains(w.id);
    final sel = isLeft ? selL?.id == w.id : selR?.id == w.id;
    final bad = flashBad != null && sel;
    return Padding(
      padding: const EdgeInsets.all(5),
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 250),
        opacity: done ? 0.25 : 1,
        child: InkWell(
          onTap: done
              ? null
              : () {
                  setState(() {
                    if (isLeft) {
                      selL = w;
                      Voice.say(w.en);
                    } else {
                      selR = w;
                    }
                  });
                  _try();
                },
          borderRadius: BorderRadius.circular(14),
          child: Container(
            height: 62,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(
              color: bad ? kBad.withAlpha(60) : (sel ? kBrand.withAlpha(50) : Colors.grey.withAlpha(25)),
              border: Border.all(color: bad ? kBad : (sel ? kBrand : Colors.transparent), width: 2),
              borderRadius: BorderRadius.circular(14),
            ),
            child: isLeft
                ? En(w.en, align: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))
                : Text(w.fa, textAlign: TextAlign.center, style: const TextStyle(fontSize: 14), maxLines: 2, overflow: TextOverflow.ellipsis),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('جفت‌سازی • مرحله ${round + 1} از $rounds')),
      body: MaxWidth(820, child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(children: [
          Text('اشتباه: $mistakes', style: const TextStyle(color: kBad)),
          const SizedBox(height: 8),
          Expanded(
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: Column(children: [for (final w in right) _cell(w, false)])),
              Expanded(child: Column(children: [for (final w in left) _cell(w, true)])),
            ]),
          ),
        ]),
      )),
    );
  }
}
