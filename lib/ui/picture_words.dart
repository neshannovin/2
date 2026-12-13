import 'dart:math';
import 'package:flutter/material.dart';
import '../core/store.dart';
import '../data/clips.dart';
import '../data/vocab.dart';
import 'book_page.dart';
import 'clip_player.dart';
import 'common.dart';
import 'vocab_ui.dart';

/// "لغات تصویری" block on the vocabulary home page.
class PictureWordsSection extends StatelessWidget {
  const PictureWordsSection({super.key});

  @override
  Widget build(BuildContext context) {
    final ids = Vocab.clipBookIds;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const FadeIn(child: _CinemaHero()),
      const SizedBox(height: 4),
      LayoutBuilder(builder: (context, cons) {
        final cols = cons.maxWidth >= 900 ? 3 : (cons.maxWidth >= 600 ? 2 : 1);
        final w = (cons.maxWidth - 12 * (cols - 1)) / cols;
        return Wrap(spacing: 12, runSpacing: 0, children: [
          for (var k = 0; k < ids.length; k++) SizedBox(width: w, child: FadeIn(index: k + 1, child: _SetCard(book: ids[k]))),
        ]);
      }),
    ]);
  }
}

class _FilmStrip extends StatelessWidget {
  const _FilmStrip();
  @override
  Widget build(BuildContext context) => SizedBox(
        height: 8,
        child: LayoutBuilder(builder: (context, c) {
          final n = max(6, (c.maxWidth / 22).floor());
          return Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            for (var k = 0; k < n; k++) Container(width: 11, height: 7, decoration: BoxDecoration(color: Colors.white.withAlpha(34), borderRadius: BorderRadius.circular(2))),
          ]);
        }),
      );
}

class _CinemaHero extends StatelessWidget {
  const _CinemaHero();

  void _shuffle(BuildContext context) {
    final r = Random();
    final all = <Word>[for (final b in Vocab.clipBookIds) ...Vocab.books[b]]..shuffle(r);
    final pick = all.take(25).toList();
    openClips(context, pick, title: 'کلیپ‌های تصادفی');
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: const LinearGradient(colors: [Color(0xFF0E0A26), Color(0xFF2A1F6B), Color(0xFF6C2BD9)], begin: Alignment.bottomLeft, end: Alignment.topRight),
        boxShadow: [BoxShadow(color: const Color(0xFF6C2BD9).withAlpha(90), blurRadius: 28, offset: const Offset(0, 12))],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(26),
        child: Stack(children: [
          Positioned(left: -40, top: -50, child: _glow(180, const Color(0xFFFF5FA2))),
          Positioned(right: -30, bottom: -60, child: _glow(200, const Color(0xFF00A6D6))),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const _FilmStrip(),
              const SizedBox(height: 14),
              Row(children: [
                Container(
                  width: 60,
                  height: 60,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    gradient: const LinearGradient(colors: [Color(0xFFFF5FA2), Color(0xFFB04DFF)]),
                    boxShadow: [BoxShadow(color: const Color(0xFFFF5FA2).withAlpha(110), blurRadius: 18)],
                  ),
                  child: const Icon(Icons.movie_filter_rounded, color: Colors.white, size: 34),
                ),
                const SizedBox(width: 14),
                const Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('لغات تصویری', style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900)),
                    SizedBox(height: 2),
                    Text('هر واژه با کلیپ‌های کوتاه و واقعی از فیلم‌ها و سریال‌ها؛ همراه زیرنویس، تلفظ، معنی و همه تمرین‌ها',
                        style: TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.6)),
                  ]),
                ),
              ]),
              const SizedBox(height: 14),
              ValueListenableBuilder<int>(
                valueListenable: Store.tick,
                builder: (context, _, __) => Row(children: [
                  _stat('${Clips.totalWords}', 'واژه'),
                  _stat('${Clips.totalClips}', 'کلیپ'),
                  _stat('${Store.count('clips')}', 'تماشا شده'),
                ]),
              ),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: const Color(0xFF3B2A8C), minimumSize: const Size.fromHeight(46)),
                    onPressed: () => _shuffle(context),
                    icon: const Icon(Icons.shuffle_rounded),
                    label: const Text('پخش تصادفی کلیپ‌ها', style: TextStyle(fontWeight: FontWeight.w900)),
                  ),
                ),
              ]),
              const SizedBox(height: 12),
              const _FilmStrip(),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _glow(double s, Color c) => Container(
        width: s,
        height: s,
        decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [c.withAlpha(90), c.withAlpha(0)])),
      );

  Widget _stat(String v, String l) => Expanded(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 3),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(color: Colors.white.withAlpha(22), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white10)),
          child: Column(children: [
            Text(v, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
            Text(l, style: const TextStyle(color: Colors.white60, fontSize: 11)),
          ]),
        ),
      );
}

class _SetCard extends StatelessWidget {
  final int book;
  const _SetCard({required this.book});

  @override
  Widget build(BuildContext context) {
    final cs = Clips.setFor(book);
    final words = Vocab.books[book];
    final learned = words.where((w) => Store.known(w.id)).length;
    final cols = bookColors(book);
    return GradientBox(
      colors: cols,
      padding: const EdgeInsets.all(16),
      onTap: () => push(context, BookPage(book: book)),
      child: Row(children: [
        ProgressRing(
          value: words.isEmpty ? 0 : learned / words.length,
          size: 66,
          stroke: 7,
          colors: const [Colors.white, Color(0xFFFFE08A)],
          child: const Icon(Icons.movie_rounded, color: Colors.white, size: 28),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(cs?.fa ?? Vocab.bookTitles[book], style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900)),
            En(cs?.en ?? '', maxLines: 1, style: const TextStyle(color: Colors.white70, fontSize: 12)),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 4, children: [
              if ((cs?.level ?? '').isNotEmpty) Pill(cs!.level, color: Colors.white24),
              Pill('${words.length} واژه', color: Colors.white24),
              Pill('🎬 ${cs?.clipCount ?? 0}', color: Colors.white24),
            ]),
            const SizedBox(height: 6),
            Text('$learned از ${words.length} یادگرفته • ${Vocab.unitCount(book)} درس', style: const TextStyle(color: Colors.white70, fontSize: 11.5)),
          ]),
        ),
        const Icon(Icons.chevron_left_rounded, color: Colors.white),
      ]),
    );
  }
}

/// Header of a picture-word book: play all clips / book video test.
class ClipBookBanner extends StatelessWidget {
  final int book;
  const ClipBookBanner({super.key, required this.book});

  @override
  Widget build(BuildContext context) {
    final cs = Clips.setFor(book);
    final words = Vocab.books[book];
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(colors: [Color(0xFF0E0A26), Color(0xFF2A1F6B)], begin: Alignment.bottomLeft, end: Alignment.topRight),
        boxShadow: [BoxShadow(color: const Color(0xFF2A1F6B).withAlpha(90), blurRadius: 20, offset: const Offset(0, 8))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(Icons.theaters_rounded, color: Color(0xFFFFD25A), size: 30),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(cs?.fa ?? '', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 17)),
              En(cs?.en ?? '', style: const TextStyle(color: Colors.white60, fontSize: 12)),
            ]),
          ),
          Pill('${cs?.clipCount ?? 0} کلیپ', color: Colors.white24),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: const Color(0xFF3B2A8C), minimumSize: const Size.fromHeight(46)),
              onPressed: () => openClips(context, words, title: cs?.fa ?? 'لغات تصویری'),
              icon: const Icon(Icons.play_circle_fill_rounded),
              label: const Text('تماشای پیوسته', style: TextStyle(fontWeight: FontWeight.w900)),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white38), minimumSize: const Size.fromHeight(46)),
              onPressed: () => push(context, ClipQuizPage(words: words, count: 20, title: 'آزمون تصویری ${cs?.fa ?? ''}')),
              icon: const Icon(Icons.live_tv_rounded),
              label: const Text('آزمون تصویری'),
            ),
          ),
        ]),
      ]),
    );
  }
}
