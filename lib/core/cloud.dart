import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:ui' show AppExitResponse;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:pocketbase/pocketbase.dart';
import 'applog.dart';
import 'prefs.dart';
import 'store.dart';
import '../classroom/sync.dart';
import '../groups/group_service.dart';

// =====================================================================
//  Cloud (Shavix 4.1): PocketBase accounts + progress sync
//   Server: https://api.shavix.xyz
//     users      auth collection (email/password; v5.0: Google sign-in removed),
//                role = student | teacher (set only by the admin)
//     user_data  one row per user: data (JSON), xp, streak
//   • session persisted with AsyncAuthStore on SharedPreferences (pb_auth)
//   • on start: authRefresh; offline → continue with the saved token
//   • after login: pull → merge → push (never replaces more with less)
//   • push: 10 s after the last change, when the app goes to background,
//     before sign-out and before the desktop window closes; failures are
//     retried with back-off. The app keeps working offline.
//   • the account id becomes Store.uid (class roster / assignments)
//   • the teacher role is only trusted when it comes from a server
//     response in this session (login response or a fresh authRefresh)
// =====================================================================

class CloudError implements Exception {
  final String fa;
  CloudError(this.fa);
  @override
  String toString() => fa;
}

class Cloud {
  static const baseUrl = 'https://api.shavix.xyz';
  static const _authKey = 'pb_auth';
  static const _ownerKey = 'cloud_owner'; // account the local data belongs to
  static const _rowKey = 'cloud_row'; // user_data record id
  static const _dirtyKey = 'cloud_dirty';
  static const _pushedKey = 'cloud_pushed_at';
  static const _skipKey = 'auth_skip';
  static const schema = 1;
  static const maxBytes = 4800000; // user_data.data limit is 5 MB

  static PocketBase? _pb;
  static PocketBase get pb => _pb!;

  /// Bumped on every login / logout (UI listens to this).
  static final ValueNotifier<int> state = ValueNotifier<int>(0);

  /// Human readable sync status (Persian).
  static final ValueNotifier<String> status = ValueNotifier<String>('');
  static final ValueNotifier<bool> busy = ValueNotifier<bool>(false);

  /// Hooks run after server data was merged into this device (e.g. reload
  /// in-memory caches of the galaxy theme).
  static final List<VoidCallback> afterMerge = [];

  static String? _serverRole; // role from a server response in THIS session
  static Timer? _debounce, _retry;
  static int _retryStep = 0;
  static Future<bool>? _running;
  static bool _again = false;
  static int _lastPull = 0;

  // ---------------------------------------------------------------- init
  static Future<void> init() async {
    final store = AsyncAuthStore(
      save: (String data) async => Store.p.raw.setString(_authKey, data),
      initial: Store.p.raw.getString(_authKey),
      clear: () async => Store.p.raw.remove(_authKey),
    );
    _pb = PocketBase(baseUrl, authStore: store);
    Prefs.onUserChange = (_) => markDirty();
    WidgetsBinding.instance.addObserver(_Life());
  }

  static bool get ready => _pb != null;
  static bool get signedIn => ready && pb.authStore.token.isNotEmpty && pb.authStore.record != null;
  static String get userId => pb.authStore.record?.id ?? '';
  static String get email => _field(pb.authStore.record, 'email');
  static String get displayName => _field(pb.authStore.record, 'name');
  static String get username => _field(pb.authStore.record, 'username');

  /// True only if the server said so during this session.
  static bool get isTeacher => signedIn && _serverRole == 'teacher';

  static bool get skipped => Store.p.raw.getBool(_skipKey) ?? false;
  static Future<void> setSkipped(bool v) async => Store.p.raw.setBool(_skipKey, v);

  static String _field(RecordModel? r, String k) {
    if (r == null) return '';
    final v = r.toJson()[k];
    return v is String ? v : '';
  }

  static void _takeRole(RecordModel r) {
    final v = r.toJson()['role'];
    _serverRole = (v is String && v.isNotEmpty) ? v : 'student';
  }

  /// Start-up: refresh the saved session. Offline → keep the saved token.
  static Future<void> resume() async {
    if (!signedIn) return;
    try {
      final a = await pb.collection('users').authRefresh().timeout(const Duration(seconds: 8));
      _takeRole(a.record);
      _adoptIdentity(a.record);
      state.value++;
    } on ClientException catch (e) {
      if (e.statusCode == 401 || e.statusCode == 403 || e.statusCode == 404) {
        // token rejected by the server – the SDK clears the store
        pb.authStore.clear();
        status.value = 'نشست حساب تمام شده؛ دوباره وارد شو.';
        state.value++;
      } else {
        status.value = 'آفلاین: با حساب ذخیره‌شده ادامه می‌دهیم.';
      }
    } catch (_) {
      status.value = 'آفلاین: با حساب ذخیره‌شده ادامه می‌دهیم.';
    }
    if (signedIn) unawaited(sync(reason: 'start'));
  }

  /// Fresh role from the server (needs internet).
  static Future<String> fetchRole() async {
    if (!signedIn) throw CloudError('ابتدا وارد حساب شو.');
    try {
      final a = await pb.collection('users').authRefresh().timeout(const Duration(seconds: 12));
      _takeRole(a.record);
      return _serverRole!;
    } catch (e) {
      throw CloudError(errorFa(e));
    }
  }

  // ---------------------------------------------------------------- login
  static Future<RecordAuth> loginEmail(String email, String password) async {
    try {
      return await pb.collection('users').authWithPassword(email.trim(), password).timeout(const Duration(seconds: 20));
    } catch (e) {
      throw CloudError(errorFa(e, login: true));
    }
  }

  static Future<RecordAuth> signUpEmail(String email, String password, String name) async {
    try {
      await pb.collection('users').create(body: {
        'email': email.trim(),
        'password': password,
        'passwordConfirm': password,
        if (name.trim().isNotEmpty) 'name': name.trim(),
      }).timeout(const Duration(seconds: 20));
    } catch (e) {
      throw CloudError(errorFa(e, signup: true));
    }
    return loginEmail(email, password);
  }

  static Future<void> requestPasswordReset(String email) async {
    try {
      await pb.collection('users').requestPasswordReset(email.trim()).timeout(const Duration(seconds: 20));
    } catch (e) {
      throw CloudError(errorFa(e));
    }
  }

  /// Everything that must happen right after a successful login:
  /// identity, migration of anonymous data, first pull + merge + push.
  static Future<void> afterLogin(RecordAuth a, {String? metaName}) async {
    _takeRole(a.record);
    await setSkipped(false);
    final hadOwner = Store.p.raw.getString(_ownerKey);
    // anonymous data on this device (no owner yet) is moved into the account
    final anonymous = hadOwner == null || hadOwner.isEmpty;
    final hasData = Store.xp > 0 || Store.name.trim().isNotEmpty || Store.mySubs.isNotEmpty || Store.srs.isNotEmpty;
    _adoptIdentity(a.record, migrateFrom: (anonymous && hasData) ? Store.uid : null);
    // name from the account when the device has none
    final accName = _field(a.record, 'name');
    final gName = metaName ?? (a.meta['name'] is String ? a.meta['name'] as String : '');
    if (Store.name.trim().isEmpty && accName.isNotEmpty) Store.name = accName;
    if (accName.isEmpty && (gName.isNotEmpty || Store.name.trim().isNotEmpty)) {
      unawaited(pb.collection('users').update(a.record.id, body: {'name': gName.isNotEmpty ? gName : Store.name.trim()}).then((_) {}, onError: (_) {}));
    }
    // pull + merge + push before the app continues (so onboarding, level,
    // progress … are already the account's when the next screen opens)
    await sync(reason: 'login', force: true);
    state.value++;
  }

  static void _adoptIdentity(RecordModel r, {String? migrateFrom}) {
    final id = r.id;
    if (id.isEmpty) return;
    final old = Store.uid;
    if (old == id) return;
    Store.p.raw.setString('uid', id);
    if (migrateFrom != null && migrateFrom.isNotEmpty && migrateFrom != id) {
      final prev = (Store.p.getStringList('prev_uids') ?? const <String>[]).toList();
      if (!prev.contains(migrateFrom)) {
        prev.add(migrateFrom);
        Store.p.setStringList('prev_uids', prev);
      }
      Store.p.raw.setString('uid_legacy', migrateFrom);
      // move the class identity (roster, submissions) to the account id
      Future.delayed(const Duration(seconds: 4), () => ClassSync.migrateIdentity(migrateFrom));
    }
  }

  /// Sign out: one last push, then clear the session and this device's
  /// copy of the account data (it stays on the server).
  /// Returns false if the last push failed and [force] is false.
  static Future<bool> signOut({bool force = false}) async {
    if (!signedIn) return true;
    final ok = await sync(reason: 'logout', force: true);
    if (!ok && !force) return false;
    _debounce?.cancel();
    _retry?.cancel();
    pb.authStore.clear();
    _serverRole = null;
    await Groups.clearCache();
    await Store.resetAll(keepUid: false);
    for (final f in afterMerge) {
      try {
        f();
      } catch (_) {}
    }
    Store.reloadFromPrefs();
    status.value = '';
    state.value++;
    return ok;
  }

  /// Local reset (settings → «پاک کردن همه پیشرفت‌ها»): nothing on the server
  /// is deleted; the session is dropped without pushing.
  static Future<void> resetLocal() async {
    _debounce?.cancel();
    _retry?.cancel();
    final wasSignedIn = signedIn;
    if (ready) pb.authStore.clear();
    _serverRole = null;
    await Store.resetAll(keepUid: !wasSignedIn);
    state.value++;
  }

  // ---------------------------------------------------------------- push scheduling
  static void markDirty() {
    if (!signedIn) return;
    Store.p.raw.setBool(_dirtyKey, true);
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 10), () => sync(reason: 'change'));
  }

  static bool get dirty => Store.p.raw.getBool(_dirtyKey) ?? false;

  static Future<void> flush() async {
    _debounce?.cancel();
    if (signedIn && dirty) await sync(reason: 'flush');
  }

  static void _scheduleRetry() {
    _retry?.cancel();
    final secs = min(300, 15 * pow(2, _retryStep).toInt());
    _retryStep = min(_retryStep + 1, 6);
    _retry = Timer(Duration(seconds: secs), () => sync(reason: 'retry'));
  }

  // ---------------------------------------------------------------- sync
  /// Pull → merge → push. Safe to call any time; concurrent calls are joined.
  static Future<bool> sync({String reason = '', bool force = false}) {
    if (!signedIn) return Future.value(false);
    if (_running != null) {
      _again = true;
      return _running!;
    }
    final f = _sync(reason, force).whenComplete(() {
      _running = null;
      if (_again) {
        _again = false;
        if (dirty) unawaited(sync(reason: 'again'));
      }
    });
    _running = f;
    return f;
  }

  static Future<bool> _sync(String reason, bool force) async {
    busy.value = true;
    try {
      final uid = userId;
      final row = await _fetchRow(uid);
      final owner = Store.p.raw.getString(_ownerKey);
      final foreign = owner != null && owner.isNotEmpty && owner != uid;
      final server = row == null ? null : _payloadOf(row);
      var changed = false;
      if (server != null) {
        changed = foreign ? await _replaceLocal(server) : await _mergeIntoLocal(server);
      } else if (foreign) {
        await _wipeUserData();
        changed = true;
      }
      await Store.p.raw.setString(_ownerKey, uid);
      _lastPull = DateTime.now().millisecondsSinceEpoch;
      if (changed) {
        for (final f in afterMerge) {
          try {
            f();
          } catch (e) {
            AppLog.w('afterMerge: $e');
          }
        }
        Store.reloadFromPrefs();
        if (reason != 'login') state.value++;
      }
      // push (always after login / when something changed locally)
      if (force || dirty || row == null || changed) {
        await _upload(row);
      }
      await Store.p.raw.setBool(_dirtyKey, false);
      await Store.p.raw.setInt(_pushedKey, DateTime.now().millisecondsSinceEpoch);
      _retryStep = 0;
      _retry?.cancel();
      status.value = 'همگام شد • ${_clock(DateTime.now())}';
      return true;
    } on CloudError catch (e) {
      status.value = e.fa;
      _scheduleRetry();
      return false;
    } catch (e) {
      AppLog.w('cloud sync ($reason): $e');
      status.value = errorFa(e);
      if (e is ClientException && e.statusCode == 401) {
        state.value++;
      } else {
        _scheduleRetry();
      }
      return false;
    } finally {
      busy.value = false;
    }
  }

  static String _clock(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  static int get lastPushed => Store.p.raw.getInt(_pushedKey) ?? 0;

  static Future<RecordModel?> _fetchRow(String uid) async {
    final list = await pb
        .collection('user_data')
        .getList(page: 1, perPage: 1, filter: pb.filter('user = {:u}', {'u': uid}), skipTotal: true)
        .timeout(const Duration(seconds: 15));
    if (list.items.isEmpty) {
      await Store.p.raw.remove(_rowKey);
      return null;
    }
    final r = list.items.first;
    await Store.p.raw.setString(_rowKey, r.id);
    return r;
  }

  static Map<String, dynamic>? _payloadOf(RecordModel row) {
    final d = row.toJson()['data'];
    if (d is Map) {
      final m = Map<String, dynamic>.from(d);
      if (m['keys'] is Map) return m;
    }
    if (d is String && d.isNotEmpty) {
      try {
        final m = jsonDecode(d);
        if (m is Map && m['keys'] is Map) return Map<String, dynamic>.from(m);
      } catch (_) {}
    }
    return null;
  }

  // ------------------------------------------------ payload (de)serialisation
  /// {"v":1,"at":ms,"keys":{k:[type,value]},"stamps":{k:ms}}
  static Map<String, dynamic> _buildPayload({bool lean = false}) {
    final keys = <String, dynamic>{};
    final stamps = <String, int>{};
    for (final k in Store.p.userKeys()) {
      final v = Store.p.get(k);
      if (v == null) continue;
      Object enc = v;
      String t;
      if (v is bool) {
        t = 'b';
      } else if (v is int) {
        t = 'i';
      } else if (v is double) {
        t = 'd';
      } else if (v is String) {
        t = 's';
        if (lean && v.length > 20000) enc = _strip(v);
      } else if (v is List) {
        t = 'l';
        enc = v.map((e) => '$e').toList();
      } else {
        continue;
      }
      keys[k] = [t, enc];
      final s = Store.p.stamp(k);
      if (s > 0) stamps[k] = s;
    }
    return {'v': schema, 'at': DateTime.now().millisecondsSinceEpoch, 'app': '4.2.0', 'keys': keys, 'stamps': stamps};
  }

  /// Removes big embedded blobs (e.g. base64 voice answers) from a JSON value
  /// so the row stays under the 5 MB limit. The device keeps the original.
  static String _strip(String raw) {
    try {
      dynamic walk(dynamic x) {
        if (x is Map) return {for (final e in x.entries) e.key: (e.value is String && (e.value as String).length > 4000) ? null : walk(e.value)};
        if (x is List) return x.map(walk).toList();
        return x;
      }

      return jsonEncode(walk(jsonDecode(raw)));
    } catch (_) {
      return raw.length > 200000 ? '' : raw;
    }
  }

  static Object? _decodeVal(dynamic e) {
    if (e is! List || e.length < 2) return null;
    final t = e[0], v = e[1];
    switch (t) {
      case 'b':
        return v is bool ? v : null;
      case 'i':
        return v is num ? v.toInt() : null;
      case 'd':
        return v is num ? v.toDouble() : null;
      case 's':
        return v is String ? v : null;
      case 'l':
        return v is List ? v.map((x) => '$x').toList() : null;
    }
    return null;
  }

  static Future<void> _upload(RecordModel? row) async {
    var payload = _buildPayload();
    if (utf8.encode(jsonEncode(payload)).length > maxBytes) payload = _buildPayload(lean: true);
    if (utf8.encode(jsonEncode(payload)).length > maxBytes) {
      throw CloudError('حجم داده‌ها از سقف ۵ مگابایت حساب بیشتر است؛ همگام‌سازی کامل انجام نشد.');
    }
    final body = <String, dynamic>{'data': payload, 'xp': Store.xp, 'streak': Store.streak};
    final col = pb.collection('user_data');
    if (row != null) {
      try {
        await col.update(row.id, body: body).timeout(const Duration(seconds: 25));
        return;
      } on ClientException catch (e) {
        if (e.statusCode != 404) rethrow;
      }
    }
    try {
      final r = await col.create(body: {...body, 'user': userId}).timeout(const Duration(seconds: 25));
      await Store.p.raw.setString(_rowKey, r.id);
    } on ClientException catch (e) {
      // another device created the row a moment ago → update that one
      if (e.statusCode == 400) {
        final again = await _fetchRow(userId);
        if (again != null) {
          await col.update(again.id, body: body).timeout(const Duration(seconds: 25));
          return;
        }
      }
      rethrow;
    }
  }

  // ------------------------------------------------ merge rules
  /// Settings-like numbers: the more recent change wins (not max).
  static const _newerNumbers = <String>{'level', 'goal', 'rate', 'clip_speed', 'cosmos_weight'};

  /// Booleans where «true» is progress and must never be lost.
  static bool _orBool(String k) => k.startsWith('done_') || k == 'onboarded' || k == 'placed' || k == 'cosmos_asked';

  /// JSON values that are replaced as a whole (the class sync rebuilds them).
  static const _wholeJson = <String>{'inbox'};

  static Future<bool> _mergeIntoLocal(Map<String, dynamic> server) async {
    final keys = Map<String, dynamic>.from(server['keys'] as Map);
    final sStamps = <String, int>{};
    if (server['stamps'] is Map) {
      (server['stamps'] as Map).forEach((k, v) {
        if (v is num) sStamps['$k'] = v.toInt();
      });
    }
    var changed = false;
    final all = <String>{...keys.keys, ...Store.p.userKeys()};
    for (final k in all) {
      if (!Prefs.isUserKey(k)) continue;
      final local = Store.p.get(k);
      final remote = keys.containsKey(k) ? _decodeVal(keys[k]) : null;
      final ls = Store.p.stamp(k), rs = sStamps[k] ?? 0;
      final merged = mergeValue(k, local, remote, localNewer: ls > rs);
      if (!_same(merged, local)) {
        await Store.p.writeSilently(k, merged);
        changed = true;
      }
      final st = max(ls, rs);
      if (st > 0 && st != ls) Store.p.setStamp(k, st);
    }
    Store.p.saveStamps();
    return changed;
  }

  static Future<bool> _replaceLocal(Map<String, dynamic> server) async {
    await _wipeUserData();
    final keys = Map<String, dynamic>.from(server['keys'] as Map);
    for (final e in keys.entries) {
      if (!Prefs.isUserKey(e.key)) continue;
      await Store.p.writeSilently(e.key, _decodeVal(e.value));
    }
    if (server['stamps'] is Map) {
      (server['stamps'] as Map).forEach((k, v) {
        if (v is num) Store.p.setStamp('$k', v.toInt());
      });
    }
    Store.p.saveStamps();
    return true;
  }

  static Future<void> _wipeUserData() async {
    for (final k in Store.p.userKeys().toList()) {
      await Store.p.raw.remove(k);
    }
  }

  static bool _same(Object? a, Object? b) {
    if (a is List && b is List) return listEquals(a, b);
    return a == b;
  }

  /// Merges one key. Never replaces «more» with «less»:
  ///  numbers → max (settings numbers: newer), done_*/onboarded → OR,
  ///  srs → per card the one with more reps, JSON maps/lists → deep union,
  ///  string lists → union, everything else → the newer change.
  @visibleForTesting
  static Object? mergeValue(String k, Object? local, Object? remote, {required bool localNewer}) {
    if (remote == null) return local;
    if (local == null) return remote;
    if (k == 'srs' && local is String && remote is String) return _mergeSrs(local, remote, localNewer);
    if (local is num && remote is num) {
      if (_newerNumbers.contains(k)) return localNewer ? local : remote;
      final m = max(local, remote);
      return local is int && remote is int ? m.toInt() : m.toDouble();
    }
    if (local is bool && remote is bool) {
      if (_orBool(k)) return local || remote;
      return localNewer ? local : remote;
    }
    if (local is List && remote is List) {
      final out = <String>[...local.map((e) => '$e')];
      for (final e in remote) {
        if (!out.contains('$e')) out.add('$e');
      }
      return out;
    }
    if (local is String && remote is String) {
      if (local.isEmpty) return remote;
      if (remote.isEmpty) return local;
      final lj = local.trimLeft(), rj = remote.trimLeft();
      if (!_wholeJson.contains(k) && (lj.startsWith('{') || lj.startsWith('[')) && (rj.startsWith('{') || rj.startsWith('['))) {
        try {
          return jsonEncode(_deep(jsonDecode(local), jsonDecode(remote), localNewer));
        } catch (_) {}
      }
      return localNewer ? local : remote;
    }
    return localNewer ? local : remote;
  }

  static dynamic _deep(dynamic a, dynamic b, bool aNewer) {
    if (a == null) return b;
    if (b == null) return a;
    if (a is Map && b is Map) {
      // time-stamped records (submissions, feedback …): the later one wins
      final at = a['at'], bt = b['at'];
      if (at is num && bt is num) return at >= bt ? a : b;
      final out = <String, dynamic>{};
      for (final k in {...a.keys, ...b.keys}) {
        out['$k'] = _deep(a[k], b[k], aNewer);
      }
      return out;
    }
    if (a is num && b is num) return max(a, b);
    if (a is bool && b is bool) return a || b;
    if (a is List && b is List) {
      final seen = <String>{};
      final out = <dynamic>[];
      for (final x in [...a, ...b]) {
        final key = jsonEncode(x);
        if (seen.add(key)) out.add(x);
      }
      return out;
    }
    return aNewer ? a : b;
  }

  static String _mergeSrs(String local, String remote, bool localNewer) {
    try {
      final a = Map<String, dynamic>.from(jsonDecode(local) as Map);
      final b = Map<String, dynamic>.from(jsonDecode(remote) as Map);
      final out = <String, dynamic>{...b};
      a.forEach((id, ca) {
        final cb = out[id];
        if (cb is! Map || ca is! Map) {
          out[id] = ca;
          return;
        }
        int g(Map m, String f) => (m[f] as num?)?.toInt() ?? 0;
        final ra = g(ca, 'r'), rb = g(cb, 'r');
        if (ra != rb) {
          out[id] = ra > rb ? ca : cb;
        } else if (g(ca, 'i') != g(cb, 'i')) {
          out[id] = g(ca, 'i') > g(cb, 'i') ? ca : cb;
        } else {
          out[id] = localNewer ? ca : cb;
        }
      });
      return jsonEncode(out);
    } catch (_) {
      return local.length >= remote.length ? local : remote;
    }
  }

  // ---------------------------------------------------------------- errors
  static String errorFa(Object e, {bool login = false, bool signup = false}) {
    if (e is CloudError) return e.fa;
    if (e is TimeoutException) return 'سرور در زمان مقرر پاسخ نداد. اینترنت را بررسی کن و دوباره تلاش کن.';
    if (e is ClientException) {
      if (e.isAbort) return 'درخواست لغو شد.';
      final data = e.response['data'];
      final msg = '${e.response['message'] ?? ''}';
      const serverFa = <String, String>{
        'role_locked': 'نقش حساب فقط توسط مدیر تغییر می‌کند.',
      };
      if (serverFa.containsKey(msg)) return serverFa[msg]!;
      switch (e.statusCode) {
        case 0:
          return 'اتصال به سرور برقرار نشد. اینترنت را بررسی کن.';
        case 400:
          if (signup && data is Map) {
            final em = data['email'];
            if (em is Map && '${em['code']}'.contains('not_unique')) return 'این ایمیل قبلاً ثبت شده؛ از «ورود» استفاده کن.';
            if (em is Map) return 'ایمیل معتبر نیست.';
            final pw = data['password'];
            if (pw is Map) return 'رمز قابل قبول نیست (حداقل ۸ حرف).';
          }
          if (login) return 'ایمیل یا رمز اشتباه است.';
          return 'درخواست نامعتبر بود.';
        case 401:
          return 'نشست حساب تمام شده؛ دوباره وارد شو.';
        case 403:
          return login ? 'این حساب هنوز تأیید نشده یا اجازه ورود ندارد. ایمیلت را بررسی کن.' : 'اجازه این کار را نداری.';
        case 404:
          return 'اطلاعات روی سرور پیدا نشد.';
        case 429:
          return 'تعداد تلاش‌ها زیاد بود؛ چند دقیقه بعد دوباره امتحان کن.';
      }
      if (e.statusCode >= 500) return 'سرور موقتاً در دسترس نیست. کمی بعد دوباره تلاش کن.';
    }
    return 'خطای ناشناخته رخ داد. دوباره تلاش کن.';
  }

  static int get lastPull => _lastPull;
}

class _Life extends WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (!Cloud.signedIn) return;
    if (s == AppLifecycleState.paused || s == AppLifecycleState.hidden || s == AppLifecycleState.detached) {
      unawaited(Cloud.flush());
    } else if (s == AppLifecycleState.resumed) {
      final stale = DateTime.now().millisecondsSinceEpoch - Cloud.lastPull > 2 * 60000;
      if (Cloud.dirty || stale) unawaited(Cloud.sync(reason: 'resume'));
    }
  }

  @override
  Future<AppExitResponse> didRequestAppExit() async {
    try {
      await Cloud.flush().timeout(const Duration(seconds: 4));
    } catch (_) {}
    return AppExitResponse.exit;
  }
}
