import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/cloud.dart';
import '../data/vocab.dart';
import '../ui/auth_ui.dart';
import '../ui/common.dart';
import '../ui/vocab_ui.dart' show FlashcardsPage;
import 'group_cards.dart' show faDate, initialOf;
import 'group_chat.dart';
import 'group_service.dart';

// =====================================================================
//  «کلاس‌های من» – list, join by name or @handle, invites & requests,
//  create (teachers), class info: members (mute / kick), permissions,
//  invite by name / @username, join requests, 🏆 class board, 💎 words.
// =====================================================================

String _ago(DateTime? d) {
  if (d == null) return '';
  final x = DateTime.now().difference(d);
  if (x.inMinutes < 1) return 'الان';
  if (x.inMinutes < 60) return '${x.inMinutes} دقیقه';
  if (x.inHours < 24) return '${x.inHours} ساعت';
  if (x.inDays < 7) return '${x.inDays} روز';
  return '${d.month}/${d.day}';
}

class ClassesHome extends StatefulWidget {
  const ClassesHome({super.key});
  @override
  State<ClassesHome> createState() => _ClassesHomeState();
}

class _ClassesHomeState extends State<ClassesHome> {
  final search = TextEditingController();
  List<Map<String, dynamic>>? found;
  bool searching = false;
  Timer? _debounce, _rt;
  GroupUnsub? _unsub;

  @override
  void initState() {
    super.initState();
    Groups.loadCache();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Groups.refresh();
      _unsub = await Groups.subscribeClasses(() {
        _rt?.cancel();
        _rt = Timer(const Duration(milliseconds: 700), Groups.refresh);
      });
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _rt?.cancel();
    final u = _unsub;
    if (u != null) u().catchError((Object _) {});
    search.dispose();
    super.dispose();
  }

  void _onSearch(String q) {
    _debounce?.cancel();
    if (q.trim().length < 2) {
      setState(() => found = null);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      setState(() => searching = true);
      try {
        final r = await Groups.findClasses(q);
        if (mounted) setState(() => found = r);
      } catch (e) {
        if (mounted) toast(context, Groups.errorFa(e));
      } finally {
        if (mounted) setState(() => searching = false);
      }
    });
  }

  Future<void> _join(Map<String, dynamic> c) async {
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('درخواست عضویت در «${c['name']}»'),
        content: TextField(controller: note, decoration: const InputDecoration(labelText: 'پیام برای استاد (اختیاری)')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('ارسال درخواست')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final st = await Groups.join('${c['id']}', note: note.text.trim());
      if (!mounted) return;
      toast(context, st == 'member' ? 'عضو کلاس شدی 🎉' : 'درخواستت برای استاد فرستاده شد ⏳');
      _onSearch(search.text);
    } catch (e) {
      if (mounted) toast(context, Groups.errorFa(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!Cloud.signedIn) {
      return Scaffold(
        appBar: AppBar(title: const Text('کلاس‌های من')),
        body: ListView(padding: const EdgeInsets.all(20), children: [
          const EmptyState(Icons.groups_rounded, 'کلاس‌ها روی حساب کاربری ساخته می‌شوند.\nبا گوگل یا ایمیل وارد شو تا استادت بتواند دعوتت کند.'),
          FilledButton.icon(onPressed: () => push(context, const AuthPage()).then((_) => setState(() {})), icon: const Icon(Icons.login_rounded), label: const Text('ورود به حساب')),
        ]),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('کلاس‌های من'),
        actions: [
          ValueListenableBuilder<bool>(
            valueListenable: Groups.loading,
            builder: (_, l, __) => l
                ? const Padding(padding: EdgeInsets.all(14), child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)))
                : IconButton(onPressed: Groups.refresh, icon: const Icon(Icons.sync_rounded)),
          ),
        ],
      ),
      floatingActionButton: Cloud.isTeacher
          ? FloatingActionButton.extended(
              onPressed: () async {
                final c = await push<SxClass>(context, const CreateClassPage());
                if (c != null && context.mounted) push(context, ClassChatPage(classId: c.id));
              },
              icon: const Icon(Icons.add_rounded),
              label: const Text('کلاس جدید'),
            )
          : null,
      body: RefreshIndicator(
        onRefresh: Groups.refresh,
        child: AnimatedBuilder(
          animation: Listenable.merge([Groups.classes, Groups.requests]),
          builder: (context, _) {
            final cls = Groups.classes.value;
            final reqs = Groups.requests.value;
            final mineToAnswer = reqs.where((r) => r.forMe).toList();
            final myPending = reqs.where((r) => !r.forMe).toList();
            return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 100), children: [
              const UsernameCard(),
              TextField(
                controller: search,
                onChanged: _onSearch,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: searching ? const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))) : null,
                  hintText: 'پیوستن: نام کلاس یا شناسه (مثلاً @english_b1)',
                ),
              ),
              if (found != null) ...[
                const SizedBox(height: 6),
                if (found!.isEmpty) Padding(padding: const EdgeInsets.all(8), child: Text('کلاسی پیدا نشد', style: TextStyle(color: softText(context)))),
                for (final c in found!) _foundTile(c),
              ],
              if (mineToAnswer.isNotEmpty) ...[
                const SectionTitle('منتظر پاسخ تو'),
                for (final r in mineToAnswer) _requestTile(r, true),
              ],
              if (myPending.isNotEmpty) ...[
                const SectionTitle('درخواست‌ها و دعوت‌های فرستاده‌شده'),
                for (final r in myPending) _requestTile(r, false),
              ],
              SectionTitle('کلاس‌ها (${cls.length})'),
              if (cls.isEmpty)
                EmptyState(Icons.school_rounded, Cloud.isTeacher ? 'هنوز کلاسی نساخته‌ای.\nبا دکمه‌ی «کلاس جدید» شروع کن.' : 'هنوز عضو کلاسی نیستی.\nنام یا شناسه‌ی کلاس را جستجو کن، یا منتظر دعوت استاد بمان.'),
              for (var i = 0; i < cls.length; i++) FadeIn(index: i, child: _classTile(cls[i])),
            ]);
          },
        ),
      ),
    );
  }

  Widget _classTile(SxClass c) {
    final unread = c.unread > 0;
    return SoftCard(
      onTap: () => push(context, ClassChatPage(classId: c.id)).then((_) => setState(() {})),
      padding: const EdgeInsets.all(12),
      child: Row(children: [
        Stack(clipBehavior: Clip.none, children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(gradient: const LinearGradient(colors: kAurora), borderRadius: BorderRadius.circular(18)),
            alignment: Alignment.center,
            child: Text(c.emoji, style: const TextStyle(fontSize: 26)),
          ),
          if (c.liveNow)
            Positioned(
              bottom: -4,
              left: -4,
              child: Container(padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1), decoration: BoxDecoration(color: kBad, borderRadius: BorderRadius.circular(8)), child: const Text('LIVE', style: TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w900))),
            ),
        ]),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15.5))),
              Text(_ago(c.lastAt), style: TextStyle(fontSize: 11, color: softText(context))),
            ]),
            const SizedBox(height: 2),
            Row(children: [
              Expanded(
                child: Text(c.lastPreview.isEmpty ? '@${c.handle} • ${c.iAmTeacher ? 'استاد کلاس' : c.teacherName}' : c.lastPreview,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: softText(context), fontSize: 12.5)),
              ),
              if (unread) Container(width: 10, height: 10, decoration: const BoxDecoration(color: kPink, shape: BoxShape.circle)),
            ]),
          ]),
        ),
      ]),
    );
  }

  Widget _foundTile(Map<String, dynamic> c) {
    final st = '${c['status']}';
    final closed = '${c['join_mode']}' == 'closed';
    return SoftCard(
      padding: const EdgeInsets.all(12),
      child: Row(children: [
        Text('${(c['emoji'] ?? '').toString().isEmpty ? '🎓' : c['emoji']}', style: const TextStyle(fontSize: 26)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${c['name']}', style: const TextStyle(fontWeight: FontWeight.w900)),
            Text('@${c['handle']} • ${c['teacher_name']} • ${c['members']} عضو', style: TextStyle(color: softText(context), fontSize: 12)),
          ]),
        ),
        if (st == 'member' || st == 'teacher')
          TextButton(
            onPressed: () async {
              await Groups.refresh();
              if (mounted) push(context, ClassChatPage(classId: '${c['id']}'));
            },
            child: const Text('ورود'),
          )
        else if (st == 'pending')
          const Pill('در انتظار', color: kOrange, solid: false)
        else if (st == 'invited')
          FilledButton(onPressed: () => _join(c), child: const Text('پذیرش دعوت'))
        else if (closed)
          const Pill('فقط با دعوت', color: kBad, solid: false)
        else
          FilledButton.tonal(onPressed: () => _join(c), child: const Text('درخواست')),
      ]),
    );
  }

  Widget _requestTile(SxRequest r, bool answer) {
    final title = r.isInvite ? (answer ? '${r.teacherName} تو را به «${r.className}» دعوت کرده' : 'دعوت ${r.userName} به «${r.className}»') : (answer ? '${r.userName} می‌خواهد به «${r.className}» بپیوندد' : 'درخواست تو برای «${r.className}»');
    return SoftCard(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          CircleAvatar(backgroundColor: kBrand.withAlpha(30), child: Text(r.isInvite ? '✉️' : '🙋')),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
              if (r.username.isNotEmpty && !r.isInvite && answer) Text('@${r.username}', textDirection: TextDirection.ltr, style: TextStyle(color: softText(context), fontSize: 12)),
              if (r.note.isNotEmpty) Text('«${r.note}»', style: TextStyle(color: softText(context), fontSize: 12)),
            ]),
          ),
        ]),
        const SizedBox(height: 6),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          if (answer) ...[
            TextButton(onPressed: () => _respond(r, false), child: const Text('رد')),
            const SizedBox(width: 6),
            FilledButton(onPressed: () => _respond(r, true), child: Text(r.isInvite ? 'پیوستن' : 'تأیید')),
          ] else
            TextButton.icon(
              onPressed: () async {
                try {
                  await Groups.cancelRequest(r.id);
                } catch (e) {
                  if (mounted) toast(context, Groups.errorFa(e));
                }
              },
              icon: const Icon(Icons.close_rounded),
              label: const Text('لغو'),
            ),
        ]),
      ]),
    );
  }

  Future<void> _respond(SxRequest r, bool yes) async {
    try {
      await Groups.respond(r.id, yes);
      if (!mounted) return;
      toast(context, yes ? (r.isInvite ? 'به کلاس پیوستی 🎉' : '${r.userName} عضو کلاس شد ✓') : 'رد شد');
      if (yes && r.isInvite) push(context, ClassChatPage(classId: r.classId));
    } catch (e) {
      if (mounted) toast(context, Groups.errorFa(e));
    }
  }
}

/// «@username» – how teachers find you (email is never shown).
class UsernameCard extends StatelessWidget {
  const UsernameCard({super.key});

  Future<void> _edit(BuildContext context) async {
    final c = TextEditingController(text: Cloud.username);
    String? err;
    final v = await showDialog<String>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, setD) => AlertDialog(
          title: const Text('نام کاربری'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: c,
              autofocus: true,
              textDirection: TextDirection.ltr,
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9_]')), LengthLimitingTextInputFormatter(24)],
              decoration: InputDecoration(prefixText: '@', errorText: err, helperText: 'حروف انگلیسی کوچک، عدد و _ (۳ تا ۲۴)'),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('انصراف')),
            FilledButton(
              onPressed: () async {
                final u = c.text.trim().toLowerCase();
                if (!RegExp(r'^[a-z0-9_]{3,24}$').hasMatch(u)) {
                  setD(() => err = 'نامعتبر است');
                  return;
                }
                if (u != Cloud.username && !await Groups.usernameFree(u)) {
                  setD(() => err = 'این نام قبلاً گرفته شده');
                  return;
                }
                if (d.mounted) Navigator.pop(d, u);
              },
              child: const Text('ذخیره'),
            ),
          ],
        ),
      ),
    );
    if (v == null || v == Cloud.username) return;
    try {
      await Groups.setUsername(v);
      if (context.mounted) toast(context, 'نام کاربری ذخیره شد: @$v');
    } catch (e) {
      if (context.mounted) toast(context, Groups.errorFa(e));
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<Object?>(
        stream: Cloud.pb.authStore.onChange,
        builder: (context, _) {
          final u = Cloud.username;
          return SoftCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            onTap: () => _edit(context),
            child: Row(children: [
              const Icon(Icons.alternate_email_rounded, color: kBrand),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(u.isEmpty ? 'نام کاربری‌ات را انتخاب کن' : '@$u', textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w900)),
                  Text('استاد با نام یا همین نام کاربری پیدایت می‌کند؛ ایمیلت هیچ‌جا نمایش داده نمی‌شود.', style: TextStyle(color: softText(context), fontSize: 11.5)),
                ]),
              ),
              const Icon(Icons.edit_rounded, size: 18),
            ]),
          );
        },
      );
}

// ---------------------------------------------------------------- create
class CreateClassPage extends StatefulWidget {
  const CreateClassPage({super.key});
  @override
  State<CreateClassPage> createState() => _CreateClassPageState();
}

class _CreateClassPageState extends State<CreateClassPage> {
  final name = TextEditingController(), handle = TextEditingController(), desc = TextEditingController();
  String emoji = '🎓';
  bool chat = true, files = true, reactions = true, english = false, closed = false, busy = false, handleEdited = false;

  static const emojis = ['🎓', '📚', '🇬🇧', '🗽', '🎬', '🗣', '✏️', '🚀', '🌟', '🦊', '🏆', '🎧'];

  @override
  void initState() {
    super.initState();
    name.addListener(() {
      if (handleEdited) return;
      final t = name.text.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_').replaceAll(RegExp(r'^_+|_+$'), '');
      final h = t.isEmpty ? '' : (RegExp(r'^[a-z]').hasMatch(t) ? t : 'c_$t');
      handle.text = h.length > 24 ? h.substring(0, 24) : h;
    });
  }

  @override
  void dispose() {
    name.dispose();
    handle.dispose();
    desc.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final h = handle.text.trim().toLowerCase();
    if (name.text.trim().length < 2) {
      toast(context, 'نام کلاس را بنویس');
      return;
    }
    if (!RegExp(r'^[a-z][a-z0-9_]{3,23}$').hasMatch(h)) {
      toast(context, 'شناسه: با حرف انگلیسی شروع شود، ۴ تا ۲۴ حرف (a-z، 0-9، _)');
      return;
    }
    setState(() => busy = true);
    try {
      final c = await Groups.create(
        name: name.text,
        handle: h,
        description: desc.text,
        emoji: emoji,
        allowChat: chat,
        allowFiles: files,
        allowReactions: reactions,
        englishOnly: english,
        joinMode: closed ? 'closed' : 'request',
      );
      if (mounted) Navigator.pop(context, c);
    } catch (e) {
      if (mounted) toast(context, Groups.errorFa(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('ساخت کلاس')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final e in emojis)
              ChoiceChip(label: Text(e, style: const TextStyle(fontSize: 20)), selected: emoji == e, onSelected: (_) => setState(() => emoji = e)),
          ]),
          const SizedBox(height: 12),
          TextField(controller: name, decoration: const InputDecoration(labelText: 'نام کلاس', hintText: 'مثلاً مکالمه‌ی B1 – عصرهای شنبه')),
          const SizedBox(height: 10),
          TextField(
            controller: handle,
            onChanged: (_) => handleEdited = true,
            textDirection: TextDirection.ltr,
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9_]')), LengthLimitingTextInputFormatter(24)],
            decoration: const InputDecoration(labelText: 'شناسه‌ی کوتاه یکتا', prefixText: '@', helperText: 'دانش‌آموزان با این شناسه یا نام کلاس پیدایش می‌کنند'),
          ),
          const SizedBox(height: 10),
          TextField(controller: desc, maxLines: 2, decoration: const InputDecoration(labelText: 'توضیح (اختیاری)')),
          const SectionTitle('دسترسی دانش‌آموزان'),
          SwitchListTile(value: chat, onChanged: (v) => setState(() => chat = v), title: const Text('دانش‌آموزان بتوانند پیام بفرستند')),
          SwitchListTile(value: files, onChanged: chat ? (v) => setState(() => files = v) : null, title: const Text('ارسال عکس، ویدیو، فایل و صدا')),
          SwitchListTile(value: reactions, onChanged: (v) => setState(() => reactions = v), title: const Text('واکنش (👍 ❤️ 😂 …)')),
          SwitchListTile(value: english, onChanged: (v) => setState(() => english = v), title: const Text('🇬🇧 منطقه‌ی فقط انگلیسی'), subtitle: const Text('پیام فارسی دانش‌آموزان روی سرور رد می‌شود')),
          SwitchListTile(value: closed, onChanged: (v) => setState(() => closed = v), title: const Text('فقط با دعوت'), subtitle: const Text('خاموش: دانش‌آموز درخواست می‌دهد و تو تأیید می‌کنی')),
          const InfoBox('دانش‌آموزان فقط داخل کلاس با هم گفتگو می‌کنند؛ چت خصوصی بین دانش‌آموزان وجود ندارد.', icon: Icons.shield_rounded, color: kTeal),
          const SizedBox(height: 10),
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            onPressed: busy ? null : _create,
            icon: busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.check_rounded),
            label: const Text('ساخت کلاس'),
          ),
        ]),
      );
}

// ---------------------------------------------------------------- info
class ClassInfoPage extends StatefulWidget {
  final String classId;
  const ClassInfoPage({super.key, required this.classId});
  @override
  State<ClassInfoPage> createState() => _ClassInfoPageState();
}

class _ClassInfoPageState extends State<ClassInfoPage> {
  SxClass? c;
  List<Map<String, dynamic>>? members, board;
  final invite = TextEditingController();
  List<Map<String, dynamic>>? people;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    c = Groups.byId(widget.classId);
    _load();
  }

  @override
  void dispose() {
    invite.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final fresh = await Groups.fetchClass(widget.classId);
    if (!mounted) return;
    setState(() => c = fresh ?? c);
    try {
      final m = await Groups.members(widget.classId);
      if (mounted) setState(() => members = m);
    } catch (e) {
      if (mounted) setState(() => members = const []);
    }
  }

  Future<void> _loadBoard() async {
    try {
      final b = await Groups.board(widget.classId);
      if (mounted) setState(() => board = b);
    } catch (e) {
      if (mounted) toast(context, Groups.errorFa(e));
    }
  }

  Future<void> _set(String k, Object v) async {
    try {
      final u = await Groups.updateClass(widget.classId, {k: v});
      if (mounted) setState(() => c = u);
    } catch (e) {
      if (mounted) toast(context, Groups.errorFa(e));
    }
  }

  Future<void> _member(Map<String, dynamic> m, String action) async {
    if (action == 'kick') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          title: Text('${m['name']} از کلاس بیرون شود؟'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('انصراف')),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('بیرون کردن')),
          ],
        ),
      );
      if (ok != true) return;
    }
    try {
      await Groups.memberAction(widget.classId, '${m['id']}', action);
      await _load();
    } catch (e) {
      if (mounted) toast(context, Groups.errorFa(e));
    }
  }

  void _searchPeople(String q) {
    _debounce?.cancel();
    if (q.trim().length < 2) {
      setState(() => people = null);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      try {
        final r = await Groups.searchUsers(q);
        if (mounted) setState(() => people = r);
      } catch (e) {
        if (mounted) toast(context, Groups.errorFa(e));
      }
    });
  }

  Future<void> _invite(Map<String, dynamic> u) async {
    try {
      final st = await Groups.invite(widget.classId, '${u['id']}');
      if (!mounted) return;
      toast(context, st == 'member' ? '${u['name']} عضو کلاس شد ✓' : 'دعوت برای ${u['name']} فرستاده شد ✉️');
      _load();
    } catch (e) {
      if (mounted) toast(context, Groups.errorFa(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cl = c;
    if (cl == null) return Scaffold(appBar: AppBar(), body: const Center(child: CircularProgressIndicator()));
    final teacher = cl.iAmTeacher;
    final tabs = <(String, Widget)>[
      ('اعضا', _membersTab(cl)),
      ('🏆 جدول', _boardTab()),
      if (teacher) ('تنظیمات', _settingsTab(cl)),
      if (teacher) ('دعوت', _inviteTab(cl)),
      ('💎 واژه‌ها', _wordsTab()),
    ];
    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        appBar: AppBar(
          title: Text('${cl.emoji} ${cl.name}'),
          bottom: TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [for (final t in tabs) Tab(text: t.$1)]),
        ),
        body: TabBarView(children: [for (final t in tabs) t.$2]),
      ),
    );
  }

  Widget _membersTab(SxClass cl) {
    final m = members;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.all(14), children: [
        SoftCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text('@${cl.handle}', textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16))),
              IconButton(
                tooltip: 'کپی شناسه',
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: '@${cl.handle}'));
                  toast(context, 'شناسه‌ی کلاس کپی شد');
                },
                icon: const Icon(Icons.copy_rounded),
              ),
            ]),
            if (cl.description.isNotEmpty) Text(cl.description, style: TextStyle(color: softText(context))),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 4, children: [
              Pill(cl.allowChat ? 'گفتگو باز' : 'فقط استاد', color: cl.allowChat ? kGood : kOrange, solid: false),
              if (cl.allowChat) Pill(cl.allowFiles ? 'فایل مجاز' : 'بدون فایل', color: kSky, solid: false),
              if (cl.englishOnly) const Pill('🇬🇧 فقط انگلیسی', color: kBrand, solid: false),
              if (cl.slowMode > 0) Pill('حالت آرام ${cl.slowMode} ثانیه', color: kTeal, solid: false),
              Pill(cl.joinMode == 'closed' ? 'فقط با دعوت' : 'با درخواست', color: kPink, solid: false),
            ]),
          ]),
        ),
        if (m == null) const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator())),
        for (final u in m ?? const <Map<String, dynamic>>[])
          ListTile(
            leading: CircleAvatar(backgroundColor: (u['role'] == 'teacher' ? kOrange : kBrand).withAlpha(40), child: Text(initialOf('${u['name']}'))),
            title: Text('${u['name']}${u['role'] == 'teacher' ? ' • استاد' : ''}${u['muted'] == true ? ' 🔇' : ''}'),
            subtitle: '${u['username'] ?? ''}'.isEmpty ? null : Text('@${u['username']}', textDirection: TextDirection.ltr, textAlign: TextAlign.right),
            trailing: cl.iAmTeacher && u['role'] != 'teacher'
                ? PopupMenuButton<String>(
                    onSelected: (a) => _member(u, a),
                    itemBuilder: (_) => [
                      PopupMenuItem(value: u['muted'] == true ? 'unmute' : 'mute', child: Text(u['muted'] == true ? 'برداشتن بی‌صدا' : 'بی‌صدا کردن')),
                      const PopupMenuItem(value: 'kick', child: Text('بیرون کردن از کلاس', style: TextStyle(color: kBad))),
                    ],
                  )
                : null,
          ),
        const SizedBox(height: 16),
        if (!cl.iAmTeacher)
          OutlinedButton.icon(
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (d) => AlertDialog(title: const Text('کلاس را ترک می‌کنی؟'), actions: [
                  TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('نه')),
                  FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('ترک کلاس')),
                ]),
              );
              if (ok != true) return;
              try {
                await Groups.leave(cl.id);
                if (!mounted) return;
                Navigator.of(context)
                  ..pop()
                  ..maybePop();
              } catch (e) {
                if (mounted) toast(context, Groups.errorFa(e));
              }
            },
            icon: const Icon(Icons.logout_rounded, color: kBad),
            label: const Text('ترک کلاس', style: TextStyle(color: kBad)),
          ),
      ]),
    );
  }

  Widget _boardTab() {
    final b = board;
    if (b == null) {
      return Center(
        child: FilledButton.icon(onPressed: _loadBoard, icon: const Icon(Icons.leaderboard_rounded), label: const Text('نمایش جدول کلاس')),
      );
    }
    return RefreshIndicator(
      onRefresh: _loadBoard,
      child: ListView(padding: const EdgeInsets.all(14), children: [
        const InfoBox('رتبه بر اساس امتیاز کل؛ میانگین نمره‌ی تکالیف همین کلاس و روزهای پیاپی هم دیده می‌شود.', icon: Icons.emoji_events_rounded, color: kAccent),
        if (b.isEmpty) const EmptyState(Icons.groups_rounded, 'هنوز عضوی نیست'),
        for (var i = 0; i < b.length; i++)
          SoftCard(
            color: b[i]['me'] == true ? kBrand.withAlpha(36) : null,
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              SizedBox(width: 34, child: Text(i < 3 ? ['🥇', '🥈', '🥉'][i] : '${i + 1}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900))),
              const SizedBox(width: 8),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${b[i]['name']}', style: const TextStyle(fontWeight: FontWeight.w900)),
                  Text('🔥 ${b[i]['streak']} روز • 📝 ${b[i]['homework']} تکلیف${(b[i]['avg'] as num? ?? -1) >= 0 ? ' • میانگین ${b[i]['avg']}٪' : ''} • 💬 ${b[i]['messages']}',
                      style: TextStyle(color: softText(context), fontSize: 11.5)),
                ]),
              ),
              Pill('${b[i]['xp']} XP', color: kBrand),
            ]),
          ),
      ]),
    );
  }

  Widget _settingsTab(SxClass cl) => ListView(padding: const EdgeInsets.all(14), children: [
        SwitchListTile(value: cl.allowChat, onChanged: (v) => _set('allow_chat', v), title: const Text('دانش‌آموزان پیام بفرستند')),
        SwitchListTile(value: cl.allowFiles, onChanged: cl.allowChat ? (v) => _set('allow_files', v) : null, title: const Text('ارسال فایل، عکس، ویدیو و صدا')),
        SwitchListTile(value: cl.allowReactions, onChanged: (v) => _set('allow_reactions', v), title: const Text('واکنش‌ها')),
        SwitchListTile(value: cl.englishOnly, onChanged: (v) => _set('english_only', v), title: const Text('🇬🇧 منطقه‌ی فقط انگلیسی'), subtitle: const Text('پیام‌های دارای حروف فارسی از دانش‌آموزان پذیرفته نمی‌شود')),
        SwitchListTile(value: cl.joinMode == 'closed', onChanged: (v) => _set('join_mode', v ? 'closed' : 'request'), title: const Text('فقط با دعوت')),
        ListTile(
          title: const Text('حالت آرام (Slow mode)'),
          subtitle: const Text('فاصله‌ی حداقل بین دو پیام هر دانش‌آموز'),
          trailing: DropdownButton<int>(
            value: const [0, 10, 30, 60, 300].contains(cl.slowMode) ? cl.slowMode : 0,
            items: const [
              DropdownMenuItem(value: 0, child: Text('خاموش')),
              DropdownMenuItem(value: 10, child: Text('۱۰ ثانیه')),
              DropdownMenuItem(value: 30, child: Text('۳۰ ثانیه')),
              DropdownMenuItem(value: 60, child: Text('۱ دقیقه')),
              DropdownMenuItem(value: 300, child: Text('۵ دقیقه')),
            ],
            onChanged: (v) => _set('slow_mode', v ?? 0),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.edit_rounded),
          title: const Text('نام و توضیح کلاس'),
          onTap: () async {
            final n = TextEditingController(text: cl.name), d = TextEditingController(text: cl.description);
            final ok = await showDialog<bool>(
              context: context,
              builder: (x) => AlertDialog(
                content: Column(mainAxisSize: MainAxisSize.min, children: [
                  TextField(controller: n, decoration: const InputDecoration(labelText: 'نام')),
                  TextField(controller: d, maxLines: 2, decoration: const InputDecoration(labelText: 'توضیح')),
                ]),
                actions: [FilledButton(onPressed: () => Navigator.pop(x, true), child: const Text('ذخیره'))],
              ),
            );
            if (ok == true) {
              final u = await Groups.updateClass(cl.id, {'name': n.text.trim(), 'description': d.text.trim()}).catchError((Object e) {
                if (mounted) toast(context, Groups.errorFa(e));
                return cl;
              });
              if (mounted) setState(() => c = u);
            }
          },
        ),
        const SizedBox(height: 20),
        OutlinedButton.icon(
          onPressed: () async {
            final ok = await showDialog<bool>(
              context: context,
              builder: (d) => AlertDialog(
                title: const Text('حذف کامل کلاس؟'),
                content: const Text('همه‌ی پیام‌ها، فایل‌ها و تحویل‌های این کلاس برای همیشه پاک می‌شود.'),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('انصراف')),
                  FilledButton(style: FilledButton.styleFrom(backgroundColor: kBad), onPressed: () => Navigator.pop(d, true), child: const Text('حذف')),
                ],
              ),
            );
            if (ok != true) return;
            try {
              await Groups.deleteClass(cl.id);
              if (!mounted) return;
              Navigator.of(context)
                ..pop()
                ..maybePop();
            } catch (e) {
              if (mounted) toast(context, Groups.errorFa(e));
            }
          },
          icon: const Icon(Icons.delete_forever_rounded, color: kBad),
          label: const Text('حذف کلاس', style: TextStyle(color: kBad)),
        ),
      ]);

  Widget _inviteTab(SxClass cl) {
    final reqs = Groups.requests.value.where((r) => r.classId == cl.id).toList();
    final pending = reqs.where((r) => !r.isInvite).toList();
    final invited = reqs.where((r) => r.isInvite).toList();
    return ListView(padding: const EdgeInsets.all(14), children: [
      TextField(
        controller: invite,
        onChanged: _searchPeople,
        decoration: const InputDecoration(prefixIcon: Icon(Icons.person_search_rounded), hintText: 'نام یا @نام‌کاربری دانش‌آموز'),
      ),
      for (final u in people ?? const <Map<String, dynamic>>[])
        ListTile(
          leading: CircleAvatar(child: Text(initialOf('${u['name']}'))),
          title: Text('${u['name']}'),
          subtitle: Text('@${u['username']}', textDirection: TextDirection.ltr, textAlign: TextAlign.right),
          trailing: cl.members.contains(u['id'])
              ? const Pill('عضو', color: kGood, solid: false)
              : FilledButton.tonal(onPressed: () => _invite(u), child: const Text('دعوت')),
        ),
      if (people != null && people!.isEmpty) Padding(padding: const EdgeInsets.all(8), child: Text('کسی پیدا نشد', style: TextStyle(color: softText(context)))),
      if (pending.isNotEmpty) ...[
        const SectionTitle('درخواست‌های عضویت'),
        for (final r in pending)
          ListTile(
            title: Text(r.userName),
            subtitle: Text(r.note.isEmpty ? '@${r.username}' : r.note),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(onPressed: () => Groups.respond(r.id, false).then((_) => setState(() {})).catchError((Object e) => toast(context, Groups.errorFa(e))), icon: const Icon(Icons.close_rounded, color: kBad)),
              IconButton(onPressed: () => Groups.respond(r.id, true).then((_) => _load()).catchError((Object e) => toast(context, Groups.errorFa(e))), icon: const Icon(Icons.check_rounded, color: kGood)),
            ]),
          ),
      ],
      if (invited.isNotEmpty) ...[
        const SectionTitle('دعوت‌های بی‌پاسخ'),
        for (final r in invited) ListTile(leading: const Text('✉️'), title: Text(r.userName), subtitle: Text(faDate(r.created))),
      ],
    ]);
  }

  Widget _wordsTab() {
    final w = Groups.myWords;
    final words = [
      for (final e in w.entries)
        if (e.value is List && (e.value as List).length >= 2) Word('${(e.value as List)[0]}', '${(e.value as List)[1]}', 0, 0),
    ];
    return ListView(padding: const EdgeInsets.all(14), children: [
      InfoBox('هر «واژه‌ی کلاس» که اضافه کنی این‌جا جمع می‌شود و در مرور فاصله‌دار تو قرار می‌گیرد (${words.length} واژه).', icon: Icons.diamond_rounded, color: kBrand),
      if (words.isNotEmpty)
        FilledButton.icon(
          onPressed: () => push(context, FlashcardsPage(title: 'واژه‌های کلاس', words: words)),
          icon: const Icon(Icons.style_rounded),
          label: const Text('مرور با فلش‌کارت'),
        ),
      for (final x in words) ListTile(title: En(x.en, style: const TextStyle(fontWeight: FontWeight.w800)), subtitle: Text(x.fa), trailing: SpeakButton(x.en, size: 20)),
    ]);
  }
}
