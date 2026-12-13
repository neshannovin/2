import 'dart:async';
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';
import '../classroom/class_ui.dart' show ClassRoomPage;
import '../classroom/teacher_ui.dart' show Composer;
import '../core/audio.dart';
import '../core/cloud.dart';
import '../core/store.dart';
import '../core/voice.dart';
import '../ui/common.dart';
import 'group_cards.dart';
import 'group_service.dart';
import 'group_ui.dart' show ClassInfoPage;

// =====================================================================
//  Class chat (Telegram-like): text, photo, video, file, voice, reply,
//  reactions, pins, edit/delete, teacher moderation, special language
//  cards, «شروع کلاس زنده» into the existing live class system.
//  Opens instantly from the local cache, then refreshes + realtime.
// =====================================================================

final _persian = RegExp(r'[\u0600-\u06FF]');
const _resultKinds = {'chain_line', 'echo_result', 'dictation_result'};
const _reactions = ['👍', '❤️', '😂', '😮', '👏', '🔥', '🎉', '💯', '🤔', '🙏'];

String _two(int v) => v.toString().padLeft(2, '0');
String _hm(DateTime d) => '${_two(d.hour)}:${_two(d.minute)}';
String _size(int b) => b < 1024 ? '$b B' : (b < 1048576 ? '${(b / 1024).toStringAsFixed(0)} KB' : '${(b / 1048576).toStringAsFixed(1)} MB');

String mimeOf(String name) {
  final e = name.toLowerCase().split('.').last;
  const m = {
    'jpg': 'image/jpeg', 'jpeg': 'image/jpeg', 'png': 'image/png', 'gif': 'image/gif', 'webp': 'image/webp',
    'mp4': 'video/mp4', 'mov': 'video/quicktime', 'mkv': 'video/x-matroska', 'webm': 'video/webm',
    'mp3': 'audio/mpeg', 'm4a': 'audio/mp4', 'aac': 'audio/aac', 'wav': 'audio/wav', 'ogg': 'audio/ogg',
    'pdf': 'application/pdf', 'doc': 'application/msword', 'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'ppt': 'application/vnd.ms-powerpoint', 'pptx': 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'txt': 'text/plain', 'zip': 'application/zip',
  };
  return m[e] ?? 'application/octet-stream';
}

class ClassChatPage extends StatefulWidget {
  final String classId;
  const ClassChatPage({super.key, required this.classId});
  @override
  State<ClassChatPage> createState() => _ClassChatPageState();
}

class _ClassChatPageState extends State<ClassChatPage> with WidgetsBindingObserver {
  SxClass? cls;
  final List<SxMsg> msgs = [];
  bool loading = true, loadingMore = false, noMore = false, hasText = false, recording = false;
  int recSecs = 0;
  Timer? recTimer, _cacheTimer;
  GroupUnsub? _unsub, _unsubClass;
  final input = TextEditingController();
  final scroll = ScrollController();
  final focus = FocusNode();
  SxMsg? replyTo, editing;
  List<SxMsg> pins = const [];

  String get id => widget.classId;
  String get myName => Store.name.trim().isNotEmpty ? Store.name.trim() : (Cloud.displayName.isNotEmpty ? Cloud.displayName : 'من');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    cls = Groups.byId(id);
    msgs.addAll(Groups.cachedMessages(id));
    loading = msgs.isEmpty;
    input.addListener(() {
      final h = input.text.trim().isNotEmpty;
      if (h != hasText) setState(() => hasText = h);
    });
    scroll.addListener(_onScroll);
    // first frame from the cache, network right after
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _load();
      _subscribe();
    });
    Groups.markSeen(id);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cacheTimer?.cancel();
    recTimer?.cancel();
    if (recording) VoiceNotes.cancel();
    final u = _unsub, uc = _unsubClass;
    if (u != null) u().catchError((Object _) {});
    if (uc != null) uc().catchError((Object _) {});
    Groups.cacheMessages(id, msgs);
    Groups.markSeen(id);
    input.dispose();
    scroll.dispose();
    focus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _load();
      _resubscribe();
    }
  }

  // ------------------------------------------------------------ data
  void _upsert(SxMsg m) {
    final i = msgs.indexWhere((x) => x.id == m.id);
    if (i >= 0) {
      msgs[i] = m;
    } else {
      msgs.add(m);
    }
  }

  void _sort() => msgs.sort((a, b) => a.created.compareTo(b.created));

  void _scheduleCache() {
    _cacheTimer?.cancel();
    _cacheTimer = Timer(const Duration(seconds: 2), () => Groups.cacheMessages(id, msgs));
  }

  Future<void> _load() async {
    final res = await Future.wait<Object?>([
      Groups.fetchClass(id),
      Groups.messages(id).then<Object?>((v) => v, onError: (Object e) => e),
      Groups.pinned(id).then<Object?>((v) => v, onError: (Object e) => null),
    ]);
    if (!mounted) return;
    setState(() {
      final c = res[0];
      if (c is SxClass) cls = c;
      final r = res[1];
      if (r is List<SxMsg>) {
        if (r.isNotEmpty) {
          final oldest = r.first.created;
          final ids = {for (final m in r) m.id};
          msgs.removeWhere((m) => !m.pending && !m.failed && !m.id.startsWith('tmp_') && !m.created.isBefore(oldest) && !ids.contains(m.id));
        } else {
          msgs.removeWhere((m) => !m.pending && !m.id.startsWith('tmp_'));
        }
        for (final m in r) {
          _upsert(m);
        }
        _sort();
        noMore = r.length < 40;
      } else if (r != null && msgs.isEmpty) {
        toast(context, Groups.errorFa(r));
      }
      final p = res[2];
      if (p is List<SxMsg>) pins = p;
      loading = false;
    });
    _scheduleCache();
  }

  void _onScroll() {
    if (!scroll.hasClients || loadingMore || noMore || msgs.isEmpty) return;
    if (scroll.position.pixels > scroll.position.maxScrollExtent - 500) _loadMore();
  }

  Future<void> _loadMore() async {
    loadingMore = true;
    try {
      final real = msgs.where((m) => !m.id.startsWith('tmp_')).toList();
      if (real.isEmpty) return;
      final l = await Groups.messages(id, before: '${real.first.raw['created']}');
      if (!mounted) return;
      setState(() {
        for (final m in l) {
          _upsert(m);
        }
        _sort();
        noMore = l.length < 40;
      });
    } catch (_) {
    } finally {
      loadingMore = false;
    }
  }

  Future<void> _subscribe() async {
    _unsub = await Groups.subscribe(id, (action, m) {
      if (!mounted) return;
      setState(() {
        if (action == 'delete') {
          msgs.removeWhere((x) => x.id == m.id);
        } else {
          if (m.mine) msgs.removeWhere((x) => x.id.startsWith('tmp_') && x.pending && x.kind == m.kind && x.text == m.text);
          _upsert(m);
          _sort();
        }
        if (m.pinned || pins.any((p) => p.id == m.id)) {
          pins = [
            ...pins.where((p) => p.id != m.id),
            if (m.pinned && action != 'delete') m,
          ];
        }
      });
      Groups.markSeen(id);
      _scheduleCache();
    });
    _unsubClass = await Groups.subscribeClass(id, (c) {
      if (!mounted) return;
      if (c == null) {
        toast(context, 'این کلاس حذف شد');
        Navigator.of(context).maybePop();
        return;
      }
      setState(() => cls = c);
    });
  }

  Future<void> _resubscribe() async {
    final u = _unsub, uc = _unsubClass;
    _unsub = null;
    _unsubClass = null;
    try {
      if (u != null) await u();
      if (uc != null) await uc();
    } catch (_) {}
    if (mounted) await _subscribe();
  }

  void _jumpBottom() {
    if (scroll.hasClients) scroll.animateTo(0, duration: const Duration(milliseconds: 180), curve: Curves.easeOut);
  }

  // ------------------------------------------------------------ sending
  Future<void> post(String kind, {String text = '', Map<String, dynamic>? payload, String? replyTo, String replyPreview = '', List<int>? bytes, String? fileName, String? mime}) async {
    final tmpId = 'tmp_${DateTime.now().microsecondsSinceEpoch}';
    final tmp = SxMsg(<String, dynamic>{
      'id': tmpId,
      'class': id,
      'sender': Cloud.userId,
      'sender_name': myName,
      'sender_role': cls?.iAmTeacher == true ? 'teacher' : 'student',
      'kind': kind,
      'text': text,
      'payload': payload ?? <String, dynamic>{},
      'reply_to': replyTo ?? '',
      'reply_preview': replyPreview,
      'file_name': fileName ?? '',
      'file_size': bytes?.length ?? 0,
      'created': DateTime.now().toUtc().toIso8601String(),
      '__pending': true,
    });
    setState(() => msgs.add(tmp));
    _jumpBottom();
    try {
      final m = await Groups.send(id, kind: kind, text: text, payload: payload, replyTo: replyTo, replyPreview: replyPreview, bytes: bytes, fileName: fileName, mime: mime);
      if (!mounted) return;
      setState(() {
        msgs.removeWhere((x) => x.id == tmpId);
        _upsert(m);
        _sort();
      });
      _scheduleCache();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        tmp.raw['__pending'] = false;
        tmp.raw['__failed'] = true;
      });
      toast(context, Groups.errorFa(e));
    }
  }

  Future<void> _sendText() async {
    final t = input.text.trim();
    final c = cls;
    if (t.isEmpty || c == null) return;
    final ed = editing;
    if (ed != null) {
      try {
        final m = await Groups.edit(ed.id, t);
        if (!mounted) return;
        setState(() {
          _upsert(m);
          editing = null;
        });
        input.clear();
      } catch (e) {
        if (mounted) toast(context, Groups.errorFa(e));
      }
      return;
    }
    if (!c.iAmTeacher && c.englishOnly && _persian.hasMatch(t)) {
      toast(context, '🇬🇧 این کلاس «فقط انگلیسی» است؛ جمله‌ات را انگلیسی بنویس.');
      return;
    }
    input.clear();
    final r = replyTo;
    setState(() => replyTo = null);
    await post('text', text: t, replyTo: r?.id, replyPreview: r == null ? '' : '${r.senderName}: ${r.preview}');
  }

  Future<void> _attach() async {
    final c = cls;
    if (c == null) return;
    if (!c.canSendFiles) {
      toast(context, 'ارسال فایل در این کلاس بسته است.');
      return;
    }
    final kind = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (b) => SafeArea(
        child: Wrap(children: [
          ListTile(leading: const Icon(Icons.image_rounded, color: kSky), title: const Text('عکس'), onTap: () => Navigator.pop(b, 'image')),
          ListTile(leading: const Icon(Icons.movie_rounded, color: kPink), title: const Text('ویدیو'), onTap: () => Navigator.pop(b, 'video')),
          ListTile(leading: const Icon(Icons.audio_file_rounded, color: kOrange), title: const Text('فایل صوتی'), onTap: () => Navigator.pop(b, 'audiofile')),
          ListTile(leading: const Icon(Icons.attach_file_rounded, color: kTeal), title: const Text('فایل (PDF، Word، …)'), onTap: () => Navigator.pop(b, 'file')),
        ]),
      ),
    );
    if (kind == null) return;
    try {
      final type = kind == 'image' ? FileType.image : (kind == 'video' ? FileType.video : (kind == 'audiofile' ? FileType.audio : FileType.any));
      final picked = await FilePicker.pickFiles(type: type);
      if (picked.isEmpty) return;
      final pf = picked.first;
      final bytes = await pf.readAsBytes();
      if (bytes.length > 50 * 1024 * 1024) {
        if (mounted) toast(context, 'حداکثر حجم فایل ۵۰ مگابایت است.');
        return;
      }
      final cap = input.text.trim();
      input.clear();
      await post(kind == 'audiofile' ? 'audio' : kind, text: cap, bytes: bytes, fileName: pf.name, mime: mimeOf(pf.name));
    } catch (e) {
      if (mounted) toast(context, 'انتخاب فایل ممکن نشد: $e');
    }
  }

  Future<void> _toggleRecord() async {
    final c = cls;
    if (c == null) return;
    if (recording) {
      recTimer?.cancel();
      final secs = recSecs;
      final b64 = await VoiceNotes.stop();
      if (!mounted) return;
      setState(() => recording = false);
      if (b64 == null) {
        toast(context, 'ضبط انجام نشد. اجازه‌ی میکروفون را بررسی کن.');
        return;
      }
      await post('audio', bytes: base64Decode(b64), fileName: 'voice_${DateTime.now().millisecondsSinceEpoch}.m4a', mime: 'audio/mp4', payload: {'secs': secs});
      return;
    }
    if (!c.canSendFiles) {
      toast(context, 'ارسال صدا در این کلاس بسته است.');
      return;
    }
    final ok = await VoiceNotes.start();
    if (!mounted) return;
    if (!ok) {
      toast(context, 'دسترسی به میکروفون داده نشد');
      return;
    }
    setState(() {
      recording = true;
      recSecs = 0;
    });
    recTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => recSecs++);
      if (recSecs >= VoiceNotes.maxSeconds) _toggleRecord();
    });
  }

  Future<void> _cancelRecord() async {
    recTimer?.cancel();
    await VoiceNotes.cancel();
    if (mounted) setState(() => recording = false);
  }

  // ------------------------------------------------------------ live class
  Future<void> _startLive() async {
    final c = cls;
    if (c == null) return;
    try {
      final u = await Groups.updateClass(id, {'live_at': DateTime.now().toUtc().toIso8601String()});
      if (mounted) setState(() => cls = u);
    } catch (e) {
      if (mounted) toast(context, Groups.errorFa(e));
      return;
    }
    unawaited(post('live', text: 'کلاس زنده شروع شد'));
    if (!mounted) return;
    await push(context, ClassRoomPage(room: c.liveRoom, name: myName, teacher: true, title: 'کلاس زنده • ${c.name}'));
    try {
      final u = await Groups.updateClass(id, {'live_at': ''});
      if (mounted) setState(() => cls = u);
    } catch (_) {}
  }

  void _joinLive() {
    final c = cls;
    if (c == null) return;
    push(context, ClassRoomPage(room: c.liveRoom, name: myName, teacher: false, title: 'کلاس زنده • ${c.name}'));
  }

  CardCtx _ctx(SxClass c, Map<String, List<SxMsg>> replies) => CardCtx(
        cls: c,
        replies: (pid) => replies[pid] ?? const [],
        post: (kind, {String text = '', Map<String, dynamic>? payload, String? replyTo, String replyPreview = ''}) =>
            post(kind, text: text, payload: payload, replyTo: replyTo, replyPreview: replyPreview),
        updated: (m) {
          if (!mounted || m.id.isEmpty) return;
          setState(() => _upsert(m));
        },
        startLive: _startLive,
        joinLive: _joinLive,
      );

  Future<void> _teacherTools(CardCtx x) async {
    final k = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (b) => SafeArea(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Padding(padding: EdgeInsets.only(bottom: 6), child: Text('✨ ابزارهای کلاس زبان', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16))),
            for (final e in const [
              ['word', '💎', 'واژه‌ی کلاس', 'یک لمس تا جعبه‌ی مرور دانش‌آموزان'],
              ['poll', '📊', 'نظرسنجی / کوییز سریع', 'رأی زنده؛ پاسخ درست را بعداً اعلام کن'],
              ['echo', '🎤', 'چالش تلفظ', 'جمله را تکرار کنند؛ جدول امتیاز تلفظ'],
              ['dictation', '🎧', 'دیکته‌ی کلاسی', 'بشنوند و بنویسند؛ بازخورد کلمه‌به‌کلمه'],
              ['chain', '🔗', 'داستان زنجیره‌ای', 'هر نفر یک جمله؛ برنامه کل داستان را می‌خواند'],
              ['schedule', '🗓', 'جلسه‌ی بعدی', 'موضوع و شمارش معکوس در بالای کلاس'],
              ['asg', '📝', 'تکلیف / آزمون', 'همان سامانه‌ی تکلیف، این‌بار داخل کلاس'],
              ['live', '🔴', 'شروع کلاس زنده', 'تصویر، صدا، تخته‌ی هوشمند و ابزارها'],
            ])
              ListTile(
                leading: Text(e[1], style: const TextStyle(fontSize: 24)),
                title: Text(e[2], style: const TextStyle(fontWeight: FontWeight.w800)),
                subtitle: Text(e[3]),
                onTap: () => Navigator.pop(b, e[0]),
              ),
          ]),
        ),
      ),
    );
    if (k == null || !mounted) return;
    if (k == 'live') return _startLive();
    if (k == 'asg') {
      await push(context, Composer(roster: const {}, classId: id));
      return;
    }
    await composeSpecial(context, k, x);
  }

  // ------------------------------------------------------------ message actions
  Future<void> _actions(SxMsg m, CardCtx x) async {
    final c = cls;
    if (c == null || m.kind == 'system') return;
    HapticFeedback.selectionClick();
    final a = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (b) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (c.canReact && !m.pending && !m.failed)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Wrap(alignment: WrapAlignment.center, children: [
                for (final e in _reactions)
                  InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () => Navigator.pop(b, 'r:$e'),
                    child: Padding(padding: const EdgeInsets.all(8), child: Text(e, style: const TextStyle(fontSize: 26))),
                  ),
              ]),
            ),
          if (c.canWrite && !m.pending) ListTile(leading: const Icon(Icons.reply_rounded), title: const Text('پاسخ'), onTap: () => Navigator.pop(b, 'reply')),
          if (m.text.isNotEmpty) ListTile(leading: const Icon(Icons.copy_rounded), title: const Text('کپی متن'), onTap: () => Navigator.pop(b, 'copy')),
          if (m.text.isNotEmpty && RegExp(r'[A-Za-z]').hasMatch(m.text)) ListTile(leading: const Icon(Icons.volume_up_rounded), title: const Text('خواندن با صدا'), onTap: () => Navigator.pop(b, 'say')),
          if (c.iAmTeacher && !m.mine && m.kind == 'text') ListTile(leading: const Text('✍️', style: TextStyle(fontSize: 20)), title: const Text('اصلاح جمله (کلینیک غلط‌ها)'), onTap: () => Navigator.pop(b, 'fix')),
          if (c.iAmTeacher && !m.pending && !m.failed) ListTile(leading: Icon(m.pinned ? Icons.push_pin_outlined : Icons.push_pin_rounded), title: Text(m.pinned ? 'برداشتن سنجاق' : 'سنجاق کردن'), onTap: () => Navigator.pop(b, 'pin')),
          if (m.mine && m.kind == 'text' && !m.pending && !m.failed) ListTile(leading: const Icon(Icons.edit_rounded), title: const Text('ویرایش'), onTap: () => Navigator.pop(b, 'edit')),
          if (m.failed && m.kind == 'text') ListTile(leading: const Icon(Icons.refresh_rounded), title: const Text('ارسال دوباره'), onTap: () => Navigator.pop(b, 'retry')),
          if (m.mine || c.iAmTeacher) ListTile(leading: const Icon(Icons.delete_rounded, color: kBad), title: const Text('حذف', style: TextStyle(color: kBad)), onTap: () => Navigator.pop(b, 'delete')),
        ]),
      ),
    );
    if (a == null || !mounted) return;
    if (a.startsWith('r:')) {
      try {
        final r = await Groups.react(m.id, a.substring(2));
        if (mounted) setState(() => m.raw['reactions'] = r);
      } catch (e) {
        if (mounted) toast(context, Groups.errorFa(e));
      }
      return;
    }
    switch (a) {
      case 'reply':
        setState(() {
          replyTo = m;
          editing = null;
        });
        focus.requestFocus();
        break;
      case 'copy':
        await Clipboard.setData(ClipboardData(text: m.text));
        if (mounted) toast(context, 'کپی شد');
        break;
      case 'say':
        Voice.say(m.text);
        break;
      case 'fix':
        await composeFix(context, m, x);
        break;
      case 'pin':
        try {
          await Groups.pin(m.id, !m.pinned);
          if (!mounted) return;
          setState(() {
            m.raw['pinned'] = !m.pinned;
            pins = [...pins.where((p) => p.id != m.id), if (m.pinned) m];
          });
        } catch (e) {
          if (mounted) toast(context, Groups.errorFa(e));
        }
        break;
      case 'edit':
        setState(() {
          editing = m;
          replyTo = null;
          input.text = m.text;
        });
        focus.requestFocus();
        break;
      case 'retry':
        setState(() => msgs.removeWhere((x) => x.id == m.id));
        await post('text', text: m.text, replyTo: m.replyTo.isEmpty ? null : m.replyTo, replyPreview: m.replyPreview);
        break;
      case 'delete':
        if (m.id.startsWith('tmp_')) {
          setState(() => msgs.removeWhere((x) => x.id == m.id));
          return;
        }
        final yes = await showDialog<bool>(
          context: context,
          builder: (d) => AlertDialog(
            title: const Text('حذف پیام؟'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('انصراف')),
              FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('حذف')),
            ],
          ),
        );
        if (yes != true) return;
        try {
          await Groups.delete(m.id);
          if (mounted) setState(() => msgs.removeWhere((x) => x.id == m.id));
        } catch (e) {
          if (mounted) toast(context, Groups.errorFa(e));
        }
        break;
    }
  }

  Future<void> _react(SxMsg m, String e) async {
    final c = cls;
    if (c == null || !c.canReact) return;
    try {
      final r = await Groups.react(m.id, e);
      if (mounted) setState(() => m.raw['reactions'] = r);
    } catch (err) {
      if (mounted) toast(context, Groups.errorFa(err));
    }
  }

  // ------------------------------------------------------------ UI
  @override
  Widget build(BuildContext context) {
    final c = cls;
    // index replies once per build (special cards look their answers up here)
    final replies = <String, List<SxMsg>>{};
    final ids = <String>{};
    for (final m in msgs) {
      ids.add(m.id);
      if (m.replyTo.isNotEmpty) (replies[m.replyTo] ??= <SxMsg>[]).add(m);
    }
    final visible = msgs.where((m) => !(_resultKinds.contains(m.kind) && ids.contains(m.replyTo))).toList();
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: InkWell(
          onTap: c == null ? null : () => push(context, ClassInfoPage(classId: id)).then((_) => setState(() => cls = Groups.byId(id) ?? cls)),
          child: Row(children: [
            CircleAvatar(radius: 19, backgroundColor: kBrand.withAlpha(40), child: Text(c?.emoji ?? '🎓', style: const TextStyle(fontSize: 20))),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(c?.name ?? 'کلاس', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900)),
                Text(c == null ? '' : '${c.members.length} دانش‌آموز • ${c.teacherName}${c.englishOnly ? ' • 🇬🇧' : ''}',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: softText(context), fontWeight: FontWeight.w500)),
              ]),
            ),
          ]),
        ),
        actions: [
          if (c != null && c.iAmTeacher)
            IconButton(tooltip: 'شروع کلاس زنده', onPressed: _startLive, icon: const Icon(Icons.video_call_rounded, color: kBad))
          else if (c != null && c.liveNow)
            IconButton(tooltip: 'پیوستن به کلاس زنده', onPressed: _joinLive, icon: const Icon(Icons.video_call_rounded, color: kBad)),
          IconButton(tooltip: 'اطلاعات کلاس', onPressed: c == null ? null : () => push(context, ClassInfoPage(classId: id)), icon: const Icon(Icons.info_outline_rounded)),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(children: [
          if (c != null) ..._banners(c),
          Expanded(
            child: loading && msgs.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : c == null
                    ? const Center(child: Text('کلاس پیدا نشد'))
                    : _list(c, visible, replies),
          ),
          if (c != null) _composer(c, _ctx(c, replies)),
        ]),
      ),
    );
  }

  List<Widget> _banners(SxClass c) {
    final out = <Widget>[];
    if (c.liveNow && !c.iAmTeacher) {
      out.add(Material(
        color: kBad.withAlpha(30),
        child: ListTile(
          dense: true,
          leading: const Icon(Icons.circle, color: kBad, size: 14),
          title: const Text('کلاس زنده در جریان است', style: TextStyle(fontWeight: FontWeight.w900)),
          trailing: FilledButton(onPressed: _joinLive, child: const Text('پیوستن')),
        ),
      ));
    }
    final ns = c.nextSession;
    if (ns != null && ns.isAfter(DateTime.now().subtract(const Duration(hours: 2)))) {
      out.add(Material(
        color: kGood.withAlpha(24),
        child: ListTile(dense: true, leading: const Text('🗓', style: TextStyle(fontSize: 18)), title: Text(c.nextTopic.isEmpty ? 'جلسه‌ی بعدی' : c.nextTopic), subtitle: Text('${faDate(ns)} • ${countdownFa(ns)}')),
      ));
    }
    if (pins.isNotEmpty) {
      final p = pins.last;
      out.add(Material(
        color: kBrand.withAlpha(22),
        child: ListTile(
          dense: true,
          leading: const Icon(Icons.push_pin_rounded, color: kBrand, size: 20),
          title: Text(pins.length > 1 ? 'پیام‌های سنجاق‌شده (${pins.length})' : 'پیام سنجاق‌شده', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
          subtitle: Text(p.preview, maxLines: 1, overflow: TextOverflow.ellipsis),
          onTap: () => showModalBottomSheet<void>(
            context: context,
            showDragHandle: true,
            builder: (b) => ListView(shrinkWrap: true, padding: const EdgeInsets.all(12), children: [
              for (final m in pins.reversed) ListTile(leading: const Icon(Icons.push_pin_rounded), title: Text(m.preview), subtitle: Text(m.senderName)),
            ]),
          ),
        ),
      ));
    }
    return out;
  }

  Widget _list(SxClass c, List<SxMsg> visible, Map<String, List<SxMsg>> replies) {
    if (visible.isEmpty) {
      return EmptyState(Icons.forum_rounded, c.iAmTeacher ? 'کلاس آماده است ✨\nاولین پیام، واژه یا نظرسنجی را بفرست.' : 'هنوز پیامی نیست.');
    }
    final x = _ctx(c, replies);
    return ListView.builder(
      controller: scroll,
      reverse: true,
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      itemCount: visible.length + (noMore ? 0 : 1),
      itemBuilder: (context, i) {
        if (i == visible.length) {
          return const Padding(padding: EdgeInsets.all(12), child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))));
        }
        final k = visible.length - 1 - i;
        final m = visible[k];
        final prev = k > 0 ? visible[k - 1] : null;
        final newDay = prev == null || prev.created.day != m.created.day || prev.created.month != m.created.month || prev.created.year != m.created.year;
        final showName = prev == null || newDay || prev.senderId != m.senderId || m.created.difference(prev.created).inMinutes > 6 || prev.kind == 'system';
        return Column(children: [
          if (newDay) _dayChip(m.created),
          _bubble(m, c, x, showName),
        ]);
      },
    );
  }

  Widget _dayChip(DateTime d) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(d.year, d.month, d.day);
    final diff = today.difference(day).inDays;
    final label = diff == 0 ? 'امروز' : (diff == 1 ? 'دیروز' : faDate(d).split(' ساعت').first);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Center(child: Pill(label, color: softText(context), solid: false)),
    );
  }

  Widget _bubble(SxMsg m, SxClass c, CardCtx x, bool showName) {
    if (m.kind == 'system') {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(color: softText(context).withAlpha(28), borderRadius: BorderRadius.circular(14)),
            child: Text(m.text, style: TextStyle(fontSize: 12, color: softText(context))),
          ),
        ),
      );
    }
    final mine = m.mine;
    final special = specialBody(context, m, x);
    final dark = isDark(context);
    final bg = mine ? (dark ? const Color(0xFF3A2D7A) : const Color(0xFFE7E0FF)) : cardColor(context);
    final reactions = m.reactions;
    final body = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      if (showName && !mine)
        Padding(
          padding: const EdgeInsets.only(bottom: 3),
          child: Text('${m.senderAvatar.isEmpty ? '' : '${m.senderAvatar} '}${m.senderName}${m.fromTeacher ? ' • استاد' : ''}',
              style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12, color: m.fromTeacher ? themedColor(context, kOrange) : themedColor(context, kBrand))),
        ),
      if (m.replyPreview.isNotEmpty)
        Container(
          margin: const EdgeInsets.only(bottom: 5),
          decoration: BoxDecoration(color: kBrand.withAlpha(22), borderRadius: BorderRadius.circular(8)),
          clipBehavior: Clip.antiAlias,
          child: IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              Container(width: 3, color: kBrand),
              Flexible(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
                  child: Text(m.replyPreview, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: softText(context))),
                ),
              ),
            ]),
          ),
        ),
      special ?? _content(m),
      const SizedBox(height: 3),
      Row(mainAxisSize: MainAxisSize.min, children: [
        if (m.pinned) const Padding(padding: EdgeInsetsDirectional.only(end: 4), child: Icon(Icons.push_pin_rounded, size: 12)),
        if (m.edited) Text('ویرایش‌شده • ', style: TextStyle(fontSize: 10, color: softText(context))),
        Text(_hm(m.created), style: TextStyle(fontSize: 10.5, color: softText(context))),
        if (mine) ...[
          const SizedBox(width: 4),
          Icon(m.failed ? Icons.error_outline_rounded : (m.pending ? Icons.schedule_rounded : Icons.done_rounded), size: 13, color: m.failed ? kBad : softText(context)),
        ],
      ]),
    ]);
    return Align(
      alignment: mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * (special != null ? 0.9 : 0.8) > 560 ? 560 : MediaQuery.sizeOf(context).width * (special != null ? 0.9 : 0.8)),
        child: Column(crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
          GestureDetector(
            onLongPress: () => _actions(m, x),
            onSecondaryTap: () => _actions(m, x),
            onDoubleTap: c.canReact && !m.pending ? () => _react(m, '👍') : null,
            child: Container(
              margin: EdgeInsets.only(top: showName ? 6 : 2),
              padding: const EdgeInsets.fromLTRB(11, 8, 11, 6),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadiusDirectional.only(
                  topStart: const Radius.circular(18),
                  topEnd: const Radius.circular(18),
                  bottomStart: Radius.circular(mine ? 18 : 5),
                  bottomEnd: Radius.circular(mine ? 5 : 18),
                ),
                border: m.failed ? Border.all(color: kBad) : null,
                boxShadow: dark ? null : [BoxShadow(color: kBrand.withAlpha(14), blurRadius: 8, offset: const Offset(0, 2))],
              ),
              child: body,
            ),
          ),
          if (reactions.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Wrap(spacing: 4, children: [
                for (final e in reactions.entries)
                  if (e.value is List && (e.value as List).isNotEmpty)
                    InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => _react(m, e.key),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: (e.value as List).contains(Cloud.userId) ? kBrand.withAlpha(50) : cardColor(context),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: kBrand.withAlpha(60)),
                        ),
                        child: Text('${e.key} ${(e.value as List).length}', style: const TextStyle(fontSize: 12)),
                      ),
                    ),
              ]),
            ),
        ]),
      ),
    );
  }

  Widget _content(SxMsg m) {
    switch (m.kind) {
      case 'image':
        return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          _NetImage(m: m),
          if (m.text.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 5), child: _text(m.text)),
        ]);
      case 'video':
        return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          _MediaTile(m: m, icon: Icons.play_circle_fill_rounded, color: kPink, onTap: () => _openVideo(m)),
          if (m.text.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 5), child: _text(m.text)),
        ]);
      case 'audio':
        return _AudioTile(m: m);
      case 'file':
        return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          _MediaTile(m: m, icon: Icons.insert_drive_file_rounded, color: kTeal, onTap: () => _openFile(m)),
          if (m.text.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 5), child: _text(m.text)),
        ]);
      case 'chain_line':
        return _text('🔗 ${m.text}');
      case 'echo_result':
        return Text('🎤 امتیاز تلفظ: ${m.payload['score'] ?? 0}٪', style: const TextStyle(fontWeight: FontWeight.w800));
      case 'dictation_result':
        return Text('🎧 دقت دیکته: ${m.payload['score'] ?? 0}٪', style: const TextStyle(fontWeight: FontWeight.w800));
    }
    return _text(m.text);
  }

  Widget _text(String t) {
    final en = !_persian.hasMatch(t) && RegExp(r'[A-Za-z]').hasMatch(t);
    return Text(t, textDirection: en ? TextDirection.ltr : TextDirection.rtl, style: const TextStyle(fontSize: 15, height: 1.5));
  }

  Future<void> _openVideo(SxMsg m) async {
    final u = await Groups.fileUrl(m);
    if (u == null || !mounted) return;
    await push(context, _VideoPage(url: u, title: m.fileName));
  }

  Future<void> _openFile(SxMsg m) async {
    final u = await Groups.fileUrl(m, download: true);
    if (u == null) {
      if (mounted) toast(context, 'دریافت فایل ممکن نشد');
      return;
    }
    final ok = await launchUrl(u, mode: LaunchMode.externalApplication);
    if (!ok && mounted) toast(context, 'برنامه‌ای برای باز کردن فایل پیدا نشد');
  }

  Widget _composer(SxClass c, CardCtx x) {
    if (!c.canWrite) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        color: softText(context).withAlpha(20),
        child: Text(c.iAmMuted ? '🔇 استاد تو را در این کلاس بی‌صدا کرده است.' : '🔒 فعلاً فقط استاد پیام می‌فرستد. می‌توانی واکنش نشان بدهی و تمرین‌ها را انجام دهی.',
            textAlign: TextAlign.center, style: TextStyle(color: softText(context), fontSize: 12.5)),
      );
    }
    final quote = editing ?? replyTo;
    return Material(
      color: cardColor(context),
      elevation: 6,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 4, 6, 6),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (quote != null)
            Row(children: [
              Icon(editing != null ? Icons.edit_rounded : Icons.reply_rounded, size: 18, color: kBrand),
              const SizedBox(width: 6),
              Expanded(child: Text(editing != null ? 'ویرایش: ${quote.text}' : '${quote.senderName}: ${quote.preview}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5))),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(() {
                  if (editing != null) input.clear();
                  editing = null;
                  replyTo = null;
                }),
                icon: const Icon(Icons.close_rounded, size: 18),
              ),
            ]),
          if (c.englishOnly && !c.iAmTeacher)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text('🇬🇧 English-only zone • فقط انگلیسی بنویس', style: TextStyle(fontSize: 11, color: softText(context))),
            ),
          if (recording)
            Row(children: [
              IconButton(onPressed: _cancelRecord, icon: const Icon(Icons.delete_outline_rounded, color: kBad)),
              const Icon(Icons.circle, color: kBad, size: 12),
              const SizedBox(width: 8),
              Expanded(child: Text('در حال ضبط… ${recSecs ~/ 60}:${_two(recSecs % 60)}', style: const TextStyle(fontWeight: FontWeight.w800))),
              IconButton.filled(onPressed: _toggleRecord, icon: const Icon(Icons.send_rounded)),
            ])
          else
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              if (c.iAmTeacher) IconButton(tooltip: 'ابزارهای کلاس زبان', onPressed: () => _teacherTools(x), icon: const Icon(Icons.auto_awesome_rounded, color: kAccent)),
              if (c.canSendFiles) IconButton(tooltip: 'پیوست', onPressed: _attach, icon: const Icon(Icons.attach_file_rounded)),
              Expanded(
                child: TextField(
                  controller: input,
                  focusNode: focus,
                  minLines: 1,
                  maxLines: 5,
                  textInputAction: TextInputAction.newline,
                  decoration: InputDecoration(
                    hintText: c.englishOnly && !c.iAmTeacher ? 'Write in English…' : 'پیام…',
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              if (hasText || editing != null)
                IconButton.filled(onPressed: _sendText, icon: Icon(editing != null ? Icons.check_rounded : Icons.send_rounded))
              else if (c.canSendFiles)
                IconButton.filledTonal(tooltip: 'پیام صوتی', onPressed: _toggleRecord, icon: const Icon(Icons.mic_rounded))
              else
                IconButton.filled(onPressed: null, icon: const Icon(Icons.send_rounded)),
            ]),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------- media
class _NetImage extends StatefulWidget {
  final SxMsg m;
  const _NetImage({required this.m});
  @override
  State<_NetImage> createState() => _NetImageState();
}

class _NetImageState extends State<_NetImage> {
  late Future<Uri?> url = Groups.stableUrl(widget.m, thumb: '480x0');
  int retries = 0;

  @override
  Widget build(BuildContext context) {
    const ph = SizedBox(width: 220, height: 160, child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
    if (widget.m.pending) return const SizedBox(width: 220, height: 160, child: Center(child: Icon(Icons.cloud_upload_rounded, size: 36)));
    return FutureBuilder<Uri?>(
      future: url,
      builder: (context, s) {
        final u = s.data;
        if (u == null) return s.connectionState == ConnectionState.done ? const Icon(Icons.broken_image_rounded, size: 40) : ph;
        final dpr = MediaQuery.devicePixelRatioOf(context);
        return GestureDetector(
          onTap: () async {
            final full = await Groups.stableUrl(widget.m);
            if (full == null || !context.mounted) return;
            showDialog<void>(
              context: context,
              builder: (d) => Dialog(
                backgroundColor: Colors.black,
                insetPadding: const EdgeInsets.all(12),
                child: InteractiveViewer(maxScale: 5, child: Image.network(full.toString(), fit: BoxFit.contain)),
              ),
            );
          },
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.network(
              u.toString(),
              width: 240,
              fit: BoxFit.cover,
              cacheWidth: (240 * dpr).round(),
              loadingBuilder: (c, child, p) => p == null ? child : ph,
              errorBuilder: (c, e, st) {
                if (retries < 1) {
                  retries++;
                  Groups.forgetUrl(widget.m);
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) setState(() => url = Groups.stableUrl(widget.m, thumb: '480x0'));
                  });
                }
                return const Icon(Icons.broken_image_rounded, size: 40);
              },
            ),
          ),
        );
      },
    );
  }
}

class _MediaTile extends StatelessWidget {
  final SxMsg m;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
  const _MediaTile({required this.m, required this.icon, required this.color, required this.onTap});
  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: m.pending ? null : onTap,
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(color: color.withAlpha(28), borderRadius: BorderRadius.circular(12)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(m.pending ? Icons.cloud_upload_rounded : icon, color: color, size: 34),
            const SizedBox(width: 8),
            Flexible(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(m.fileName, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                if (m.fileSize > 0) Text(_size(m.fileSize), style: TextStyle(fontSize: 11, color: softText(context))),
              ]),
            ),
          ]),
        ),
      );
}

class _AudioTile extends StatelessWidget {
  final SxMsg m;
  const _AudioTile({required this.m});
  @override
  Widget build(BuildContext context) {
    final key = 'cls_${m.id}';
    final secs = (m.payload['secs'] as num?)?.toInt() ?? 0;
    return ValueListenableBuilder<String?>(
      valueListenable: VoiceNotes.playing,
      builder: (context, playing, _) {
        final on = playing == key;
        return InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: m.pending
              ? null
              : () async {
                  if (on) {
                    await VoiceNotes.stopPlay();
                    return;
                  }
                  final u = await Groups.fileUrl(m);
                  if (u != null) await VoiceNotes.playUrl(u.toString(), key);
                },
          child: Container(
            padding: const EdgeInsets.fromLTRB(6, 6, 14, 6),
            decoration: BoxDecoration(gradient: const LinearGradient(colors: kAurora), borderRadius: BorderRadius.circular(22)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              CircleAvatar(radius: 18, backgroundColor: Colors.white, child: Icon(m.pending ? Icons.cloud_upload_rounded : (on ? Icons.pause_rounded : Icons.play_arrow_rounded), color: kBrand)),
              const SizedBox(width: 8),
              for (var i = 0; i < 18; i++)
                Container(
                  width: 3,
                  height: 6.0 + ((m.id.hashCode >> (i % 16)) & 15),
                  margin: const EdgeInsets.symmetric(horizontal: 1),
                  decoration: BoxDecoration(color: Colors.white.withAlpha(on ? 255 : 170), borderRadius: BorderRadius.circular(2)),
                ),
              const SizedBox(width: 8),
              Text(secs > 0 ? '${secs ~/ 60}:${_two(secs % 60)}' : '🎙', style: const TextStyle(color: Colors.white, fontSize: 12)),
            ]),
          ),
        );
      },
    );
  }
}

class _VideoPage extends StatefulWidget with FullWidthPage {
  final Uri url;
  final String title;
  const _VideoPage({required this.url, required this.title});
  @override
  State<_VideoPage> createState() => _VideoPageState();
}

class _VideoPageState extends State<_VideoPage> {
  late final VideoPlayerController ctrl = VideoPlayerController.networkUrl(widget.url);
  bool ready = false;
  String? err;

  @override
  void initState() {
    super.initState();
    ctrl.initialize().then((_) {
      if (!mounted) return;
      setState(() => ready = true);
      ctrl.play();
    }).catchError((Object e) {
      if (mounted) setState(() => err = '$e');
    });
    ctrl.addListener(_tick);
  }

  void _tick() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    ctrl.removeListener(_tick);
    ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white, title: Text(widget.title, style: const TextStyle(color: Colors.white, fontSize: 15))),
        body: Center(
          child: err != null
              ? Text('پخش ویدیو ممکن نشد\n$err', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70))
              : !ready
                  ? const CircularProgressIndicator()
                  : GestureDetector(
                      onTap: () => ctrl.value.isPlaying ? ctrl.pause() : ctrl.play(),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        AspectRatio(aspectRatio: ctrl.value.aspectRatio == 0 ? 16 / 9 : ctrl.value.aspectRatio, child: VideoPlayer(ctrl)),
                        VideoProgressIndicator(ctrl, allowScrubbing: true, padding: const EdgeInsets.all(10)),
                        Icon(ctrl.value.isPlaying ? Icons.pause_circle_rounded : Icons.play_circle_rounded, color: Colors.white, size: 46),
                      ]),
                    ),
        ),
      );
}
