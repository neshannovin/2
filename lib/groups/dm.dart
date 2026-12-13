import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../classroom/class_service.dart';
import '../classroom/class_ui.dart' show ClassRoomPage;
import '../core/cloud.dart';
import '../core/store.dart';
import '../core/voice.dart';
import '../data/vocab.dart';
import '../ui/common.dart';
import '../ui/vocab_ui.dart' show FlashcardsPage;

// =====================================================================
//  Shavix 7.0 – private messages («پیام خصوصی»)
//  Offline-first over the same retained-MQTT network the live class
//  uses – no new server needed.
//   dm/{pair}/{msgId}      one message (retained → delivered later too)
//   dmidx/{to}/{from}      inbox index for the receiver (retained)
//   dmtyping/{pair}        «در حال نوشتن…» (not retained)
//  Message kinds: text • word (a word card) • quiz (5-word challenge)
//                 • nudge («بیا با هم تمرین کنیم») • call (voice/video room)
// =====================================================================

String dmMyName() => Store.name.trim().isNotEmpty ? Store.name.trim() : (Cloud.displayName.trim().isEmpty ? 'کاربر' : Cloud.displayName.trim());

class DmThread {
  final String peer, mine, name, avatar, last;
  final int ts;
  final bool unread;
  const DmThread({required this.peer, required this.mine, required this.name, this.avatar = '', this.last = '', this.ts = 0, this.unread = false});
  String get pair => Dm.pair(mine, peer);
  Map<String, dynamic> toJson() => {'peer': peer, 'mine': mine, 'name': name, 'avatar': avatar, 'last': last, 'ts': ts, 'unread': unread};
  factory DmThread.fromJson(Map<String, dynamic> j) => DmThread(
        peer: '${j['peer'] ?? ''}',
        mine: '${j['mine'] ?? Dm.me}',
        name: '${j['name'] ?? 'کاربر'}',
        avatar: '${j['avatar'] ?? ''}',
        last: '${j['last'] ?? ''}',
        ts: (j['ts'] as num?)?.toInt() ?? 0,
        unread: j['unread'] == true,
      );
  DmThread copy({String? last, int? ts, bool? unread, String? name, String? avatar}) =>
      DmThread(peer: peer, mine: mine, name: name ?? this.name, avatar: avatar ?? this.avatar, last: last ?? this.last, ts: ts ?? this.ts, unread: unread ?? this.unread);
}

class DmMsg {
  final Map<String, dynamic> raw;
  DmMsg(this.raw);
  String get id => '${raw['id'] ?? ''}';
  String get from => '${raw['from'] ?? ''}';
  String get name => '${raw['name'] ?? ''}';
  String get kind => '${raw['kind'] ?? 'text'}';
  String get text => '${raw['text'] ?? ''}';
  int get ts => (raw['ts'] as num?)?.toInt() ?? 0;
  Map<String, dynamic> get data => raw['data'] is Map ? Map<String, dynamic>.from(raw['data'] as Map) : const {};
}

class Dm {
  static String get root => ClassConfig.topicRoot;

  /// The id others reach this person by (account id when signed in).
  static String get me => Cloud.signedIn && Cloud.userId.isNotEmpty ? Cloud.userId : Store.uid;

  /// Every id this person may be addressed by.
  static List<String> get myIds => {me, Store.uid, if (Cloud.userId.isNotEmpty) Cloud.userId, ...?Store.p.getStringList('prev_uids')}.where((e) => e.isNotEmpty).toList();

  static String pair(String a, String b) => (a.compareTo(b) <= 0) ? '${a}__$b' : '${b}__$a';
  static String _clean(String s) => s.replaceAll(RegExp(r'[^A-Za-z0-9_\-]'), '');

  static final ValueNotifier<List<DmThread>> threads = ValueNotifier<List<DmThread>>(_load());
  static final ValueNotifier<bool> syncing = ValueNotifier<bool>(false);

  static int get unread => threads.value.where((t) => t.unread).length;

  static List<DmThread> _load() {
    try {
      final m = Store.jmap('dm_threads');
      final l = [for (final v in m.values) if (v is Map) DmThread.fromJson(Map<String, dynamic>.from(v))];
      l.sort((a, b) => b.ts.compareTo(a.ts));
      return l;
    } catch (_) {
      return [];
    }
  }

  static void _save(List<DmThread> l) {
    l.sort((a, b) => b.ts.compareTo(a.ts));
    threads.value = List.unmodifiable(l);
    Store.setJmap('dm_threads', {for (final t in l) t.peer: t.toJson()});
    Store.refresh();
  }

  static DmThread? thread(String peer) {
    for (final t in threads.value) {
      if (t.peer == peer) return t;
    }
    return null;
  }

  static void upsert(DmThread t) {
    final l = threads.value.where((e) => e.peer != t.peer).toList()..add(t);
    _save(l);
  }

  static void markRead(String peer) {
    final t = thread(peer);
    if (t != null && t.unread) upsert(t.copy(unread: false));
  }

  /// Pulls the inbox index (who wrote to me while I was away).
  static Future<int> refreshInbox() async {
    if (syncing.value) return 0;
    syncing.value = true;
    final mq = Mq();
    var fresh = 0;
    try {
      if (!await mq.connect()) return 0;
      final got = <String, Map<String, dynamic>>{};
      final sub = mq.listen((t, d) => got[t] = d);
      for (final id in myIds) {
        mq.subscribe('$root/dmidx/${_clean(id)}/+');
      }
      await Future.delayed(const Duration(seconds: 3));
      await sub?.cancel();
      final l = [...threads.value];
      got.forEach((topic, d) {
        final parts = topic.split('/');
        if (parts.length < 2) return;
        final mine = parts[parts.length - 2];
        final from = '${d['from'] ?? parts.last}';
        if (from.isEmpty || myIds.contains(from)) return;
        final ts = (d['ts'] as num?)?.toInt() ?? 0;
        final i = l.indexWhere((e) => e.peer == from);
        if (i < 0) {
          l.add(DmThread(peer: from, mine: mine, name: '${d['name'] ?? 'کاربر'}', avatar: '${d['avatar'] ?? ''}', last: '${d['last'] ?? ''}', ts: ts, unread: true));
          fresh++;
        } else if (ts > l[i].ts) {
          l[i] = l[i].copy(last: '${d['last'] ?? ''}', ts: ts, unread: true, name: '${d['name'] ?? l[i].name}', avatar: '${d['avatar'] ?? l[i].avatar}');
          fresh++;
        }
      });
      if (fresh > 0) _save(l);
      return fresh;
    } catch (_) {
      return 0;
    } finally {
      mq.close();
      syncing.value = false;
    }
  }

  static String preview(Map<String, dynamic> m) {
    switch (m['kind']) {
      case 'word':
        return '💎 واژه: ${(m['data'] as Map?)?['en'] ?? ''}';
      case 'quiz':
        return '🎯 چالش ۵ واژه‌ای';
      case 'nudge':
        return '📣 بیا با هم تمرین کنیم!';
      case 'call':
        return '📞 دعوت به تماس';
      default:
        final t = '${m['text'] ?? ''}';
        return t.length > 60 ? '${t.substring(0, 60)}…' : t;
    }
  }

  static Map<String, dynamic> build(String mine, String kind, {String text = '', Map<String, dynamic> data = const {}}) => {
        'id': '${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}${Random().nextInt(1 << 20).toRadixString(36)}',
        'from': mine,
        'name': dmMyName(),
        'avatar': Store.avatar,
        'kind': kind,
        'text': text,
        'data': data,
        'ts': DateTime.now().millisecondsSinceEpoch,
      };

  /// Publishes one message + the receiver's inbox index on an open client.
  static void publish(Mq mq, String mine, String peer, Map<String, dynamic> m) {
    final p = pair(_clean(mine), _clean(peer));
    mq.publish('$root/dm/$p/${m['id']}', m, retain: true);
    mq.publish('$root/dmidx/${_clean(peer)}/${_clean(mine)}', {'from': mine, 'name': dmMyName(), 'avatar': Store.avatar, 'last': preview(m), 'ts': m['ts']}, retain: true);
  }

  /// Fire-and-forget send (used from outside the chat page).
  static Future<bool> sendOnce(String peer, String peerName, String kind, {String text = '', Map<String, dynamic> data = const {}}) async {
    final mine = thread(peer)?.mine ?? me;
    final m = build(mine, kind, text: text, data: data);
    final mq = Mq();
    try {
      if (!await mq.connect()) return false;
      publish(mq, mine, peer, m);
      await mq.settle();
      upsert((thread(peer) ?? DmThread(peer: peer, mine: mine, name: peerName)).copy(last: preview(m), ts: m['ts'] as int, unread: false));
      return true;
    } catch (_) {
      return false;
    } finally {
      mq.close();
    }
  }

  static List<Map<String, dynamic>> cached(String pairKey) {
    final m = Store.jmap('dmc_$pairKey');
    final l = [for (final v in m.values) if (v is Map) Map<String, dynamic>.from(v)];
    l.sort((a, b) => ((a['ts'] as num?) ?? 0).compareTo((b['ts'] as num?) ?? 0));
    return l;
  }

  static void cache(String pairKey, Iterable<Map<String, dynamic>> msgs) {
    final l = msgs.toList()..sort((a, b) => ((a['ts'] as num?) ?? 0).compareTo((b['ts'] as num?) ?? 0));
    final keep = l.length > 300 ? l.sublist(l.length - 300) : l;
    Store.setJmap('dmc_$pairKey', {for (final m in keep) '${m['id']}': m});
  }
}

// =====================================================================
class DmChatPage extends StatefulWidget {
  final String peer, name, avatar;
  const DmChatPage({super.key, required this.peer, required this.name, this.avatar = ''});
  @override
  State<DmChatPage> createState() => _DmChatPageState();
}

class _DmChatPageState extends State<DmChatPage> {
  final _mq = Mq();
  final _text = TextEditingController();
  final _scroll = ScrollController();
  final Map<String, Map<String, dynamic>> msgs = {};
  StreamSubscription? _sub;
  bool online = false, connecting = true, peerTyping = false;
  Timer? _typingOff, _retry;
  int _lastTyping = 0;
  late final String mine = Dm.thread(widget.peer)?.mine ?? Dm.me;
  late final String pairKey = Dm.pair(Dm._clean(mine), Dm._clean(widget.peer));

  @override
  void initState() {
    super.initState();
    for (final m in Dm.cached(pairKey)) {
      msgs['${m['id']}'] = m;
    }
    Dm.markRead(widget.peer);
    _connect();
  }

  Future<void> _connect() async {
    setState(() => connecting = true);
    final ok = await _mq.connect();
    if (!mounted) return _mq.close();
    setState(() {
      online = ok;
      connecting = false;
    });
    if (!ok) {
      _retry = Timer(const Duration(seconds: 8), _connect);
      return;
    }
    _sub = _mq.listen((topic, d) {
      if (topic.contains('/dmtyping/')) {
        if (d['from'] != mine) {
          setState(() => peerTyping = true);
          _typingOff?.cancel();
          _typingOff = Timer(const Duration(seconds: 4), () {
            if (mounted) setState(() => peerTyping = false);
          });
        }
        return;
      }
      final id = '${d['id'] ?? ''}';
      if (id.isEmpty) return;
      final isNew = !msgs.containsKey(id);
      msgs[id] = d;
      if (isNew && mounted) {
        if (d['from'] != mine) {
          peerTyping = false;
          HapticFeedback.selectionClick();
        }
        setState(() {});
        _save();
        _toEnd();
      }
    });
    _mq.subscribe('${Dm.root}/dm/$pairKey/+');
    _mq.subscribe('${Dm.root}/dmtyping/$pairKey');
  }

  void _save() {
    Dm.cache(pairKey, msgs.values);
    final l = _sorted;
    if (l.isNotEmpty) {
      final last = l.last;
      Dm.upsert((Dm.thread(widget.peer) ?? DmThread(peer: widget.peer, mine: mine, name: widget.name, avatar: widget.avatar)).copy(last: Dm.preview(last), ts: (last['ts'] as num?)?.toInt() ?? 0, unread: false));
    }
  }

  List<Map<String, dynamic>> get _sorted => msgs.values.toList()..sort((a, b) => ((a['ts'] as num?) ?? 0).compareTo((b['ts'] as num?) ?? 0));

  void _toEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _typingOff?.cancel();
    _retry?.cancel();
    _mq.close();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _send(String kind, {String text = '', Map<String, dynamic> data = const {}}) {
    if (!online) {
      toast(context, 'اتصال برقرار نیست؛ چند ثانیه دیگر دوباره امتحان کن.');
      return;
    }
    final m = Dm.build(mine, kind, text: text, data: data);
    Dm.publish(_mq, mine, widget.peer, m);
    msgs['${m['id']}'] = m;
    setState(() {});
    _save();
    _toEnd();
    Store.bump('dm_sent');
  }

  void _onType(String v) {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (online && v.isNotEmpty && now - _lastTyping > 2500) {
      _lastTyping = now;
      _mq.publish('${Dm.root}/dmtyping/$pairKey', {'from': mine, 'ts': now});
    }
  }

  void _sendText() {
    final t = _text.text.trim();
    if (t.isEmpty) return;
    _text.clear();
    _send('text', text: t);
  }

  Future<void> _attach() async {
    final k = await showModalBottomSheet<String>(
      context: context,
      builder: (_) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Text('💎', style: TextStyle(fontSize: 22)), title: const Text('فرستادن یک واژه'), subtitle: const Text('یکی از واژه‌هایی که یاد گرفته‌ای'), onTap: () => Navigator.pop(context, 'word')),
          ListTile(leading: const Text('🎯', style: TextStyle(fontSize: 22)), title: const Text('چالش ۵ واژه‌ای'), subtitle: const Text('ببینیم دوستت چندتا رو می‌داند!'), onTap: () => Navigator.pop(context, 'quiz')),
          ListTile(leading: const Text('📣', style: TextStyle(fontSize: 22)), title: const Text('تلنگر تشویق'), subtitle: const Text('«بیا با هم تمرین کنیم!»'), onTap: () => Navigator.pop(context, 'nudge')),
          ListTile(leading: const Text('📞', style: TextStyle(fontSize: 22)), title: const Text('تماس صوتی/تصویری با تخته'), subtitle: const Text('اتاق دونفره با تخته‌ی هوشمند'), onTap: () => Navigator.pop(context, 'call')),
        ]),
      ),
    );
    if (k == null || !mounted) return;
    final learned = [for (final e in Store.srs.entries) if (e.value.reps > 0 && Vocab.byId.containsKey(e.key)) Vocab.byId[e.key]!];
    final r = Random();
    switch (k) {
      case 'word':
        if (learned.isEmpty) return toast(context, 'هنوز واژه‌ای یاد نگرفته‌ای.');
        final w = await showModalBottomSheet<Word>(
          context: context,
          isScrollControlled: true,
          builder: (_) => _WordPicker(words: learned),
        );
        if (w != null) _send('word', data: {'en': w.en, 'fa': w.fa});
        break;
      case 'quiz':
        final pool = learned.length >= 5 ? learned : Vocab.books.isEmpty ? <Word>[] : Vocab.unit(0, 0);
        if (pool.length < 5) return toast(context, 'برای چالش دست‌کم ۵ واژه لازم است.');
        final pick = ([...pool]..shuffle(r)).take(5).toList();
        _send('quiz', data: {'words': [for (final w in pick) w.en]});
        break;
      case 'nudge':
        _send('nudge', text: 'بیا با هم تمرین کنیم! من امروز ${Store.todayXp} امتیاز گرفتم 🔥');
        break;
      case 'call':
        final room = 'dm-${pairKey.hashCode.abs().toRadixString(36)}${r.nextInt(999)}';
        _send('call', data: {'room': room});
        _openCall(room, host: true);
        break;
    }
  }

  void _openCall(String room, {required bool host}) {
    push(context, ClassRoomPage(room: room, name: dmMyName(), teacher: host, title: 'تماس با ${widget.name}'));
  }

  Widget _bubble(Map<String, dynamic> raw) {
    final m = DmMsg(raw);
    final me = m.from == mine || Dm.myIds.contains(m.from);
    final cs = Theme.of(context).colorScheme;
    Widget body;
    switch (m.kind) {
      case 'word':
        final en = '${m.data['en'] ?? ''}', fa = '${m.data['fa'] ?? ''}';
        body = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          const Text('💎 کارت واژه', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
          Text(en, textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
          Text(fa),
          TextButton.icon(onPressed: () => Voice.say(en), icon: const Icon(Icons.volume_up_rounded, size: 18), label: const Text('بشنو')),
        ]);
        break;
      case 'quiz':
        final ws = [for (final e in (m.data['words'] as List? ?? const [])) if (Vocab.byId.containsKey('$e'.toLowerCase())) Vocab.byId['$e'.toLowerCase()]!];
        body = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          const Text('🎯 چالش ۵ واژه‌ای', style: TextStyle(fontWeight: FontWeight.w900)),
          Text(ws.map((w) => w.en).join(' • '), textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 12)),
          if (!me && ws.isNotEmpty) FilledButton.tonal(onPressed: () => push(context, FlashcardsPage(title: 'چالش ${m.name}', words: ws)), child: const Text('قبول چالش')),
        ]);
        break;
      case 'call':
        final room = '${m.data['room'] ?? ''}';
        final fresh = DateTime.now().millisecondsSinceEpoch - m.ts < 3 * 3600 * 1000;
        body = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(me ? '📞 تماس گرفتی' : '📞 ${m.name} تماس گرفت', style: const TextStyle(fontWeight: FontWeight.w900)),
          if (room.isNotEmpty && fresh) FilledButton.icon(onPressed: () => _openCall(room, host: me), icon: const Icon(Icons.call_rounded), label: Text(me ? 'بازگشت به تماس' : 'پیوستن')),
          if (!fresh) const Text('این تماس تمام شده است', style: TextStyle(fontSize: 12)),
        ]);
        break;
      case 'nudge':
        body = Text('📣 ${m.text}', style: const TextStyle(fontWeight: FontWeight.w700));
        break;
      default:
        body = SelectableText(m.text, style: const TextStyle(fontSize: 15, height: 1.5));
    }
    final t = DateTime.fromMillisecondsSinceEpoch(m.ts);
    return Align(
      alignment: me ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 3, horizontal: 10),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          decoration: BoxDecoration(
            color: me ? kBrand.withAlpha(40) : cs.surfaceContainerHighest,
            borderRadius: BorderRadiusDirectional.only(
              topStart: const Radius.circular(18),
              topEnd: const Radius.circular(18),
              bottomStart: Radius.circular(me ? 4 : 18),
              bottomEnd: Radius.circular(me ? 18 : 4),
            ),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            body,
            const SizedBox(height: 2),
            Text('${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}', style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant)),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = _sorted;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(children: [
          CircleAvatar(child: Text(widget.avatar.isNotEmpty ? widget.avatar : (widget.name.trim().isEmpty ? '?' : widget.name.trim().characters.first))),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(widget.name, overflow: TextOverflow.ellipsis),
              Text(
                peerTyping ? 'در حال نوشتن…' : (connecting ? 'در حال اتصال…' : (online ? 'پیام خصوصی • آنلاین' : 'آفلاین • دوباره تلاش می‌کنیم')),
                style: TextStyle(fontSize: 12, color: peerTyping ? kGood : Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ]),
          ),
        ]),
        actions: [
          IconButton(tooltip: 'تماس', onPressed: () {
            final room = 'dm-${pairKey.hashCode.abs().toRadixString(36)}${Random().nextInt(999)}';
            _send('call', data: {'room': room});
            if (online) _openCall(room, host: true);
          }, icon: const Icon(Icons.videocam_rounded)),
        ],
      ),
      body: Column(children: [
        Expanded(
          child: l.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(30),
                    child: Text('اولین پیام را بفرست 👋\nمی‌توانی واژه، چالش ۵ واژه‌ای یا دعوت به تماس هم بفرستی.', textAlign: TextAlign.center, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, height: 1.7)),
                  ),
                )
              : ListView.builder(controller: _scroll, padding: const EdgeInsets.symmetric(vertical: 10), itemCount: l.length, itemBuilder: (_, i) => _bubble(l[i])),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 4, 6, 6),
            child: Row(children: [
              IconButton(tooltip: 'واژه، چالش، تماس', onPressed: _attach, icon: const Icon(Icons.add_circle_rounded, color: kBrand)),
              Expanded(
                child: TextField(
                  controller: _text,
                  minLines: 1,
                  maxLines: 5,
                  onChanged: _onType,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _sendText(),
                  decoration: InputDecoration(hintText: 'پیام… (انگلیسی بنویسی تمرین هم هست!)', filled: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none), contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10)),
                ),
              ),
              const SizedBox(width: 4),
              IconButton.filled(tooltip: 'بفرست', onPressed: _sendText, icon: const Icon(Icons.send_rounded)),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _WordPicker extends StatefulWidget {
  final List<Word> words;
  const _WordPicker({required this.words});
  @override
  State<_WordPicker> createState() => _WordPickerState();
}

class _WordPickerState extends State<_WordPicker> {
  String q = '';
  @override
  Widget build(BuildContext context) {
    final l = widget.words.where((w) => q.isEmpty || w.en.toLowerCase().contains(q) || w.fa.contains(q)).take(80).toList();
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(autofocus: true, decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'جستجوی واژه'), onChanged: (v) => setState(() => q = v.trim().toLowerCase())),
          ),
          Expanded(
            child: ListView(children: [
              for (final w in l) ListTile(title: Text(w.en, textDirection: TextDirection.ltr, textAlign: TextAlign.right), subtitle: Text(w.fa), onTap: () => Navigator.pop(context, w)),
            ]),
          ),
        ]),
      ),
    );
  }
}
