import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/cloud.dart';
import '../core/voice.dart';
import '../cosmos/galaxy_map.dart';
import '../ui/auth_ui.dart';
import '../ui/common.dart';
import 'uni_ideas.dart';
import 'uni_social.dart';
import 'uni_state.dart';
import 'world_play.dart';

// =====================================================================
//  Shavix 5.0 – meeting people inside the worlds
//   showTravellerCard   wave · study together · chat request · duel ·
//                       friend · report · block
//   InboxPage           requests to me, my requests + duel results, chats
//   showRoomsSheet      study pods / watch parties / teams of a world
//   RoomPage            room chat (realtime), timer, shared word chest
//   openBeacon          the question lantern of a world (mentor badges)
//   showFriendsSheet    «صورت فلکی دوستان» – jump to the world of a friend
//  Safety: every 1:1 contact needs the other side to accept; report and
//  block are one tap away; blocked users disappear everywhere.
// =====================================================================

Widget loginNotice(BuildContext context, {String? text}) => Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(text ?? 'برای دیدن هم‌سفرها، گفتگو، مطالعه‌ی مشترک و دوئل وارد حساب شو. (در حالت مهمان، همه‌ی جهان‌ها و فعالیت‌ها کار می‌کنند.)', style: const TextStyle(height: 1.7)),
          const SizedBox(height: 10),
          FilledButton.icon(onPressed: () => push(context, const AuthPage()), icon: const Icon(Icons.login_rounded), label: const Text('ورود یا ثبت‌نام با ایمیل')),
        ]),
      ),
    );

// ------------------------------------------------------------------ traveller card
Future<void> showTravellerCard(BuildContext context, Traveller t, WorldPack pack) async {
  Future<void> send(String kind, {String note = ''}) async {
    try {
      await Social.request(t.user, kind, pack.id, note: note);
      if (context.mounted) {
        toast(
            context,
            {
                  'wave': 'برای ${t.name} دست تکان دادی 👋',
                  'study': 'دعوت مطالعه‌ی مشترک فرستاده شد 📚',
                  'chat': 'درخواست گفتگو فرستاده شد؛ با پذیرش ${t.name} باز می‌شود 💬',
                  'friend': 'درخواست دوستی فرستاده شد ⭐',
                }[kind] ??
                'فرستاده شد');
      }
    } catch (e) {
      if (context.mounted) toast(context, Social.errorFa(e));
    }
  }

  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          CircleAvatar(radius: 30, backgroundColor: pack.theme.glow.withAlpha(60), child: Text(t.avatar, style: const TextStyle(fontSize: 30))),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(child: Text(t.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900))),
                if (t.mentor) const Padding(padding: EdgeInsetsDirectional.only(start: 6), child: Pill('راهنما', color: kAccent)),
              ]),
              if (t.username.isNotEmpty) Text('@${t.username}', textDirection: TextDirection.ltr, style: TextStyle(color: softText(ctx))),
              Text('سطح ${t.levelName} • ${worldById(t.world)?.fa ?? ''}${t.status.isNotEmpty ? ' • ${t.status}' : ''}', style: TextStyle(color: softText(ctx), fontSize: 12.5)),
            ]),
          ),
        ]),
        const SizedBox(height: 14),
        Wrap(spacing: 8, runSpacing: 8, children: [
          ActionChip(avatar: const Text('👋'), label: const Text('دست تکان بده'), onPressed: () {
            Navigator.pop(ctx);
            send('wave');
          }),
          ActionChip(avatar: const Text('📚'), label: const Text('مطالعه با هم'), onPressed: () {
            Navigator.pop(ctx);
            send('study');
          }),
          ActionChip(avatar: const Text('💬'), label: const Text('درخواست گفتگو'), onPressed: () async {
            Navigator.pop(ctx);
            final c = TextEditingController();
            final note = await showDialog<String>(
              context: context,
              builder: (d) => AlertDialog(
                title: const Text('درخواست گفتگو'),
                content: TextField(controller: c, maxLength: 120, decoration: const InputDecoration(hintText: 'یک جمله‌ی کوتاه (مثلاً: Let\'s practise speaking!)')),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(d), child: const Text('انصراف')),
                  FilledButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: const Text('بفرست')),
                ],
              ),
            );
            c.dispose();
            if (note != null) send('chat', note: note);
          }),
          ActionChip(avatar: const Text('⚔️'), label: const Text('دوئل'), onPressed: () {
            Navigator.pop(ctx);
            startDuel(context, pack, t.user, t.name);
          }),
          ActionChip(avatar: const Text('⭐'), label: const Text('دوستی'), onPressed: () {
            Navigator.pop(ctx);
            send('friend');
          }),
        ]),
        const Divider(height: 26),
        Row(children: [
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: kOrange),
            onPressed: () async {
              Navigator.pop(ctx);
              await reportUser(context, t.user, t.name);
            },
            icon: const Icon(Icons.flag_outlined),
            label: const Text('گزارش'),
          ),
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: kBad),
            onPressed: () async {
              Navigator.pop(ctx);
              await Uni.block(t.user);
              if (context.mounted) toast(context, '${t.name} مسدود شد و دیگر دیده نمی‌شود.');
            },
            icon: const Icon(Icons.block_rounded),
            label: const Text('مسدود'),
          ),
        ]),
        Text('قانون کهکشان: احترام، بدون اطلاعات شخصی (شماره، آدرس، شبکه‌های اجتماعی). هر گفتگو فقط با پذیرش طرف مقابل باز می‌شود.', style: TextStyle(color: softText(ctx), fontSize: 11.5, height: 1.6)),
      ]),
    ),
  );
}

Future<void> reportUser(BuildContext context, String userId, String name, {String contextText = ''}) async {
  final reasons = ['رفتار بی‌ادبانه', 'پیام‌های مزاحم', 'درخواست اطلاعات شخصی', 'محتوای نامناسب', 'دیگر'];
  final r = await showDialog<String>(
    context: context,
    builder: (d) => SimpleDialog(
      title: Text('گزارش $name'),
      children: [for (final x in reasons) SimpleDialogOption(onPressed: () => Navigator.pop(d, x), child: Text(x))],
    ),
  );
  if (r == null) return;
  try {
    await Social.report(userId, r, context: contextText);
    await Uni.block(userId);
    if (context.mounted) toast(context, 'گزارش ثبت شد و این کاربر برای تو مسدود شد. ممنون که کهکشان را امن نگه می‌داری 💙');
  } catch (e) {
    if (context.mounted) toast(context, Social.errorFa(e));
  }
}

/// A list of travellers of a world to pick one (duel / invite).
Future<Traveller?> pickTraveller(BuildContext context, String world, {String title = 'یک هم‌سفر انتخاب کن'}) async {
  if (!Social.online) {
    await showModalBottomSheet<void>(context: context, showDragHandle: true, builder: (ctx) => Padding(padding: const EdgeInsets.all(16), child: loginNotice(ctx)));
    return null;
  }
  return showModalBottomSheet<Traveller>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => FutureBuilder<List<Traveller>>(
      future: Social.here(world),
      builder: (ctx, snap) {
        if (snap.connectionState != ConnectionState.done) return const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()));
        if (snap.hasError) return Padding(padding: const EdgeInsets.all(16), child: InfoBox(Social.errorFa(snap.error!), color: kOrange));
        final l = snap.data ?? const <Traveller>[];
        final friends = Uni.friends;
        return ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(12, 0, 12, 20), children: [
          Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
          if (l.isEmpty) const InfoBox('الان کسی در این جهان نیست. می‌توانی یکی از دوستانت را انتخاب کنی یا بعداً سر بزنی.'),
          for (final t in l) ListTile(leading: Text(t.avatar, style: const TextStyle(fontSize: 26)), title: Text(t.name), subtitle: Text('سطح ${t.levelName}'), onTap: () => Navigator.pop(ctx, t)),
          if (friends.isNotEmpty) const Padding(padding: EdgeInsets.only(top: 10), child: Text('⭐ دوستانم', style: TextStyle(fontWeight: FontWeight.w800))),
          for (final id in friends.keys)
            ListTile(
              leading: Text('${(friends[id] as Map?)?['avatar'] ?? '⭐'}', style: const TextStyle(fontSize: 24)),
              title: Text('${(friends[id] as Map?)?['name'] ?? 'دوست'}'),
              onTap: () => Navigator.pop(ctx, Traveller({'user': id, 'name': (friends[id] as Map?)?['name'] ?? 'دوست', 'avatar': (friends[id] as Map?)?['avatar'] ?? '⭐', 'world': world})),
            ),
        ]);
      },
    ),
  );
}

// ------------------------------------------------------------------ inbox
class InboxPage extends StatefulWidget {
  const InboxPage({super.key});
  @override
  State<InboxPage> createState() => _InboxPageState();
}

class _InboxPageState extends State<InboxPage> {
  List<WorldReq>? reqs;
  List<WorldRoom>? chats;
  String? err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!Social.online) return;
    try {
      final r = await Social.requests();
      final c = await Social.myChats();
      // friend requests I sent that were accepted → add locally
      for (final q in r.where((q) => q.mine && q.kind == 'friend' && q.status == 'accepted')) {
        if (!Uni.friends.containsKey(q.to)) await Uni.addFriend(q.to, q.toName, '⭐');
      }
      if (mounted) {
        setState(() {
          reqs = r;
          chats = c;
          err = null;
        });
      }
      unawaited(Social.refreshInbox());
    } catch (e) {
      if (mounted) setState(() => err = Social.errorFa(e));
    }
  }

  Future<void> _respond(WorldReq q, bool accept) async {
    try {
      if (q.kind == 'duel' && accept) {
        await Social.respond(q.id, true);
        if (!mounted) return;
        final pack = packOf(q.world);
        await push(
            context,
            QuizPage(
              pack: pack,
              mode: 'duel',
              title: 'دوئل با ${q.fromName}',
              seed: q.seed,
              onScore: (s) async {
                try {
                  await Social.score(q.id, s);
                  await Uni.countWeek('duel');
                } catch (_) {}
              },
            ));
        _load();
        return;
      }
      final r = await Social.respond(q.id, accept);
      if (accept && q.kind == 'friend') await Uni.addFriend(q.from, q.fromName, q.fromAvatar);
      final room = '${r['room'] ?? ''}';
      if (accept && room.isNotEmpty && mounted) await push(context, RoomPage(roomId: room));
      _load();
    } catch (e) {
      if (mounted) toast(context, Social.errorFa(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!Social.online) {
      return Scaffold(appBar: AppBar(title: const Text('پیام‌ها و درخواست‌ها')), body: ListView(padding: const EdgeInsets.all(16), children: [loginNotice(context)]));
    }
    final pending = (reqs ?? const <WorldReq>[]).where((q) => !q.mine && q.status == 'pending').toList();
    final others = (reqs ?? const <WorldReq>[]).where((q) => !(!q.mine && q.status == 'pending')).toList();
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('پیام‌ها و درخواست‌ها'),
          bottom: TabBar(tabs: [Tab(text: 'برای من (${pending.length})'), const Tab(text: 'تاریخچه و دوئل‌ها'), const Tab(text: 'گفتگوها')]),
        ),
        body: err != null
            ? ListView(padding: const EdgeInsets.all(16), children: [InfoBox(err!, color: kOrange)])
            : reqs == null
                ? const Center(child: CircularProgressIndicator())
                : TabBarView(children: [
                    RefreshIndicator(
                      onRefresh: _load,
                      child: ListView(padding: const EdgeInsets.all(12), children: [
                        if (pending.isEmpty) const EmptyState(Icons.inbox_rounded, 'درخواست تازه‌ای نداری'),
                        for (final q in pending)
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                Row(children: [
                                  Text(q.fromAvatar, style: const TextStyle(fontSize: 28)),
                                  const SizedBox(width: 10),
                                  Expanded(child: Text('${q.fromName} • ${q.kindFa}\n${worldById(q.world)?.fa ?? ''} • ${ago(q.created.millisecondsSinceEpoch)}', style: const TextStyle(height: 1.5))),
                                ]),
                                if (q.note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text('«${q.note}»', style: TextStyle(color: softText(context)))),
                                const SizedBox(height: 8),
                                Row(children: [
                                  Expanded(child: FilledButton(onPressed: () => _respond(q, true), child: Text(q.kind == 'duel' ? 'قبول و شروع دوئل' : 'قبول'))),
                                  const SizedBox(width: 8),
                                  OutlinedButton(onPressed: () => _respond(q, false), child: const Text('نه، ممنون')),
                                  IconButton(tooltip: 'گزارش', onPressed: () => reportUser(context, q.from, q.fromName, contextText: q.note), icon: const Icon(Icons.flag_outlined)),
                                ]),
                              ]),
                            ),
                          ),
                      ]),
                    ),
                    RefreshIndicator(
                      onRefresh: _load,
                      child: ListView(padding: const EdgeInsets.all(12), children: [
                        if (others.isEmpty) const EmptyState(Icons.history_rounded, 'هنوز چیزی نیست'),
                        for (final q in others) _HistoryTile(q: q, onCancel: () async {
                          try {
                            await Social.cancel(q.id);
                            _load();
                          } catch (e) {
                            if (context.mounted) toast(context, Social.errorFa(e));
                          }
                        }),
                      ]),
                    ),
                    RefreshIndicator(
                      onRefresh: _load,
                      child: ListView(padding: const EdgeInsets.all(12), children: [
                        if ((chats ?? const []).isEmpty) const EmptyState(Icons.forum_outlined, 'گفتگویی نداری؛ از کارت هم‌سفرها درخواست گفتگو بده.'),
                        for (final c in chats ?? const <WorldRoom>[])
                          Card(
                            child: ListTile(
                              leading: const Text('💬', style: TextStyle(fontSize: 26)),
                              title: Text(c.names.entries.where((e) => e.key != Cloud.userId).map((e) => '${e.value}').join('، ')),
                              subtitle: Text(c.open ? 'باز' : 'بسته شده'),
                              onTap: () => push(context, RoomPage(roomId: c.id)),
                            ),
                          ),
                      ]),
                    ),
                  ]),
      ),
    );
  }
}

class _HistoryTile extends StatelessWidget {
  final WorldReq q;
  final VoidCallback onCancel;
  const _HistoryTile({required this.q, required this.onCancel});
  @override
  Widget build(BuildContext context) {
    final status = const {'pending': 'در انتظار', 'accepted': 'پذیرفته شد', 'declined': 'رد شد', 'cancelled': 'لغو شد', 'done': 'تمام شد'}[q.status] ?? q.status;
    String extra = '';
    if (q.kind == 'duel') {
      final s = q.scores;
      final me = s[Cloud.userId], other = s[q.otherId];
      if (me != null && other != null) {
        final a = me is num ? me.toInt() : 0, b = other is num ? other.toInt() : 0;
        extra = '\nمن $a – $b ${q.otherName} ${a > b ? '🏆 بردی!' : (a == b ? '🤝 مساوی' : '💪 دفعه‌ی بعد!')}';
      } else if (me != null) {
        extra = '\nامتیاز من: $me – منتظر ${q.otherName}…';
      }
    }
    return Card(
      child: ListTile(
        leading: Text(q.mine ? '📤' : '📥', style: const TextStyle(fontSize: 24)),
        title: Text('${q.kindFa} ${q.mine ? 'به' : 'از'} ${q.otherName}'),
        subtitle: Text('$status • ${worldById(q.world)?.fa ?? ''}$extra'),
        trailing: q.mine && q.status == 'pending' ? IconButton(tooltip: 'لغو', onPressed: onCancel, icon: const Icon(Icons.close_rounded)) : (q.room.isNotEmpty ? IconButton(onPressed: () => push(context, RoomPage(roomId: q.room)), icon: const Icon(Icons.forum_rounded)) : null),
      ),
    );
  }
}

// ------------------------------------------------------------------ rooms
Future<void> showRoomsSheet(BuildContext context, WorldPack pack, {String kind = 'pod'}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      maxChildSize: 0.95,
      builder: (ctx, sc) => _RoomsList(pack: pack, kind: kind, controller: sc),
    ),
  );
}

class _RoomsList extends StatefulWidget {
  final WorldPack pack;
  final String kind;
  final ScrollController controller;
  const _RoomsList({required this.pack, required this.kind, required this.controller});
  @override
  State<_RoomsList> createState() => _RoomsListState();
}

class _RoomsListState extends State<_RoomsList> {
  List<WorldRoom>? rooms;
  String? err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!Social.online) return;
    try {
      final r = await Social.rooms(widget.pack.id);
      if (mounted) setState(() => rooms = r);
    } catch (e) {
      if (mounted) setState(() => err = Social.errorFa(e));
    }
  }

  Future<void> _create() async {
    final title = TextEditingController();
    var kind = widget.kind;
    var english = kind == 'watch';
    var minutes = 25;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, setS) => AlertDialog(
          title: const Text('اتاق تازه'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: title, maxLength: 60, decoration: const InputDecoration(labelText: 'نام اتاق (مثلاً: تمرین حال کامل)')),
            SegmentedButton<String>(
              segments: const [ButtonSegment(value: 'pod', label: Text('📚 مطالعه')), ButtonSegment(value: 'watch', label: Text('🍿 تماشا')), ButtonSegment(value: 'team', label: Text('🎮 تیم'))],
              selected: {kind},
              onSelectionChanged: (s) => setS(() => kind = s.first),
            ),
            SwitchListTile(contentPadding: EdgeInsets.zero, value: english, onChanged: (v) => setS(() => english = v), title: const Text('فقط انگلیسی')),
            Row(children: [
              const Text('تایمر: '),
              Expanded(child: Slider(value: minutes.toDouble(), min: 10, max: 90, divisions: 8, label: '$minutes دقیقه', onChanged: (v) => setS(() => minutes = v.round()))),
              Text('$minutes′'),
            ]),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('انصراف')),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('ساختن')),
          ],
        ),
      ),
    );
    final t = title.text.trim();
    title.dispose();
    if (ok != true) return;
    try {
      final id = await Social.createRoom(widget.pack.id, kind, t, englishOnly: english, minutes: minutes);
      if (mounted) {
        Navigator.pop(context);
        push(context, RoomPage(roomId: id));
      }
    } catch (e) {
      if (mounted) toast(context, Social.errorFa(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(controller: widget.controller, padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
      Row(children: [
        const Expanded(child: Text('🏠 اتاق‌های این جهان', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900))),
        if (Social.online) FilledButton.icon(onPressed: _create, icon: const Icon(Icons.add_rounded), label: const Text('اتاق تازه')),
      ]),
      const SizedBox(height: 8),
      if (!Social.online) loginNotice(context),
      if (err != null) InfoBox(err!, color: kOrange),
      if (Social.online && rooms == null && err == null) const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator())),
      if (rooms != null && rooms!.isEmpty) const InfoBox('هنوز اتاقی باز نیست؛ اولین اتاق را بساز تا بقیه بپیوندند.'),
      for (final r in rooms ?? const <WorldRoom>[])
        Card(
          child: ListTile(
            leading: Text(r.emoji, style: const TextStyle(fontSize: 26)),
            title: Text(r.title.isEmpty ? r.kindFa : r.title),
            subtitle: Text('${r.kindFa} • ${r.members.length}/${r.max} نفر${r.englishOnly ? ' • فقط انگلیسی' : ''}${r.endsAt != null ? ' • تا ${two(r.endsAt!.hour)}:${two(r.endsAt!.minute)}' : ''}'),
            trailing: FilledButton.tonal(
              onPressed: () async {
                try {
                  if (!r.amIn) await Social.join(r.id);
                  if (context.mounted) push(context, RoomPage(roomId: r.id));
                } catch (e) {
                  if (context.mounted) toast(context, Social.errorFa(e));
                }
              },
              child: Text(r.amIn ? 'ورود' : 'پیوستن'),
            ),
          ),
        ),
    ]);
  }
}

Future<void> openBeacon(BuildContext context, WorldPack pack) async {
  if (!Social.online) {
    await showModalBottomSheet<void>(context: context, showDragHandle: true, builder: (ctx) => Padding(padding: const EdgeInsets.all(16), child: loginNotice(ctx)));
    return;
  }
  try {
    final id = await Social.beacon(pack.id);
    if (context.mounted) await push(context, RoomPage(roomId: id, beaconOf: pack));
  } catch (e) {
    if (context.mounted) toast(context, Social.errorFa(e));
  }
}

// ------------------------------------------------------------------ a room
class RoomPage extends StatefulWidget {
  final String roomId;
  final WorldPack? beaconOf;
  const RoomPage({super.key, required this.roomId, this.beaconOf});
  @override
  State<RoomPage> createState() => _RoomPageState();
}

class _RoomPageState extends State<RoomPage> {
  WorldRoom? room;
  final msgs = <WorldMsg>[];
  final input = TextEditingController();
  final scroll = ScrollController();
  SocialUnsub? _sub;
  Timer? _poll, _clock;
  String? err;
  bool sending = false;
  int tab = 0;

  bool get beacon => widget.beaconOf != null || room?.kind == 'beacon';

  @override
  void initState() {
    super.initState();
    _load();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && room?.endsAt != null) setState(() {});
    });
  }

  @override
  void dispose() {
    _sub?.call();
    _poll?.cancel();
    _clock?.cancel();
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await Social.room(widget.roomId);
      final m = await Social.messages(widget.roomId);
      if (!mounted) return;
      setState(() {
        room = r;
        msgs
          ..clear()
          ..addAll(m);
      });
      _toEnd();
      _sub ??= await Social.subscribeRoom(widget.roomId, (action, msg) {
        if (!mounted) return;
        setState(() {
          msgs.removeWhere((x) => x.id == msg.id);
          if (action != 'delete') msgs.add(msg);
        });
        _toEnd();
      });
      if (_sub == null) _poll ??= Timer.periodic(const Duration(seconds: 12), (_) => _refresh());
    } catch (e) {
      if (mounted) setState(() => err = Social.errorFa(e));
    }
  }

  Future<void> _refresh() async {
    try {
      final m = await Social.messages(widget.roomId);
      if (mounted) {
        setState(() {
          msgs
            ..clear()
            ..addAll(m);
        });
      }
    } catch (_) {}
  }

  void _toEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (scroll.hasClients) scroll.animateTo(scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
    });
  }

  Future<void> _send({String kind = 'text'}) async {
    final t = input.text.trim();
    if (t.isEmpty || sending) return;
    setState(() => sending = true);
    try {
      await Social.send(widget.roomId, t, kind: beacon ? (kind == 'text' ? 'question' : kind) : kind);
      input.clear();
      if (_sub == null) await _refresh();
    } catch (e) {
      if (mounted) toast(context, Social.errorFa(e));
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Future<void> _addWord() async {
    final en = TextEditingController(), fa = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('واژه به صندوق مشترک'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: en, textDirection: TextDirection.ltr, decoration: const InputDecoration(labelText: 'English')),
          TextField(controller: fa, decoration: const InputDecoration(labelText: 'معنی')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('اضافه کن')),
        ],
      ),
    );
    final e = en.text.trim(), f = fa.text.trim();
    en.dispose();
    fa.dispose();
    if (ok != true || e.isEmpty) return;
    try {
      await Social.addToChest(widget.roomId, e, f);
      await _load();
    } catch (x) {
      if (mounted) toast(context, Social.errorFa(x));
    }
  }

  void _msgMenu(WorldMsg m) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.volume_up_rounded), title: const Text('بلند بخوان'), onTap: () {
            Navigator.pop(ctx);
            Voice.say(m.text);
          }),
          ListTile(leading: const Icon(Icons.copy_rounded), title: const Text('کپی'), onTap: () {
            Navigator.pop(ctx);
            Clipboard.setData(ClipboardData(text: m.text));
          }),
          if (m.mine || room?.host == Cloud.userId)
            ListTile(leading: const Icon(Icons.delete_outline_rounded), title: const Text('حذف'), onTap: () async {
              Navigator.pop(ctx);
              try {
                await Social.deleteMsg(m.id);
                await _refresh();
              } catch (e) {
                if (mounted) toast(context, Social.errorFa(e));
              }
            }),
          if (!m.mine)
            ListTile(leading: const Icon(Icons.flag_outlined, color: kOrange), title: Text('گزارش ${m.name}'), onTap: () {
              Navigator.pop(ctx);
              reportUser(context, m.user, m.name, contextText: m.text).then((_) => _refresh());
            }),
          if (!m.mine)
            ListTile(leading: const Icon(Icons.block_rounded, color: kBad), title: Text('مسدود کردن ${m.name}'), onTap: () async {
              Navigator.pop(ctx);
              await Uni.block(m.user);
              await _refresh();
            }),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = room;
    final left = r?.endsAt?.difference(DateTime.now());
    final title = beacon ? '✋ فانوس سؤال ${worldById(widget.beaconOf?.id ?? r?.world ?? '')?.fa ?? ''}' : (r == null ? 'اتاق' : '${r.emoji} ${r.title.isEmpty ? r.kindFa : r.title}');
    return Scaffold(
      appBar: AppBar(
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (r != null && left != null && !left.isNegative)
            Center(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Text('⏱ ${two(left.inMinutes)}:${two(left.inSeconds % 60)}', textDirection: TextDirection.ltr, style: const TextStyle(fontWeight: FontWeight.w900)))),
          if (r != null && !beacon)
            IconButton(
              tooltip: 'ترک اتاق',
              onPressed: () async {
                try {
                  await Social.leaveRoom(r.id);
                  if (context.mounted) Navigator.pop(context);
                } catch (e) {
                  if (context.mounted) toast(context, Social.errorFa(e));
                }
              },
              icon: const Icon(Icons.logout_rounded),
            ),
        ],
      ),
      body: err != null
          ? ListView(padding: const EdgeInsets.all(16), children: [InfoBox(err!, color: kOrange)])
          : r == null
              ? const Center(child: CircularProgressIndicator())
              : Column(children: [
                  if (!beacon)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                      child: SegmentedButton<int>(
                        segments: [const ButtonSegment(value: 0, label: Text('گفتگو')), ButtonSegment(value: 1, label: Text('صندوق واژه (${r.chest.length})')), ButtonSegment(value: 2, label: Text('اعضا (${r.members.length})'))],
                        selected: {tab},
                        onSelectionChanged: (s) => setState(() => tab = s.first),
                      ),
                    ),
                  if (r.englishOnly) const Padding(padding: EdgeInsets.fromLTRB(12, 8, 12, 0), child: InfoBox('🇬🇧 این اتاق «فقط انگلیسی» است. اشتباه کردن اشکالی ندارد!', color: kSky)),
                  if (beacon) const Padding(padding: EdgeInsets.fromLTRB(12, 8, 12, 0), child: InfoBox('سؤالت را بنویس؛ هم‌سفرها و راهنماها (🎓) جواب می‌دهند. هر پیام را نگه داری، می‌توانی گزارشش کنی.')),
                  Expanded(child: tab == 1 && !beacon ? _chest(r) : (tab == 2 && !beacon ? _members(r) : _chat())),
                  if (tab == 0 || beacon)
                    SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
                        child: Row(children: [
                          Expanded(
                            child: TextField(
                              controller: input,
                              minLines: 1,
                              maxLines: 4,
                              maxLength: 500,
                              decoration: InputDecoration(counterText: '', hintText: beacon ? 'سؤالت را بنویس…' : 'پیام…', border: OutlineInputBorder(borderRadius: BorderRadius.circular(22)), isDense: true),
                              onSubmitted: (_) => _send(),
                            ),
                          ),
                          if (beacon)
                            IconButton(tooltip: 'جواب', onPressed: sending ? null : () => _send(kind: 'answer'), icon: const Icon(Icons.reply_rounded)),
                          IconButton.filled(onPressed: sending ? null : () => _send(), icon: const Icon(Icons.send_rounded)),
                        ]),
                      ),
                    ),
                ]),
    );
  }

  Widget _chat() {
    if (msgs.isEmpty) return const EmptyState(Icons.chat_bubble_outline_rounded, 'هنوز پیامی نیست؛ اولین پیام را بفرست 👋');
    return ListView.builder(
      controller: scroll,
      padding: const EdgeInsets.all(10),
      itemCount: msgs.length,
      itemBuilder: (context, i) {
        final m = msgs[i];
        final mine = m.mine;
        final badge = m.kind == 'question' ? '❓ ' : (m.kind == 'answer' ? '💡 ' : '');
        return Align(
          alignment: mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
          child: GestureDetector(
            onLongPress: () => _msgMenu(m),
            child: Container(
              margin: const EdgeInsets.symmetric(vertical: 3),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              constraints: const BoxConstraints(maxWidth: 320),
              decoration: BoxDecoration(color: mine ? kBrand.withAlpha(80) : Colors.white12, borderRadius: BorderRadius.circular(16)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (!mine) Text('${m.avatar} ${m.name}${m.mentor ? ' 🎓' : ''}', style: TextStyle(fontSize: 11.5, color: softText(context), fontWeight: FontWeight.w800)),
                Text('$badge${m.text}', style: const TextStyle(height: 1.5)),
                Text('${two(m.created.hour)}:${two(m.created.minute)}', style: TextStyle(fontSize: 10, color: softText(context))),
              ]),
            ),
          ),
        );
      },
    );
  }

  Widget _chest(WorldRoom r) => ListView(padding: const EdgeInsets.all(12), children: [
        FilledButton.tonalIcon(onPressed: _addWord, icon: const Icon(Icons.add_rounded), label: const Text('اضافه کردن واژه')),
        const SizedBox(height: 8),
        if (r.chest.isEmpty) const InfoBox('واژه‌هایی که با هم یاد می‌گیرید این‌جا جمع می‌شود.'),
        for (final w in r.chest.reversed)
          Card(
            child: ListTile(
              title: Text('${w['en'] ?? ''}', textDirection: TextDirection.ltr, style: const TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text('${w['fa'] ?? ''} • ${w['by'] ?? ''}'),
              trailing: IconButton(onPressed: () => Voice.say('${w['en'] ?? ''}'), icon: const Icon(Icons.volume_up_rounded)),
            ),
          ),
      ]);

  Widget _members(WorldRoom r) => ListView(padding: const EdgeInsets.all(12), children: [
        for (final id in r.members)
          ListTile(
            leading: const Icon(Icons.person_rounded),
            title: Text('${r.names[id] ?? 'عضو'}${id == r.host ? ' 👑' : ''}${id == Cloud.userId ? ' (من)' : ''}'),
            trailing: id == Cloud.userId ? null : IconButton(tooltip: 'گزارش', onPressed: () => reportUser(context, id, '${r.names[id] ?? 'عضو'}'), icon: const Icon(Icons.flag_outlined)),
          ),
      ]);
}

// ------------------------------------------------------------------ friends
Future<void> showFriendsSheet(BuildContext context, {required void Function(String worldId) onJump}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      maxChildSize: 0.95,
      builder: (ctx, sc) {
        final f = Uni.friends;
        return FutureBuilder<Map<String, Traveller>>(
          future: Social.online && f.isNotEmpty ? Social.whereIs(f.keys.toList()) : Future.value(<String, Traveller>{}),
          builder: (ctx, snap) {
            final where = snap.data ?? const <String, Traveller>{};
            return ListView(controller: sc, padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
              const Text('✨ صورت فلکی دوستان', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
              const SizedBox(height: 6),
              Text('دوستانی که درخواست دوستی را پذیرفته‌اند. اگر الان در جهانی باشند، با یک ضربه به همان‌جا بپر.', style: TextStyle(color: softText(ctx), height: 1.6)),
              const SizedBox(height: 8),
              if (!Social.online) loginNotice(ctx),
              if (f.isEmpty) const InfoBox('هنوز دوستی نداری؛ روی یک هم‌سفر بزن و «دوستی» را انتخاب کن.'),
              for (final id in f.keys)
                Card(
                  child: ListTile(
                    leading: Text('${(f[id] as Map?)?['avatar'] ?? '⭐'}', style: const TextStyle(fontSize: 26)),
                    title: Text('${(f[id] as Map?)?['name'] ?? 'دوست'}'),
                    subtitle: Text(where[id] == null ? 'الان آنلاین نیست' : '🟢 در ${worldById(where[id]!.world)?.fa ?? 'کهکشان'}'),
                    trailing: where[id] == null || where[id]!.world.isEmpty
                        ? IconButton(
                            tooltip: 'حذف از دوستان',
                            onPressed: () async {
                              await Uni.removeFriend(id);
                              if (ctx.mounted) Navigator.pop(ctx);
                            },
                            icon: const Icon(Icons.person_remove_outlined))
                        : FilledButton.icon(
                            onPressed: () {
                              Navigator.pop(ctx);
                              onJump(where[id]!.world);
                            },
                            icon: const Icon(Icons.rocket_launch_rounded, size: 18),
                            label: const Text('پرش')),
                  ),
                ),
              if (Uni.blocked.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text('${Uni.blocked.length} کاربر مسدود', style: TextStyle(color: softText(ctx))),
                TextButton(
                  onPressed: () async {
                    for (final b in Uni.blocked.toList()) {
                      await Uni.unblock(b);
                    }
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                  child: const Text('رفع مسدودی همه'),
                ),
              ],
            ]);
          },
        );
      },
    ),
  );
}
