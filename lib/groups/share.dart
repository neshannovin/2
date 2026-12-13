import 'package:flutter/material.dart';
import '../classroom/sync.dart' show newId;
import '../core/cloud.dart';
import '../data/content.dart';
import '../data/grammar_data.dart';
import '../data/roleplay_data.dart';
import '../data/types.dart';
import '../data/vocab.dart';
import '../series/series_data.dart';
import '../series/series_ui.dart';
import '../ui/accent.dart';
import '../ui/common.dart';
import '../ui/games.dart';
import '../ui/grammar.dart';
import '../ui/listening.dart';
import '../ui/pages.dart' show SpeakingHub;
import '../ui/reading.dart';
import '../ui/roleplay_ui.dart';
import '../ui/speak.dart';
import '../ui/tprs.dart';
import '../ui/vocab_ui.dart';
import '../ui/writing.dart';
import 'group_service.dart';

// =====================================================================
//  «ارسال به کلاس» – every lesson, series scene, grammar lesson, story,
//  role-play and drill can be posted into a class as a card that opens
//  the very same page for every member. Teachers can send it as a real
//  assignment (deadline + XP) that lands in the students' inbox.
// =====================================================================

class ShareItem {
  final String type; // unit | grammar | story | read | roleplay | clip | speak | hub
  final String title, subtitle;
  final Map<String, dynamic> data;
  const ShareItem(this.type, this.title, this.subtitle, this.data);

  Map<String, dynamic> toPayload() => {'type': type, 'title': title, 'sub': subtitle, 'data': data};

  static ShareItem unit(int book, int unit) => ShareItem('unit', '${Vocab.shortTitle(book)} • ${Vocab.unitLabel(book, unit)}', 'درس واژگان', {'book': book, 'unit': unit});
  static ShareItem grammar(GLesson l) => ShareItem('grammar', '${l.emoji} ${l.title}', l.titleEn, {'id': l.id});
  static ShareItem story(Story s) => ShareItem('story', s.titleFa, '${s.title} • داستان TPRS', {'id': s.id});
  static ShareItem read(Story s) => ShareItem('read', s.titleFa, '${s.title} • خواندن', {'id': s.id});
  static ShareItem roleplay(RpScene s) => ShareItem('roleplay', '${s.emoji} ${s.titleFa}', '${s.title} • نقش‌آفرینی', {'id': s.id});
  static ShareItem clip(TvClip c) => ShareItem('clip', 'صحنه ${c.number}: ${c.titleFa}', '${c.series.titleFa} • ${c.titleEn}', {'series': c.series.id, 'clip': c.id});
  static ShareItem speak(String title, List<SpeakItem> items) => ShareItem('speak', title, 'تمرین گفتار • ${items.length} جمله', {
        'lines': [
          for (final e in items.take(15)) [e.en, e.fa]
        ]
      });
  static ShareItem hub(String id, String title) => ShareItem('hub', title, 'یک بخش از برنامه', {'id': id});

  /// The assignment type of the existing homework system (null = not assignable).
  String? get asgType => const {'unit': 'unit', 'grammar': 'grammar', 'story': 'story', 'speak': 'speak'}[type];

  Map<String, dynamic> asgData() {
    switch (type) {
      case 'unit':
        return {'book': data['book'], 'unit': data['unit'], 'n': 12};
      case 'grammar':
        return {'lesson': data['id']};
      case 'story':
        return {'story': data['id']};
      case 'speak':
        return {
          'lines': [for (final l in (data['lines'] as List? ?? const [])) (l is List && l.isNotEmpty) ? '${l.first}' : '$l']
        };
    }
    return {};
  }
}

/// Section pages by id (also used by the galaxy map).
Widget? hubPage(String id) {
  switch (id) {
    case 'listening':
      return const ListeningHub();
    case 'speaking':
      return const SpeakingHub();
    case 'reading':
      return const ReadingHub();
    case 'writing':
      return const WritingHub();
    case 'grammar':
      return const GrammarHub();
    case 'tprs':
      return const TprsHub();
    case 'games':
      return const GamesHub();
    case 'accent':
      return const AccentHub();
    case 'roleplay':
      return const RoleplayHub();
    case 'series':
      return const SeriesHub(standalone: true);
  }
  return null;
}

/// Opens a shared card for the person who tapped it.
Future<void> openShared(BuildContext context, Map<String, dynamic> p) async {
  final type = '${p['type'] ?? ''}';
  final d = Map<String, dynamic>.from((p['data'] as Map?) ?? const {});
  int n(String k) {
    final v = d[k];
    return v is num ? v.toInt() : (int.tryParse('$v') ?? 0);
  }

  Widget? page;
  switch (type) {
    case 'unit':
      final b = n('book');
      if (b >= 0 && b < Vocab.books.length) {
        final u = n('unit').clamp(0, Vocab.unitCount(b) - 1);
        page = UnitPage(book: b, unit: u);
      }
      break;
    case 'grammar':
      for (final g in kGrammar) {
        if (g.id == d['id']) page = GrammarLessonPage(lesson: g);
      }
      break;
    case 'story':
    case 'read':
      for (final s in Content.stories) {
        if (s.id == d['id']) page = type == 'story' ? TprsSession(story: s) : Reader(story: s);
      }
      break;
    case 'roleplay':
      for (final r in kRoleplays) {
        if (r.id == d['id']) page = RoleplayPage(scene: r);
      }
      break;
    case 'speak':
      final lines = [
        for (final l in (d['lines'] as List? ?? const []))
          if (l is List && l.isNotEmpty) SpeakItem('${l.first}', l.length > 1 ? '${l[1]}' : '')
      ];
      if (lines.isNotEmpty) page = SpeakDrill(title: '${p['title'] ?? 'تمرین گفتار'}', items: lines);
      break;
    case 'hub':
      page = hubPage('${d['id']}');
      break;
    case 'clip':
      await _openClip(context, '${d['series']}', '${d['clip']}');
      return;
  }
  if (!context.mounted) return;
  if (page == null) {
    toast(context, 'این محتوا در نسخه‌ی تو پیدا نشد؛ برنامه را به‌روز کن.');
    return;
  }
  await push(context, page);
}

Future<void> _openClip(BuildContext context, String seriesId, String clipId) async {
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const Center(child: Card(child: Padding(padding: EdgeInsets.all(22), child: CircularProgressIndicator()))),
  );
  TvClip? clip;
  SeriesSeason? season;
  try {
    final cat = await SeriesRepo.catalog();
    for (final info in cat) {
      if (info.id != seriesId) continue;
      season = await SeriesRepo.season(info);
      for (final c in season?.clips ?? const <TvClip>[]) {
        if (c.id == clipId) clip = c;
      }
    }
  } catch (_) {}
  if (!context.mounted) return;
  Navigator.of(context, rootNavigator: true).pop();
  if (clip == null) {
    toast(context, 'این صحنه پیدا نشد (شاید اینترنت قطع است).');
    return;
  }
  await push(context, SeriesClipPage(clip: clip, season: season));
}

/// AppBar action: «ارسال به کلاس».
class ShareToClassButton extends StatelessWidget {
  final ShareItem item;
  final Color? color;
  const ShareToClassButton({super.key, required this.item, this.color});

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: 'ارسال به کلاس',
        icon: Icon(Icons.forward_to_inbox_rounded, color: color),
        onPressed: () => shareToClass(context, item),
      );
}

Future<void> shareToClass(BuildContext context, ShareItem item) async {
  if (!Cloud.signedIn) {
    toast(context, 'برای ارسال به کلاس، اول وارد حسابت شو.');
    return;
  }
  Groups.loadCache();
  if (Groups.classes.value.isEmpty) await Groups.refresh();
  if (!context.mounted) return;
  final mine = Groups.classes.value.where((c) => c.canWrite).toList();
  if (mine.isEmpty) {
    toast(context, Groups.classes.value.isEmpty ? 'هنوز عضو هیچ کلاسی نیستی.' : 'در کلاس‌هایت اجازه‌ی ارسال نداری.');
    return;
  }
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => _ShareSheet(item: item, classes: mine),
  );
}

class _ShareSheet extends StatefulWidget {
  final ShareItem item;
  final List<SxClass> classes;
  const _ShareSheet({required this.item, required this.classes});
  @override
  State<_ShareSheet> createState() => _ShareSheetState();
}

class _ShareSheetState extends State<_ShareSheet> {
  final picked = <String>{};
  final note = TextEditingController();
  bool asAssignment = false, sending = false;
  int dueDays = 3;

  @override
  void initState() {
    super.initState();
    if (widget.classes.length == 1) picked.add(widget.classes.first.id);
  }

  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  bool get canAssign => widget.item.asgType != null && widget.classes.where((c) => picked.contains(c.id)).every((c) => c.iAmTeacher) && picked.isNotEmpty;

  Future<void> _send() async {
    if (picked.isEmpty) {
      toast(context, 'یک کلاس انتخاب کن');
      return;
    }
    setState(() => sending = true);
    var ok = 0;
    String? err;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final id in picked) {
      try {
        if (asAssignment && canAssign) {
          await Groups.postAssignment(id, {
            'id': newId(),
            'type': widget.item.asgType,
            'title': widget.item.title,
            'note': note.text.trim(),
            'due': dueDays == 0 ? 0 : now + dueDays * 86400000,
            'xp': 10,
            'at': now,
            'data': widget.item.asgData(),
          });
        } else {
          await Groups.send(id, kind: 'lesson', text: note.text.trim(), payload: widget.item.toPayload());
        }
        ok++;
      } catch (e) {
        err = Groups.errorFa(e);
      }
    }
    if (!mounted) return;
    setState(() => sending = false);
    Navigator.pop(context);
    toast(context, ok > 0 ? 'به $ok کلاس ارسال شد ✓' : (err ?? 'ارسال نشد'));
  }

  @override
  Widget build(BuildContext context) {
    final it = widget.item;
    return Padding(
      padding: EdgeInsets.fromLTRB(18, 0, 18, 18 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('ارسال به کلاس', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900)),
        const SizedBox(height: 6),
        SoftCard(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            const Text('📚', style: TextStyle(fontSize: 26)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(it.title, style: const TextStyle(fontWeight: FontWeight.w900)),
                Text(it.subtitle, style: TextStyle(color: softText(context), fontSize: 12)),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 8),
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.32),
          child: ListView(shrinkWrap: true, children: [
            for (final c in widget.classes)
              CheckboxListTile(
                value: picked.contains(c.id),
                onChanged: (v) => setState(() => v == true ? picked.add(c.id) : picked.remove(c.id)),
                title: Text('${c.emoji} ${c.name}'),
                subtitle: Text('@${c.handle}${c.iAmTeacher ? ' • استاد' : ''}', textDirection: TextDirection.ltr, textAlign: TextAlign.right),
              ),
          ]),
        ),
        TextField(controller: note, maxLines: 2, decoration: const InputDecoration(labelText: 'یادداشت (اختیاری)')),
        if (it.asgType != null) ...[
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: asAssignment && canAssign,
            onChanged: canAssign ? (v) => setState(() => asAssignment = v) : null,
            title: const Text('ارسال به‌صورت تکلیف'),
            subtitle: Text(canAssign ? 'در صندوق تکالیف دانش‌آموزان می‌نشیند و نمره‌اش برایت می‌آید' : 'فقط استادِ کلاس‌های انتخاب‌شده'),
          ),
          if (asAssignment && canAssign)
            Wrap(spacing: 6, children: [
              for (final dd in const [0, 1, 3, 7])
                ChoiceChip(label: Text(dd == 0 ? 'بدون مهلت' : '$dd روز'), selected: dueDays == dd, onSelected: (_) => setState(() => dueDays = dd)),
            ]),
        ],
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: sending ? null : _send,
          icon: sending ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send_rounded),
          label: Text(asAssignment && canAssign ? 'ارسال تکلیف' : 'ارسال'),
        ),
      ]),
    );
  }
}
