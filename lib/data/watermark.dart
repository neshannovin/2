import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' show Rect;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import '../classroom/class_service.dart';
import '../core/applog.dart';
import '../core/store.dart';

/// How a masked area is hidden while playing.
///  auto  – zoom-crop when the text is near the edges (cleanest), otherwise cover
///  zoom  – always zoom-crop the text out of the picture
///  blur  – frosted blur
///  cover – strong blur + soft fill (works even where blur is weak)
///  solid – opaque patch
///  none  – off
const wmModes = ['auto', 'zoom', 'blur', 'cover', 'solid', 'none'];

class WmRule {
  final String set; // set id or "*"
  final double aspect; // 0 = any video size
  final List<Rect> boxes; // normalised 0..1
  final String mode;
  const WmRule(this.set, this.aspect, this.boxes, this.mode);
  Map<String, dynamic> toJson() => {'set': set, 'aspect': aspect, 'mode': mode, 'boxes': [for (final b in boxes) _box(b)]};
}

class WmSpec {
  final List<Rect> boxes;
  final String mode;
  const WmSpec(this.boxes, this.mode);
  static const none = WmSpec([], 'none');
  bool get isEmpty => boxes.isEmpty || mode == 'none';
}

List<double> _box(Rect b) => [for (final v in [b.left, b.top, b.width, b.height]) double.parse(v.toStringAsFixed(4))];

/// Hides burned-in watermark / promotional text on the picture-word clips.
///
/// Sources (the newest wins, by "updated"):
///  1. assets/clips/watermark_mask.json      (generated in the GitHub build)
///  2. https://media.shavix.xyz/watermark_mask.json   (optional server copy)
///  3. the class channel (MQTT, retained)    – the teacher's mask editor publishes here,
///     so every installed app gets the fix within seconds, no new release needed
///  4. a mask saved on this device by the teacher
class Watermark {
  static const remoteUrl = 'https://media.shavix.xyz/watermark_mask.json';
  static String get topic => '${ClassConfig.topicRoot}/config/watermark';

  static final ValueNotifier<int> version = ValueNotifier<int>(0);
  static List<WmRule> rules = const [];
  static Map<String, WmSpec> clips = const {}; // per clip URL
  static String style = 'auto';
  static double blur = 16;
  static int updated = 0;
  static String source = 'none';
  static bool _busy = false;

  static int get boxCount => rules.fold<int>(0, (a, r) => a + r.boxes.length) + clips.length;

  static Future<void> load() async {
    try {
      offer(await rootBundle.loadString('assets/clips/watermark_mask.json'), 'asset', force: true);
    } catch (e) {
      AppLog.w('watermark asset: $e');
    }
    final cached = Store.p.getString('wm_best');
    if (cached != null && cached.isNotEmpty) offer(cached, Store.p.getString('wm_src') ?? 'cache');
    Future.delayed(const Duration(seconds: 2), () {
      unawaited(refreshRemote());
      unawaited(refreshClass());
    });
  }

  static List<Rect> _boxes(dynamic list) {
    final out = <Rect>[];
    for (final b in (list as List? ?? const [])) {
      final l = (b as List).map((e) => (e as num).toDouble()).toList();
      if (l.length < 4) continue;
      final x = l[0].clamp(0.0, 1.0), y = l[1].clamp(0.0, 1.0);
      final w = l[2].clamp(0.0, 1.0 - x), h = l[3].clamp(0.0, 1.0 - y);
      if (w > 0.002 && h > 0.002) out.add(Rect.fromLTWH(x, y, w, h));
    }
    return out;
  }

  /// Accepts a mask JSON if it is newer than the current one. Returns true if applied.
  static bool offer(String raw, String from, {bool force = false}) {
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      if (m['version'] == null) return false;
      final up = (m['updated'] as num?)?.toInt() ?? 0;
      final defStyle = (m['style'] as String?) ?? 'auto';
      final rs = <WmRule>[];
      for (final r in (m['rules'] as List? ?? const [])) {
        final rm = r as Map<String, dynamic>;
        final boxes = _boxes(rm['boxes']);
        if (boxes.isEmpty) continue;
        rs.add(WmRule((rm['set'] as String?) ?? '*', (rm['aspect'] as num?)?.toDouble() ?? 0, boxes, (rm['mode'] as String?) ?? defStyle));
      }
      final cs = <String, WmSpec>{};
      final cm = m['clips'];
      if (cm is Map) {
        cm.forEach((k, v) {
          if (v is Map) {
            final b = _boxes(v['boxes']);
            final mode = (v['mode'] as String?) ?? defStyle;
            if (b.isNotEmpty || mode == 'none') cs['$k'] = WmSpec(b, mode);
          }
        });
      }
      final count = rs.fold<int>(0, (a, r) => a + r.boxes.length) + cs.length;
      if (!force) {
        if (up < updated) return false;
        if (up == updated && count <= boxCount) return false;
      }
      rules = rs;
      clips = cs;
      style = defStyle;
      blur = (m['blur'] as num?)?.toDouble() ?? 16;
      updated = up;
      source = from;
      if (from != 'asset') {
        Store.p.setString('wm_best', raw);
        Store.p.setString('wm_src', from);
      }
      version.value++;
      AppLog.w('watermark mask from $from: ${rs.length} rules, ${cs.length} clips');
      return true;
    } catch (e) {
      AppLog.w('watermark json ($from): $e');
      return false;
    }
  }

  static Future<void> refreshRemote() async {
    HttpClient? client;
    try {
      client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
      final req = await client.getUrl(Uri.parse('$remoteUrl?t=${DateTime.now().millisecondsSinceEpoch ~/ 60000}')).timeout(const Duration(seconds: 8));
      final res = await req.close().timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        offer(await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 8)), 'server');
      } else {
        await res.drain<void>();
      }
    } catch (_) {
      // offline / no file on the server
    } finally {
      client?.close(force: true);
    }
  }

  /// Reads the mask the teacher published on the class channel.
  static Future<void> refreshClass() async {
    if (_busy) return;
    _busy = true;
    final mq = Mq();
    try {
      if (!await mq.connect()) return;
      Map<String, dynamic>? got;
      final sub = mq.listen((t, d) {
        if (t == topic) got = d;
      });
      mq.subscribe(topic);
      await Future.delayed(const Duration(seconds: 4));
      await sub?.cancel();
      final g = got;
      if (g != null) offer(jsonEncode(g), 'class');
    } catch (_) {
    } finally {
      mq.close();
      _busy = false;
    }
  }

  /// Current mask as JSON (to publish, or to copy to the media server).
  static Map<String, dynamic> toJson() => {
        'version': 2,
        'updated': updated,
        'style': style,
        'blur': blur,
        'rules': [for (final r in rules) r.toJson()],
        'clips': {
          for (final e in clips.entries) e.key: {'mode': e.value.mode, 'boxes': [for (final b in e.value.boxes) _box(b)]}
        },
      };

  /// Saves a mask made in the editor. [scope]: 'clip' | 'set' | 'all'.
  /// Returns true when it was also delivered to the class channel (all devices).
  static Future<bool> save({required String scope, required List<Rect> boxes, required String mode, required String url, String? setId, double aspect = 0}) async {
    final rs = List<WmRule>.from(rules);
    final cs = Map<String, WmSpec>.from(clips);
    if (scope == 'clip') {
      cs[url] = WmSpec(boxes, boxes.isEmpty ? 'none' : mode);
    } else {
      final sid = scope == 'all' ? '*' : (setId ?? '*');
      rs.removeWhere((r) => r.set == sid && (r.aspect == 0 || aspect == 0 || (r.aspect - aspect).abs() < 0.06));
      if (boxes.isNotEmpty) rs.add(WmRule(sid, aspect, boxes, mode));
      cs.remove(url);
    }
    rules = rs;
    clips = cs;
    updated = DateTime.now().millisecondsSinceEpoch;
    source = 'editor';
    final raw = jsonEncode(toJson());
    Store.p.setString('wm_best', raw);
    Store.p.setString('wm_src', 'editor');
    version.value++;
    return publish();
  }

  static Future<bool> publish() async {
    final mq = Mq();
    try {
      if (!await mq.connect()) return false;
      final data = toJson();
      mq.publish(topic, data, retain: true);
      await mq.settle(jsonEncode(data).length);
      return true;
    } catch (_) {
      return false;
    } finally {
      mq.close();
    }
  }

  /// What to hide for one clip.
  static WmSpec forClip(String? url, String? setId, double aspect) {
    if (url != null) {
      final c = clips[url];
      if (c != null) return c;
    }
    WmRule? best;
    var bd = 9.0;
    for (final prefer in [setId ?? '*', '*']) {
      for (final r in rules) {
        if (r.set != prefer) continue;
        final d = r.aspect == 0 ? 0.03 : (r.aspect - aspect).abs();
        if (d < bd && d < 0.08) {
          best = r;
          bd = d;
        }
      }
      if (best != null) return WmSpec(best.boxes, best.mode);
    }
    return WmSpec.none;
  }
}

/// Geometry of the picture after masking: zoom z, visible origin (x0, y0) in
/// normalised frame coordinates, and the boxes that still need a patch.
class WmView {
  final double z, x0, y0;
  final List<Rect> patches;
  final String patchStyle;
  const WmView(this.z, this.x0, this.y0, this.patches, this.patchStyle);
  static const plain = WmView(1, 0, 0, [], 'none');

  static WmView plan(WmSpec s) {
    if (s.isEmpty) return plain;
    if (s.mode == 'auto' || s.mode == 'zoom') {
      var l = 0.0, r = 0.0, t = 0.0, b = 0.0;
      for (final x in s.boxes) {
        final cuts = [x.right, 1 - x.left, x.bottom, 1 - x.top];
        var k = 0;
        for (var i = 1; i < 4; i++) {
          if (cuts[i] < cuts[k]) k = i;
        }
        final c = cuts[k] + 0.004;
        if (k == 0) l = l > c ? l : c;
        if (k == 1) r = r > c ? r : c;
        if (k == 2) t = t > c ? t : c;
        if (k == 3) b = b > c ? b : c;
      }
      final wAvail = 1 - l - r, hAvail = 1 - t - b;
      if (wAvail > 0.2 && hAvail > 0.2) {
        final z = 1 / (wAvail < hAvail ? wAvail : hAvail);
        if (s.mode == 'zoom' || z <= 1.32) {
          final v = 1 / z;
          final x0 = (l + (wAvail - v) / 2).clamp(l, max(l, 1 - r - v)).toDouble();
          final y0 = (t + (hAvail - v) / 2).clamp(t, max(t, 1 - b - v)).toDouble();
          return WmView(z, x0, y0, const [], 'none');
        }
      }
      return WmView(1, 0, 0, s.boxes, 'cover');
    }
    return WmView(1, 0, 0, s.boxes, s.mode);
  }
}
