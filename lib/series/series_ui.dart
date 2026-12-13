import '../groups/share.dart';
import 'dart:math';
import 'package:flutter/material.dart';
import '../core/store.dart';
import '../core/voice.dart';
import '../ui/autumn.dart' show AutumnWind;
import '../ui/common.dart';
import 'series_data.dart';
import 'series_exam.dart';
import 'series_lessons.dart';
import 'series_player.dart';
import 'series_relearn.dart';

// =====================================================================
//  «آموزش با سریال» — Shavix Cinema
//   SeriesHub        – the cinema lobby (tab page): marquee header, continue
//                      watching, scene of the day, word chest, series shelf
//   SeriesSeasonPage – film-strip grid of the clips with progress & filters
//   SeriesClipPage   – player + script + vocab / grammar / speaking / writing / exam
//   TvDeckPage       – «صندوقچه واژه‌های سریال» spaced repetition
//   SeriesHomeBanner – the ticket on the home page
// =====================================================================

const kCinemaNight = [Color(0xFF14102E), Color(0xFF2A1F6B), Color(0xFF6C2BD9)];

List<Color> cinemaColors(BuildContext c) => isWinter(c) ? Winter.night3 : themed(c, kCinemaNight);

/// Opens a clip after the content-warning gate.
Future<void> openTvClip(BuildContext context, TvClip clip, {SeriesSeason? season}) async {
  if (TvProgress.family && clip.sensitivity >= 3) {
    toast(context, 'این صحنه در «حالت خانواده» پنهان است (تنظیمات صفحه سریال)');
    return;
  }
  if (clip.sensitivity >= 2 && !TvProgress.warned(clip.key)) {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        icon: Icon(Icons.shield_moon_rounded, color: clip.sensitivity >= 3 ? kBad : kOrange, size: 40),
        title: Text(clip.sensitivity >= 3 ? 'مناسب بزرگسالان' : 'هشدار محتوا'),
        content: Text(clip.warning, style: const TextStyle(height: 1.7)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('متوجه‌ام، ادامه')),
        ],
      ),
    );
    if (ok != true) return;
    TvProgress.setWarned(clip.key);
  }
  if (!context.mounted) return;
  await push(context, SeriesClipPage(clip: clip, season: season));
}

// ------------------------------------------------------------------ marquee header

class _Marquee extends StatefulWidget {
  final Widget child;
  final List<Color> colors;
  const _Marquee({required this.child, required this.colors});
  @override
  State<_Marquee> createState() => _MarqueeState();
}

class _MarqueeState extends State<_Marquee> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400))..repeat();
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: widget.colors, begin: Alignment.topRight, end: Alignment.bottomLeft),
        borderRadius: BorderRadius.circular(28),
        boxShadow: [BoxShadow(color: widget.colors.last.withAlpha(90), blurRadius: 28, offset: const Offset(0, 12))],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: Stack(children: [
          Positioned.fill(child: AnimatedBuilder(animation: c, builder: (_, __) => CustomPaint(painter: _BulbsPainter(c.value)))),
          if (isWinter(context)) const Positioned(left: 0, right: 0, top: 0, child: SnowCap(height: 14)),
          Padding(padding: const EdgeInsets.fromLTRB(22, 24, 22, 20), child: widget.child),
        ]),
      ),
    );
  }
}

class _BulbsPainter extends CustomPainter {
  final double t;
  _BulbsPainter(this.t);
  @override
  void paint(Canvas canvas, Size size) {
    // spotlight beams
    final beam = Paint()
      ..shader = RadialGradient(colors: [Colors.white.withAlpha(40), Colors.white.withAlpha(0)])
          .createShader(Rect.fromCircle(center: Offset(size.width * 0.15, -20), radius: size.height * 1.1));
    canvas.drawPath(
        Path()
          ..moveTo(size.width * 0.12, -10)
          ..lineTo(size.width * 0.02, size.height)
          ..lineTo(size.width * 0.42, size.height)
          ..close(),
        beam);
    // bulbs around the frame
    const gap = 22.0;
    final pts = <Offset>[];
    for (var x = 14.0; x < size.width - 10; x += gap) {
      pts.add(Offset(x, 8));
    }
    for (var y = 8.0 + gap; y < size.height - 10; y += gap) {
      pts.add(Offset(size.width - 8, y));
    }
    for (var x = size.width - 14; x > 10; x -= gap) {
      pts.add(Offset(x, size.height - 8));
    }
    for (var y = size.height - 8 - gap; y > 10; y -= gap) {
      pts.add(Offset(8, y));
    }
    for (var k = 0; k < pts.length; k++) {
      final on = ((k / pts.length + t) * 3 % 1) < 0.5;
      final a = on ? 230 : 70;
      canvas.drawCircle(pts[k], 6, Paint()
        ..color = const Color(0xFFFFD27A).withAlpha(on ? 90 : 0)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5));
      canvas.drawCircle(pts[k], 2.6, Paint()..color = const Color(0xFFFFE6A8).withAlpha(a));
    }
  }

  @override
  bool shouldRepaint(covariant _BulbsPainter old) => old.t != t;
}

// ------------------------------------------------------------------ hub

class SeriesHub extends StatefulWidget {
  final bool standalone;
  const SeriesHub({super.key, this.standalone = false});
  @override
  State<SeriesHub> createState() => _SeriesHubState();
}

class _SeriesHubState extends State<SeriesHub> {
  String shelf = 'all'; // v3: all | series | movie
  List<SeriesInfo>? catalog;
  final seasons = <String, SeriesSeason?>{};
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _load();
    SeriesRepo.version.addListener(_onRepo);
  }

  @override
  void dispose() {
    SeriesRepo.version.removeListener(_onRepo);
    super.dispose();
  }

  void _onRepo() {
    if (!mounted || catalog == null) return;
    setState(() {
      for (final s in catalog!) {
        final c = SeriesRepo.cached(s.id);
        if (c != null) seasons[s.id] = c;
      }
    });
  }

  Future<void> _load({bool refresh = false}) async {
    if (refresh && mounted) setState(() => loading = true);
    final cat = await SeriesRepo.catalog(refresh: refresh);
    if (!mounted) return;
    setState(() => catalog = cat);
    await Future.wait([
      for (final s in cat)
        SeriesRepo.season(s, refresh: refresh).then((v) {
          if (mounted) setState(() => seasons[s.id] = v);
        })
    ]);
    if (mounted) setState(() => loading = false);
  }

  List<TvClip> get allClips => [for (final s in seasons.values) ...?s?.clips];

  TvClip? _find(String? key) {
    if (key == null) return null;
    for (final c in allClips) {
      if (c.key == key) return c;
    }
    return null;
  }

  SeriesSeason? _seasonOf(TvClip c) => seasons[c.series.id];

  @override
  Widget build(BuildContext context) {
    final body = ValueListenableBuilder<int>(
      valueListenable: TvProgress.changed,
      builder: (context, _, __) {
        final clips = allClips;
        final last = _find(TvProgress.lastKey);
        final allowed = clips.where((c) => c.sensitivity <= (TvProgress.family ? 1 : 2)).toList();
        final today = allowed.isEmpty ? null : allowed[Store.today() % allowed.length];
        final deck = TvProgress.words().length;
        final due = TvProgress.dueWords().length;
        if (clips.isNotEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => TvRelearn.syncWatched(clips));
        return RefreshIndicator(
          onRefresh: () => _load(refresh: true),
          child: ListView(padding: EdgeInsets.fromLTRB(16, widget.standalone ? 4 : 12, 16, 110), children: [
            if (!widget.standalone)
              Row(children: [
                const Expanded(child: Text('سینمای شاویکس', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900))),
                IconButton(tooltip: 'تنظیمات', onPressed: () => _settings(context), icon: const Icon(Icons.tune_rounded)),
              ]),
            if (!widget.standalone) Text('زبان واقعی، از زبان شخصیت‌های واقعی 🎬', style: TextStyle(color: softText(context))),
            const SizedBox(height: 10),
            FadeIn(
              index: 0,
              child: _Marquee(
                colors: cinemaColors(context),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Row(children: [
                    Text('🎬', style: TextStyle(fontSize: 34)),
                    SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('آموزش با سریال و فیلم', style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900)),
                        Text('ببین • بفهم • تکرار کن • بنویس • قبول شو', style: TextStyle(color: Colors.white70, fontSize: 12.5)),
                      ]),
                    ),
                  ]),
                  const SizedBox(height: 14),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    Pill('🎞 ${clips.length} صحنه', color: Colors.white24),
                    Pill('🏅 ${TvProgress.totalBadges()} نشان', color: Colors.white24),
                    Pill('✅ ${TvProgress.completedClips()} صحنه کامل', color: Colors.white24),
                    Pill('🎁 $deck واژه', color: Colors.white24),
                    Pill('🧠 ${TvRelearn.mastered()} تسلط', color: Colors.white24),
                    if (TvPlayer.oracleTotal > 0) Pill('🔮 ${TvPlayer.oracleRight}/${TvPlayer.oracleTotal} پیشگویی', color: Colors.white24),
                  ]),
                ]),
              ),
            ),
            if (loading && clips.isEmpty)
              const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
            else if (clips.isEmpty)
              EmptyState(Icons.wifi_off_rounded, 'فهرست سریال‌ها بارگذاری نشد.\nاتصال اینترنت را بررسی کن و صفحه را پایین بکش.'),
            if (last != null) ...[
              const SectionTitle('ادامه تماشا'),
              FadeIn(index: 1, child: _wideClipCard(context, last, 'ادامه از ${fmtSec(TvProgress.lastPos(last.key))}')),
            ],
            if (today != null && today.key != last?.key) ...[
              const SectionTitle('صحنه امروز'),
              FadeIn(index: 2, child: _wideClipCard(context, today, 'هر روز یک صحنه تازه')),
            ],
            const SectionTitle('صندوقچه واژه‌های سریال'),
            GradientBox(
              colors: kRose,
              onTap: () => push(context, const TvDeckPage()),
              child: Row(children: [
                const Text('🎁', style: TextStyle(fontSize: 38)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(deck == 0 ? 'هنوز واژه‌ای جمع نکرده‌ای' : '$deck واژه از صحنه‌ها', style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900)),
                    Text(due > 0 ? '$due واژه برای مرور امروز آماده است' : 'روی هر کلمه زیرنویس بزن و آن را به صندوقچه بفرست',
                        style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
                  ]),
                ),
                if (due > 0) Pill('$due', color: Colors.white24),
                const Icon(Icons.chevron_left_rounded, color: Colors.white),
              ]),
            ),
            const SectionTitle('مسیر علمی'),
            const FadeIn(index: 3, child: TvRelearnCard()),
            const SectionTitle('قفسه سینما'),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final k in const [
                ['all', '\uD83C\uDFAC همه'],
                ['series', '\uD83D\uDCFA سریال‌ها'],
                ['movie', '\uD83C\uDF9E فیلم‌ها'],
              ])
                ChoiceChip(
                  selected: shelf == k[0],
                  label: Text('${k[1]} (${(catalog ?? const <SeriesInfo>[]).where((s) => k[0] == 'all' || s.kind == k[0]).length})'),
                  onSelected: (_) => setState(() => shelf = k[0]),
                ),
            ]),
            const SizedBox(height: 6),
            if (shelf == 'movie')
              const InfoBox('فیلم‌ها دقیقاً مثل سریال‌ها کار می‌کنند: هر بخش فیلم به صحنه‌های حدوداً دودقیقه‌ای تقسیم شده و همه امکانات (زیرنویس دوزبانه، جمله‌به‌جمله، چالش‌ها، واژگان، آزمون…) را دارد. پخش مستقیم از لینک؛ نیازی به دانلود نیست.', icon: Icons.movie_rounded, color: kPink),
            for (final g in _groups((catalog ?? const <SeriesInfo>[]).where((s) => shelf == 'all' || s.kind == shelf).toList())) ...[
              _showHeader(context, g),
              for (final s in g) FadeIn(index: 3, child: _poster(context, s, seasons[s.id])),
            ],
            const SectionTitle('روش ۷ مرحله‌ای یادگیری با سریال'),
            SoftCard(
              child: Column(children: [
                for (final st in const [
                  ['0', 'پیش‌آزمون ۶۰ ثانیه‌ای 🎯', 'قبل از تماشا معنی ۴ واژه کلیدی را حدس بزن؛ حدس اشتباه + دیدن فوری جواب، یادگیری را قوی‌تر می‌کند.'],
                  ['1', 'تماشای دوزبانه', 'یک بار با زیرنویس انگلیسی و فارسی ببین تا داستان را کامل بفهمی.'],
                  ['2', 'پیشگوی دیالوگ 🔮', 'بار دوم «پیشگوی دیالوگ» را روشن کن و قبل از شنیدن، جمله بعدی را حدس بزن.'],
                  ['3', 'واژگان و گرامر', 'واژه‌ها را به صندوقچه بفرست، جورچین و کارت‌ها را بازی کن و نکته‌ها را بخوان.'],
                  ['4', 'سایه‌خوانی و دوبله', 'هر جمله را همراه شخصیت‌ها تکرار کن؛ در حالت دوبله جای آن‌ها حرف بزن.'],
                  ['5', 'زیرنویس محوشونده + آزمون', 'با «زیرنویس محوشونده» یا بدون زیرنویس ببین و آزمون صحنه را با ۷۰٪ قبول شو.'],
                  ['6', 'بازآموزی پیاپی 🧠', 'واژه‌ها را در جلسه‌های فاصله‌دار (۱، ۳، ۷ و ۲۱ روز بعد) از حافظه بنویس تا ماندگار شوند.'],
                ])
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      CircleAvatar(radius: 15, backgroundColor: themedColor(context, kBrand), child: Text(st[0], style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900))),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(st[1], style: const TextStyle(fontWeight: FontWeight.w900)),
                          Text(st[2], style: TextStyle(color: softText(context), height: 1.6, fontSize: 13)),
                        ]),
                      ),
                    ]),
                  ),
              ]),
            ),
          ]),
        );
      },
    );
    return Scaffold(
      appBar: widget.standalone
          ? AppBar(title: const Text('سینما: سریال و فیلم'), actions: [IconButton(onPressed: () => _settings(context), icon: const Icon(Icons.tune_rounded))])
          : null,
      body: SafeArea(child: body),
    );
  }

  Future<void> _settings(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (c) => SafeArea(
        child: StatefulBuilder(
          builder: (c, setSt) => Column(mainAxisSize: MainAxisSize.min, children: [
            const Padding(padding: EdgeInsets.all(14), child: Text('تنظیمات سینما', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16))),
            SwitchListTile(
              title: const Text('حالت خانواده 👨‍👩‍👧'),
              subtitle: const Text('صحنه‌های مخصوص بزرگسالان پنهان شوند'),
              value: TvProgress.family,
              onChanged: (v) => setSt(() => TvProgress.family = v),
            ),
            ListTile(
              leading: const Icon(Icons.refresh_rounded),
              title: const Text('به‌روزرسانی از سرور'),
              subtitle: const Text('دریافت دوباره فهرست سریال‌ها و صحنه‌ها'),
              onTap: () {
                Navigator.pop(c);
                _load(refresh: true);
              },
            ),
            const SizedBox(height: 8),
          ]),
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  /// Catalog rows grouped by show (each show = one shelf), in catalog order.
  List<List<SeriesInfo>> _groups(List<SeriesInfo> all) {
    final map = <String, List<SeriesInfo>>{};
    for (final s in all) {
      map.putIfAbsent(s.titleEn.isEmpty ? s.id : s.titleEn, () => []).add(s);
    }
    return map.values.toList();
  }

  Widget _showHeader(BuildContext context, List<SeriesInfo> g) {
    final s = g.first;
    final clips = g.fold<int>(0, (a, x) => a + (seasons[x.id]?.clips.length ?? 0));
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 10, 4, 2),
      child: Row(children: [
        Container(width: 6, height: 26, decoration: BoxDecoration(color: Color(s.color), borderRadius: BorderRadius.circular(4))),
        const SizedBox(width: 8),
        Flexible(child: Text(s.titleFa, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17))),
        const SizedBox(width: 6),
        Flexible(child: En(s.titleEn, maxLines: 1, style: TextStyle(color: softText(context), fontSize: 12.5))),
        const Spacer(),
        if (g.any((x) => x.isNew)) ...[Pill('تازه ✨', color: Color(s.color)), const SizedBox(width: 6)],
        Pill('${g.length} قسمت${clips > 0 ? ' • $clips صحنه' : ''}', color: themedColor(context, kBrand), solid: false),
      ]),
    );
  }

  Widget _wideClipCard(BuildContext context, TvClip c, String note) {
    final w = TvProgress.watched(c.key);
    return SoftCard(
      padding: EdgeInsets.zero,
      onTap: () => openTvClip(context, c, season: _seasonOf(c)),
      child: Row(children: [
        ClipRRect(
          borderRadius: const BorderRadius.horizontal(right: Radius.circular(22)),
          child: SizedBox(
            width: 150,
            height: 96,
            child: Stack(fit: StackFit.expand, children: [
              TvThumb(url: c.thumbnail),
              const Center(child: Icon(Icons.play_circle_fill_rounded, color: Colors.white, size: 40)),
              Positioned(left: 0, right: 0, bottom: 0, child: LinearProgressIndicator(value: w, minHeight: 4, backgroundColor: Colors.black26)),
            ]),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('صحنه ${c.number} • ${c.series.titleFa}', style: TextStyle(color: softText(context), fontSize: 11.5)),
              Text(c.titleFa, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15.5)),
              En(c.titleEn, maxLines: 1, style: TextStyle(color: softText(context), fontSize: 12)),
              const SizedBox(height: 4),
              Row(children: [
                TvBadges(clipKey: c.key, size: 14),
                const Spacer(),
                Text(note, style: TextStyle(color: themedColor(context, kBrand), fontSize: 11.5, fontWeight: FontWeight.w800)),
                const SizedBox(width: 10),
              ]),
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _poster(BuildContext context, SeriesInfo s, SeriesSeason? season) {
    final clips = season?.clips ?? const <TvClip>[];
    final badges = clips.fold<int>(0, (a, c) => a + TvProgress.count(c.key));
    final frac = clips.isEmpty ? 0.0 : badges / (clips.length * TvProgress.badges.length);
    final base = Color(s.color2);
    return Pressable(
      onTap: season == null ? null : () => push(context, SeriesSeasonPage(info: s)),
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        height: 210,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(26), boxShadow: [BoxShadow(color: base.withAlpha(90), blurRadius: 24, offset: const Offset(0, 10))]),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(26),
          child: Stack(fit: StackFit.expand, children: [
            TvThumb(url: s.poster.isNotEmpty ? s.poster : (clips.isNotEmpty ? clips.first.thumbnail : '')),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(begin: Alignment.centerLeft, end: Alignment.centerRight, colors: [base.withAlpha(60), base.withAlpha(200), base.withAlpha(245)], stops: const [0, 0.5, 1]),
              ),
            ),
            if (isWinter(context)) const Positioned(left: 0, right: 0, top: 0, child: SnowCap(height: 14)),
            Padding(
              padding: const EdgeInsets.all(18),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Pill(s.genreFa.isEmpty ? 'سریال' : s.genreFa, color: Color(s.color)),
                  const SizedBox(width: 6),
                  Pill(s.level, color: Colors.white24),
                  const SizedBox(width: 6),
                  Pill(s.accent, color: Colors.white24),
                ]),
                const SizedBox(height: 10),
                Text(s.titleFa, style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900)),
                En(s.titleEn, style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w800)),
                Text(s.episodeLabel, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 12)),
                const Spacer(),
                if (season == null)
                  const Text('در حال بارگذاری…', style: TextStyle(color: Colors.white70))
                else
                  Row(children: [
                    Text('${clips.length} صحنه • ${season.totalMinutes.round()} دقیقه • ${season.totalWords} واژه', style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700)),
                    const Spacer(),
                    SizedBox(
                      width: 90,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(value: frac, minHeight: 6, backgroundColor: Colors.white24, color: const Color(0xFFFFD25A)),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text('${(frac * 100).round()}٪', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
                  ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Network (or bundled asset) thumbnail with a cinematic placeholder.
class TvThumb extends StatelessWidget {
  final String url;
  const TvThumb({super.key, required this.url});
  @override
  Widget build(BuildContext context) {
    const ph = DecoratedBox(
      decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0xFF1B2A4A), Color(0xFF2E4A7A)])),
      child: Center(child: Icon(Icons.movie_filter_rounded, color: Colors.white30, size: 40)),
    );
    if (url.isEmpty) return ph;
    // v4.2: decode at the size actually shown (sharp, but far less memory/CPU)
    return LayoutBuilder(builder: (context, box) {
      final dpr = MediaQuery.devicePixelRatioOf(context);
      final w = box.maxWidth.isFinite && box.maxWidth > 0 ? (box.maxWidth * dpr).round().clamp(64, 1600).toInt() : null;
      // scenes of direct-link episodes ship small thumbnails inside the app
      if (url.startsWith('assets/')) return Image.asset(url, fit: BoxFit.cover, cacheWidth: w, errorBuilder: (_, __, ___) => ph);
      return Image.network(
        url,
        fit: BoxFit.cover,
        cacheWidth: w,
        errorBuilder: (_, __, ___) => ph,
        loadingBuilder: (c, child, p) => p == null ? child : ph,
      );
    });
  }
}

/// The five badges of a clip: watch, vocab, speak, write, exam.
class TvBadges extends StatelessWidget {
  final String clipKey;
  final double size;
  final bool labels;
  const TvBadges({super.key, required this.clipKey, this.size = 16, this.labels = false});
  static const icons = {
    'watch': Icons.visibility_rounded,
    'vocab': Icons.style_rounded,
    'speak': Icons.mic_rounded,
    'write': Icons.edit_rounded,
    'exam': Icons.workspace_premium_rounded,
  };
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
        valueListenable: TvProgress.changed,
        builder: (context, _, __) => Row(mainAxisSize: MainAxisSize.min, children: [
          for (final b in TvProgress.badges)
            Tooltip(
              message: TvProgress.badgeFa[b]!,
              child: Padding(
                padding: const EdgeInsets.only(left: 3),
                child: Container(
                  padding: EdgeInsets.all(size * 0.22),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: TvProgress.has(clipKey, b) ? const Color(0xFFDDAA3C) : softText(context).withAlpha(30),
                  ),
                  child: Icon(icons[b], size: size, color: TvProgress.has(clipKey, b) ? Colors.white : softText(context).withAlpha(150)),
                ),
              ),
            ),
          if (labels) ...[const SizedBox(width: 6), Text('${TvProgress.count(clipKey)}/5', style: TextStyle(fontSize: size * 0.8, fontWeight: FontWeight.w900))],
        ]),
      );
}

// ------------------------------------------------------------------ season

class SeriesSeasonPage extends StatefulWidget {
  final SeriesInfo info;
  const SeriesSeasonPage({super.key, required this.info});
  @override
  State<SeriesSeasonPage> createState() => _SeriesSeasonPageState();
}

class _SeriesSeasonPageState extends State<SeriesSeasonPage> {
  SeriesSeason? season;
  String filter = 'all'; // all | new | doing | done
  String level = '';

  @override
  void initState() {
    super.initState();
    season = SeriesRepo.cached(widget.info.id);
    SeriesRepo.season(widget.info).then((s) {
      if (mounted) setState(() => season = s);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = season;
    return Scaffold(
      appBar: AppBar(title: Text('${widget.info.titleFa} • فصل ${widget.info.season}')),
      body: s == null
          ? const Center(child: CircularProgressIndicator())
          : ValueListenableBuilder<int>(
              valueListenable: TvProgress.changed,
              builder: (context, _, __) {
                final levels = {for (final c in s.clips) c.level}.toList()..sort();
                final list = s.clips.where((c) {
                  if (TvProgress.family && c.sensitivity >= 3) return false;
                  if (level.isNotEmpty && c.level != level) return false;
                  final n = TvProgress.count(c.key);
                  if (filter == 'new') return n == 0 && TvProgress.watched(c.key) == 0;
                  if (filter == 'doing') return n > 0 && n < 5 || (n == 0 && TvProgress.watched(c.key) > 0);
                  if (filter == 'done') return n == 5;
                  return true;
                }).toList();
                final done = s.clips.where((c) => TvProgress.count(c.key) == 5).length;
                return LayoutBuilder(builder: (context, box) {
                  final cols = box.maxWidth >= 1000 ? 4 : (box.maxWidth >= 700 ? 3 : 2);
                  return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 40), children: [
                    _Marquee(
                      colors: [Color(widget.info.color2), Color.lerp(Color(widget.info.color2), Color(widget.info.color), 0.55)!, Color(widget.info.color)],
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        En(widget.info.titleEn, style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900)),
                        Text(widget.info.episodeLabel, style: const TextStyle(color: Colors.white70)),
                        const SizedBox(height: 8),
                        Text(widget.info.descriptionFa, style: const TextStyle(color: Colors.white, height: 1.7, fontSize: 13)),
                        const SizedBox(height: 10),
                        Wrap(spacing: 6, runSpacing: 6, children: [
                          Pill('${s.clips.length} صحنه', color: Colors.white24),
                          Pill('$done کامل', color: Colors.white24),
                          Pill('${s.totalWords} واژه', color: Colors.white24),
                          Pill(s.source == 'server' ? 'به‌روز از سرور' : (s.source == 'cache' ? 'ذخیره روی دستگاه' : 'نسخه همراه برنامه'), color: Colors.white24),
                        ]),
                      ]),
                    ),
                    Row(children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => push(
                              context,
                              Scaffold(
                                appBar: AppBar(title: const Text('آزمون جامع فصل')),
                                body: SafeArea(child: Builder(builder: (c) => TvExamRunner(questions: seasonExam(s.clips), title: 'آزمون جامع فصل', onExit: () => Navigator.pop(c)))),
                              )),
                          icon: const Icon(Icons.workspace_premium_rounded),
                          label: const Text('آزمون جامع فصل'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => push(context, TvWordBankPage(season: s)),
                          icon: const Icon(Icons.menu_book_rounded),
                          label: const Text('واژه‌نامه فصل'),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 10),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(children: [
                        for (final f in const [
                          ['all', 'همه'],
                          ['new', 'تازه'],
                          ['doing', 'در حال یادگیری'],
                          ['done', 'کامل‌شده'],
                        ])
                          Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: ChoiceChip(label: Text(f[1]), selected: filter == f[0], onSelected: (_) => setState(() => filter = f[0])),
                          ),
                        const SizedBox(width: 8),
                        for (final l in levels)
                          Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: ChoiceChip(label: Text(l), selected: level == l, onSelected: (v) => setState(() => level = v ? l : '')),
                          ),
                      ]),
                    ),
                    const SizedBox(height: 10),
                    if (list.isEmpty) const EmptyState(Icons.filter_alt_off_rounded, 'صحنه‌ای با این فیلتر نیست'),
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: list.length,
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, mainAxisSpacing: 12, crossAxisSpacing: 12, mainAxisExtent: 262),
                      itemBuilder: (context, k) => FadeIn(index: k, child: TvClipCard(clip: list[k], season: s)),
                    ),
                  ]);
                });
              },
            ),
    );
  }
}

class TvClipCard extends StatelessWidget {
  final TvClip clip;
  final SeriesSeason? season;
  const TvClipCard({super.key, required this.clip, this.season});

  @override
  Widget build(BuildContext context) {
    final w = TvProgress.watched(clip.key);
    final n = TvProgress.count(clip.key);
    return Pressable(
      onTap: () => openTvClip(context, clip, season: season),
      child: Container(
        decoration: BoxDecoration(
          color: cardColor(context),
          borderRadius: BorderRadius.circular(22),
          boxShadow: softShadow(context),
          border: n == 5 ? Border.all(color: const Color(0xFFDDAA3C), width: 2) : Border.all(color: softText(context).withAlpha(30)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Stack(fit: StackFit.expand, children: [
              TvThumb(url: clip.thumbnail),
              // film-strip perforations
              const Positioned(left: 0, right: 0, top: 0, child: _Perforation()),
              const Positioned(left: 0, right: 0, bottom: 4, child: _Perforation()),
              Positioned(
                top: 16,
                right: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: Colors.black.withAlpha(150), borderRadius: BorderRadius.circular(10)),
                  child: Text('${clip.number}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
                ),
              ),
              Positioned(
                top: 16,
                left: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(color: Colors.black.withAlpha(150), borderRadius: BorderRadius.circular(10)),
                  child: Text('${fmtSec(clip.duration)}${clip.sensitivity >= 3 ? ' • 🔞' : (clip.sensitivity == 2 ? ' • ⚠️' : '')}',
                      textDirection: TextDirection.ltr, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
                ),
              ),
              if (n == 5) const Center(child: Text('🏆', style: TextStyle(fontSize: 34))),
              Positioned(left: 0, right: 0, bottom: 0, child: LinearProgressIndicator(value: w, minHeight: 4, backgroundColor: Colors.black38, color: const Color(0xFFFFD25A))),
            ]),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(clip.titleFa, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13.5, height: 1.4)),
                En(clip.titleEn, maxLines: 1, style: TextStyle(color: softText(context), fontSize: 11.5)),
                const Spacer(),
                Row(children: [
                  Pill(clip.level, color: kBrand, solid: false),
                  const Spacer(),
                  TvBadges(clipKey: clip.key, size: 10),
                ]),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

class _Perforation extends StatelessWidget {
  const _Perforation();
  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: Container(
          height: 12,
          color: Colors.black.withAlpha(120),
          child: LayoutBuilder(
            builder: (context, b) => Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
              for (var k = 0; k < max(4, (b.maxWidth / 16).floor()); k++)
                Container(width: 7, height: 5, decoration: BoxDecoration(color: Colors.white.withAlpha(170), borderRadius: BorderRadius.circular(1.5))),
            ]),
          ),
        ),
      );
}

// ------------------------------------------------------------------ clip page

class SeriesClipPage extends StatefulWidget with FullWidthPage {
  final TvClip clip;
  final SeriesSeason? season;
  SeriesClipPage({super.key, required this.clip, this.season});
  @override
  State<SeriesClipPage> createState() => _SeriesClipPageState();
}

class _SeriesClipPageState extends State<SeriesClipPage> with SingleTickerProviderStateMixin {
  late final TvPlayer player = TvPlayer(widget.clip);
  late final TabController tabs = TabController(length: 6, vsync: this);

  @override
  void initState() {
    super.initState();
    AutumnWind.calm.value++;
    Store.p.setString('tv_last', widget.clip.key);
    player.init();
  }

  @override
  void dispose() {
    Future.microtask(() => AutumnWind.calm.value = max(0, AutumnWind.calm.value - 1));
    Voice.stop();
    tabs.dispose();
    player.dispose();
    super.dispose();
  }

  void _go(int d) {
    final s = widget.season;
    if (s == null) return;
    final k = s.clips.indexWhere((c) => c.key == widget.clip.key) + d;
    if (k < 0 || k >= s.clips.length) return;
    final next = s.clips[k];
    if (TvProgress.family && next.sensitivity >= 3) {
      toast(context, 'صحنه بعدی در حالت خانواده پنهان است');
      return;
    }
    Navigator.of(context).pushReplacement(PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 300),
      pageBuilder: (_, __, ___) => SeriesClipPage(clip: next, season: s),
      transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
    ));
  }

  Widget _topBar(BuildContext context) {
    final c = widget.clip;
    final s = widget.season;
    final k = s?.clips.indexWhere((x) => x.key == c.key) ?? -1;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 8, 4),
      child: Row(children: [
        const BackButton(),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('صحنه ${c.number}: ${c.titleFa}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
            Row(children: [
              Flexible(child: En(c.titleEn, maxLines: 1, style: TextStyle(color: softText(context), fontSize: 12))),
              const SizedBox(width: 8),
              TvBadges(clipKey: c.key, size: 11),
            ]),
          ]),
        ),
        ShareToClassButton(item: ShareItem.clip(c)),
        if (s != null) ...[
          IconButton(tooltip: 'صحنه قبل', onPressed: k > 0 ? () => _go(-1) : null, icon: const Icon(Icons.skip_next_rounded)),
          IconButton(tooltip: 'صحنه بعد', onPressed: k >= 0 && k + 1 < s.clips.length ? () => _go(1) : null, icon: const Icon(Icons.skip_previous_rounded)),
        ],
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.clip;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1420),
            child: LayoutBuilder(builder: (context, box) {
              final wide = box.maxWidth >= 980;
              final tabBar = TabBar(
                controller: tabs,
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                labelStyle: const TextStyle(fontFamily: 'AppFont', fontWeight: FontWeight.w900),
                unselectedLabelStyle: const TextStyle(fontFamily: 'AppFont', fontWeight: FontWeight.w600),
                tabs: [
                  Tab(text: wide ? 'درباره صحنه' : 'متن و ترجمه'),
                  const Tab(text: 'واژگان'),
                  const Tab(text: 'اصطلاح و گرامر'),
                  const Tab(text: 'گفتار'),
                  const Tab(text: 'نوشتن'),
                  const Tab(text: 'آزمون'),
                ],
              );
              final views = TabBarView(controller: tabs, children: [
                wide ? ListView(padding: const EdgeInsets.all(14), children: [TvAbout(clip: c)]) : TvTranscript(player: player),
                TvVocabTab(player: player),
                TvGrammarTab(clip: c),
                TvSpeakTab(player: player),
                TvWriteTab(player: player),
                TvExamTab(player: player),
              ]);
              final videoW = min(box.maxWidth, box.maxHeight * (wide ? 0.6 : 0.4) * 16 / 9);
              final screen = Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Column(children: [
                  Center(child: ConstrainedBox(constraints: BoxConstraints(maxWidth: videoW), child: TvScreen(player: player))),
                  const SizedBox(height: 4),
                  TvControls(player: player),
                  TvPretestBanner(clip: c, onDone: player.play),
                ]),
              );
              if (wide) {
                return Column(children: [
                  _topBar(context),
                  Expanded(
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(
                        flex: 11,
                        child: Column(children: [
                          screen,
                          const SizedBox(height: 4),
                          Expanded(child: TvTranscript(player: player, showAbout: false)),
                        ]),
                      ),
                      Expanded(
                        flex: 9,
                        child: Column(children: [
                          Align(alignment: AlignmentDirectional.centerStart, child: tabBar),
                          Expanded(child: views),
                        ]),
                      ),
                    ]),
                  ),
                ]);
              }
              return Column(children: [
                _topBar(context),
                screen,
                Align(alignment: AlignmentDirectional.centerStart, child: tabBar),
                Expanded(child: views),
              ]);
            }),
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ word bank & deck

class TvWordBankPage extends StatefulWidget {
  final SeriesSeason season;
  const TvWordBankPage({super.key, required this.season});
  @override
  State<TvWordBankPage> createState() => _TvWordBankPageState();
}

class _TvWordBankPageState extends State<TvWordBankPage> {
  String q = '';
  @override
  Widget build(BuildContext context) {
    final rows = <(TvWord, TvClip)>[
      for (final c in widget.season.clips)
        if (!(TvProgress.family && c.sensitivity >= 3))
          for (final w in c.words)
            if (q.isEmpty || w.w.toLowerCase().contains(q.toLowerCase()) || w.fa.contains(q)) (w, c)
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('واژه‌نامه فصل')),
      body: SafeArea(
        child: MaxWidth(
          820,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: TextField(
                decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'جستجوی واژه (انگلیسی یا فارسی)'),
                onChanged: (v) => setState(() => q = v.trim()),
              ),
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
                itemCount: rows.length,
                itemBuilder: (context, k) {
                  final (w, c) = rows[k];
                  final deck = TvProgress.inDeck(w);
                  return SoftCard(
                    padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                    onTap: () => openTvClip(context, c, season: widget.season),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          En(w.w, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                          Text(w.fa, style: TextStyle(color: softText(context), fontSize: 13)),
                          Text('صحنه ${c.number}: ${c.titleFa}', style: TextStyle(color: themedColor(context, kBrand), fontSize: 11)),
                        ]),
                      ),
                      SpeakButton(w.head, size: 22),
                      IconButton(
                        onPressed: () => setState(() {
                          if (deck) {
                            TvProgress.removeWord(w.key);
                          } else {
                            TvProgress.addWord(w, c);
                          }
                        }),
                        icon: Icon(deck ? Icons.bookmark_rounded : Icons.bookmark_add_outlined, color: themedColor(context, kPink)),
                      ),
                    ]),
                  );
                },
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class TvDeckPage extends StatelessWidget {
  const TvDeckPage({super.key});

  static TvWord _w(String key, Map<String, dynamic> m) => TvWord.fromJson({
        'w': m['w'],
        'pos': m['pos'],
        'ipa': m['ipa'],
        'fa': m['fa'],
        'ex': m['ex'],
        'start': m['start'],
        'end': m['end'],
      });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('صندوقچه واژه‌های سریال')),
      body: SafeArea(
        child: ValueListenableBuilder<int>(
          valueListenable: TvProgress.changed,
          builder: (context, _, __) {
            final all = TvProgress.words();
            final due = TvProgress.dueWords();
            final keys = all.keys.toList()..sort((a, b) => Store.strength(a).compareTo(Store.strength(b)));
            if (all.isEmpty) {
              return const EmptyState(Icons.card_giftcard_rounded, 'صندوقچه خالی است.\nدر صفحه هر صحنه روی کلمه‌های زیرنویس بزن\nیا در تب «واژگان» دکمه نشانک را بزن.');
            }
            return MaxWidth(
              820,
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 40), children: [
                GradientBox(
                  colors: kRose,
                  child: Row(children: [
                    ProgressRing(
                      value: all.isEmpty ? 0 : keys.where((k) => Store.strength(k) >= 4).length / all.length,
                      size: 76,
                      colors: const [Colors.white, Color(0xFFFFE08A)],
                      child: Text('${all.length}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 20)),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(due.isEmpty ? 'امروز مروری نمانده 🎉' : '${due.length} واژه برای مرور', style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
                        const Text('مرور فاصله‌دار: هر واژه درست وقتی برمی‌گردد که در آستانه فراموشی است', style: TextStyle(color: Colors.white70, fontSize: 12)),
                        const SizedBox(height: 8),
                        FilledButton.tonalIcon(
                          onPressed: () => push(
                              context,
                              TvFlashcards(
                                  title: 'مرور صندوقچه',
                                  words: [for (final k in (due.isEmpty ? keys : due).take(30)) _w(k, Map<String, dynamic>.from(all[k] as Map))])),
                          icon: const Icon(Icons.style_rounded),
                          label: Text(due.isEmpty ? 'مرور آزاد' : 'شروع مرور'),
                        ),
                      ]),
                    ),
                  ]),
                ),
                const SectionTitle('همه واژه‌ها'),
                for (final k in keys)
                  Builder(builder: (context) {
                    final m = Map<String, dynamic>.from(all[k] as Map);
                    final st = Store.strength(k);
                    return SoftCard(
                      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                      child: Row(children: [
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Row(children: [
                              Flexible(child: En('${m['w']}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16))),
                              const SizedBox(width: 6),
                              for (var d = 0; d < 5; d++)
                                Container(
                                  width: 6,
                                  height: 6,
                                  margin: const EdgeInsets.only(left: 2),
                                  decoration: BoxDecoration(shape: BoxShape.circle, color: d < st ? kGood : softText(context).withAlpha(50)),
                                ),
                            ]),
                            if ('${m['fa'] ?? ''}'.isNotEmpty) Text('${m['fa']}', style: TextStyle(color: softText(context), fontSize: 13)),
                            if ('${m['ex'] ?? ''}'.isNotEmpty) En('${m['ex']}', maxLines: 2, style: TextStyle(color: softText(context), fontSize: 12, fontStyle: FontStyle.italic)),
                            if ('${m['title'] ?? ''}'.isNotEmpty) Text('از صحنه: ${m['title']}', style: TextStyle(color: themedColor(context, kBrand), fontSize: 11)),
                          ]),
                        ),
                        SpeakButton('${m['w']}', size: 22),
                        IconButton(onPressed: () => TvProgress.removeWord(k), icon: const Icon(Icons.delete_outline_rounded)),
                      ]),
                    );
                  }),
              ]),
            );
          },
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ home banner

/// The cinema ticket on the home page.
class SeriesHomeBanner extends StatelessWidget {
  final VoidCallback onOpen;
  const SeriesHomeBanner({super.key, required this.onOpen});
  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: TvProgress.changed,
      builder: (context, _, __) {
        final badges = TvProgress.totalBadges();
        final started = TvProgress.startedClips();
        return Pressable(
          onTap: onOpen,
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 6),
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: cinemaColors(context), begin: Alignment.topRight, end: Alignment.bottomLeft),
              borderRadius: BorderRadius.circular(24),
              boxShadow: [BoxShadow(color: cinemaColors(context).last.withAlpha(80), blurRadius: 22, offset: const Offset(0, 10))],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: Stack(children: [
                // ticket notches
                Positioned(left: 74, top: -12, child: _notch(context)),
                Positioned(left: 74, bottom: -12, child: _notch(context)),
                Positioned(
                  left: 85,
                  top: 14,
                  bottom: 14,
                  child: CustomPaint(size: const Size(1, double.infinity), painter: _DashPainter()),
                ),
                if (isWinter(context)) const Positioned(left: 0, right: 0, top: 0, child: SnowCap(height: 12)),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 18, 14, 16),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Row(children: [
                          Text('🎬', style: TextStyle(fontSize: 22)),
                          SizedBox(width: 6),
                          Text('آموزش با سریال', style: TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w900)),
                        ]),
                        const SizedBox(height: 4),
                        const Text('صحنه‌های واقعی با زیرنویس دوزبانه، واژگان، سایه‌خوانی، دوبله، نوشتن و آزمون',
                            style: TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.6)),
                        const SizedBox(height: 8),
                        Wrap(spacing: 6, runSpacing: 6, children: [
                          Pill(started == 0 ? 'شروع کن' : '$started صحنه دیده‌ای', color: Colors.white24),
                          Pill('🏅 $badges نشان', color: Colors.white24),
                        ]),
                      ]),
                    ),
                    const SizedBox(width: 26),
                    const Column(children: [
                      Text('ADMIT', style: TextStyle(color: Color(0xFFFFD25A), fontWeight: FontWeight.w900, fontSize: 11, letterSpacing: 2)),
                      Text('ONE', style: TextStyle(color: Color(0xFFFFD25A), fontWeight: FontWeight.w900, fontSize: 18, letterSpacing: 2)),
                      SizedBox(height: 6),
                      Icon(Icons.play_circle_fill_rounded, color: Colors.white, size: 40),
                    ]),
                  ]),
                ),
              ]),
            ),
          ),
        );
      },
    );
  }

  Widget _notch(BuildContext c) => Container(width: 24, height: 24, decoration: BoxDecoration(shape: BoxShape.circle, color: isWinter(c) ? Winter.frost : Theme.of(c).scaffoldBackgroundColor.withAlpha(255)));
}

class _DashPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = Colors.white38
      ..strokeWidth = 1.4;
    for (var y = 0.0; y < size.height; y += 8) {
      canvas.drawLine(Offset(0, y), Offset(0, y + 4), p);
    }
  }

  @override
  bool shouldRepaint(covariant _DashPainter old) => false;
}
