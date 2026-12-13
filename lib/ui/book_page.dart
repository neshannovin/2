import 'dart:math';
import 'package:flutter/material.dart';
import '../core/store.dart';
import '../data/clips.dart';
import '../data/vocab.dart';
import 'clip_player.dart';
import 'common.dart';
import 'picture_words.dart';
import 'quiz.dart';
import 'vocab_ui.dart';

/// A book as a journey: hero with a constellation of its words, "continue" button,
/// filters, in-book search and every lesson as a card with a preview of its words.
class BookPage extends StatefulWidget {
  final int book;
  const BookPage({super.key, required this.book});
  @override
  State<BookPage> createState() => _BookPageState();
}

enum _Filter { all, fresh, learning, done }

class _BookPageState extends State<BookPage> {
  _Filter filter = _Filter.all;
  String q = '';
  int get book => widget.book;

  int _status(int u) {
    final words = Vocab.unit(book, u);
    if (Store.unitStars(book, u) > 0) return 2;
    return words.any((w) => Store.known(w.id)) ? 1 : 0;
  }

  int? _current() {
    for (var u = 0; u < Vocab.unitCount(book); u++) {
      if (Store.unitStars(book, u) == 0) return u;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: Store.tick,
      builder: (context, _, __) {
        final cols = themed(context, bookColors(book));
        final n = Vocab.unitCount(book);
        final cur = _current();
        final lessons = [
          for (var u = 0; u < n; u++)
            if (filter == _Filter.all ||
                (filter == _Filter.fresh && _status(u) == 0) ||
                (filter == _Filter.learning && _status(u) == 1) ||
                (filter == _Filter.done && _status(u) == 2))
              u
        ];
        return Scaffold(
          body: CustomScrollView(slivers: [
            SliverAppBar(
              pinned: true,
              expandedHeight: 300,
              backgroundColor: cols.first,
              foregroundColor: Colors.white,
              title: Text(Vocab.shortTitle(book), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
              flexibleSpace: FlexibleSpaceBar(background: _hero(context, cols, cur)),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
              sliver: SliverToBoxAdapter(child: _actions(context, cols, cur)),
            ),
            if (Vocab.isClipBook(book))
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                sliver: SliverToBoxAdapter(child: ClipBookBanner(book: book)),
              ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              sliver: SliverToBoxAdapter(child: _searchAndFilter(context, cols)),
            ),
            if (q.trim().isNotEmpty)
              SliverPadding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), sliver: SliverToBoxAdapter(child: _searchResults(context, cols)))
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 60),
                sliver: SliverLayoutBuilder(builder: (context, cons) {
                  final wide = cons.crossAxisExtent >= 760;
                  if (lessons.isEmpty) {
                    return const SliverToBoxAdapter(child: EmptyState(Icons.filter_alt_off_rounded, 'درسی با این فیلتر نیست'));
                  }
                  if (wide) {
                    return SliverGrid(
                      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: cons.crossAxisExtent >= 1100 ? 380 : 460,
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 12,
                        mainAxisExtent: 196,
                      ),
                      delegate: SliverChildBuilderDelegate((c, k) => _LessonCard(book: book, unit: lessons[k], current: lessons[k] == cur, cols: cols, timeline: false, index: k), childCount: lessons.length),
                    );
                  }
                  return SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (c, k) => _LessonCard(book: book, unit: lessons[k], current: lessons[k] == cur, cols: cols, timeline: true, first: k == 0, last: k == lessons.length - 1, index: k),
                      childCount: lessons.length,
                    ),
                  );
                }),
              ),
          ]),
        );
      },
    );
  }

  Widget _hero(BuildContext context, List<Color> cols, int? cur) {
    final words = Vocab.books[book];
    final learned = words.where((w) => Store.known(w.id)).length;
    final n = Vocab.unitCount(book);
    var stars = 0, done = 0;
    for (var u = 0; u < n; u++) {
      final s = Store.unitStars(book, u);
      stars += s;
      if (s > 0) done++;
    }
    final title = Vocab.isClipBook(book) ? (Clips.setFor(book)?.fa ?? Vocab.bookTitles[book]) : Vocab.bookTitles[book];
    final sub = Vocab.isClipBook(book) ? (Clips.setFor(book)?.en ?? '') : '${words.length} واژه • $n درس';
    return Container(
      decoration: BoxDecoration(gradient: LinearGradient(colors: cols, begin: Alignment.topRight, end: Alignment.bottomLeft)),
      child: Stack(children: [
        Positioned.fill(child: CustomPaint(painter: _WordSky(words.take(60).map((w) => w.en).toList(), book))),
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.black.withAlpha(0), Colors.black.withAlpha(70)]),
            ),
          ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 56, 20, 18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.end, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                ProgressRing(
                  value: words.isEmpty ? 0 : learned / words.length,
                  size: 96,
                  stroke: 9,
                  colors: const [Colors.white, Color(0xFFFFF0B3)],
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text('${words.isEmpty ? 0 : (learned * 100 / words.length).round()}٪', style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900)),
                    const Text('یادگرفته', style: TextStyle(color: Colors.white70, fontSize: 10.5)),
                  ]),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900, height: 1.3)),
                    const SizedBox(height: 2),
                    En(sub, maxLines: 1, style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
                  ]),
                ),
              ]),
              const SizedBox(height: 14),
              Row(children: [
                _stat('$learned/${words.length}', 'واژه', Icons.style_rounded),
                _stat('$done/$n', 'درس', Icons.flag_rounded),
                _stat('$stars/${n * 3}', 'ستاره', Icons.star_rounded),
              ]),
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _stat(String v, String l, IconData ic) => Expanded(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 3),
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
          decoration: BoxDecoration(color: Colors.white.withAlpha(36), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white24)),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(ic, color: Colors.white, size: 16),
            const SizedBox(width: 5),
            Flexible(child: Text(v, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13.5))),
            const SizedBox(width: 3),
            Text(l, style: const TextStyle(color: Colors.white70, fontSize: 11)),
          ]),
        ),
      );

  Widget _actions(BuildContext context, List<Color> cols, int? cur) {
    final all = Vocab.books[book];
    return Row(children: [
      Expanded(
        flex: 3,
        child: _bigBtn(
          context,
          cur == null ? 'همه درس‌ها تمام شد 🎉' : 'ادامه: ${Vocab.unitLabel(book, cur)}',
          cur == null ? 'برای تسلط، آزمون جامع بده' : '${Vocab.unit(book, cur).length} واژه منتظرت هستند',
          Icons.play_arrow_rounded,
          cols,
          () => push(context, UnitPage(book: book, unit: cur ?? 0)),
        ),
      ),
      const SizedBox(width: 10),
      Expanded(
        flex: 2,
        child: _bigBtn(context, 'آزمون جامع', '۳۰ سؤال • ۱۵ دقیقه', Icons.workspace_premium_rounded, const [kAccent, kOrange],
            () => push(context, QuizRunner(title: 'آزمون جامع ${Vocab.shortTitle(book)}', items: wordQuiz(all, 30), skill: 'exam', timeLimitSec: 900))),
      ),
    ]);
  }

  Widget _bigBtn(BuildContext context, String t, String s, IconData ic, List<Color> cols, VoidCallback f) {
    final cs = themed(context, cols);
    return Pressable(
      onTap: f,
      child: Container(
        height: 74,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: cs, begin: Alignment.topRight, end: Alignment.bottomLeft),
          borderRadius: BorderRadius.circular(20),
          boxShadow: [BoxShadow(color: cs.first.withAlpha(80), blurRadius: 16, offset: const Offset(0, 7))],
        ),
        child: Row(children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(color: Colors.white.withAlpha(50), shape: BoxShape.circle),
            child: Icon(ic, color: Colors.white, size: 28),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 14.5)),
              Text(s, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 11.5)),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _searchAndFilter(BuildContext context, List<Color> cols) {
    const names = {_Filter.all: 'همه', _Filter.fresh: 'جدید', _Filter.learning: 'در حال یادگیری', _Filter.done: 'تمام‌شده'};
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(
        onChanged: (v) => setState(() => q = v),
        decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'جستجوی واژه در همین کتاب...', isDense: true),
      ),
      const SizedBox(height: 10),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final e in names.entries)
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: ChoiceChip(
                selected: filter == e.key,
                onSelected: (_) => setState(() => filter = e.key),
                label: Text(e.value),
                selectedColor: cols.first.withAlpha(60),
                showCheckmark: false,
                side: BorderSide(color: cols.first.withAlpha(filter == e.key ? 160 : 50)),
              ),
            ),
        ]),
      ),
    ]);
  }

  Widget _searchResults(BuildContext context, List<Color> cols) {
    final t = q.trim().toLowerCase();
    final res = Vocab.books[book].where((w) => w.id.contains(t) || w.fa.contains(t)).take(40).toList();
    if (res.isEmpty) return const EmptyState(Icons.search_off_rounded, 'در این کتاب پیدا نشد');
    return Column(children: [
      for (final w in res)
        SoftCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          onTap: () => showWordSheet(context, w),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                En(w.en, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                Text(w.fa, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: softText(context), fontSize: 12.5)),
              ]),
            ),
            if (w.hasClips) ...[ClipBadge(w.clips.length), const SizedBox(width: 6)],
            ActionChip(
              label: Text(Vocab.unitLabel(book, w.unit)),
              onPressed: () => push(context, UnitPage(book: book, unit: w.unit)),
            ),
          ]),
        ),
    ]);
  }
}

class _LessonCard extends StatelessWidget {
  final int book, unit, index;
  final bool current, timeline, first, last;
  final List<Color> cols;
  const _LessonCard({required this.book, required this.unit, required this.current, required this.cols, required this.timeline, required this.index, this.first = false, this.last = false});

  @override
  Widget build(BuildContext context) {
    final words = Vocab.unit(book, unit);
    final learned = words.where((w) => Store.known(w.id)).length;
    final stars = Store.unitStars(book, unit);
    final status = stars > 0 ? 2 : (learned > 0 ? 1 : 0);
    final clipCount = words.fold<int>(0, (a, w) => a + w.clips.length);
    final accent = status == 2 ? themedColor(context, kGood) : (status == 1 ? cols.first : softText(context).withAlpha(140));
    final card = Pressable(
      onTap: () => push(context, UnitPage(book: book, unit: unit)),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: cardColor(context),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: current ? cols.first : accent.withAlpha(status == 0 ? 40 : 110), width: current ? 2.2 : 1.2),
          boxShadow: current
              ? [BoxShadow(color: cols.first.withAlpha(90), blurRadius: 22, offset: const Offset(0, 8))]
              : softShadow(context, cols.first),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Text(Vocab.unitLabel(book, unit), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16.5)),
            const SizedBox(width: 8),
            _statusPill(context, status, current),
            const Spacer(),
            for (var s = 0; s < 3; s++) Icon(s < stars ? Icons.star_rounded : Icons.star_border_rounded, size: 18, color: themedColor(context, kAccent)),
          ]),
          const SizedBox(height: 8),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Wrap(spacing: 6, runSpacing: 6, children: [
              for (final w in words.take(6)) _chip(context, w.en, Store.strength(w.id)),
              if (words.length > 6)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(color: cols.first.withAlpha(24), borderRadius: BorderRadius.circular(10)),
                  child: Text('+${words.length - 6}', style: TextStyle(color: cols.first, fontWeight: FontWeight.w900, fontSize: 12)),
                ),
            ]),
          ),
          const Spacer(),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: words.isEmpty ? 0 : learned / words.length,
                  minHeight: 7,
                  backgroundColor: cols.first.withAlpha(26),
                  valueColor: AlwaysStoppedAnimation(status == 2 ? themedColor(context, kGood) : cols.first),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Text('$learned/${words.length}', style: TextStyle(color: softText(context), fontSize: 12, fontWeight: FontWeight.w700)),
            if (clipCount > 0) ...[const SizedBox(width: 8), ClipBadge(clipCount)],
          ]),
        ]),
      ),
    );
    if (!timeline) return FadeIn(index: min(index, 10), child: card);
    // journey timeline: a medallion and a thread connecting the lessons
    return FadeIn(
      index: min(index, 10),
      child: SizedBox(
        height: 190,
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            width: 54,
            child: Stack(alignment: Alignment.center, children: [
              Positioned(
                top: first ? 40 : 0,
                bottom: last ? null : 0,
                height: last ? 40 : null,
                child: Container(width: 3, decoration: BoxDecoration(color: cols.first.withAlpha(50), borderRadius: BorderRadius.circular(2))),
              ),
              Positioned(
                top: 20,
                child: ProgressRing(
                  value: words.isEmpty ? 0 : learned / words.length,
                  size: 46,
                  stroke: 4.5,
                  colors: cols,
                  track: cols.first.withAlpha(30),
                  child: Container(
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: status == 0 && !current ? null : LinearGradient(colors: status == 2 ? themed(context, kMint) : cols),
                      color: status == 0 && !current ? cardColor(context) : null,
                      border: status == 0 && !current ? Border.all(color: cols.first.withAlpha(60)) : null,
                    ),
                    child: status == 2
                        ? const Icon(Icons.check_rounded, color: Colors.white, size: 20)
                        : Text('${Vocab.lessonNo(book, unit)}', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14, color: status == 0 && !current ? cols.first : Colors.white)),
                  ),
                ),
              ),
            ]),
          ),
          Expanded(child: card),
        ]),
      ),
    );
  }

  Widget _statusPill(BuildContext context, int status, bool current) {
    if (current) return Pill('▶ ادامه از اینجا', color: cols.first);
    if (status == 2) return Pill('تمام‌شده', color: themedColor(context, kGood), solid: false);
    if (status == 1) return Pill('در حال یادگیری', color: cols.first, solid: false);
    return Pill('جدید', color: softText(context), solid: false);
  }

  Widget _chip(BuildContext context, String w, int s) {
    final c = s == 0 ? softText(context) : strengthColor(s);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: (s == 0 ? cols.first : c).withAlpha(s == 0 ? 16 : 34),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: (s == 0 ? cols.first : c).withAlpha(s == 0 ? 30 : 90)),
      ),
      child: Text(w, maxLines: 1, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: s == 0 ? null : c)),
    );
  }
}

/// A constellation of the book's words drifting in the hero background.
class _WordSky extends CustomPainter {
  final List<String> words;
  final int seed;
  _WordSky(this.words, this.seed);
  @override
  void paint(Canvas canvas, Size size) {
    if (words.isEmpty) return;
    final r = Random(seed * 31 + 7);
    final placed = <Rect>[];
    var tries = 0;
    for (final w in words) {
      if (placed.length >= 26 || tries > 400) break;
      final fs = 11.0 + r.nextDouble() * 20;
      final tp = TextPainter(
        text: TextSpan(text: w, style: TextStyle(color: Colors.white.withAlpha(22 + r.nextInt(40)), fontSize: fs, fontWeight: r.nextBool() ? FontWeight.w900 : FontWeight.w500)),
        textDirection: TextDirection.ltr,
      )..layout();
      for (var k = 0; k < 14; k++) {
        tries++;
        final x = r.nextDouble() * (size.width - tp.width).clamp(1.0, double.infinity);
        final y = r.nextDouble() * (size.height * 0.62);
        final rect = Rect.fromLTWH(x, y, tp.width, tp.height).inflate(4);
        if (placed.any((p) => p.overlaps(rect))) continue;
        placed.add(rect);
        tp.paint(canvas, Offset(x, y));
        break;
      }
    }
    // tiny stars between the words
    final dot = Paint()..color = Colors.white.withAlpha(60);
    for (var i = 0; i < 40; i++) {
      canvas.drawCircle(Offset(r.nextDouble() * size.width, r.nextDouble() * size.height * 0.7), r.nextDouble() * 1.6 + 0.4, dot);
    }
  }

  @override
  bool shouldRepaint(covariant _WordSky old) => old.seed != seed;
}
