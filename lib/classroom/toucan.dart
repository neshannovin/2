import 'dart:math';
import 'package:flutter/material.dart';

// =====================================================================
//  v3 – «آموزشگاه توکان» (Toucan Academy) brand for the online class:
//   ToucanLogo   – a hand-painted toucan (black body, white chest, rainbow
//                  beak) that gently bobs, with an orbit ring around it
//   ToucanHeader – the new lobby header: animated tropical-to-galaxy
//                  gradient, academy name, live notice and feature chips
// =====================================================================

class Toucan {
  static const name = 'آموزشگاه توکان';
  static const nameEn = 'Toucan Academy';
  static const tagline = 'کلاس زنده انگلیسی • تخته هوشمند • تکلیف و آزمون آنلاین';
  static const orange = Color(0xFFFF8A00);
  static const yellow = Color(0xFFFFD23F);
  static const red = Color(0xFFE63946);
  static const leaf = Color(0xFF06D6A0);
  static const night = Color(0xFF14102E);
  static const grad = [Color(0xFF0B3D2E), Color(0xFF06A77D), Color(0xFFFF8A00)];
}

class ToucanLogo extends StatefulWidget {
  final double size;
  const ToucanLogo({super.key, this.size = 76});
  @override
  State<ToucanLogo> createState() => _ToucanLogoState();
}

class _ToucanLogoState extends State<ToucanLogo> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(seconds: 4))..repeat();
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        width: widget.size,
        height: widget.size,
        child: AnimatedBuilder(animation: c, builder: (_, __) => CustomPaint(painter: _ToucanPainter(c.value))),
      );
}

class _ToucanPainter extends CustomPainter {
  final double t;
  _ToucanPainter(this.t);
  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, h = s.height;
    final c = Offset(w / 2, h / 2);
    // glowing disc
    canvas.drawCircle(c, w * 0.48, Paint()..shader = const RadialGradient(colors: [Color(0xFFFFF6D6), Color(0xFFFFD23F), Color(0xFFFF8A00)]).createShader(Rect.fromCircle(center: c, radius: w * 0.48)));
    // orbit ring + moon
    final ring = Rect.fromCenter(center: c, width: w * 1.0, height: h * 0.36);
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(-0.4);
    canvas.translate(-c.dx, -c.dy);
    canvas.drawOval(ring, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.025
      ..color = Colors.white.withAlpha(170));
    final a = t * 2 * pi;
    canvas.drawCircle(Offset(c.dx + cos(a) * ring.width / 2, c.dy + sin(a) * ring.height / 2), w * 0.045, Paint()..color = Colors.white);
    canvas.restore();
    // bird (bobbing)
    final bob = sin(t * 2 * pi) * h * 0.02;
    canvas.save();
    canvas.translate(0, bob);
    final body = Path()
      ..moveTo(w * 0.36, h * 0.30)
      ..quadraticBezierTo(w * 0.20, h * 0.45, w * 0.30, h * 0.72)
      ..quadraticBezierTo(w * 0.36, h * 0.86, w * 0.30, h * 0.94)
      ..lineTo(w * 0.42, h * 0.90)
      ..quadraticBezierTo(w * 0.52, h * 0.70, w * 0.52, h * 0.48)
      ..quadraticBezierTo(w * 0.52, h * 0.30, w * 0.36, h * 0.30)
      ..close();
    canvas.drawPath(body, Paint()..color = Toucan.night);
    // white chest
    final chest = Path()
      ..moveTo(w * 0.47, h * 0.38)
      ..quadraticBezierTo(w * 0.53, h * 0.48, w * 0.47, h * 0.58)
      ..quadraticBezierTo(w * 0.40, h * 0.50, w * 0.47, h * 0.38)
      ..close();
    canvas.drawPath(chest, Paint()..color = Colors.white);
    // beak
    final beak = Path()
      ..moveTo(w * 0.48, h * 0.33)
      ..quadraticBezierTo(w * 0.74, h * 0.26, w * 0.88, h * 0.40)
      ..quadraticBezierTo(w * 0.72, h * 0.44, w * 0.49, h * 0.44)
      ..close();
    canvas.drawPath(beak, Paint()..shader = const LinearGradient(colors: [Toucan.leaf, Toucan.yellow, Toucan.orange, Toucan.red]).createShader(Rect.fromLTWH(w * 0.48, h * 0.26, w * 0.42, h * 0.2)));
    canvas.drawPath(beak, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.012
      ..color = Toucan.night.withAlpha(120));
    // eye
    canvas.drawCircle(Offset(w * 0.42, h * 0.36), w * 0.05, Paint()..color = const Color(0xFF7CF5FF));
    canvas.drawCircle(Offset(w * 0.425, h * 0.36), w * 0.025, Paint()..color = Toucan.night);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ToucanPainter o) => o.t != t;
}

class ToucanHeader extends StatefulWidget {
  final String? notice;
  final bool loading;
  const ToucanHeader({super.key, this.notice, this.loading = false});
  @override
  State<ToucanHeader> createState() => _ToucanHeaderState();
}

class _ToucanHeaderState extends State<ToucanHeader> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(seconds: 10))..repeat(reverse: true);
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const feats = [
      ['🎥', 'ویدیو و صدای زنده'],
      ['🧑‍🏫', 'تخته هوشمند'],
      ['📊', 'نظرسنجی زنده'],
      ['💬', 'چت کلاس'],
      ['📝', 'تکلیف و آزمون'],
      ['📁', 'فایل‌های کلاس'],
    ];
    return AnimatedBuilder(
      animation: c,
      builder: (context, child) {
        final v = c.value;
        return Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            gradient: LinearGradient(
              begin: Alignment(-1 + v, -1),
              end: Alignment(1, 1 - v),
              colors: const [Color(0xFF14102E), Color(0xFF0B3D2E), Color(0xFF06A77D), Color(0xFFFF8A00)],
              stops: const [0, 0.35, 0.7, 1],
            ),
            boxShadow: [BoxShadow(color: Toucan.orange.withAlpha(70), blurRadius: 30, spreadRadius: -6, offset: const Offset(0, 14))],
          ),
          child: child,
        );
      },
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Row(children: [
          ToucanLogo(size: 78),
          SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(Toucan.name, style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900)),
              Text(Toucan.nameEn, textDirection: TextDirection.ltr, style: TextStyle(color: Toucan.yellow, fontSize: 13, fontWeight: FontWeight.w800, letterSpacing: 1.2)),
              SizedBox(height: 4),
              Text(Toucan.tagline, style: TextStyle(color: Colors.white70, fontSize: 12, height: 1.5)),
            ]),
          ),
        ]),
        const SizedBox(height: 14),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final f in feats)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(color: Colors.white.withAlpha(30), borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.white.withAlpha(50))),
              child: Text('${f[0]} ${f[1]}', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
            ),
        ]),
        const SizedBox(height: 14),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: Colors.black.withAlpha(60), borderRadius: BorderRadius.circular(16), border: Border.all(color: Toucan.yellow.withAlpha(90))),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('📢 ', style: TextStyle(fontSize: 16)),
            Expanded(
              child: Text(
                widget.loading ? 'در حال دریافت اطلاعیه آموزشگاه…' : ((widget.notice == null || widget.notice!.isEmpty) ? 'اطلاعیه‌ای از آموزشگاه ثبت نشده است.' : widget.notice!),
                style: const TextStyle(color: Colors.white, height: 1.6),
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}
