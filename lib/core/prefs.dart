import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

// =====================================================================
//  Prefs: a thin proxy over SharedPreferences (same API the app already
//  uses: Store.p.getX / setX / remove / clear / getKeys).
//  It adds two things the cloud sync needs:
//   • a per-key «last changed» time stamp (kept in __cloud_stamps), so a
//     merge can tell which side changed a setting more recently
//   • a change hook (Prefs.onUserChange) that fires only for keys that
//     belong to the user, debounced by the cloud layer to a push
//  Writes that do not change the stored value are ignored.
// =====================================================================

class Prefs {
  final SharedPreferences raw;
  Prefs(this.raw) {
    try {
      final s = raw.getString(_stampKey);
      if (s != null) {
        (jsonDecode(s) as Map).forEach((k, v) {
          if (v is num) _stamps[k as String] = v.toInt();
        });
      }
    } catch (_) {}
  }

  static const _stampKey = '__cloud_stamps';

  /// Called after a user-data key really changed (set by the cloud layer).
  static void Function(String key)? onUserChange;

  // ------------------------------------------------------ key classification
  /// Keys that describe this device / install, never synced.
  static const deviceOnly = <String>{
    'uid', // identity (replaced by the account id after login)
    'tpass', 'tlogged', // old fixed teacher login (removed in 4.1, cleaned up)
    'lastSync', // last MQTT class sync time
    'win_tts', // chosen Windows voice
    'wb_draft', 'wb_student', // whiteboard drafts (large, device specific)
    'wm_best', 'wm_src', // watermark mask downloaded from the server (cache)
    't_roster', 't_subs', // teacher cache of the MQTT roster / submissions
    'winter_default_v1', 'space_default_v3', // one-time migration flags
    'pb_auth', // PocketBase session (token)
    'auth_skip', // «continue without account» on this device
    'uid_legacy',
  };
  static const devicePrefixes = <String>['cloud_', '__'];

  static bool isUserKey(String k) {
    if (deviceOnly.contains(k)) return false;
    for (final p in devicePrefixes) {
      if (k.startsWith(p)) return false;
    }
    return true;
  }

  // ------------------------------------------------------ stamps
  final Map<String, int> _stamps = {};
  Timer? _stampTimer;

  int stamp(String k) => _stamps[k] ?? 0;
  Map<String, int> get stamps => Map<String, int>.unmodifiable(_stamps);

  void setStamp(String k, int t) {
    _stamps[k] = t;
    _saveStampsSoon();
  }

  void _saveStampsSoon() {
    _stampTimer?.cancel();
    _stampTimer = Timer(const Duration(seconds: 2), saveStamps);
  }

  void saveStamps() {
    _stampTimer?.cancel();
    raw.setString(_stampKey, jsonEncode(_stamps));
  }

  void _touch(String k) {
    if (!isUserKey(k)) return;
    _stamps[k] = DateTime.now().millisecondsSinceEpoch;
    _saveStampsSoon();
    try {
      onUserChange?.call(k);
    } catch (e) {
      debugPrint('prefs hook: $e');
    }
  }

  // ------------------------------------------------------ read
  Set<String> getKeys() => raw.getKeys();
  bool containsKey(String k) => raw.containsKey(k);
  Object? get(String k) => raw.get(k);
  String? getString(String k) => raw.getString(k);
  int? getInt(String k) => raw.getInt(k);
  double? getDouble(String k) => raw.getDouble(k);
  bool? getBool(String k) => raw.getBool(k);
  List<String>? getStringList(String k) => raw.getStringList(k);

  // ------------------------------------------------------ write (tracked)
  Future<bool> setString(String k, String v) {
    if (raw.containsKey(k) && raw.get(k) == v) return Future.value(true);
    final f = raw.setString(k, v);
    _touch(k);
    return f;
  }

  Future<bool> setInt(String k, int v) {
    if (raw.containsKey(k) && raw.get(k) == v) return Future.value(true);
    final f = raw.setInt(k, v);
    _touch(k);
    return f;
  }

  Future<bool> setDouble(String k, double v) {
    if (raw.containsKey(k) && raw.get(k) == v) return Future.value(true);
    final f = raw.setDouble(k, v);
    _touch(k);
    return f;
  }

  Future<bool> setBool(String k, bool v) {
    if (raw.containsKey(k) && raw.get(k) == v) return Future.value(true);
    final f = raw.setBool(k, v);
    _touch(k);
    return f;
  }

  Future<bool> setStringList(String k, List<String> v) {
    final old = raw.getStringList(k);
    if (old != null && listEquals(old, v)) return Future.value(true);
    final f = raw.setStringList(k, v);
    _touch(k);
    return f;
  }

  Future<bool> remove(String k) {
    if (!raw.containsKey(k)) return Future.value(true);
    final f = raw.remove(k);
    _touch(k);
    return f;
  }

  /// Clears everything on this device (also the stamps).
  Future<bool> clear() {
    _stampTimer?.cancel();
    _stamps.clear();
    return raw.clear();
  }

  // ------------------------------------------------------ untracked (sync)
  /// Writes a value coming from the server without firing the change hook.
  Future<void> writeSilently(String k, Object? v) async {
    if (v == null) {
      await raw.remove(k);
    } else if (v is bool) {
      await raw.setBool(k, v);
    } else if (v is int) {
      await raw.setInt(k, v);
    } else if (v is double) {
      await raw.setDouble(k, v);
    } else if (v is String) {
      await raw.setString(k, v);
    } else if (v is List) {
      await raw.setStringList(k, v.map((e) => '$e').toList());
    }
  }

  /// All user-data keys currently on this device.
  Iterable<String> userKeys() => raw.getKeys().where(isUserKey);
}
