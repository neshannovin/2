import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:pocketbase/pocketbase.dart';
import '../core/applog.dart';
import '../core/cloud.dart';
import '../core/store.dart';
import 'uni_state.dart';

// =====================================================================
//  Shavix 5.0 – meeting other travellers (PocketBase, see
//  server/pb_hooks/shavix_worlds.pb.js). Everything is optional: without
//  an account (guest) or when the server has no «worlds» routes yet, the
//  worlds still work – only the social layer shows a friendly notice.
//  No fake people are ever shown.
// =====================================================================

class SocialError implements Exception {
  final String fa;
  SocialError(this.fa);
  @override
  String toString() => fa;
}

Map<String, dynamic> _m(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
int _i(dynamic v) => v is num ? v.toInt() : (int.tryParse('$v') ?? 0);
String _s(dynamic v) => v == null ? '' : '$v';
List<String> _ls(dynamic v) => v is List ? [for (final e in v) '$e'] : <String>[];

class Traveller {
  final String user, name, username, avatar, world, status;
  final int level, spot, wxp;
  final bool mentor;
  Traveller(Map<String, dynamic> j)
      : user = _s(j['user']),
        name = _s(j['name']).isEmpty ? 'مسافر' : _s(j['name']),
        username = _s(j['username']),
        avatar = _s(j['avatar']).isEmpty ? '🚀' : _s(j['avatar']),
        world = _s(j['world']),
        status = _s(j['status']),
        level = _i(j['level']),
        spot = _i(j['spot']),
        wxp = _i(j['wxp']),
        mentor = j['mentor'] == true;
  String get levelName => Store.levelName(level);
}

class WorldReq {
  final String id, from, to, fromName, fromAvatar, toName, kind, world, status, note, room;
  final Map<String, dynamic> payload;
  final DateTime created;
  WorldReq(Map<String, dynamic> j)
      : id = _s(j['id']),
        from = _s(j['from']),
        to = _s(j['to']),
        fromName = _s(j['from_name']),
        fromAvatar = _s(j['from_avatar']).isEmpty ? '🚀' : _s(j['from_avatar']),
        toName = _s(j['to_name']),
        kind = _s(j['kind']),
        world = _s(j['world']),
        status = _s(j['status']),
        note = _s(j['note']),
        room = _s(j['room']),
        payload = _m(j['payload']),
        created = DateTime.tryParse(_s(j['created']).replaceFirst(' ', 'T')) ?? DateTime.now();
  bool get mine => from == Cloud.userId;
  String get otherId => mine ? to : from;
  String get otherName => mine ? toName : fromName;
  Map<String, dynamic> get scores => _m(payload['scores']);
  int get seed => _i(payload['seed']);

  String get kindFa => const {
        'chat': 'درخواست گفتگو',
        'study': 'دعوت به مطالعه‌ی مشترک',
        'duel': 'دعوت به دوئل',
        'wave': 'دست تکان داد 👋',
        'friend': 'درخواست دوستی',
      }[kind] ??
      kind;
}

class WorldRoom {
  final String id, world, kind, title, host, hostName, status;
  final List<String> members;
  final Map<String, dynamic> names;
  final int max;
  final bool englishOnly;
  final DateTime? endsAt;
  final List<Map<String, dynamic>> chest;
  WorldRoom(Map<String, dynamic> j)
      : id = _s(j['id']),
        world = _s(j['world']),
        kind = _s(j['kind']),
        title = _s(j['title']),
        host = _s(j['host']),
        hostName = _s(j['host_name']),
        status = _s(j['status']),
        members = _ls(j['members']),
        names = _m(j['names']),
        max = _i(j['max']) == 0 ? 6 : _i(j['max']),
        englishOnly = j['english_only'] == true,
        endsAt = _s(j['ends_at']).isEmpty ? null : DateTime.tryParse(_s(j['ends_at']).replaceFirst(' ', 'T'))?.toLocal(),
        chest = [for (final e in (j['chest'] is List ? j['chest'] as List : const [])) _m(e)];
  bool get amIn => members.contains(Cloud.userId);
  bool get open => status == 'open';
  String get kindFa => const {'pod': 'اتاق مطالعه', 'watch': 'تماشای گروهی', 'team': 'تیم بازی', 'dm': 'گفتگوی دونفره', 'beacon': 'فانوس سؤال'}[kind] ?? kind;
  String get emoji => const {'pod': '📚', 'watch': '🍿', 'team': '🎮', 'dm': '💬', 'beacon': '✋'}[kind] ?? '🏠';
}

class WorldMsg {
  final String id, room, user, name, avatar, kind, text;
  final bool mentor;
  final DateTime created;
  WorldMsg(Map<String, dynamic> j)
      : id = _s(j['id']),
        room = _s(j['room']),
        user = _s(j['user']),
        name = _s(j['name']),
        avatar = _s(j['avatar']).isEmpty ? '🚀' : _s(j['avatar']),
        kind = _s(j['kind']).isEmpty ? 'text' : _s(j['kind']),
        text = _s(j['text']),
        mentor = j['mentor'] == true,
        created = DateTime.tryParse(_s(j['created']).replaceFirst(' ', 'T'))?.toLocal() ?? DateTime.now();
  bool get mine => user == Cloud.userId;
}

class WorldNote {
  final String id, world, user, name, avatar, text;
  final int spot, likes;
  final bool liked;
  final DateTime created;
  WorldNote(Map<String, dynamic> j)
      : id = _s(j['id']),
        world = _s(j['world']),
        user = _s(j['user']),
        name = _s(j['name']),
        avatar = _s(j['avatar']).isEmpty ? '🚀' : _s(j['avatar']),
        text = _s(j['text']),
        spot = _i(j['spot']),
        likes = _i(j['likes']),
        liked = _ls(j['liked']).contains(Cloud.userId),
        created = DateTime.tryParse(_s(j['created']).replaceFirst(' ', 'T'))?.toLocal() ?? DateTime.now();
}

class Governor {
  final String user, name, avatar;
  final int wxp;
  Governor(Map<String, dynamic> j)
      : user = _s(j['user']),
        name = _s(j['name']),
        avatar = _s(j['avatar']).isEmpty ? '👑' : _s(j['avatar']),
        wxp = _i(j['wxp']);
}

typedef SocialUnsub = Future<void> Function();

class Social {
  static bool get online => Cloud.ready && Cloud.signedIn;
  static PocketBase get _pb => Cloud.pb;
  static String get me => Cloud.userId;

  /// live travellers per world + governors (refreshed every ~60 s by the home)
  static final ValueNotifier<Map<String, int>> counts = ValueNotifier<Map<String, int>>(const {});
  static final ValueNotifier<Map<String, Governor>> governors = ValueNotifier<Map<String, Governor>>(const {});

  /// pending requests to me
  static final ValueNotifier<List<WorldReq>> inbox = ValueNotifier<List<WorldReq>>(const []);

  /// false once the server answered 404 for the worlds routes
  static bool serverReady = true;

  static String errorFa(Object e) {
    if (e is SocialError) return e.fa;
    if (e is ClientException) {
      final r = e.response;
      final msg = '${r['message'] ?? ''}'.trim();
      const map = {
        'english_only': 'در این اتاق فقط انگلیسی بنویس 🙂',
        'slow_mode': 'کمی آهسته‌تر؛ یک لحظه صبر کن.',
        'too_many_requests': 'درخواست‌های زیادی فرستاده‌ای؛ کمی بعد دوباره تلاش کن.',
        'too_many_notes': 'امروز به اندازه‌ی کافی کپسول گذاشته‌ای ✨',
        'room_full': 'این اتاق پر است.',
        'room_closed': 'این اتاق بسته شده است.',
        'private_room': 'این گفتگو خصوصی است.',
        'not_member': 'اول به اتاق بپیوند.',
        'not_pending': 'این درخواست قبلاً پاسخ داده شده.',
        'user_not_found': 'این مسافر پیدا نشد.',
        'empty': 'متن خالی است.',
        'bad_target': 'نمی‌شود به خودت درخواست بدهی 🙂',
      };
      if (map.containsKey(msg)) return map[msg]!;
      if (e.statusCode == 404 && '${e.url ?? ''}'.contains('/api/shavix/world')) {
        serverReady = false;
        return 'بخش هم‌سفرها هنوز روی سرور فعال نشده (فایل‌های server/ نسخه‌ی ۵ را نصب کنید).';
      }
      if (e.statusCode == 0) return 'اتصال به سرور برقرار نشد.';
      if (e.statusCode == 403) return 'اجازه‌ی این کار را نداری.';
    }
    return Cloud.errorFa(e);
  }

  static Future<T> _guard<T>(Future<T> Function() f, {int seconds = 15}) async {
    if (!online) throw SocialError('برای دیدن و پیدا کردن هم‌سفرها وارد حساب شو (مهمان‌ها فقط جهان‌ها را می‌بینند).');
    try {
      return await f().timeout(Duration(seconds: seconds));
    } catch (e) {
      if (e is SocialError) rethrow;
      AppLog.w('social: $e');
      throw SocialError(errorFa(e));
    }
  }

  static Future<Map<String, dynamic>> _send(String path, {String method = 'POST', Map<String, dynamic> body = const {}}) async {
    final res = await _pb.send(path, method: method, body: body);
    return _m(res);
  }

  // ------------------------------------------------------------ presence
  static Timer? _beat;
  static String _world = '';
  static int _spot = 0;
  static String _status = '';

  /// Starts the heartbeat in a world (call again when the camp changes).
  static void enter(String world, {int spot = 0, String status = ''}) {
    _world = world;
    _spot = spot;
    _status = status;
    _beat?.cancel();
    if (!online || !serverReady) return;
    unawaited(_heartbeat());
    _beat = Timer.periodic(const Duration(seconds: 45), (_) => _heartbeat());
  }

  static void move(int spot, {String status = ''}) {
    if (spot == _spot && status == _status) return;
    _spot = spot;
    _status = status;
    unawaited(_heartbeat());
  }

  static void leave() {
    _beat?.cancel();
    _beat = null;
    _world = '';
    if (online && serverReady) unawaited(_heartbeat());
  }

  static Future<void> _heartbeat() async {
    if (!online || !serverReady) return;
    try {
      await _send('/api/shavix/world/presence', body: {
        'world': _world,
        'spot': _spot,
        'status': _status,
        'avatar': Store.avatar,
        'level': Store.level,
        'wxp': _world.isEmpty ? 0 : Uni.worldXp(_world),
        'week': Uni.week,
        'hidden': Uni.invisible,
      }).timeout(const Duration(seconds: 12));
    } catch (e) {
      errorFa(e);
      AppLog.w('presence: $e');
    }
  }

  static Future<List<Traveller>> here(String world) => _guard(() async {
        final r = await _send('/api/shavix/world/here/$world', method: 'GET');
        final blocked = Uni.blocked;
        return [
          for (final j in (r['items'] is List ? r['items'] as List : const []))
            if (!blocked.contains(_s(_m(j)['user']))) Traveller(_m(j)),
        ];
      });

  static Future<void> refreshStats() async {
    if (!online || !serverReady) return;
    try {
      final r = await _send('/api/shavix/world/stats', method: 'GET').timeout(const Duration(seconds: 12));
      final c = _m(r['counts']);
      counts.value = {for (final k in c.keys) k: _i(c[k])};
      final g = _m(r['governors']);
      governors.value = {for (final k in g.keys) k: Governor(_m(g[k]))};
    } catch (e) {
      errorFa(e);
    }
  }

  /// Where are my friends right now? (last 10 minutes)
  static Future<Map<String, Traveller>> whereIs(List<String> ids) => _guard(() async {
        if (ids.isEmpty) return <String, Traveller>{};
        final some = ids.take(25).toList();
        final params = <String, dynamic>{for (var i = 0; i < some.length; i++) 'u$i': some[i], 't': DateTime.now().toUtc().subtract(const Duration(minutes: 10))};
        final expr = '(${[for (var i = 0; i < some.length; i++) 'user = {:u$i}'].join(' || ')}) && updated >= {:t}';
        final res = await _pb.collection('world_presence').getList(page: 1, perPage: 50, filter: _pb.filter(expr, params), skipTotal: true);
        return {for (final r in res.items) _s(r.toJson()['user']): Traveller(r.toJson())};
      });

  // ------------------------------------------------------------ requests
  static Future<String> request(String to, String kind, String world, {String note = '', Map<String, dynamic>? payload}) => _guard(() async {
        final r = await _send('/api/shavix/world/request', body: {'to': to, 'kind': kind, 'world': world, 'note': note, 'avatar': Store.avatar, if (payload != null) 'payload': payload});
        return _s(r['id']);
      });

  static Future<Map<String, dynamic>> respond(String id, bool accept) => _guard(() => _send('/api/shavix/world/requests/$id/respond', body: {'accept': accept}));
  static Future<void> cancel(String id) => _guard(() => _send('/api/shavix/world/requests/$id/cancel'));
  static Future<Map<String, dynamic>> score(String id, int score) => _guard(() => _send('/api/shavix/world/requests/$id/score', body: {'score': score}));

  static Future<List<WorldReq>> requests({bool onlyPendingToMe = false}) => _guard(() async {
        final f = onlyPendingToMe ? _pb.filter('to = {:m} && status = "pending"', {'m': me}) : _pb.filter('(from = {:m} || to = {:m}) && created >= {:t}', {'m': me, 't': DateTime.now().toUtc().subtract(const Duration(days: 14))});
        final res = await _pb.collection('world_requests').getList(page: 1, perPage: 100, filter: f, sort: '-created', skipTotal: true);
        final blocked = Uni.blocked;
        return [for (final r in res.items) WorldReq(r.toJson())].where((q) => !blocked.contains(q.otherId)).toList();
      });

  static Future<void> refreshInbox() async {
    if (!online || !serverReady) return;
    try {
      inbox.value = await requests(onlyPendingToMe: true);
    } catch (_) {}
  }

  static SocialUnsub? _inboxSub;
  static Future<void> watchInbox() async {
    if (!online || !serverReady || _inboxSub != null) return;
    try {
      final u = await _pb.collection('world_requests').subscribe('*', (e) => refreshInbox(), filter: _pb.filter('to = {:m}', {'m': me})).timeout(const Duration(seconds: 12));
      _inboxSub = u;
    } catch (e) {
      AppLog.w('inbox sub: $e');
    }
  }

  static Future<void> unwatchInbox() async {
    final u = _inboxSub;
    _inboxSub = null;
    if (u != null) {
      try {
        await u();
      } catch (_) {}
    }
  }

  // ------------------------------------------------------------ rooms
  static Future<List<WorldRoom>> rooms(String world) => _guard(() async {
        final res = await _pb.collection('world_rooms').getList(page: 1, perPage: 50, filter: _pb.filter('world = {:w} && status = "open" && kind != "dm" && kind != "beacon"', {'w': world}), sort: '-created', skipTotal: true);
        final now = DateTime.now();
        return [for (final r in res.items) WorldRoom(r.toJson())].where((r) => r.endsAt == null || r.endsAt!.isAfter(now) || r.amIn).toList();
      });

  static Future<List<WorldRoom>> myChats() => _guard(() async {
        final res = await _pb.collection('world_rooms').getList(page: 1, perPage: 50, filter: _pb.filter('kind = "dm" && members ?= {:m}', {'m': me}), sort: '-updated', skipTotal: true);
        final blocked = Uni.blocked;
        return [for (final r in res.items) WorldRoom(r.toJson())].where((r) => !r.members.any(blocked.contains)).toList();
      });

  static Future<WorldRoom> room(String id) => _guard(() async => WorldRoom((await _pb.collection('world_rooms').getOne(id)).toJson()));

  static Future<String> createRoom(String world, String kind, String title, {bool englishOnly = false, int minutes = 25, int max = 6}) => _guard(() async {
        final r = await _send('/api/shavix/world/rooms', body: {'world': world, 'kind': kind, 'title': title, 'english_only': englishOnly, 'minutes': minutes, 'max': max});
        return _s(r['id']);
      });

  static Future<void> join(String id) => _guard(() => _send('/api/shavix/world/rooms/$id/join'));
  static Future<void> leaveRoom(String id) => _guard(() => _send('/api/shavix/world/rooms/$id/leave'));
  static Future<List<Map<String, dynamic>>> addToChest(String id, String en, String fa) => _guard(() async {
        final r = await _send('/api/shavix/world/rooms/$id/chest', body: {'en': en, 'fa': fa});
        return [for (final e in (r['chest'] is List ? r['chest'] as List : const [])) _m(e)];
      });

  static Future<String> beacon(String world) => _guard(() async => _s((await _send('/api/shavix/world/beacon/$world'))['id']));

  // ------------------------------------------------------------ messages
  static Future<List<WorldMsg>> messages(String room, {int perPage = 60}) => _guard(() async {
        final res = await _pb.collection('world_messages').getList(page: 1, perPage: perPage, filter: _pb.filter('room = {:r}', {'r': room}), sort: '-created', skipTotal: true);
        final blocked = Uni.blocked;
        return [for (final r in res.items.reversed) WorldMsg(r.toJson())].where((m) => !blocked.contains(m.user)).toList();
      });

  static Future<void> send(String room, String text, {String kind = 'text', String replyTo = ''}) => _guard(() async {
        await _pb.collection('world_messages').create(body: {'room': room, 'user': me, 'text': text, 'kind': kind, 'reply_to': replyTo});
      });

  static Future<void> deleteMsg(String id) => _guard(() => _pb.collection('world_messages').delete(id));

  static Future<SocialUnsub?> subscribeRoom(String room, void Function(String action, WorldMsg m) onEvent) async {
    if (!online) return null;
    try {
      return await _pb.collection('world_messages').subscribe('*', (e) {
        final r = e.record;
        if (r == null) return;
        final m = WorldMsg(r.toJson());
        if (Uni.blocked.contains(m.user)) return;
        onEvent(e.action, m);
      }, filter: _pb.filter('room = {:r}', {'r': room})).timeout(const Duration(seconds: 12));
    } catch (e) {
      AppLog.w('room sub: $e');
      return null;
    }
  }

  // ------------------------------------------------------------ notes
  static Future<List<WorldNote>> notes(String world) => _guard(() async {
        final res = await _pb.collection('world_notes').getList(page: 1, perPage: 40, filter: _pb.filter('world = {:w}', {'w': world}), sort: '-likes,-created', skipTotal: true);
        final blocked = Uni.blocked;
        return [for (final r in res.items) WorldNote(r.toJson())].where((n) => !blocked.contains(n.user)).toList();
      });

  static Future<void> addNote(String world, int spot, String text) => _guard(() => _send('/api/shavix/world/notes', body: {'world': world, 'spot': spot, 'text': text}));
  static Future<void> likeNote(String id) => _guard(() => _send('/api/shavix/world/notes/$id/like'));

  // ------------------------------------------------------------ safety
  static Future<void> report(String target, String reason, {String context = ''}) => _guard(() => _send('/api/shavix/world/report', body: {'target': target, 'reason': reason, 'context': context}));
}
