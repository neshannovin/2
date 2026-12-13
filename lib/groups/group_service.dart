import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:pocketbase/pocketbase.dart';
import '../core/applog.dart';
import '../core/cloud.dart';
import '../core/store.dart';

// =====================================================================
//  Shavix 4.2 – «کلاس‌ها» (classes like Telegram groups, on PocketBase)
//   SxClass / SxMsg / SxRequest   typed views of the records
//   Groups                         API + realtime + offline cache
//  Everything that changes membership goes through the server routes in
//  server/pb_hooks/shavix_classes.pb.js (the API rules alone are narrow).
//  Caches use «__grp_*» keys → device-only (never uploaded to user_data).
// =====================================================================

String _s(dynamic v, [String d = '']) => v == null ? d : '$v';
bool _b(dynamic v) => v == true;
int _i(dynamic v) => v is num ? v.toInt() : (int.tryParse('$v') ?? 0);
List<String> _ls(dynamic v) => v is List ? v.map((e) => '$e').where((e) => e.isNotEmpty).toList() : (v is String && v.isNotEmpty ? [v] : <String>[]);
Map<String, dynamic> _m(dynamic v) {
  if (v is Map) return Map<String, dynamic>.from(v);
  if (v is String && v.isNotEmpty) {
    try {
      final d = jsonDecode(v);
      if (d is Map) return Map<String, dynamic>.from(d);
    } catch (_) {}
  }
  return <String, dynamic>{};
}

DateTime? _dt(dynamic v) {
  final s = _s(v);
  if (s.isEmpty) return null;
  return DateTime.tryParse(s)?.toLocal();
}

class SxClass {
  final Map<String, dynamic> raw;
  SxClass(this.raw);

  String get id => _s(raw['id']);
  String get name => _s(raw['name'], 'کلاس');
  String get handle => _s(raw['handle']);
  String get description => _s(raw['description']);
  String get emoji => _s(raw['emoji']).isEmpty ? '🎓' : _s(raw['emoji']);
  String get teacherId => _s(raw['teacher']);
  String get teacherName => _s(raw['teacher_name'], 'استاد');
  List<String> get members => _ls(raw['members']);
  List<String> get muted => _ls(raw['muted']);
  bool get allowChat => _b(raw['allow_chat']);
  bool get allowFiles => _b(raw['allow_files']);
  bool get allowReactions => _b(raw['allow_reactions']);
  bool get englishOnly => _b(raw['english_only']);
  String get joinMode => _s(raw['join_mode'], 'request');
  int get slowMode => _i(raw['slow_mode']);
  DateTime? get liveAt => _dt(raw['live_at']);
  DateTime? get nextSession => _dt(raw['next_session']);
  String get nextTopic => _s(raw['next_topic']);
  DateTime? get lastAt => _dt(raw['last_at']);
  String get lastPreview => _s(raw['last_preview']);

  bool get iAmTeacher => teacherId.isNotEmpty && teacherId == Cloud.userId;
  bool get iAmMuted => muted.contains(Cloud.userId);

  /// Students may write when the teacher allows it and they are not muted.
  bool get canWrite => iAmTeacher || (allowChat && !iAmMuted);
  bool get canSendFiles => iAmTeacher || (allowChat && allowFiles && !iAmMuted);
  bool get canReact => iAmTeacher || allowReactions;

  /// Live class session is considered running for 3 hours after it started.
  bool get liveNow {
    final l = liveAt;
    return l != null && DateTime.now().difference(l).inMinutes < 180;
  }

  /// MQTT room of the existing live class system (letters, digits, «-»).
  String get liveRoom => 'c-${id.toLowerCase()}';

  int get unread {
    final l = lastAt;
    if (l == null) return 0;
    final seen = Store.p.raw.getInt('__grp_seen_$id') ?? 0;
    return l.millisecondsSinceEpoch > seen + 1000 ? 1 : 0;
  }
}

class SxMsg {
  final Map<String, dynamic> raw;
  SxMsg(this.raw);
  RecordModel? _rec;
  RecordModel get record => _rec ??= RecordModel.fromJson(raw);

  String get id => _s(raw['id']);
  String get classId => _s(raw['class']);
  String get senderId => _s(raw['sender']);
  String get senderName => _s(raw['sender_name'], 'کاربر');
  String get senderAvatar => _s(raw['sender_avatar']);
  bool get fromTeacher => _s(raw['sender_role']) == 'teacher';
  String get kind => _s(raw['kind'], 'text');
  String get text => _s(raw['text']);
  String get file => raw['file'] is List ? ((raw['file'] as List).isEmpty ? '' : '${(raw['file'] as List).first}') : _s(raw['file']);
  String get fileName => _s(raw['file_name'], file);
  int get fileSize => _i(raw['file_size']);
  String get mime => _s(raw['mime']);
  Map<String, dynamic> get payload => _m(raw['payload']);
  Map<String, dynamic> get reactions => _m(raw['reactions']);
  Map<String, dynamic> get votes => _m(raw['votes']);
  bool get pinned => _b(raw['pinned']);
  bool get edited => _b(raw['edited']);
  String get replyTo => _s(raw['reply_to']);
  String get replyPreview => _s(raw['reply_preview']);
  DateTime get created => _dt(raw['created']) ?? DateTime.now();
  bool get mine => senderId.isNotEmpty && senderId == Cloud.userId;
  bool get pending => raw['__pending'] == true;
  bool get failed => raw['__failed'] == true;

  /// Short text used for reply quotes and notifications.
  String get preview {
    switch (kind) {
      case 'image':
        return '🖼 عکس${text.isEmpty ? '' : ': $text'}';
      case 'video':
        return '🎬 ویدیو${text.isEmpty ? '' : ': $text'}';
      case 'file':
        return '📎 $fileName';
      case 'audio':
        return '🎙 پیام صوتی';
      case 'lesson':
        return '📚 ${_s(payload['title'])}';
      case 'assignment':
        return '📝 تکلیف: ${_s(_m(payload['asg'])['title'])}';
      case 'poll':
        return '📊 ${_s(payload['q'])}';
      case 'word':
        return '💎 ${_s(payload['en'])}';
      case 'fix':
        return '✍️ ${_s(payload['fixed'])}';
      case 'chain':
        return '🔗 ${_s(payload['title'])}';
      case 'echo':
        return '🎤 ${_s(payload['sentence'])}';
      case 'dictation':
        return '🎧 دیکته‌ی کلاسی';
      case 'live':
        return '🔴 کلاس زنده';
      case 'schedule':
        return '🗓 ${_s(payload['topic'])}';
    }
    return text;
  }
}

class SxRequest {
  final Map<String, dynamic> raw;
  SxRequest(this.raw);
  String get id => _s(raw['id']);
  String get classId => _s(raw['class']);
  String get userId => _s(raw['user']);
  String get by => _s(raw['by']);
  bool get isInvite => _s(raw['kind']) == 'invite';
  String get status => _s(raw['status']);
  String get note => _s(raw['note']);
  String get userName => _s(raw['user_name'], 'دانش‌آموز');
  String get username => _s(raw['user_username']);
  String get className => _s(raw['class_name'], 'کلاس');
  String get classHandle => _s(raw['class_handle']);
  String get teacherName => _s(raw['teacher_name'], 'استاد');
  DateTime get created => _dt(raw['created']) ?? DateTime.now();

  /// Something I must answer (invite to me, or a request to my class).
  bool get forMe => isInvite ? userId == Cloud.userId : by != Cloud.userId;
}

typedef GroupUnsub = Future<void> Function();

class GroupError implements Exception {
  final String fa;
  GroupError(this.fa);
  @override
  String toString() => fa;
}

class Groups {
  static PocketBase get pb => Cloud.pb;
  static bool get ready => Cloud.ready && Cloud.signedIn;

  static final ValueNotifier<List<SxClass>> classes = ValueNotifier<List<SxClass>>(const []);
  static final ValueNotifier<List<SxRequest>> requests = ValueNotifier<List<SxRequest>>(const []);
  static final ValueNotifier<bool> loading = ValueNotifier<bool>(false);
  static bool _cacheLoaded = false;
  static Future<bool>? _refreshing;

  static int get badge {
    var n = requests.value.where((r) => r.forMe).length;
    for (final c in classes.value) {
      n += c.unread;
    }
    return n;
  }

  static SxClass? byId(String id) {
    for (final c in classes.value) {
      if (c.id == id) return c;
    }
    return null;
  }

  // ------------------------------------------------------------ cache
  static void loadCache() {
    if (_cacheLoaded) return;
    _cacheLoaded = true;
    try {
      final raw = Store.p.raw.getString('__grp_classes');
      if (raw != null && raw.isNotEmpty) {
        final l = jsonDecode(raw);
        if (l is List) classes.value = [for (final e in l) SxClass(_m(e))];
      }
    } catch (_) {}
  }

  static void _saveCache() {
    try {
      Store.p.raw.setString('__grp_classes', jsonEncode([for (final c in classes.value) c.raw]));
    } catch (_) {}
  }

  static List<SxMsg> cachedMessages(String classId) {
    try {
      final raw = Store.p.raw.getString('__grp_msgs_$classId');
      if (raw == null || raw.isEmpty) return const [];
      final l = jsonDecode(raw);
      if (l is List) return [for (final e in l) SxMsg(_m(e))];
    } catch (_) {}
    return const [];
  }

  static void cacheMessages(String classId, List<SxMsg> msgs) {
    final keep = msgs.where((m) => !m.pending && !m.failed && !m.id.startsWith('tmp_')).toList();
    final tail = keep.length > 60 ? keep.sublist(keep.length - 60) : keep;
    try {
      Store.p.raw.setString('__grp_msgs_$classId', jsonEncode([for (final m in tail) m.raw]));
    } catch (_) {}
  }

  static void markSeen(String classId) {
    Store.p.raw.setInt('__grp_seen_$classId', DateTime.now().millisecondsSinceEpoch);
    classes.value = List<SxClass>.from(classes.value);
  }

  /// Clears this device's class caches (sign-out).
  static Future<void> clearCache() async {
    for (final k in Store.p.raw.getKeys().where((k) => k.startsWith('__grp_')).toList()) {
      await Store.p.raw.remove(k);
    }
    classes.value = const [];
    requests.value = const [];
    _cacheLoaded = false;
  }

  // ------------------------------------------------------------ errors
  static String errorFa(Object e) {
    if (e is GroupError) return e.fa;
    if (e is CloudError) return e.fa;
    if (e is TimeoutException) return 'سرور پاسخ نداد؛ اینترنت را بررسی کن.';
    if (e is ClientException) {
      final msg = '${e.response['message'] ?? ''}';
      const map = <String, String>{
        'muted': 'استاد تو را در این کلاس بی‌صدا کرده است.',
        'chat_closed': 'استاد گفتگوی دانش‌آموزان را بسته است.',
        'files_closed': 'ارسال فایل در این کلاس بسته است.',
        'english_only': '🇬🇧 این کلاس «فقط انگلیسی» است؛ جمله‌ات را انگلیسی بنویس.',
        'slow_mode': 'حالت آرام فعال است؛ کمی صبر کن و دوباره بفرست.',
        'not_member': 'عضو این کلاس نیستی.',
        'class_closed': 'این کلاس درخواست عضویت نمی‌پذیرد؛ استاد باید دعوتت کند.',
        'teachers_only': 'این کار فقط برای حساب استاد است.',
        'teacher_only': 'این کار فقط برای استاد کلاس است.',
        'teacher_only_kind': 'این نوع پیام فقط از طرف استاد ارسال می‌شود.',
        'reactions_closed': 'واکنش در این کلاس بسته است.',
        'poll_closed': 'نظرسنجی بسته شده است.',
        'you_are_teacher': 'تو استاد همین کلاس هستی.',
        'user_not_found': 'کاربر پیدا نشد.',
        'class_not_found': 'کلاس پیدا نشد.',
        'not_pending': 'این درخواست قبلاً پاسخ داده شده.',
        'file_required': 'فایل انتخاب نشده است.',
        'empty': 'پیام خالی است.',
      };
      if (map.containsKey(msg)) return map[msg]!;
      if (msg.startsWith('field_locked')) return 'اجازه‌ی تغییر این بخش را نداری.';
      final data = e.response['data'];
      if (data is Map && data['handle'] is Map) {
        final code = '${(data['handle'] as Map)['code']}';
        if (code.contains('unique')) return 'این شناسه‌ی کلاس قبلاً گرفته شده؛ یکی دیگر انتخاب کن.';
        return 'شناسه‌ی کلاس فقط حروف کوچک انگلیسی، عدد و _ (۴ تا ۲۴ حرف، شروع با حرف).';
      }
      if (data is Map && data['username'] is Map) return 'این نام کاربری گرفته شده یا نامعتبر است (a-z، 0-9، _).';
      if (e.statusCode == 404 && '${e.url ?? ''}'.contains('/api/shavix/')) return 'سرور هنوز برای کلاس‌ها به‌روز نشده (pb_hooks نصب نشده).';
      if (e.statusCode == 404) return 'پیدا نشد (شاید حذف شده).';
      if (e.statusCode == 403) return 'اجازه‌ی این کار را نداری.';
    }
    return Cloud.errorFa(e);
  }

  static Future<T> _guard<T>(Future<T> Function() f, {int seconds = 20}) async {
    if (!ready) throw GroupError('برای کلاس‌ها ابتدا وارد حساب شو.');
    try {
      return await f().timeout(Duration(seconds: seconds));
    } catch (e) {
      if (e is GroupError) rethrow;
      throw GroupError(errorFa(e));
    }
  }

  static Future<Map<String, dynamic>> _send(String path, {String method = 'POST', Map<String, dynamic> body = const {}, Map<String, dynamic> query = const {}}) async {
    final res = await pb.send(path, method: method, body: body, query: query);
    return _m(res);
  }

  // ------------------------------------------------------------ classes & requests
  /// Fetches my classes + pending invites / join requests (joined calls).
  static Future<bool> refresh() {
    if (!ready) return Future.value(false);
    return _refreshing ??= _refresh().whenComplete(() => _refreshing = null);
  }

  static Future<bool> _refresh() async {
    loading.value = true;
    try {
      final res = await Future.wait([
        pb.collection('classes').getFullList(sort: '-last_at,-created', batch: 200).timeout(const Duration(seconds: 15)),
        pb.collection('class_requests').getFullList(filter: 'status = "pending"', sort: '-created', batch: 200).timeout(const Duration(seconds: 15)),
      ]);
      classes.value = [for (final r in res[0]) SxClass(r.toJson())];
      requests.value = [for (final r in res[1]) SxRequest(r.toJson())];
      _saveCache();
      return true;
    } catch (e) {
      AppLog.w('groups refresh: $e');
      return false;
    } finally {
      loading.value = false;
    }
  }

  static Future<SxClass> create({
    required String name,
    required String handle,
    String description = '',
    String emoji = '🎓',
    bool allowChat = true,
    bool allowFiles = true,
    bool allowReactions = true,
    bool englishOnly = false,
    String joinMode = 'request',
  }) =>
      _guard(() async {
        final r = await pb.collection('classes').create(body: {
          'name': name.trim(),
          'handle': handle.trim().toLowerCase().replaceAll('@', ''),
          'description': description.trim(),
          'emoji': emoji,
          'teacher': Cloud.userId,
          'allow_chat': allowChat,
          'allow_files': allowFiles,
          'allow_reactions': allowReactions,
          'english_only': englishOnly,
          'join_mode': joinMode,
          'slow_mode': 0,
        });
        final c = SxClass(r.toJson());
        classes.value = [c, ...classes.value];
        _saveCache();
        return c;
      });

  static Future<SxClass> updateClass(String id, Map<String, dynamic> body) => _guard(() async {
        final r = await pb.collection('classes').update(id, body: body);
        final c = SxClass(r.toJson());
        classes.value = [for (final x in classes.value) x.id == id ? c : x];
        _saveCache();
        return c;
      });

  static Future<void> deleteClass(String id) => _guard(() async {
        await pb.collection('classes').delete(id);
        classes.value = classes.value.where((c) => c.id != id).toList();
        _saveCache();
      });

  static Future<SxClass?> fetchClass(String id) async {
    try {
      final r = await pb.collection('classes').getOne(id).timeout(const Duration(seconds: 12));
      final c = SxClass(r.toJson());
      final known = classes.value.any((x) => x.id == id);
      classes.value = known ? [for (final x in classes.value) x.id == id ? c : x] : [c, ...classes.value];
      _saveCache();
      return c;
    } catch (_) {
      return null;
    }
  }

  static Future<List<Map<String, dynamic>>> findClasses(String q) => _guard(() async {
        final res = await _send('/api/shavix/classes/find', method: 'GET', query: {'q': q.trim()});
        return [for (final e in (res['items'] as List? ?? const [])) _m(e)];
      });

  /// Returns «member» or «pending».
  static Future<String> join(String classId, {String note = ''}) => _guard(() async {
        final res = await _send('/api/shavix/classes/$classId/join', body: {'note': note});
        unawaited(refresh());
        return _s(res['status']);
      });

  static Future<List<Map<String, dynamic>>> searchUsers(String q) => _guard(() async {
        final res = await _send('/api/shavix/users/search', method: 'GET', query: {'q': q.trim()});
        return [for (final e in (res['items'] as List? ?? const [])) _m(e)];
      });

  /// Returns «invited» or «member».
  static Future<String> invite(String classId, String userId) => _guard(() async {
        final res = await _send('/api/shavix/classes/$classId/invite', body: {'user': userId});
        unawaited(refresh());
        return _s(res['status']);
      });

  static Future<void> respond(String requestId, bool accept) => _guard(() async {
        await _send('/api/shavix/requests/$requestId/respond', body: {'accept': accept});
        await refresh();
      });

  static Future<void> cancelRequest(String requestId) => _guard(() async {
        await _send('/api/shavix/requests/$requestId/cancel');
        await refresh();
      });

  static Future<void> memberAction(String classId, String userId, String action) => _guard(() async {
        await _send('/api/shavix/classes/$classId/member', body: {'user': userId, 'action': action});
        await fetchClass(classId);
      });

  static Future<void> leave(String classId) => _guard(() async {
        await _send('/api/shavix/classes/$classId/leave');
        classes.value = classes.value.where((c) => c.id != classId).toList();
        _saveCache();
      });

  static Future<List<Map<String, dynamic>>> members(String classId) => _guard(() async {
        final res = await _send('/api/shavix/classes/$classId/members', method: 'GET');
        return [for (final e in (res['items'] as List? ?? const [])) _m(e)];
      });

  static Future<List<Map<String, dynamic>>> board(String classId) => _guard(() async {
        final res = await _send('/api/shavix/classes/$classId/board', method: 'GET');
        return [for (final e in (res['items'] as List? ?? const [])) _m(e)];
      }, seconds: 30);

  static Future<bool> usernameFree(String u) async {
    try {
      final res = await _send('/api/shavix/me/username-free', method: 'GET', query: {'u': u});
      return res['free'] == true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> setUsername(String u) => _guard(() async {
        final r = await pb.collection('users').update(Cloud.userId, body: {'username': u.trim().toLowerCase().replaceAll('@', '')});
        pb.authStore.save(pb.authStore.token, r);
      });

  // ------------------------------------------------------------ messages
  /// Newest page (ascending order). [before] = created of the oldest shown.
  static Future<List<SxMsg>> messages(String classId, {String? before, int perPage = 40}) => _guard(() async {
        final f = before == null ? pb.filter('class = {:c}', {'c': classId}) : pb.filter('class = {:c} && created < {:b}', {'c': classId, 'b': before});
        final res = await pb.collection('class_messages').getList(page: 1, perPage: perPage, filter: f, sort: '-created', skipTotal: true);
        final l = [for (final r in res.items) SxMsg(r.toJson())];
        return l.reversed.toList();
      });

  static Future<List<SxMsg>> replies(String messageId) => _guard(() async {
        final res = await pb.collection('class_messages').getList(page: 1, perPage: 200, filter: pb.filter('reply_to = {:m}', {'m': messageId}), sort: 'created', skipTotal: true);
        return [for (final r in res.items) SxMsg(r.toJson())];
      });

  static Future<List<SxMsg>> pinned(String classId) => _guard(() async {
        final res = await pb.collection('class_messages').getList(page: 1, perPage: 20, filter: pb.filter('class = {:c} && pinned = true', {'c': classId}), sort: '-created', skipTotal: true);
        return [for (final r in res.items) SxMsg(r.toJson())];
      });

  static Future<SxMsg> send(
    String classId, {
    String kind = 'text',
    String text = '',
    Map<String, dynamic>? payload,
    String? replyTo,
    String replyPreview = '',
    List<int>? bytes,
    String? fileName,
    String? mime,
  }) =>
      _guard(() async {
        final body = <String, dynamic>{
          'class': classId,
          'kind': kind,
          'text': text,
          'sender_avatar': Store.avatar,
          if (payload != null) 'payload': bytes != null ? jsonEncode(payload) : payload,
          if (replyTo != null && replyTo.isNotEmpty) 'reply_to': replyTo,
          if (replyPreview.isNotEmpty) 'reply_preview': replyPreview.length > 280 ? replyPreview.substring(0, 280) : replyPreview,
          if (fileName != null) 'file_name': fileName,
          if (bytes != null) 'file_size': bytes.length,
          if (mime != null) 'mime': mime,
        };
        final files = bytes == null ? <http.MultipartFile>[] : [http.MultipartFile.fromBytes('file', bytes, filename: fileName ?? 'file')];
        final r = await pb.collection('class_messages').create(body: body, files: files);
        return SxMsg(r.toJson());
      }, seconds: bytes == null ? 20 : 180);

  static Future<SxMsg> edit(String id, String text) => _guard(() async => SxMsg((await pb.collection('class_messages').update(id, body: {'text': text})).toJson()));

  static Future<SxMsg> setPayload(String id, Map<String, dynamic> payload) =>
      _guard(() async => SxMsg((await pb.collection('class_messages').update(id, body: {'payload': payload})).toJson()));

  static Future<void> delete(String id) => _guard(() async => pb.collection('class_messages').delete(id));

  static Future<Map<String, dynamic>> react(String id, String emoji) => _guard(() async => _m((await _send('/api/shavix/messages/$id/react', body: {'emoji': emoji}))['reactions']));

  static Future<Map<String, dynamic>> vote(String id, int option) => _guard(() async => _m((await _send('/api/shavix/messages/$id/vote', body: {'option': option}))['votes']));

  static Future<void> pin(String id, bool pinned) => _guard(() async => _send('/api/shavix/messages/$id/pin', body: {'pinned': pinned}));

  /// Realtime: new / changed / deleted messages of one class.
  static Future<GroupUnsub?> subscribe(String classId, void Function(String action, SxMsg m) onEvent) async {
    if (!ready) return null;
    try {
      return await pb.collection('class_messages').subscribe('*', (e) {
        final r = e.record;
        if (r == null) return;
        final m = SxMsg(r.toJson());
        if (m.classId != classId) return;
        onEvent(e.action, m);
      }, filter: pb.filter('class = {:c}', {'c': classId})).timeout(const Duration(seconds: 12));
    } catch (e) {
      AppLog.w('groups realtime: $e');
      return null;
    }
  }

  /// Realtime on my classes list (last message, settings, membership).
  static Future<GroupUnsub?> subscribeClasses(VoidCallback onChange) async {
    if (!ready) return null;
    try {
      return await pb.collection('classes').subscribe('*', (e) => onChange()).timeout(const Duration(seconds: 12));
    } catch (_) {
      return null;
    }
  }

  /// Realtime on one class record (permissions, live state, mute …).
  static Future<GroupUnsub?> subscribeClass(String classId, void Function(SxClass? c) onChange) async {
    if (!ready) return null;
    try {
      return await pb.collection('classes').subscribe(classId, (e) {
        final r = e.record;
        if (e.action == 'delete') {
          onChange(null);
          return;
        }
        if (r == null) return;
        final c = SxClass(r.toJson());
        classes.value = [for (final x in classes.value) x.id == c.id ? c : x];
        onChange(c);
      }).timeout(const Duration(seconds: 12));
    } catch (_) {
      return null;
    }
  }

  // ------------------------------------------------------------ files
  /// One URL per file for the whole app session, so Flutter's image cache
  /// keeps serving it even after the short-lived file token expired.
  static final Map<String, Uri> _stable = {};

  static Future<Uri?> stableUrl(SxMsg m, {String thumb = ''}) async {
    final k = '${m.id}|$thumb';
    final u = _stable[k];
    if (u != null) return u;
    final n = await fileUrl(m, thumb: thumb);
    if (n != null) _stable[k] = n;
    return n;
  }

  static void forgetUrl(SxMsg m) => _stable.removeWhere((k, _) => k.startsWith('${m.id}|'));

  static String? _fileToken;
  static int _fileTokenAt = 0;

  static Future<String> fileToken() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (_fileToken != null && now - _fileTokenAt < 90000) return _fileToken!;
    _fileToken = await pb.files.getToken().timeout(const Duration(seconds: 12));
    _fileTokenAt = now;
    return _fileToken!;
  }

  static Future<Uri?> fileUrl(SxMsg m, {String thumb = '', bool download = false}) async {
    if (m.file.isEmpty) return null;
    try {
      final t = await fileToken();
      final u = pb.files.getURL(m.record, m.file, thumb: thumb.isEmpty ? null : thumb, token: t);
      return download ? u.replace(queryParameters: {...u.queryParameters, 'download': '1'}) : u;
    } catch (e) {
      AppLog.w('file url: $e');
      return null;
    }
  }

  // ------------------------------------------------------------ assignments
  /// Posts an existing teacher assignment (Composer / «ارسال به کلاس») into a class.
  static Future<SxMsg> postAssignment(String classId, Map<String, dynamic> asg) {
    final a = Map<String, dynamic>.from(asg)..remove('targets');
    return send(classId, kind: 'assignment', text: _s(a['note']), payload: {'asg': a});
  }

  /// Students: pulls assignments of all my classes into the existing inbox
  /// (MailboxPage / AssignmentPage keep working) + teacher grades.
  static Future<int> syncAssignments() async {
    if (!ready) return 0;
    try {
      final since = DateTime.now().toUtc().subtract(const Duration(days: 90));
      final msgs = await pb
          .collection('class_messages')
          .getList(page: 1, perPage: 200, filter: pb.filter('kind = "assignment" && created >= {:s}', {'s': since}), sort: '-created', skipTotal: true)
          .timeout(const Duration(seconds: 15));
      final me = Cloud.userId;
      final inbox = Store.inbox;
      final seenMsg = <String>{};
      var added = 0;
      for (final r in msgs.items) {
        final m = SxMsg(r.toJson());
        if (m.senderId == me) continue; // the teacher's own assignment
        final a = _m(m.payload['asg']);
        if (a.isEmpty) continue;
        final id = _s(a['id'], 'c${m.id}');
        a['id'] = id;
        a['class'] = m.classId;
        a['msg'] = m.id;
        a['className'] = byId(m.classId)?.name ?? '';
        seenMsg.add(m.id);
        if (!inbox.containsKey(id)) added++;
        inbox[id] = a;
      }
      final subs = Store.mySubs;
      inbox.removeWhere((k, v) => v is Map && v['msg'] is String && !seenMsg.contains(v['msg']) && !subs.containsKey(k));
      Store.inbox = inbox;
      // grades
      final graded = await pb
          .collection('class_submissions')
          .getList(page: 1, perPage: 200, filter: pb.filter('student = {:u} && graded = true', {'u': me}), sort: '-updated', skipTotal: true)
          .timeout(const Duration(seconds: 15));
      if (graded.items.isNotEmpty) {
        final fb = Store.feedback;
        for (final r in graded.items) {
          final j = r.toJson();
          final aid = _s(j['aid']);
          final f = _m(j['feedback']);
          if (aid.isEmpty || f.isEmpty) continue;
          fb[aid] = {...f, 'aid': aid, 'at': _dt(j['updated'])?.millisecondsSinceEpoch ?? DateTime.now().millisecondsSinceEpoch};
        }
        Store.feedback = fb;
      }
      Store.refresh();
      return added;
    } catch (e) {
      AppLog.w('groups assignments: $e');
      return 0;
    }
  }

  static Future<bool> submitAssignment(Map<String, dynamic> asg, Map<String, dynamic> sub) async {
    if (!ready) return false;
    final msg = _s(asg['msg']), cls = _s(asg['class']);
    if (msg.isEmpty || cls.isEmpty) return false;
    final body = <String, dynamic>{
      'class': cls,
      'message': msg,
      'student': Cloud.userId,
      'aid': _s(asg['id']),
      'title': _s(asg['title']),
      'score': (sub['score'] as num?) ?? 0,
      'total': (sub['total'] as num?) ?? 0,
      'result': sub,
    };
    try {
      await pb.collection('class_submissions').create(body: body).timeout(const Duration(seconds: 40));
      return true;
    } on ClientException catch (e) {
      if (e.statusCode != 400) {
        AppLog.w('submit: $e');
        return false;
      }
      try {
        final old = await pb.collection('class_submissions').getFirstListItem(pb.filter('message = {:m} && student = {:u}', {'m': msg, 'u': Cloud.userId}));
        await pb.collection('class_submissions').update(old.id, body: {'score': body['score'], 'total': body['total'], 'result': sub, 'title': body['title']}).timeout(const Duration(seconds: 40));
        return true;
      } catch (e2) {
        AppLog.w('submit update: $e2');
        return false;
      }
    } catch (e) {
      AppLog.w('submit: $e');
      return false;
    }
  }

  static Future<List<Map<String, dynamic>>> submissions(String messageId) => _guard(() async {
        final res = await pb.collection('class_submissions').getFullList(filter: pb.filter('message = {:m}', {'m': messageId}), sort: '-updated');
        return [for (final r in res) r.toJson()];
      });

  static Future<int> submissionCount(String messageId) async {
    try {
      final res = await pb.collection('class_submissions').getList(page: 1, perPage: 1, filter: pb.filter('message = {:m}', {'m': messageId})).timeout(const Duration(seconds: 10));
      return res.totalItems;
    } catch (_) {
      return -1;
    }
  }

  static Future<void> grade(String submissionId, Map<String, dynamic> feedback) => _guard(() async {
        await pb.collection('class_submissions').update(submissionId, body: {'feedback': feedback, 'graded': true});
      });

  // ------------------------------------------------------------ class words (💎)
  /// Personal deck of words dropped in classes: id → [en, fa, example].
  static Map<String, dynamic> get myWords => Store.jmap('cls_words');

  static bool hasWord(String en) => myWords.containsKey(en.trim().toLowerCase());

  static void addWord(String en, String fa, String ex) {
    final id = en.trim().toLowerCase();
    if (id.isEmpty) return;
    final m = myWords;
    m[id] = [en.trim(), fa.trim(), ex.trim()];
    Store.setJmap('cls_words', m);
    Store.card(id);
    Store.saveSrs();
    Store.refresh();
  }
}
