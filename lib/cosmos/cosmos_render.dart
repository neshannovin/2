import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'cosmos_data.dart';

// =====================================================================
//  Shavix 4 – realistic cosmic renderer
//   • procedural, seamless planet textures generated once in a background
//     isolate (3-D value-noise fBm sampled on the sphere: no seams, no
//     pinched poles): cratered moons, banded gas giants with storms,
//     Earth-like worlds with oceans, continents, ice and a cloud layer,
//     Mars with polar caps and Valles Marineris, Pluto with its heart,
//     lava worlds, Io, Europa, Titan, the granulated Sun …
//   • true orthographic sphere mapping on the GPU (Canvas.drawVertices
//     with an ImageShader) – the planet really turns, with axial tilt
//     and viewing elevation, then physically-motivated shading: limb
//     darkening, soft terminator, atmospheric rim + halo, ocean glint
//   • rings with Cassini division, stars with corona/rays/spikes, real
//     Moon phases, nebulae, a spiral galaxy and a Gargantua-style black
//     hole with a lensed, Doppler-beamed accretion disk
//  Everything degrades gracefully: until a texture is ready a shaded
//  gradient sphere is drawn.
// =====================================================================

// ------------------------------------------------------------- noise (isolate-safe)
int _hash(int x, int y, int z, int s) {
  var h = (x * 374761393 + y * 668265263 + z * 1440662683 + s * 1274126177) & 0xFFFFFFFF;
  h = ((h ^ (h >> 13)) * 1103515245) & 0xFFFFFFFF;
  h = h ^ (h >> 16);
  return h & 0xFFFF;
}

double _vnoise(double x, double y, double z, int s) {
  final xi = x.floor(), yi = y.floor(), zi = z.floor();
  final xf = x - xi, yf = y - yi, zf = z - zi;
  final u = xf * xf * (3 - 2 * xf), v = yf * yf * (3 - 2 * yf), w = zf * zf * (3 - 2 * zf);
  double c(int dx, int dy, int dz) => _hash(xi + dx, yi + dy, zi + dz, s) / 65535.0;
  final x00 = c(0, 0, 0) + (c(1, 0, 0) - c(0, 0, 0)) * u;
  final x10 = c(0, 1, 0) + (c(1, 1, 0) - c(0, 1, 0)) * u;
  final x01 = c(0, 0, 1) + (c(1, 0, 1) - c(0, 0, 1)) * u;
  final x11 = c(0, 1, 1) + (c(1, 1, 1) - c(0, 1, 1)) * u;
  final y0 = x00 + (x10 - x00) * v;
  final y1 = x01 + (x11 - x01) * v;
  return y0 + (y1 - y0) * w;
}

double _fbm(double x, double y, double z, int oct, int s) {
  var sum = 0.0, amp = 0.5, f = 1.0, norm = 0.0;
  for (var i = 0; i < oct; i++) {
    sum += amp * _vnoise(x * f, y * f, z * f, s + i * 131);
    norm += amp;
    amp *= 0.5;
    f *= 2.03;
  }
  return sum / norm;
}

double _ridged(double x, double y, double z, int oct, int s) => 1 - (2 * _fbm(x, y, z, oct, s) - 1).abs();

double _sstep(double a, double b, double x) {
  final t = ((x - a) / (b - a)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

class _Rgb {
  double r, g, b;
  _Rgb(this.r, this.g, this.b);
  factory _Rgb.of(int argb) => _Rgb(((argb >> 16) & 255).toDouble(), ((argb >> 8) & 255).toDouble(), (argb & 255).toDouble());
  _Rgb mix(_Rgb o, double t) => _Rgb(r + (o.r - r) * t, g + (o.g - g) * t, b + (o.b - b) * t);
  _Rgb scale(double k) => _Rgb(r * k, g * k, b * k);
  _Rgb add(_Rgb o, double k) => _Rgb(r + o.r * k, g + o.g * k, b + o.b * k);
}

_Rgb _ramp(List<_Rgb> p, double t) {
  if (p.length == 1) return p[0];
  final x = t.clamp(0.0, 0.9999) * (p.length - 1);
  final i = x.floor();
  return p[i].mix(p[i + 1], x - i);
}

class _Spot {
  final double x, y, z, rad;
  final double kind;
  _Spot(this.x, this.y, this.z, this.rad, this.kind);
}

List<_Spot> _spots(int n, int seed, double minR, double maxR, {double latLimit = 1.0}) {
  final rnd = Random(seed);
  return List.generate(n, (_) {
    final lon = rnd.nextDouble() * 2 * pi;
    final lat = asin((rnd.nextDouble() * 2 - 1) * latLimit);
    final rad = minR + pow(rnd.nextDouble(), 3) * (maxR - minR);
    return _Spot(cos(lat) * sin(lon), sin(lat), cos(lat) * cos(lon), rad, rnd.nextDouble());
  });
}

/// Background-isolate texture generator. Message:
/// [kind, seed, width, height, palette(List<int> ARGB)]. Returns opaque RGBA.
Uint8List cosmoGenerateTexture(List<Object> m) {
  final kind = m[0] as String;
  final seed = m[1] as int;
  final w = m[2] as int;
  final h = m[3] as int;
  final pal = [for (final c in (m[4] as List)) _Rgb.of(c as int)];
  final out = Uint8List(w * h * 4);
  final isFlat = kind == 'milkyway' || kind == 'galaxy' || kind.startsWith('nebula');

  final craters = kind == 'cratered'
      ? _spots(seed == 31 ? 90 : 120, seed, 0.015, 0.16)
      : (kind == 'mars' ? _spots(60, seed, 0.008, 0.07) : const <_Spot>[]);
  final ioSpots = kind == 'io' ? _spots(55, seed, 0.02, 0.09) : const <_Spot>[];
  final sunspots = kind == 'sun' ? _spots(7, seed, 0.02, 0.05, latLimit: 0.5) : const <_Spot>[];

  for (var j = 0; j < h; j++) {
    for (var i = 0; i < w; i++) {
      _Rgb col;
      if (isFlat) {
        col = _flatPixel(kind, i / (w - 1), j / (h - 1), seed, pal);
      } else {
        final lon = i / w * 2 * pi;
        final lat = (0.5 - j / (h - 1)) * pi;
        final x = cos(lat) * sin(lon), y = sin(lat), z = cos(lat) * cos(lon);
        col = _spherePixel(kind, x, y, z, lat, lon, seed, pal, craters, ioSpots, sunspots);
      }
      final o = (j * w + i) * 4;
      out[o] = col.r.round().clamp(0, 255);
      out[o + 1] = col.g.round().clamp(0, 255);
      out[o + 2] = col.b.round().clamp(0, 255);
      out[o + 3] = 255;
    }
  }
  return out;
}

double _craterShade(List<_Spot> cs, double x, double y, double z) {
  var k = 0.0;
  for (final c in cs) {
    final dx = x - c.x, dy = y - c.y, dz = z - c.z;
    final d2 = dx * dx + dy * dy + dz * dz;
    final lim = c.rad * 1.35;
    if (d2 > lim * lim) continue;
    final q = sqrt(d2) / c.rad;
    if (q < 1) {
      k -= 0.20 * (1 - q * q) * (0.6 + 0.4 * c.kind);
      if (q < 0.18 && c.rad > 0.08) k += 0.10; // central peak
    }
    final rim = 1 - ((q - 1).abs() / 0.25);
    if (rim > 0) k += 0.16 * rim * (0.5 + 0.5 * c.kind);
  }
  return k;
}

_Rgb _spherePixel(String kind, double x, double y, double z, double lat, double lon, int s, List<_Rgb> pal, List<_Spot> craters, List<_Spot> io, List<_Spot> sunspots) {
  switch (kind) {
    case 'cratered':
      {
        final n = _fbm(x * 2.6, y * 2.6, z * 2.6, 6, s);
        final fine = _fbm(x * 14, y * 14, z * 14, 3, s + 9);
        var col = _ramp(pal, (1 - n) * 0.75 + 0.05);
        if (s == 31) {
          final m = _fbm(x * 1.3 + 4, y * 1.3, z * 1.3, 4, s + 3);
          col = col.mix(pal.last.scale(0.85), _sstep(0.50, 0.60, m) * 0.55); // lunar maria
        }
        final k = _craterShade(craters, x, y, z);
        return col.scale(0.92 + 0.16 * fine + k);
      }
    case 'gas':
      {
        final tq = _fbm(x * 3, y * 3, z * 3, 5, s);
        final tq2 = _fbm(x * 9, y * 9, z * 9, 3, s + 3);
        final yy = y + (tq - 0.5) * (s == 53 ? 0.16 : 0.07) + (tq2 - 0.5) * (s == 53 ? 0.05 : 0.02);
        final t = 0.5 + 0.5 * sin(yy * pi * (s == 53 ? 6.2 : 7.5) + 0.8 * sin(yy * pi * 13));
        var col = _ramp(pal, s == 53 ? t : 0.25 + t * 0.5);
        final streak = _fbm(x * 3, y * 46, z * 3, 3, s + 5);
        col = col.scale(0.9 + 0.2 * streak);
        if (s == 53) {
          // Great Red Spot
          var dl = lon - 1.2;
          if (dl > pi) dl -= 2 * pi;
          if (dl < -pi) dl += 2 * pi;
          final ex = dl * cos(lat) / 0.2, ey = (lat + 0.38) / 0.09;
          final d = sqrt(ex * ex + ey * ey);
          if (d < 1.4) {
            final swirl = _fbm(ex * 2 + d * 3, ey * 2, 1.7, 3, s + 11);
            final spot = _Rgb(196, 98, 66).mix(_Rgb(232, 170, 128), swirl * 0.6);
            col = col.mix(spot, (1 - _sstep(0.75, 1.4, d)) * 0.95);
          }
          // white ovals
          final ov = _fbm(x * 9, y * 9, z * 9, 2, s + 21);
          if ((lat + 0.62).abs() < 0.03 && ov > 0.62) col = col.mix(_Rgb(250, 244, 230), 0.7);
        }
        return col;
      }
    case 'ice':
      {
        final n = _fbm(x * 2.2, y * 2.2, z * 2.2, 4, s);
        final t = 0.5 + 0.5 * sin(y * pi * 3.0 + (n - 0.5) * 1.2);
        var col = _ramp(pal, 0.2 + t * 0.6).scale(0.95 + 0.1 * n);
        if (s == 79) {
          var dl = lon - 2.0;
          if (dl > pi) dl -= 2 * pi;
          if (dl < -pi) dl += 2 * pi;
          final ex = dl * cos(lat) / 0.17, ey = (lat + 0.35) / 0.07;
          final d = sqrt(ex * ex + ey * ey);
          if (d < 1) col = col.mix(_Rgb(18, 30, 90), (1 - d) * 0.8);
          final cl = _fbm(x * 4, y * 30, z * 4, 3, s + 4);
          if (cl > 0.66 && ((lat + 0.25).abs() < 0.05 || (lat - 0.45).abs() < 0.04)) col = col.mix(_Rgb(235, 245, 255), (cl - 0.66) * 3);
        }
        return col;
      }
    case 'earth':
      {
        final wq = _fbm(x * 2.2 + 9, y * 2.2, z * 2.2, 4, s + 40) - 0.5;
        final c = _fbm(x * 1.5 + wq * 0.9, y * 1.5 - wq * 0.6, z * 1.5 + wq * 0.7, 7, s);
        final al = lat.abs();
        const sea = 0.53;
        _Rgb col;
        if (c < sea) {
          final depth = ((sea - c) * 7).clamp(0.0, 1.0);
          col = pal[1].mix(pal[0], depth);
        } else {
          final e = (c - sea) / (1 - sea);
          final dry = _fbm(x * 3 + 5, y * 3, z * 3, 4, s + 2);
          final desertBelt = 1 - ((al - 0.42).abs() / 0.25).clamp(0.0, 1.0);
          final desert = _sstep(0.45, 0.65, dry * 0.6 + desertBelt * 0.55);
          col = pal[2].mix(pal[3], desert);
          col = col.mix(_Rgb(110, 98, 84), _sstep(0.25, 0.55, e) * 0.7);
          if (e > 0.55) col = col.mix(_Rgb(240, 240, 245), _sstep(0.55, 0.75, e));
          col = col.scale(0.85 + 0.3 * _fbm(x * 12, y * 12, z * 12, 2, s + 8));
        }
        final ice = _sstep(1.12, 1.22, al + (_fbm(x * 5, y * 5, z * 5, 3, s + 4) - 0.5) * 0.25);
        return col.mix(_Rgb(240, 246, 252), ice);
      }
    case 'clouds':
      {
        final wx = _fbm(x * 2, y * 2, z * 2, 3, s) - 0.5;
        final n = _fbm(x * 2.8 + wx * 2, y * 4.0 + wx, z * 2.8 - wx * 2, 6, s + 1);
        final band = 0.06 * cos(lat * 6);
        final cl = _sstep(0.50, 0.74, n + band);
        final v = 255 * cl * 0.95;
        return _Rgb(v, v, v);
      }
    case 'venus':
      {
        final q = _fbm(x * 2, y * 2, z * 2, 4, s);
        final n = _fbm(x * 3 + q * 1.6, y * 3 + q, z * 3 - q * 1.6, 5, s + 1);
        final t = 0.5 + 0.5 * sin(y * 5 + n * 4.2);
        return _ramp(pal, t * 0.8 + 0.1).scale(0.92 + 0.12 * n);
      }
    case 'mars':
      {
        final n = _fbm(x * 2.2, y * 2.2, z * 2.2, 6, s);
        var col = _ramp(pal, 0.1 + 0.55 * (1 - n));
        final m = _fbm(x * 1.3 + 7 + n, y * 1.3, z * 1.3, 5, s + 3);
        col = col.mix(pal[2], _sstep(0.50, 0.62, m) * 0.75);
        col = col.scale(0.82 + 0.36 * _fbm(x * 9, y * 9, z * 9, 4, s + 12));
        // Valles Marineris
        if (lon > 1.0 && lon < 2.5) {
          final vm = (lat + 0.14 + 0.03 * sin(lon * 5)).abs();
          if (vm < 0.018) col = col.scale(0.6 + vm * 15);
        }
        col = col.scale(1 + _craterShade(craters, x, y, z) * 0.8);
        final capN = _sstep(1.28, 1.36, lat + (_fbm(x * 6, y * 6, z * 6, 3, s + 7) - 0.5) * 0.18);
        final capS = _sstep(1.36, 1.44, -lat + (_fbm(x * 6, y * 6, z * 6, 3, s + 8) - 0.5) * 0.18);
        return col.mix(_Rgb(245, 240, 236), max(capN, capS));
      }
    case 'lava':
      {
        final r = _ridged(x * 3, y * 3, z * 3, 5, s);
        final crack = pow(r, 7).toDouble();
        final crust = pal[0].mix(pal[1], _fbm(x * 6, y * 6, z * 6, 3, s + 2));
        final glow = pal[2].mix(pal[3], pow(r, 14).toDouble());
        return crust.mix(glow, crack);
      }
    case 'io':
      {
        final n = _fbm(x * 3, y * 3, z * 3, 5, s);
        var col = _ramp(pal, n * 0.7);
        final frost = _fbm(x * 2 + 3, y * 2, z * 2, 3, s + 5);
        col = col.mix(_Rgb(245, 240, 215), _sstep(0.58, 0.7, frost) * 0.6);
        for (final p in io) {
          final dx = x - p.x, dy = y - p.y, dz = z - p.z;
          final d = sqrt(dx * dx + dy * dy + dz * dz) / p.rad;
          if (d < 2.2) {
            if (d < 0.35) {
              col = col.mix(_Rgb(30, 18, 12), 0.85);
            } else {
              col = col.mix(p.kind > 0.5 ? _Rgb(200, 70, 30) : _Rgb(160, 110, 50), (1 - _sstep(0.35, 2.2, d)) * 0.7);
            }
          }
        }
        return col;
      }
    case 'europa':
      {
        final n = _fbm(x * 3, y * 3, z * 3, 4, s);
        var col = pal[0].mix(pal[1], n);
        for (var k = 0; k < 3; k++) {
          final r = _ridged(x * (2.0 + k * 1.7), y * (2.0 + k * 1.7), z * (2.0 + k * 1.7), 3, s + k * 7);
          final line = pow(r, 40 - k * 8).toDouble();
          col = col.mix(pal[2], line * (0.75 - k * 0.15));
        }
        final chaos = _fbm(x * 5 + 2, y * 5, z * 5, 3, s + 30);
        return col.mix(pal[2].scale(1.1), _sstep(0.66, 0.74, chaos) * 0.5);
      }
    case 'titan':
      {
        final n = _fbm(x * 2, y * 2, z * 2, 4, s);
        final t = 0.5 + 0.5 * sin(y * 2.5 + n);
        var col = _ramp(pal, 0.25 + t * 0.45);
        final dunes = _fbm(x * 4, y * 4, z * 4, 4, s + 3);
        if (lat.abs() < 0.5) col = col.mix(pal[2], _sstep(0.55, 0.7, dunes) * 0.25);
        return col;
      }
    case 'pluto':
      {
        final n = _fbm(x * 2.6, y * 2.6, z * 2.6, 5, s);
        var col = _ramp(pal, 0.15 + 0.6 * n);
        double lobe(double clon, double clat, double rr) {
          var dl = lon - clon;
          if (dl > pi) dl -= 2 * pi;
          if (dl < -pi) dl += 2 * pi;
          final ex = dl * cos(lat), ey = lat - clat;
          return sqrt(ex * ex + ey * ey) / rr;
        }
        final heart = min(lobe(pi - 0.28, 0.32, 0.36), lobe(pi + 0.34, 0.22, 0.30));
        final hv = 1 - _sstep(0.8, 1.05, heart + (_fbm(x * 8, y * 8, z * 8, 2, s + 4) - 0.5) * 0.3);
        col = col.mix(_Rgb(246, 238, 226), hv * 0.95);
        if (lon > 0.15 && lon < 2.6 && (lat + 0.1).abs() < 0.28) {
          final band = 1 - _sstep(0.12, 0.28, (lat + 0.1).abs());
          col = col.mix(_Rgb(92, 48, 32), band * 0.75 * _sstep(0.15, 0.6, lon) * (1 - _sstep(2.0, 2.6, lon)));
        }
        return col;
      }
    case 'sun':
      {
        final g = _fbm(x * 22, y * 22, z * 22, 3, s);
        final big = _fbm(x * 3, y * 3, z * 3, 3, s + 2);
        var col = _ramp([pal[2], pal[1], pal[0]], 0.3 + 0.45 * g + 0.25 * big);
        for (final p in sunspots) {
          final dx = x - p.x, dy = y - p.y, dz = z - p.z;
          final d = sqrt(dx * dx + dy * dy + dz * dz) / p.rad;
          if (d < 1) col = col.scale(d < 0.45 ? 0.25 : 0.25 + (d - 0.45) / 0.55 * 0.7);
        }
        return col;
      }
    case 'starcells':
      {
        final g = _fbm(x * 6, y * 6, z * 6, 4, s);
        final v = 170 + 85 * g;
        return _Rgb(v, v, v);
      }
  }
  return pal.first;
}

_Rgb _flatPixel(String kind, double u, double v, int s, List<_Rgb> pal) {
  if (kind == 'milkyway') {
    final cy = 0.5 + 0.05 * sin(u * 2 * pi * 1.3);
    final dv = (v - cy) / 0.17;
    final band = exp(-dv * dv);
    final bul = exp(-pow((u - 0.55) / 0.13, 2) - pow((v - cy) / 0.11, 2));
    final n = _fbm(u * 9, v * 9, 3.3, 6, s);
    final dl = _ridged(u * 7, v * 16, 1.1, 5, s + 4);
    final dust = _sstep(0.55, 0.9, dl) * exp(-pow((v - cy) / 0.06, 2));
    final cloud = band * (0.25 + 1.0 * n * n) * (1 - 0.85 * dust) + bul * 0.95 * (1 - 0.75 * dust);
    final warm = _Rgb(255, 226, 190), cool = _Rgb(176, 192, 255);
    var col = cool.mix(warm, (bul * 1.4 + band * 0.25).clamp(0.0, 1.0)).scale(cloud * 0.95);
    final sp = _hash((u * 4000).floor(), (v * 2000).floor(), 7, s) / 65535.0;
    if (sp > 0.993) col = col.add(_Rgb(255, 255, 255), (sp - 0.993) / 0.007 * (0.25 + band * 0.75));
    return col;
  }
  final x = u * 2 - 1, y = v * 2 - 1;
  final r = sqrt(x * x + y * y);
  if (kind == 'galaxy') {
    final th = atan2(y, x);
    final n = _fbm(x * 7, y * 7, 0.5, 5, s);
    final n2 = _fbm(x * 16, y * 16, 1.5, 4, s + 2);
    final ph = 2 * (th - 4.0 * log(r + 0.05)) + (n - 0.5) * 1.6;
    final arm = 0.5 + 0.5 * cos(ph);
    final dust = pow(0.5 + 0.5 * cos(ph + 0.55), 10).toDouble() * ((r > 0.1 && r < 0.9) ? 1.0 : 0.0);
    final disk = exp(-r * 2.6) * (0.3 + 1.9 * pow(arm, 5) * (0.3 + n2 * 1.2)) * (1 - 0.85 * dust);
    final bulge = exp(-pow(r / 0.12, 2)) * 1.6 + exp(-pow(r / 0.3, 2)) * 0.25;
    var col = pal[1].scale(disk).add(pal[0], bulge + disk * 0.4);
    final knot = _hash((u * 900).floor(), (v * 900).floor(), 3, s) / 65535.0;
    if (knot > 0.9975 && arm > 0.7 && r < 0.8) col = col.add(_Rgb(255, 120, 170), 0.6);
    final sp = _hash((u * 1400).floor(), (v * 1400).floor(), 5, s) / 65535.0;
    if (sp > 0.996) col = col.add(_Rgb(255, 255, 255), 0.5 * exp(-r * 2));
    return col.scale(1 - _sstep(0.85, 1.0, r));
  }
  if (kind == 'nebula_pillars') {
    final gas = _fbm(x * 2.2 + 3, y * 2.2, 0.7, 6, s);
    final fall = exp(-r * r * 1.1);
    var col = pal[2].mix(pal[1], gas).scale((0.25 + gas * 0.9) * fall * 1.2);
    // three pillars rising from the bottom
    const px = [-0.42, 0.02, 0.45];
    const top = [-0.55, -0.15, 0.2];
    const wd = [0.15, 0.11, 0.09];
    for (var k = 0; k < 3; k++) {
      if (y < top[k]) continue;
      final wob = 0.06 * sin(y * 7 + k) + (_fbm(x * 6, y * 6, k.toDouble(), 3, s + k) - 0.5) * 0.12;
      final half = wd[k] * (0.55 + 0.6 * (y - top[k]));
      final dx = (x - px[k] - wob).abs();
      if (dx < half * 1.25) {
        final edge = dx / half;
        final tipDist = ((y - top[k]) / 0.12).clamp(0.0, 1.0);
        final body = pal[0].scale(0.18 + 0.12 * _fbm(x * 12, y * 12, 2, 3, s + 9));
        final rim = pal[3].scale(1.1);
        var pc = body.mix(rim, _sstep(0.75, 1.0, edge) * 0.9 + (1 - tipDist) * 0.6);
        if (edge > 1) pc = col.mix(rim, (1.25 - edge) / 0.25 * 0.7);
        col = pc;
      }
    }
    final sp = _hash((u * 1200).floor(), (v * 1200).floor(), 9, s) / 65535.0;
    if (sp > 0.997) col = col.add(_Rgb(255, 250, 240), 0.7);
    return col;
  }
  // generic emission nebula (Orion)
  final qx = _fbm(x * 2, y * 2, 0.3, 4, s), qy = _fbm(x * 2 + 5.2, y * 2 + 1.3, 0.3, 4, s + 1);
  final n = _fbm(x * 2.4 + qx * 1.8, y * 2.4 + qy * 1.8, 0.9, 6, s + 2);
  final fall = exp(-r * r * 1.7);
  final dens = pow(n, 2.0).toDouble() * fall * 2.4;
  final dust = _sstep(0.6, 0.85, _ridged(x * 3 + 1, y * 3, 2.2, 4, s + 3)) * 0.7;
  var col = _ramp(pal, (n * 0.9 + r * 0.4).clamp(0.0, 1.0)).scale(dens * (1 - dust));
  final core = exp(-pow(r / 0.12, 2));
  col = col.add(_Rgb(230, 250, 255), core * 0.9);
  final sp = _hash((u * 1200).floor(), (v * 1200).floor(), 9, s) / 65535.0;
  if (sp > 0.996) col = col.add(_Rgb(255, 255, 255), 0.6);
  return col;
}

// ------------------------------------------------------------- texture cache
class CosmoTex {
  static final Map<String, ui.Image> _img = {};
  static final Set<String> _pending = {};
  static final ValueNotifier<int> ready = ValueNotifier<int>(0);

  static ui.Image? get(String key, String kind, int seed, List<Color> pal, {int w = 640, int h = 320}) {
    final im = _img[key];
    if (im != null) return im;
    if (_pending.add(key)) unawaited(_make(key, kind, seed, pal, w, h));
    return null;
  }

  static Future<void> _make(String key, String kind, int seed, List<Color> pal, int w, int h) async {
    try {
      final msg = <Object>[kind, seed, w, h, pal.map((c) => c.toARGB32()).toList()];
      final px = await compute(cosmoGenerateTexture, msg);
      final c = Completer<ui.Image>();
      ui.decodeImageFromPixels(px, w, h, ui.PixelFormat.rgba8888, c.complete);
      _img[key] = await c.future;
      ready.value++;
    } catch (e) {
      debugPrint('cosmos texture $key failed: $e');
    }
  }

  static ui.Image? surface(Body b) {
    final t = b.look.tex;
    if (t == 'none') return null;
    if (t == 'star') return get('starcells', 'starcells', 5, const [Colors.white], w: 384, h: 192);
    return get(b.id, t, b.look.seed, b.look.palette, w: t == 'sun' ? 512 : 640, h: t == 'sun' ? 256 : 320);
  }

  static ui.Image? clouds(Body b) => b.look.clouds ? get('${b.id}_clouds', 'clouds', b.look.seed + 7, const [Colors.white]) : null;

  static ui.Image? milkyWay() => get('milkyway', 'milkyway', 7, const [Colors.white], w: 1024, h: 512);

  static ui.Image? deep(Body b) {
    if (b.kind == BodyKind.galaxy) return get(b.id, 'galaxy', b.look.seed, b.look.palette, w: 512, h: 512);
    if (b.kind == BodyKind.nebula) return get(b.id, b.id == 'pillars' ? 'nebula_pillars' : 'nebula', b.look.seed, b.look.palette, w: 512, h: 512);
    return null;
  }

  /// Warm up the textures that are needed right away.
  static void prewarm(Iterable<Body> bodies) {
    milkyWay();
    for (final b in bodies) {
      surface(b);
      clouds(b);
      deep(b);
    }
  }
}

// ------------------------------------------------------------- sphere mesh
class _Mesh {
  final Float32List unit; // x,y per vertex (unit disk, local frame)
  final Float32List lon; // unwrapped longitude per vertex
  final Float32List v; // texture v (0..1)
  _Mesh(this.unit, this.lon, this.v);

  static final Map<String, _Mesh> _cache = {};

  static _Mesh of(int rings, int sectors, double elev) {
    final key = '$rings/$sectors/${elev.toStringAsFixed(2)}';
    return _cache[key] ??= _build(rings, sectors, elev);
  }

  static _Mesh _build(int rings, int sectors, double e) {
    final ce = cos(e), se = sin(e);
    // grid vertices
    final gx = <double>[], gy = <double>[], glon = <double>[], glat = <double>[];
    int id(int k, int i) => k * (sectors + 1) + i;
    for (var k = 0; k <= rings; k++) {
      final rho = sin(k / rings * pi / 2);
      for (var i = 0; i <= sectors; i++) {
        final phi = i / sectors * 2 * pi;
        final sx = rho * cos(phi), sy = rho * sin(phi);
        final x = sx, y = -sy;
        final z = sqrt(max(0.0, 1 - x * x - y * y));
        final yb = y * ce + z * se;
        final zb = -y * se + z * ce;
        gx.add(sx);
        gy.add(sy);
        glon.add(atan2(x, zb));
        glat.add(asin(yb.clamp(-1.0, 1.0)));
      }
    }
    final tris = <int>[];
    for (var k = 0; k < rings; k++) {
      for (var i = 0; i < sectors; i++) {
        final a = id(k, i), b = id(k, i + 1), c = id(k + 1, i), d = id(k + 1, i + 1);
        tris.addAll([a, c, d, a, d, b]);
      }
    }
    final n = tris.length;
    final unit = Float32List(n * 2), lon = Float32List(n), vv = Float32List(n);
    for (var t = 0; t < n; t += 3) {
      final l0 = glon[tris[t]];
      for (var q = 0; q < 3; q++) {
        final g = tris[t + q];
        var l = glon[g];
        while (l - l0 > pi) {
          l -= 2 * pi;
        }
        while (l - l0 < -pi) {
          l += 2 * pi;
        }
        unit[(t + q) * 2] = gx[g];
        unit[(t + q) * 2 + 1] = gy[g];
        lon[t + q] = l;
        vv[t + q] = 0.5 - glat[g] / pi;
      }
    }
    return _Mesh(unit, lon, vv);
  }
}

// ------------------------------------------------------------- painter kit
class CosmoPaint {
  static final Float64List _identity = Float64List.fromList(const <double>[1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0]);
  static const Offset defaultLight = Offset(-0.72, -0.5);

  /// Paint any body at [c] with visual radius [r].
  static void body(Canvas canvas, Body b, Offset c, double r, double t,
      {Offset light = defaultLight, double spin = 0, bool detail = true, double? moonPhase, double opacity = 1}) {
    if (r <= 0.5) return;
    switch (b.kind) {
      case BodyKind.star:
        star(canvas, b, c, r, t, detail: detail);
        return;
      case BodyKind.nebula:
        nebula(canvas, b, c, r, t, opacity: opacity);
        return;
      case BodyKind.galaxy:
        galaxy(canvas, b, c, r, t, opacity: opacity);
        return;
      case BodyKind.blackHole:
        blackHole(canvas, b, c, r, t, detail: detail);
        return;
      default:
        sphere(canvas, b, c, r, t, light: light, spin: spin, detail: detail, moonPhase: moonPhase);
    }
  }

  static double elevationOf(Body b) => b.look.rings ? 0.40 : 0.18;

  static void _texSphere(Canvas canvas, ui.Image img, Offset c, double r, double rot, double tilt, double elev,
      {BlendMode blend = BlendMode.srcOver, bool detail = true, ColorFilter? filter, double opacity = 1}) {
    final m = _Mesh.of(detail ? 26 : 14, detail ? 56 : 30, elev);
    final n = m.lon.length;
    final pos = Float32List(n * 2), tex = Float32List(n * 2);
    final wImg = img.width.toDouble(), hImg = img.height.toDouble() - 1;
    final rr = rot % (2 * pi);
    for (var k = 0; k < n; k++) {
      pos[k * 2] = m.unit[k * 2] * r;
      pos[k * 2 + 1] = m.unit[k * 2 + 1] * r;
      tex[k * 2] = (m.lon[k] + rr) / (2 * pi) * wImg;
      tex[k * 2 + 1] = m.v[k] * hImg;
    }
    final paint = Paint()
      ..shader = ui.ImageShader(img, ui.TileMode.repeated, ui.TileMode.clamp, _identity, filterQuality: FilterQuality.medium)
      ..blendMode = blend
      ..isAntiAlias = true;
    if (filter != null) paint.colorFilter = filter;
    if (opacity < 1) paint.color = Color.fromRGBO(255, 255, 255, opacity);
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(tilt);
    canvas.drawVertices(ui.Vertices.raw(ui.VertexMode.triangles, pos, textureCoordinates: tex), BlendMode.srcOver, paint);
    canvas.restore();
  }

  static Offset _norm(Offset l) {
    final d = l.distance;
    return d == 0 ? const Offset(-0.7, -0.5) : l / d;
  }

  static void sphere(Canvas canvas, Body b, Offset c, double r, double t,
      {Offset light = defaultLight, double spin = 0, bool detail = true, double? moonPhase}) {
    final look = b.look;
    final L = _norm(light);
    final elev = elevationOf(b);
    final rect = Rect.fromCircle(center: c, radius: r);
    final atmo = look.atmosphere.withAlpha(255);

    if (look.rings) _rings(canvas, b, c, r, false, L);

    // outer halo (behind)
    if (look.atmo > 0) {
      // centred toward the light so that the halo fades out on the night side
      final hc = c + L * r * 0.18;
      canvas.drawCircle(
          hc,
          r * 1.10,
          Paint()
            ..shader = ui.Gradient.radial(hc, r * 1.10, [atmo.withAlpha(0), atmo.withAlpha((185 * look.atmo).round()), atmo.withAlpha((65 * look.atmo).round()), atmo.withAlpha(0)],
                [0.745, 0.79, 0.86, 1.0])
            ..blendMode = BlendMode.screen);
    }

    final img = CosmoTex.surface(b);
    final rot = t * look.spin + spin;
    if (img != null) {
      // dark base so that the mesh never shows background through hairlines
      canvas.drawCircle(c, r * 0.995, Paint()..color = Colors.black);
      _texSphere(canvas, img, c, r, rot, look.tilt, elev, detail: detail);
      final cl = CosmoTex.clouds(b);
      if (cl != null) _texSphere(canvas, cl, c, r * 1.004, rot * 1.18 + 0.7, look.tilt, elev, blend: BlendMode.screen, detail: detail, opacity: 0.92);
    } else {
      canvas.drawCircle(
          c,
          r,
          Paint()
            ..shader = ui.Gradient.radial(c + L * r * 0.35, r * 1.3, [look.palette.first, look.palette[min(1, look.palette.length - 1)], look.palette.last], [0, 0.55, 1]));
    }

    canvas.save();
    canvas.clipPath(Path()..addOval(rect));
    // limb darkening
    canvas.drawCircle(c, r, Paint()..shader = ui.Gradient.radial(c, r, [const Color(0x00000000), const Color(0x00000000), const Color(0x66000000)], [0, 0.68, 1]));
    // atmospheric rim scattering
    if (look.atmo > 0) {
      canvas.drawCircle(
          c,
          r,
          Paint()
            ..shader = ui.Gradient.radial(c, r, [atmo.withAlpha(0), atmo.withAlpha(0), atmo.withAlpha((210 * look.atmo).round())], [0, 0.80, 1])
            ..blendMode = BlendMode.screen);
    }
    // ocean glint
    if (look.tex == 'earth') {
      final g = c + L * r * 0.42;
      canvas.drawCircle(g, r * 0.32, Paint()..shader = ui.Gradient.radial(g, r * 0.32, [const Color(0x38FFFFFF), const Color(0x00FFFFFF)]));
    }
    if (look.rings) _ringShadow(canvas, b, c, r);
    // terminator / night side
    if (moonPhase != null) {
      _phaseShadow(canvas, c, r, moonPhase);
    } else {
      final soft = look.atmo > 0.4 ? 0.20 : 0.10;
      canvas.drawCircle(
          c,
          r * 2.0,
          Paint()
            ..shader = ui.Gradient.radial(c + L * r * 0.85, r * 1.85, [const Color(0x00000000), const Color(0x00000000), const Color(0xD2000000), const Color(0xF6000000)],
                [0, 0.36, 0.36 + soft + 0.14, 0.78]));
    }
    canvas.restore();

    if (look.rings) _rings(canvas, b, c, r, true, L);
  }

  static void _ringBands(Canvas canvas, Body b, double r, bool front) {
    final cols = b.look.ringColors;
    final e = elevationOf(b);
    final flat = sin(e);
    final inner = b.id == 'uranus' ? 1.55 : 1.24;
    final outer = b.id == 'uranus' ? 2.0 : 2.28;
    const steps = 46;
    final p = Paint()..style = PaintingStyle.stroke;
    final w = (outer - inner) / steps * r;
    for (var k = 0; k < steps; k++) {
      final q = k / (steps - 1);
      final R = (inner + (outer - inner) * q) * r;
      // Cassini division + Encke gap (Saturn) / thin rings (Uranus)
      var a = b.id == 'uranus' ? ((k % 9 == 0) ? 0.9 : 0.06) : (0.35 + 0.65 * (0.5 + 0.5 * sin(k * 1.7 + q * 9)));
      if (b.id != 'uranus') {
        if (q > 0.70 && q < 0.76) a = 0.04;
        if (q > 0.91 && q < 0.925) a = 0.1;
        if (q < 0.18) a *= 0.35; // faint C ring
      }
      final col = _lerpList(cols, q);
      p
        ..strokeWidth = w * 1.15
        ..color = col.withAlpha((col.a * 255 * a * (front ? 0.95 : 0.8)).round().clamp(0, 255));
      final rect = Rect.fromCenter(center: Offset.zero, width: R * 2, height: R * 2 * flat);
      canvas.drawArc(rect, front ? 0.0 : pi, pi, false, p);
    }
  }

  static Color _lerpList(List<Color> cs, double t) {
    if (cs.length == 1) return cs.first;
    final x = t.clamp(0.0, 0.9999) * (cs.length - 1);
    final i = x.floor();
    return Color.lerp(cs[i], cs[i + 1], x - i)!;
  }

  static void _rings(Canvas canvas, Body b, Offset c, double r, bool front, Offset L) {
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(b.look.tilt);
    _ringBands(canvas, b, r, front);
    if (front) {
      // planet shadow falling on the far side of the rings is behind; the
      // front arcs get a subtle darkening on the side away from the light
      final flat = sin(elevationOf(b));
      canvas.drawOval(
          Rect.fromCenter(center: Offset(-L.dx * r * 0.9, r * flat * 0.6), width: r * 1.6, height: r * flat * 1.2),
          Paint()
            ..color = const Color(0x55000000)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.12));
    }
    canvas.restore();
  }

  static void _ringShadow(Canvas canvas, Body b, Offset c, double r) {
    // thin dark band where the rings shade the globe
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(b.look.tilt);
    final flat = sin(elevationOf(b));
    canvas.drawArc(
        Rect.fromCenter(center: Offset(0, -r * 0.18), width: r * 2.9, height: r * 2.9 * flat),
        0.15,
        pi - 0.3,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * 0.07
          ..color = const Color(0x66000000)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.02));
    canvas.restore();
  }

  /// Exact lit/unlit split of a sphere for a lunar phase 0..1 (0 = new).
  static void _phaseShadow(Canvas canvas, Offset c, double r, double ph) {
    final path = Path();
    const n = 48;
    final cosA = cos(2 * pi * ph);
    final waxing = ph < 0.5;
    final left = <Offset>[], right = <Offset>[];
    for (var i = 0; i <= n; i++) {
      final y = -r + 2 * r * i / n;
      final s = sqrt(max(0.0, r * r - y * y));
      if (waxing) {
        left.add(Offset(c.dx - s, c.dy + y));
        right.add(Offset(c.dx + cosA * s, c.dy + y));
      } else {
        left.add(Offset(c.dx - cosA * s, c.dy + y));
        right.add(Offset(c.dx + s, c.dy + y));
      }
    }
    path.moveTo(left.first.dx, left.first.dy);
    for (final p in left) {
      path.lineTo(p.dx, p.dy);
    }
    for (final p in right.reversed) {
      path.lineTo(p.dx, p.dy);
    }
    path.close();
    canvas.drawPath(
        path,
        Paint()
          ..color = const Color(0xE6000000)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, max(1.0, r * 0.03)));
  }

  /// Glow + disk + corona of a star. The Sun gets its granulated surface.
  static void star(Canvas canvas, Body b, Offset c, double r, double t, {bool detail = true, bool spikes = true}) {
    final look = b.look;
    final g = look.glow;
    final pulse = 1 + 0.03 * sin(t * 1.3 + look.seed);
    // wide corona
    canvas.drawCircle(c, r * 7 * pulse,
        Paint()..shader = ui.Gradient.radial(c, r * 7 * pulse, [g.withAlpha(90), g.withAlpha(26), g.withAlpha(0)], [0.0, 0.35, 1.0])..blendMode = BlendMode.screen);
    canvas.drawCircle(c, r * 2.2,
        Paint()..shader = ui.Gradient.radial(c, r * 2.2, [Colors.white.withAlpha(200), g.withAlpha(140), g.withAlpha(0)], [0.3, 0.55, 1.0])..blendMode = BlendMode.screen);
    // slow rotating rays
    if (detail) {
      final rays = Paint()..blendMode = BlendMode.screen;
      final rnd = Random(look.seed);
      for (var i = 0; i < 16; i++) {
        final a = i / 16 * 2 * pi + t * 0.02 + rnd.nextDouble() * 0.2;
        final len = r * (2.6 + 2.8 * rnd.nextDouble()) * (1 + 0.15 * sin(t * 0.7 + i));
        final wdt = r * (0.05 + 0.06 * rnd.nextDouble());
        final dir = Offset(cos(a), sin(a));
        final nrm = Offset(-dir.dy, dir.dx);
        final path = Path()
          ..moveTo(c.dx + nrm.dx * wdt, c.dy + nrm.dy * wdt)
          ..lineTo(c.dx + dir.dx * len, c.dy + dir.dy * len)
          ..lineTo(c.dx - nrm.dx * wdt, c.dy - nrm.dy * wdt)
          ..close();
        rays.shader = ui.Gradient.radial(c, len, [g.withAlpha(110), g.withAlpha(0)]);
        canvas.drawPath(path, rays);
      }
    }
    // disk
    final img = CosmoTex.surface(b);
    if (img != null) {
      final filter = look.tex == 'sun' ? null : ColorFilter.mode(look.palette[1], BlendMode.modulate);
      _texSphere(canvas, img, c, r, t * look.spin, 0.1, 0.1, detail: detail, filter: filter);
      if (look.tex != 'sun') {
        canvas.drawCircle(c, r, Paint()..shader = ui.Gradient.radial(c, r, [Colors.white.withAlpha(200), Colors.white.withAlpha(0)], [0, 0.8])..blendMode = BlendMode.screen);
      }
    } else {
      canvas.drawCircle(c, r, Paint()..shader = ui.Gradient.radial(c, r, [Colors.white, look.palette[1], look.palette.last], [0, 0.7, 1]));
    }
    canvas.save();
    canvas.clipPath(Path()..addOval(Rect.fromCircle(center: c, radius: r)));
    canvas.drawCircle(c, r, Paint()..shader = ui.Gradient.radial(c, r, [Colors.transparent, look.palette.last.withAlpha(0), look.palette.last.withAlpha(170)], [0, 0.6, 1]));
    canvas.restore();
    // prominences on the Sun
    if (look.tex == 'sun' && detail) {
      final p = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..blendMode = BlendMode.screen;
      for (var i = 0; i < 5; i++) {
        final a = i * 1.37 + 0.4;
        final h = 0.10 + 0.07 * (0.5 + 0.5 * sin(t * 0.5 + i * 2));
        final base = c + Offset(cos(a), sin(a)) * r;
        final rr = r * h;
        p
          ..strokeWidth = r * 0.025
          ..color = const Color(0xCCFF5A2A)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.012);
        canvas.drawArc(Rect.fromCircle(center: base, radius: rr), a - pi * 0.95, pi * 0.9, false, p);
      }
    }
    // diffraction spikes for distant stars
    if (spikes && look.tex != 'sun') {
      final sp = Paint()
        ..blendMode = BlendMode.screen
        ..strokeCap = StrokeCap.round;
      for (var i = 0; i < 4; i++) {
        final a = i * pi / 2 + 0.785 * 0;
        final len = r * 9;
        final end = c + Offset(cos(a), sin(a)) * len;
        sp
          ..strokeWidth = max(1.0, r * 0.08)
          ..shader = ui.Gradient.linear(c, end, [Colors.white.withAlpha(220), g.withAlpha(0)]);
        canvas.drawLine(c, end, sp);
      }
    }
  }

  static void nebula(Canvas canvas, Body b, Offset c, double r, double t, {double opacity = 1}) {
    final img = CosmoTex.deep(b);
    final breathe = 1 + 0.015 * sin(t * 0.25);
    final side = r * 2.6 * breathe;
    final dst = Rect.fromCenter(center: c, width: side, height: side);
    if (img != null) {
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(0.03 * sin(t * 0.05));
      canvas.translate(-c.dx, -c.dy);
      canvas.drawImageRect(img, Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()), dst,
          Paint()
            ..blendMode = BlendMode.screen
            ..filterQuality = FilterQuality.medium
            ..color = Color.fromRGBO(255, 255, 255, opacity));
      canvas.restore();
    } else {
      for (var i = 0; i < b.look.palette.length; i++) {
        final col = b.look.palette[i];
        final o = c + Offset(cos(i * 2.1) * r * 0.35, sin(i * 2.1) * r * 0.3);
        canvas.drawCircle(o, r * 0.9, Paint()..shader = ui.Gradient.radial(o, r * 0.9, [col.withAlpha((90 * opacity).round()), col.withAlpha(0)])..blendMode = BlendMode.screen);
      }
    }
    // young, twinkling stars embedded in the gas
    final rnd = Random(b.look.seed);
    final sp = Paint()..blendMode = BlendMode.screen;
    for (var i = 0; i < 26; i++) {
      final a = rnd.nextDouble() * 2 * pi, d = pow(rnd.nextDouble(), 0.8) * r * 0.95;
      final p = c + Offset(cos(a) * d, sin(a) * d);
      final tw = 0.6 + 0.4 * sin(t * (0.8 + rnd.nextDouble() * 2) + i);
      final s = (0.6 + rnd.nextDouble() * 1.6) * tw;
      sp.color = Colors.white.withAlpha((230 * opacity * tw).round().clamp(0, 255));
      canvas.drawCircle(p, s, sp);
      if (i % 6 == 0) {
        sp.strokeWidth = 0.8;
        canvas.drawLine(p - Offset(s * 5, 0), p + Offset(s * 5, 0), sp);
        canvas.drawLine(p - Offset(0, s * 5), p + Offset(0, s * 5), sp);
      }
    }
  }

  static void galaxy(Canvas canvas, Body b, Offset c, double r, double t, {double opacity = 1}) {
    final img = CosmoTex.deep(b);
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(-0.62);
    canvas.scale(1, 0.40);
    canvas.rotate(t * 0.006);
    if (img != null) {
      final side = r * 2.5;
      canvas.drawImageRect(img, Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()), Rect.fromCenter(center: Offset.zero, width: side, height: side),
          Paint()
            ..blendMode = BlendMode.screen
            ..filterQuality = FilterQuality.medium
            ..color = Color.fromRGBO(255, 255, 255, opacity));
    } else {
      canvas.drawCircle(Offset.zero, r, Paint()..shader = ui.Gradient.radial(Offset.zero, r, [b.look.palette[0].withAlpha(200), b.look.palette[1].withAlpha(60), Colors.transparent], [0, 0.3, 1]));
    }
    canvas.restore();
    canvas.drawCircle(c, r * 0.22, Paint()..shader = ui.Gradient.radial(c, r * 0.22, [const Color(0xCCFFF6E0), const Color(0x00FFF6E0)])..blendMode = BlendMode.screen);
  }

  /// Gargantua-style black hole: lensed far side, Doppler-beamed disk,
  /// photon ring and orbiting hot spots.
  static void blackHole(Canvas canvas, Body b, Offset c, double r, double t, {bool detail = true}) {
    final pal = b.look.palette;
    final glow = b.look.glow;
    canvas.drawCircle(c, r * 5.5, Paint()..shader = ui.Gradient.radial(c, r * 5.5, [glow.withAlpha(70), glow.withAlpha(18), glow.withAlpha(0)], [0, 0.4, 1])..blendMode = BlendMode.screen);
    const flat = 0.16;
    final rings = detail ? 14 : 7;
    final segs = detail ? 48 : 24;
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..blendMode = BlendMode.screen;

    void disk(bool front) {
      for (var k = 0; k < rings; k++) {
        final q = k / (rings - 1);
        final R = r * (1.55 + 1.9 * q);
        final rect = Rect.fromCenter(center: c, width: R * 2, height: R * 2 * flat);
        final omega = 0.9 / pow(1.55 + 1.9 * q, 1.5);
        p.strokeWidth = r * 0.16 * (1 - q * 0.5);
        for (var s = 0; s < segs; s++) {
          final a0 = (front ? 0.0 : pi) + s / segs * pi;
          final doppler = 0.35 + 0.65 * (0.5 + 0.5 * cos(a0 + pi * 0.5 + pi)); // left side brighter (approaching)
          final turb = 0.55 + 0.45 * sin(a0 * 5 + k * 1.3 - t * omega * 6);
          final col = Color.lerp(pal[0], pal[2], q)!;
          final a = (255 * doppler * turb * (1 - q * 0.65)).round().clamp(0, 255);
          p.color = col.withAlpha(a);
          canvas.drawArc(rect, a0, pi / segs + 0.01, false, p);
        }
      }
    }

    // lensed image of the far side: a glowing arc arching over the hole
    final halo = Paint()
      ..style = PaintingStyle.stroke
      ..blendMode = BlendMode.screen
      ..strokeWidth = r * 0.34
      ..shader = ui.Gradient.linear(c - Offset(r * 2, 0), c + Offset(r * 2, 0), [pal[0].withAlpha(230), pal[1].withAlpha(170), pal[2].withAlpha(90)], [0.0, 0.5, 1.0])
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.07);
    canvas.drawArc(Rect.fromCenter(center: c, width: r * 3.0, height: r * 2.6), pi, pi, false, halo);
    halo.strokeWidth = r * 0.12;
    canvas.drawArc(Rect.fromCenter(center: c, width: r * 2.6, height: r * 2.3), 0, pi, false, halo);

    disk(false);
    // event-horizon shadow
    canvas.drawCircle(c, r * 1.12, Paint()..shader = ui.Gradient.radial(c, r * 1.12, [Colors.black, Colors.black, Colors.black.withAlpha(0)], [0, 0.85, 1]));
    // photon ring
    canvas.drawCircle(
        c,
        r * 1.05,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * 0.05
          ..color = pal[0].withAlpha(230)
          ..blendMode = BlendMode.screen
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.03));
    disk(true);
    // hot spots
    final hs = Paint()..blendMode = BlendMode.screen;
    for (var i = 0; i < (detail ? 9 : 4); i++) {
      final R = r * (1.7 + i * 0.18);
      final a = t * 0.9 / pow(1.7 + i * 0.18, 1.5) + i * 2.4;
      final pt = c + Offset(cos(a) * R, sin(a) * R * flat);
      final front = sin(a) > 0;
      if (!front) continue;
      hs.shader = ui.Gradient.radial(pt, r * 0.12, [Colors.white.withAlpha(200), pal[1].withAlpha(0)]);
      canvas.drawCircle(pt, r * 0.12, hs);
    }
  }
}

// ------------------------------------------------------------- sky
class SkyStar {
  final double x, y, r, phase, speed, depth;
  final Color color;
  const SkyStar(this.x, this.y, this.r, this.phase, this.speed, this.depth, this.color);
}

class Sky {
  /// Realistic star colours by spectral class (O/B … M) and frequency.
  static const _cls = [
    (Color(0xFF9DB4FF), 0.04),
    (Color(0xFFC6D6FF), 0.10),
    (Color(0xFFF2F4FF), 0.22),
    (Color(0xFFFFF4E6), 0.26),
    (Color(0xFFFFDDB4), 0.24),
    (Color(0xFFFFC08A), 0.14),
  ];

  static List<SkyStar> make(int n, int seed) {
    final rnd = Random(seed);
    Color pick() {
      var x = rnd.nextDouble();
      for (final c in _cls) {
        if (x < c.$2) return c.$1;
        x -= c.$2;
      }
      return _cls[3].$1;
    }

    return List.generate(n, (i) {
      final mag = pow(rnd.nextDouble(), 5.5).toDouble();
      return SkyStar(rnd.nextDouble(), rnd.nextDouble(), 0.35 + mag * 2.1, rnd.nextDouble() * 2 * pi, 0.4 + rnd.nextDouble() * 2.4, rnd.nextDouble(), pick());
    });
  }

  static void paint(Canvas canvas, Size size, List<SkyStar> stars, double t, {double drift = 1}) {
    final w = size.width, h = size.height;
    final p = Paint();
    final glow = Paint()..blendMode = BlendMode.screen;
    for (final s in stars) {
      final dx = t * 0.0015 * (0.3 + s.depth) * drift;
      final x = ((s.x + dx) % 1.0) * w;
      final y = ((s.y + dx * 0.3) % 1.0) * h;
      final tw = 0.78 + 0.22 * sin(t * s.speed + s.phase);
      final o = Offset(x, y);
      p.color = s.color.withAlpha((255 * tw * (0.45 + 0.55 * min(1.0, s.r / 1.2))).round().clamp(20, 255));
      canvas.drawCircle(o, s.r, p);
      if (s.r > 1.5) {
        glow.shader = ui.Gradient.radial(o, s.r * 6, [s.color.withAlpha((90 * tw).round()), s.color.withAlpha(0)]);
        canvas.drawCircle(o, s.r * 6, glow);
        glow.shader = null;
        glow
          ..color = s.color.withAlpha((120 * tw).round())
          ..strokeWidth = 0.7;
        canvas.drawLine(o - Offset(s.r * 7, 0), o + Offset(s.r * 7, 0), glow);
        canvas.drawLine(o - Offset(0, s.r * 7), o + Offset(0, s.r * 7), glow);
      }
    }
  }

  static void milkyWay(Canvas canvas, Size size, double t, {double opacity = 0.75}) {
    final img = CosmoTex.milkyWay();
    if (img == null) return;
    final w = size.width, h = size.height;
    final diag = sqrt(w * w + h * h);
    canvas.save();
    canvas.translate(w * 0.5 + sin(t * 0.01) * w * 0.01, h * 0.45);
    canvas.rotate(-0.52);
    canvas.drawImageRect(
        img,
        Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
        Rect.fromCenter(center: Offset.zero, width: diag * 1.25, height: diag * 0.62),
        Paint()
          ..blendMode = BlendMode.screen
          ..filterQuality = FilterQuality.medium
          ..color = Color.fromRGBO(255, 255, 255, opacity));
    canvas.restore();
  }
}

// ------------------------------------------------------------- warp jump
class WarpPainter extends CustomPainter {
  final double p; // 0..1
  final Color tint;
  WarpPainter(this.p, {this.tint = const Color(0xFFBFD8FF)});

  static final List<(double, double, double)> _streaks = () {
    final r = Random(9);
    return List.generate(220, (_) => (r.nextDouble() * 2 * pi, 0.05 + r.nextDouble() * 0.9, 0.4 + r.nextDouble()));
  }();

  @override
  void paint(Canvas canvas, Size size) {
    if (p <= 0 || p >= 1) return;
    final c = size.center(Offset.zero);
    final m = size.longestSide * 0.75;
    final fade = p < 0.75 ? 1.0 : (1 - (p - 0.75) / 0.25);
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.black.withAlpha((235 * fade).round()));
    final s = Paint()
      ..strokeCap = StrokeCap.round
      ..blendMode = BlendMode.screen;
    final k = Curves.easeIn.transform((p / 0.75).clamp(0.0, 1.0));
    for (final st in _streaks) {
      final dir = Offset(cos(st.$1), sin(st.$1));
      final d0 = st.$2 * m * (0.2 + k * 0.8);
      final len = m * k * k * 0.9 * st.$3;
      final a = c + dir * d0;
      final b = c + dir * (d0 + len + 1);
      s
        ..strokeWidth = 1 + st.$3 * 1.6 * k
        ..shader = ui.Gradient.linear(a, b, [tint.withAlpha(0), Colors.white.withAlpha((240 * fade).round())]);
      canvas.drawLine(a, b, s);
    }
    final flash = (1 - ((p - 0.68).abs() / 0.12)).clamp(0.0, 1.0);
    if (flash > 0) canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white.withAlpha((230 * flash).round()));
  }

  @override
  bool shouldRepaint(covariant WarpPainter old) => old.p != p;
}
