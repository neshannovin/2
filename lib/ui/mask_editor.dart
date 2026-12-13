import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';
import '../core/store.dart';
import '../data/clips.dart';
import '../data/watermark.dart';
import 'clip_player.dart';
import 'common.dart';
import 'auth_ui.dart';

/// The mask is published to every device → teacher accounts only
/// (role checked on the server).
Future<bool> ensureTeacher(BuildContext context) => ensureTeacherAccount(context);

const _modeNames = {
  'auto': ['هوشمند', 'اگر متن کنار تصویر باشد با زوم ملایم بیرون می‌رود، وگرنه پوشانده می‌شود'],
  'zoom': ['برش و زوم', 'تصویر کمی بزرگ می‌شود تا متن کاملاً از قاب بیرون برود (تمیزترین)'],
  'blur': ['مات', 'ناحیه متن مات می‌شود'],
  'cover': ['پوشش قوی', 'مات شدید همراه با لایه نیمه‌تیره'],
  'solid': ['کادر تیره', 'ناحیه با یک کادر تیره کاملاً پوشانده می‌شود'],
};

class MaskEditorPage extends StatefulWidget with FullWidthPage {
  final VideoPlayerController controller;
  final Clip clip;
  const MaskEditorPage({super.key, required this.controller, required this.clip});
  @override
  State<MaskEditorPage> createState() => _MaskEditorPageState();
}

enum _Op { none, create, move, resize }

class _MaskEditorPageState extends State<MaskEditorPage> {
  late List<Rect> boxes;
  late String mode;
  String scope = 'set';
  bool preview = false;
  bool saving = false;
  int? sel;
  _Op op = _Op.none;
  Offset _start = Offset.zero;
  Rect _orig = Rect.zero;
  int _corner = 0;

  VideoPlayerController get c => widget.controller;
  double get ar => c.value.aspectRatio > 0 ? c.value.aspectRatio : 16 / 9;
  String? get setId => Clips.setFor(widget.clip.book)?.id;

  @override
  void initState() {
    super.initState();
    final spec = MaskedVideo.specFor(c, widget.clip);
    boxes = List<Rect>.from(spec.boxes);
    mode = spec.mode == 'none' ? 'auto' : spec.mode;
    if (Watermark.clips.containsKey(widget.clip.url)) scope = 'clip';
    c.pause();
  }

  Offset _norm(Offset p, Size s) => Offset((p.dx / s.width).clamp(0.0, 1.0), (p.dy / s.height).clamp(0.0, 1.0));

  void _panStart(Offset p, Size s) {
    final n = _norm(p, s);
    const grab = 0.035;
    for (var i = boxes.length - 1; i >= 0; i--) {
      final b = boxes[i];
      final corners = [b.topLeft, b.topRight, b.bottomLeft, b.bottomRight];
      for (var k = 0; k < 4; k++) {
        if ((corners[k].dx - n.dx).abs() < grab && (corners[k].dy - n.dy).abs() < grab * ar) {
          setState(() {
            sel = i;
            op = _Op.resize;
            _corner = k;
            _orig = b;
          });
          return;
        }
      }
    }
    for (var i = boxes.length - 1; i >= 0; i--) {
      if (boxes[i].contains(n)) {
        setState(() {
          sel = i;
          op = _Op.move;
          _start = n;
          _orig = boxes[i];
        });
        return;
      }
    }
    setState(() {
      boxes.add(Rect.fromLTWH(n.dx, n.dy, 0.001, 0.001));
      sel = boxes.length - 1;
      op = _Op.create;
      _start = n;
    });
  }

  void _panUpdate(Offset p, Size s) {
    final i = sel;
    if (i == null || op == _Op.none) return;
    final n = _norm(p, s);
    setState(() {
      switch (op) {
        case _Op.create:
          boxes[i] = Rect.fromPoints(_start, n);
          break;
        case _Op.move:
          final d = n - _start;
          final w = _orig.width, h = _orig.height;
          final x = (_orig.left + d.dx).clamp(0.0, 1.0 - w);
          final y = (_orig.top + d.dy).clamp(0.0, 1.0 - h);
          boxes[i] = Rect.fromLTWH(x, y, w, h);
          break;
        case _Op.resize:
          final fixed = [_orig.bottomRight, _orig.bottomLeft, _orig.topRight, _orig.topLeft][_corner];
          boxes[i] = Rect.fromPoints(fixed, n);
          break;
        case _Op.none:
          break;
      }
    });
  }

  void _panEnd() {
    final i = sel;
    if (i != null && i < boxes.length) {
      final b = boxes[i];
      if (b.width < 0.012 || b.height < 0.012) {
        boxes.removeAt(i);
        sel = null;
      }
    }
    setState(() => op = _Op.none);
  }

  Future<void> _save() async {
    setState(() => saving = true);
    final sent = await Watermark.save(scope: scope, boxes: boxes, mode: mode, url: widget.clip.url, setId: setId, aspect: scope == 'all' ? 0 : ar);
    if (!mounted) return;
    setState(() => saving = false);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(sent ? '✅ اعمال شد' : 'ذخیره شد (فقط روی این دستگاه)'),
        content: Text(
          sent
              ? 'ماسک روی این دستگاه فعال شد و از طریق کانال کلاس برای همه نصب‌ها فرستاده شد. دستگاه‌های دیگر با اولین باز شدن برنامه (و اتصال اینترنت) آن را می‌گیرند.'
              : 'اتصال به کانال کلاس برقرار نشد. ماسک روی این دستگاه فعال است؛ با اینترنت دوباره «ذخیره» را بزن، یا متن JSON را کپی کن و با نام watermark_mask.json روی سرور کلیپ‌ها قرار بده.',
          style: const TextStyle(height: 1.7),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: const JsonEncoder.withIndent(' ').convert(Watermark.toJson())));
              toast(ctx, 'JSON کپی شد');
            },
            child: const Text('کپی JSON برای سرور'),
          ),
          FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('باشه')),
        ],
      ),
    );
    if (mounted && sent) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kScreenBg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        title: const Text('🧽 پاک کردن متن روی ویدیو', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 30), children: [
        MaxWidth(
          980,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _hint('روی هر متن تبلیغاتی (مثلاً سایت یا اینستاگرام) یک کادر بکش. کادر را می‌توانی جابه‌جا کنی یا از گوشه‌هایش بزرگ و کوچک کنی. با نوار زیر تصویر، فریم‌های دیگر را هم چک کن.'),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: ColoredBox(
                color: Colors.black,
                child: AspectRatio(
                  aspectRatio: ar,
                  child: LayoutBuilder(builder: (context, cons) {
                    final size = Size(cons.maxWidth, cons.maxHeight);
                    return Stack(fit: StackFit.expand, children: [
                      if (preview) MaskedVideo(controller: c, clip: widget.clip, specOverride: WmSpec(boxes, mode)) else VideoPlayer(c),
                      if (!preview)
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onPanStart: (d) => _panStart(d.localPosition, size),
                          onPanUpdate: (d) => _panUpdate(d.localPosition, size),
                          onPanEnd: (_) => _panEnd(),
                          onTapUp: (d) {
                            final n = _norm(d.localPosition, size);
                            final i = boxes.lastIndexWhere((b) => b.contains(n));
                            setState(() => sel = i < 0 ? null : i);
                          },
                          child: CustomPaint(painter: _BoxesPainter(boxes, sel)),
                        ),
                      Positioned(
                        top: 8,
                        left: 8,
                        child: Pill(preview ? 'پیش‌نمایش نتیجه' : 'حالت ویرایش • ${boxes.length} کادر', color: Colors.black54),
                      ),
                    ]);
                  }),
                ),
              ),
            ),
            const SizedBox(height: 8),
            _seekBar(),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              _btn(preview ? Icons.edit_rounded : Icons.visibility_rounded, preview ? 'بازگشت به ویرایش' : 'پیش‌نمایش نتیجه', () => setState(() => preview = !preview)),
              _btn(Icons.delete_outline_rounded, 'حذف کادر انتخاب‌شده', sel == null ? null : () => setState(() {
                    boxes.removeAt(sel!);
                    sel = null;
                  })),
              _btn(Icons.layers_clear_rounded, 'پاک کردن همه کادرها', boxes.isEmpty ? null : () => setState(() {
                    boxes.clear();
                    sel = null;
                  })),
            ]),
            const SizedBox(height: 16),
            _label('روش پنهان کردن'),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final e in _modeNames.entries)
                Tooltip(
                  message: e.value[1],
                  child: ChoiceChip(
                    selected: mode == e.key,
                    onSelected: (_) => setState(() => mode = e.key),
                    label: Text(e.value[0]),
                    labelStyle: TextStyle(color: mode == e.key ? Colors.white : Colors.white70, fontWeight: FontWeight.w700),
                    selectedColor: const Color(0xFF6C4DFF),
                    backgroundColor: Colors.white.withAlpha(16),
                    side: BorderSide.none,
                    showCheckmark: false,
                  ),
                ),
            ]),
            const SizedBox(height: 6),
            Text(_modeNames[mode]![1], style: const TextStyle(color: Colors.white54, fontSize: 12.5)),
            const SizedBox(height: 16),
            _label('اعمال روی'),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final e in {
                'clip': 'فقط همین کلیپ',
                'set': 'همه کلیپ‌های «${Clips.setFor(widget.clip.book)?.fa ?? 'این مجموعه'}»',
                'all': 'همه کلیپ‌های هر سه مجموعه',
              }.entries)
                ChoiceChip(
                  selected: scope == e.key,
                  onSelected: (_) => setState(() => scope = e.key),
                  label: Text(e.value),
                  labelStyle: TextStyle(color: scope == e.key ? Colors.white : Colors.white70, fontWeight: FontWeight.w700),
                  selectedColor: const Color(0xFFB04DFF),
                  backgroundColor: Colors.white.withAlpha(16),
                  side: BorderSide.none,
                  showCheckmark: false,
                ),
            ]),
            const SizedBox(height: 20),
            SizedBox(
              height: 54,
              child: FilledButton.icon(
                onPressed: saving ? null : _save,
                icon: saving ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)) : const Icon(Icons.cloud_upload_rounded),
                label: Text(boxes.isEmpty ? 'ذخیره (بدون ماسک)' : 'ذخیره و اعمال برای همه دستگاه‌ها'),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'وضعیت فعلی: ${Watermark.boxCount} ماسک • منبع: ${_src(Watermark.source)}'
              '${Watermark.updated > 0 ? ' • ${DateTime.fromMillisecondsSinceEpoch(Watermark.updated).toString().substring(0, 16)}' : ''}',
              style: const TextStyle(color: Colors.white38, fontSize: 12),
            ),
          ]),
        ),
      ]),
    );
  }

  String _src(String s) => const {
        'asset': 'داخل برنامه',
        'server': 'سرور کلیپ‌ها',
        'class': 'کانال کلاس',
        'editor': 'همین دستگاه',
        'cache': 'ذخیره قبلی',
        'none': '—',
      }[s] ??
      s;

  Widget _hint(String t) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: Colors.white.withAlpha(14), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white12)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.tips_and_updates_rounded, color: Color(0xFFFFD25A)),
          const SizedBox(width: 8),
          Expanded(child: Text(t, style: const TextStyle(color: Colors.white70, height: 1.7, fontSize: 13))),
        ]),
      );

  Widget _label(String t) => Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(t, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)));

  Widget _btn(IconData ic, String t, VoidCallback? f) => OutlinedButton.icon(
        style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white24)),
        onPressed: f,
        icon: Icon(ic, size: 18),
        label: Text(t),
      );

  Widget _seekBar() => ValueListenableBuilder<VideoPlayerValue>(
        valueListenable: c,
        builder: (context, v, _) {
          final total = max(1, v.duration.inMilliseconds).toDouble();
          return Directionality(
            textDirection: TextDirection.ltr,
            child: Row(children: [
              IconButton(
                onPressed: () => v.isPlaying ? c.pause() : c.play(),
                icon: Icon(v.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded, color: Colors.white),
              ),
              Expanded(
                child: Slider(
                  value: v.position.inMilliseconds.toDouble().clamp(0.0, total),
                  max: total,
                  onChanged: (x) => c.seekTo(Duration(milliseconds: x.round())),
                ),
              ),
            ]),
          );
        },
      );
}

class _BoxesPainter extends CustomPainter {
  final List<Rect> boxes;
  final int? sel;
  _BoxesPainter(this.boxes, this.sel);
  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < boxes.length; i++) {
      final b = boxes[i];
      final r = Rect.fromLTRB(b.left * size.width, b.top * size.height, b.right * size.width, b.bottom * size.height);
      final on = i == sel;
      canvas.drawRect(r, Paint()..color = (on ? const Color(0xFFFF5FA2) : const Color(0xFFFFD25A)).withAlpha(45));
      canvas.drawRect(
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = on ? 2.5 : 2
          ..color = on ? const Color(0xFFFF5FA2) : const Color(0xFFFFD25A),
      );
      for (final p in [r.topLeft, r.topRight, r.bottomLeft, r.bottomRight]) {
        canvas.drawCircle(p, on ? 7 : 5, Paint()..color = Colors.white);
        canvas.drawCircle(p, on ? 7 : 5, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = on ? const Color(0xFFFF5FA2) : const Color(0xFFFFB547));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _BoxesPainter old) => true;
}
