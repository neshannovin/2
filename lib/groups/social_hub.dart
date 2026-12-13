import 'dart:async';
import 'package:flutter/material.dart';
import '../classroom/class_ui.dart' show ClassRoomPage, ClassLobby;
import '../classroom/sync.dart' show ClassSync;
import '../core/cloud.dart';
import '../core/store.dart';
import '../ui/common.dart';
import 'dm.dart';
import 'group_chat.dart' show ClassChatPage;
import 'group_service.dart';
import 'group_ui.dart' show ClassesHome;

// =====================================================================
//  Shavix 7.0 – «پاتوق» (Social Hub): one home for everything social
//   • live classes running right now (one tap to join) + countdowns
//   • one inbox: class chats AND private messages, newest first
//   • people: classmates, study buddies (streak / XP), user search
//   • study-buddy actions: message, 5-word challenge, nudge, call
// =====================================================================

class SocialHub extends StatefulWidget {
  const SocialHub({super.key});

  /// set to false in widget tests (no network / MQTT sockets)
  static bool autoSync = true;
  @override
  State<SocialHub> createState() => _SocialHubState();
}

class _SocialHubState extends State<SocialHub> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 3, vsync: this);
  Timer? _clock;
  bool loading = false;

  @override
  void initState() {
    super.initState();
    if (SocialHub.autoSync) _refresh();
    _clock = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() => loading = true);
    try {
      await Future.wait([
        if (Groups.ready) Groups.refresh(),
        Dm.refreshInbox(),
        if (ClassSync.roster.isEmpty) ClassSync.studentSync(),
      ]);
    } catch (_) {}
    if (mounted) setState(() => loading = false);
  }

  void _joinLive(SxClass c) {
    push(context, ClassRoomPage(room: c.liveRoom, name: dmMyName(), teacher: c.iAmTeacher, title: 'کلاس زنده • ${c.name}'));
  }

  Future<void> _openDm(String peer, String name, String avatar) async {
    await push(context, DmChatPage(peer: peer, name: name, avatar: avatar));
    if (mounted) setState(() {});
  }

  Future<void> _openClass(SxClass c) async {
    await push(context, ClassChatPage(classId: c.id));
    if (mounted) setState(() {});
  }

  static String _ago(int ms) {
    if (ms <= 0) return '';
    final d = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ms));
    if (d.inMinutes < 1) return 'همین الان';
    if (d.inHours < 1) return '${d.inMinutes} دقیقه';
    if (d.inDays < 1) return '${d.inHours} ساعت';
    return '${d.inDays} روز';
  }

  static String _until(DateTime t) {
    final d = t.difference(DateTime.now());
    if (d.inMinutes < 1) return 'همین حالا';
    if (d.inHours < 1) return '${d.inMinutes} دقیقه دیگر';
    if (d.inDays < 1) return '${d.inHours} ساعت و ${d.inMinutes % 60} دقیقه دیگر';
    return '${d.inDays} روز دیگر';
  }

  // ------------------------------------------------------------ live
  Widget _live(List<SxClass> cls) {
    final live = cls.where((c) => c.liveNow).toList();
    final soon = cls.where((c) => !c.liveNow && c.nextSession != null && c.nextSession!.isAfter(DateTime.now())).toList()..sort((a, b) => a.nextSession!.compareTo(b.nextSession!));
    if (live.isEmpty && soon.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final c in live)
        Container(
          margin: const EdgeInsets.fromLTRB(12, 10, 12, 0),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: const LinearGradient(colors: [Color(0xFFFF4D6D), Color(0xFF6C4DFF)]),
            boxShadow: [BoxShadow(color: const Color(0xFFFF4D6D).withAlpha(70), blurRadius: 22, offset: const Offset(0, 8))],
          ),
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            leading: Text(c.emoji, style: const TextStyle(fontSize: 30)),
            title: Text('🔴 زنده: ${c.name}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
            subtitle: Text('${c.teacherName} الان در کلاس است${c.nextTopic.isEmpty ? '' : ' • ${c.nextTopic}'}', style: const TextStyle(color: Colors.white70)),
            trailing: FilledButton(style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Colors.black), onPressed: () => _joinLive(c), child: const Text('پیوستن')),
          ),
        ),
      for (final c in soon.take(3))
        Card(
          margin: const EdgeInsets.fromLTRB(12, 10, 12, 0),
          child: ListTile(
            leading: const Icon(Icons.event_rounded, color: kSky),
            title: Text('جلسه‌ی بعدی ${c.name}'),
            subtitle: Text('${_until(c.nextSession!)}${c.nextTopic.isEmpty ? '' : ' • ${c.nextTopic}'}'),
            onTap: () => _openClass(c),
          ),
        ),
    ]);
  }

  // ------------------------------------------------------------ inbox
  Widget _inbox(List<SxClass> cls, List<DmThread> dms, {bool classes = true, bool private = true}) {
    final rows = <(int, Widget)>[];
    if (classes) {
      for (final c in cls) {
        rows.add((
          c.lastAt?.millisecondsSinceEpoch ?? 0,
          ListTile(
            leading: CircleAvatar(backgroundColor: kBrand.withAlpha(30), child: Text(c.emoji, style: const TextStyle(fontSize: 20))),
            title: Row(children: [
              Expanded(child: Text(c.name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800))),
              if (c.liveNow) const Pill('زنده', color: Color(0xFFFF4D6D)),
            ]),
            subtitle: Text(c.lastPreview.isEmpty ? 'کلاس • ${c.teacherName}' : c.lastPreview, maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(_ago(c.lastAt?.millisecondsSinceEpoch ?? 0), style: const TextStyle(fontSize: 11)),
              if (c.unread > 0) const Padding(padding: EdgeInsets.only(top: 4), child: CircleAvatar(radius: 5, backgroundColor: kPink)),
            ]),
            onTap: () => _openClass(c),
          )
        ));
      }
    }
    if (private) {
      for (final t in dms) {
        rows.add((
          t.ts,
          ListTile(
            leading: CircleAvatar(backgroundColor: kTeal.withAlpha(40), child: Text(t.avatar.isNotEmpty ? t.avatar : (t.name.trim().isEmpty ? '?' : t.name.trim().characters.first))),
            title: Row(children: [
              Expanded(child: Text(t.name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800))),
              const Icon(Icons.lock_rounded, size: 14),
            ]),
            subtitle: Text(t.last, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: t.unread ? FontWeight.w800 : FontWeight.normal)),
            trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(_ago(t.ts), style: const TextStyle(fontSize: 11)),
              if (t.unread) const Padding(padding: EdgeInsets.only(top: 4), child: CircleAvatar(radius: 5, backgroundColor: kPink)),
            ]),
            onTap: () => _openDm(t.peer, t.name, t.avatar),
          )
        ));
      }
    }
    rows.sort((a, b) => b.$1.compareTo(a.$1));
    if (rows.isEmpty) {
      return EmptyState(Icons.forum_rounded, private && !classes ? 'هنوز پیام خصوصی نداری.\nاز برگه‌ی «هم‌مسیرها» یک نفر را پیدا کن و سلام بده 👋' : 'هنوز گفتگویی نداری.\nبه یک کلاس بپیوند یا به یک هم‌مسیر پیام بده.');
    }
    return Column(children: [for (final r in rows) r.$2]);
  }

  // ------------------------------------------------------------ people
  Widget _people() {
    final ros = ClassSync.roster.values.where((u) => '${u['uid']}' != Store.uid && !Dm.myIds.contains('${u['uid']}')).toList()
      ..sort((a, b) => ((b['streak'] as num?) ?? 0).compareTo((a['streak'] as num?) ?? 0));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        child: FilledButton.tonalIcon(
          onPressed: _search,
          icon: const Icon(Icons.person_search_rounded),
          label: Text(Cloud.signedIn ? 'جستجوی کاربر با نام یا شناسه' : 'برای جستجوی کاربران وارد حساب شو'),
        ),
      ),
      if (ros.isEmpty)
        const Padding(padding: EdgeInsets.all(24), child: Text('هم‌مسیری پیدا نشد. با کشیدن به پایین دوباره بررسی کن.', textAlign: TextAlign.center))
      else
        const Padding(padding: EdgeInsets.fromLTRB(16, 10, 16, 2), child: Text('🔥 هم‌مسیرها (بر اساس روزهای پیاپی)', style: TextStyle(fontWeight: FontWeight.w900))),
      for (final u in ros.take(60))
        ListTile(
          leading: CircleAvatar(child: Text('${u['avatar'] ?? ''}'.isNotEmpty ? '${u['avatar']}' : '?')),
          title: Text('${u['name']}'),
          subtitle: Text('🔥 ${u['streak'] ?? 0} روز • ⭐ ${u['learned'] ?? 0} واژه • امروز ${u['today'] ?? 0} XP'),
          trailing: _buddyMenu('${u['uid']}', '${u['name']}', '${u['avatar'] ?? ''}'),
          onTap: () => _openDm('${u['uid']}', '${u['name']}', '${u['avatar'] ?? ''}'),
        ),
    ]);
  }

  Widget _buddyMenu(String id, String name, String avatar) => PopupMenuButton<String>(
        tooltip: 'کارها',
        onSelected: (k) async {
          if (k == 'dm') return _openDm(id, name, avatar);
          final ok = await Dm.sendOnce(id, name, 'nudge', text: 'بیا با هم تمرین کنیم! من امروز ${Store.todayXp} امتیاز گرفتم 🔥');
          if (mounted) toast(context, ok ? 'تلنگر برای $name فرستاده شد 📣' : 'اتصال برقرار نشد');
        },
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'dm', child: Text('💬 پیام خصوصی')),
          PopupMenuItem(value: 'nudge', child: Text('📣 تلنگر تشویق')),
        ],
      );

  Future<void> _search() async {
    if (!Cloud.signedIn) {
      toast(context, 'اول از تنظیمات وارد حساب کاربری شو.');
      return;
    }
    final u = await showModalBottomSheet<Map<String, dynamic>>(context: context, isScrollControlled: true, builder: (_) => const _UserSearch());
    if (u != null && mounted) _openDm('${u['id']}', '${u['name'] ?? u['username'] ?? 'کاربر'}', '${u['avatar'] ?? ''}');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('پاتوق • کلاس‌ها و گفتگو'),
        actions: [
          IconButton(tooltip: 'همه‌ی کلاس‌ها', onPressed: () => push(context, const ClassesHome()), icon: const Icon(Icons.school_rounded)),
          IconButton(tooltip: 'کلاس آنلاین (اتاق اصلی)', onPressed: () => push(context, const ClassLobby()), icon: const Icon(Icons.cast_for_education_rounded)),
          if (loading) const Padding(padding: EdgeInsets.all(14), child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))),
        ],
        bottom: TabBar(controller: _tabs, tabs: [
          const Tab(text: 'همه‌ی گفتگوها'),
          Tab(child: ValueListenableBuilder<List<DmThread>>(valueListenable: Dm.threads, builder: (context, l, _) => Text(Dm.unread > 0 ? 'خصوصی (${Dm.unread})' : 'خصوصی'))),
          const Tab(text: 'هم‌مسیرها'),
        ]),
      ),
      body: ValueListenableBuilder<List<SxClass>>(
        valueListenable: Groups.classes,
        builder: (context, cls, _) => ValueListenableBuilder<List<DmThread>>(
          valueListenable: Dm.threads,
          builder: (context, dms, _) => TabBarView(controller: _tabs, children: [
            RefreshIndicator(onRefresh: _refresh, child: ListView(children: [_live(cls), const SizedBox(height: 6), _inbox(cls, dms), const SizedBox(height: 90)])),
            RefreshIndicator(onRefresh: _refresh, child: ListView(children: [_inbox(cls, dms, classes: false), const SizedBox(height: 90)])),
            RefreshIndicator(onRefresh: _refresh, child: ListView(children: [_people(), const SizedBox(height: 90)])),
          ]),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(onPressed: _search, icon: const Icon(Icons.edit_rounded), label: const Text('پیام تازه')),
    );
  }
}

class _UserSearch extends StatefulWidget {
  const _UserSearch();
  @override
  State<_UserSearch> createState() => _UserSearchState();
}

class _UserSearchState extends State<_UserSearch> {
  List<Map<String, dynamic>> res = [];
  bool busy = false;
  String? err;
  Timer? _deb;

  void _q(String q) {
    _deb?.cancel();
    _deb = Timer(const Duration(milliseconds: 400), () async {
      if (q.trim().length < 2) return;
      setState(() {
        busy = true;
        err = null;
      });
      try {
        final r = await Groups.searchUsers(q);
        if (mounted) setState(() => res = r.where((u) => '${u['id']}' != Cloud.userId).toList());
      } catch (e) {
        if (mounted) setState(() => err = Groups.errorFa(e));
      } finally {
        if (mounted) setState(() => busy = false);
      }
    });
  }

  @override
  void dispose() {
    _deb?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.75,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: TextField(autofocus: true, onChanged: _q, decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'نام یا @شناسه (حداقل ۲ حرف)')),
            ),
            if (busy) const LinearProgressIndicator(),
            if (err != null) Padding(padding: const EdgeInsets.all(12), child: Text(err!, style: const TextStyle(color: kPink))),
            Expanded(
              child: ListView(children: [
                for (final u in res)
                  ListTile(
                    leading: CircleAvatar(child: Text('${u['name'] ?? '?'}'.trim().isEmpty ? '?' : '${u['name']}'.trim().characters.first)),
                    title: Text('${u['name'] ?? ''}${u['role'] == 'teacher' ? ' • استاد' : ''}'),
                    subtitle: '${u['username'] ?? ''}'.isEmpty ? null : Text('@${u['username']}', textDirection: TextDirection.ltr, textAlign: TextAlign.right),
                    trailing: const Icon(Icons.chat_bubble_rounded),
                    onTap: () => Navigator.pop(context, u),
                  ),
              ]),
            ),
          ]),
        ),
      );
}
