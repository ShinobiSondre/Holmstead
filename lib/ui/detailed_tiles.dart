import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../engine/types.dart';
import '../net/saved_games.dart';
import '../store/plus.dart';
import 'palette.dart';

/// Holmstead Plus: detailed tiles that live. Trees sway, sheep wander and
/// graze, wheat waves in the wind, the kiln smokes, snow glints and a
/// tumbleweed rolls through the desert. On by default for Plus players.
class TileStyle extends ValueNotifier<bool> {
  TileStyle() : super(true);
  static final instance = TileStyle();

  /// Whether the board draws detailed tiles right now.
  static bool get on => instance.value && Plus.instance.owned;

  Future<void> load() async {
    final v = (await SavedGames.flags())['detailedTiles'];
    if (v is bool) value = v;
  }

  void set(bool on) {
    value = on;
    SavedGames.setFlags({'detailedTiles': on});
  }
}

Color _light(Color c, double a) => Color.lerp(c, Colors.white, a)!;
Color _dark(Color c, double a) => Palette.darker(c, a);

/// Draws the detailed tiles. Everything that stands still is recorded once
/// per tile and size; only what moves is drawn every frame.
class DetailedTiles {
  static const _kinds = {Terrain.fields, Terrain.forest, Terrain.hills, Terrain.mountains, Terrain.pasture, Terrain.desert};
  static bool supports(Terrain t) => _kinds.contains(t);

  static final _still = <String, ui.Picture>{};
  static double _size = -1;

  /// Tile [id] of terrain [t], centred at [c] with radius [r] and clipped
  /// to [hex]. [time] in seconds; [base] is the terrain's (theme) color.
  static void paint(Canvas canvas, int id, Terrain t, Path hex, Offset c, double r, double time, Color base) {
    if ((r - _size).abs() > 0.01) {
      for (final p in _still.values) {
        p.dispose();
      }
      _still.clear();
      _size = r;
    }
    final still = _still.putIfAbsent('$id:${t.index}:${base.toARGB32()}', () => _record(id, t, r, base));
    canvas.save();
    canvas.clipPath(hex);
    canvas.translate(c.dx, c.dy);
    canvas.drawPicture(still);
    _moving(canvas, id, t, r, time, base);
    canvas.restore();
    // Light from the top left, shade to the bottom right.
    canvas.drawPath(
        hex,
        Paint()
          ..shader = ui.Gradient.linear(c - Offset(r, r), c + Offset(r, r),
              [Colors.white.withValues(alpha: 0.16), Colors.white.withValues(alpha: 0), Colors.black.withValues(alpha: 0.18)], [0, 0.5, 1]));
  }

  // --- What stands still ---------------------------------------------------------

  static ui.Picture _record(int id, Terrain t, double r, Color base) {
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec);
    final rng = Random(id * 7919 + t.index * 31);
    final k = r / 80; // Drawn on an 80-pixel tile, scaled to the real one.
    canvas.drawRect(Rect.fromCircle(center: Offset.zero, radius: r * 1.1), Paint()..color = base);
    switch (t) {
      case Terrain.fields:
        _fields(canvas, r, k, rng, base);
      case Terrain.forest:
        _forestFloor(canvas, r, k, rng, base);
      case Terrain.hills:
        _hills(canvas, r, k, rng, base);
      case Terrain.mountains:
        _mountains(canvas, r, k, base);
      case Terrain.pasture:
        _pasture(canvas, r, k, rng, base);
      case Terrain.desert:
        _desert(canvas, r, k, base);
      default:
        break;
    }
    return rec.endRecording();
  }

  static void _fields(Canvas canvas, double r, double k, Random rng, Color base) {
    for (var i = -12; i <= 12; i++) {
      final off = i * 9 * k;
      canvas.drawLine(
          Offset(-r + off, r),
          Offset(r + off - 60 * k, -r),
          Paint()
            ..color = i.isOdd ? _light(base, 0.18) : _dark(base, 0.1)
            ..strokeWidth = 5 * k);
    }
    for (final (dx, dy) in const [(-30.0, -34.0), (26.0, -40.0), (34.0, 28.0)]) {
      final x = dx * k, y = dy * k;
      canvas.drawOval(Rect.fromCenter(center: Offset(x + 2 * k, y + 9 * k), width: 16 * k, height: 6 * k),
          Paint()..color = const Color(0xFF7A5A10).withValues(alpha: 0.35));
      final sheaf = Path()
        ..moveTo(x - 6 * k, y + 8 * k)
        ..lineTo(x - 2 * k, y - 8 * k)
        ..lineTo(x + 2 * k, y - 8 * k)
        ..lineTo(x + 6 * k, y + 8 * k)
        ..close();
      canvas.drawPath(sheaf, Paint()..color = _light(base, 0.08));
      canvas.drawPath(
          sheaf,
          Paint()
            ..color = _dark(base, 0.4)
            ..style = PaintingStyle.stroke
            ..strokeWidth = k);
      canvas.drawLine(Offset(x - 5 * k, y + k), Offset(x + 5 * k, y + k), Paint()
        ..color = _dark(base, 0.5)
        ..strokeWidth = 1.6 * k);
    }
  }

  static void _forestFloor(Canvas canvas, double r, double k, Random rng, Color base) {
    final moss = Paint()..color = _light(base, 0.12).withValues(alpha: 0.6);
    for (var i = 0; i < 25; i++) {
      canvas.drawCircle(Offset(rng.nextDouble() * 2 * r - r, rng.nextDouble() * 2 * r - r), (4 + rng.nextDouble() * 5) * k, moss);
    }
  }

  static void _hills(Canvas canvas, double r, double k, Random rng, Color base) {
    final shades = [_dark(base, 0.08), _light(base, 0.12), _dark(base, 0.16)];
    for (var i = 0; i < 7; i++) {
      final y = -r + i * 26 * k + (rng.nextDouble() * 8 - 4) * k;
      final band = Path()
        ..moveTo(-r, y + 14 * k)
        ..quadraticBezierTo(-r / 2, y - 10 * k, 0, y + 6 * k)
        ..quadraticBezierTo(r / 2, y + 22 * k, r, y + 2 * k)
        ..lineTo(r, y + 30 * k)
        ..lineTo(-r, y + 30 * k)
        ..close();
      canvas.drawPath(band, Paint()..color = shades[i % 3].withValues(alpha: 0.85));
    }
    // The clay pit.
    canvas.drawOval(Rect.fromCenter(center: Offset(-18 * k, -22 * k), width: 44 * k, height: 22 * k), Paint()..color = _dark(base, 0.35));
    canvas.drawOval(Rect.fromCenter(center: Offset(-18 * k, -24 * k), width: 36 * k, height: 16 * k), Paint()..color = _dark(base, 0.45));
    // Brick stacks.
    final brick = Paint()..color = const Color(0xFFA63E1F);
    final edge = Paint()
      ..color = const Color(0xFF5C1E0C)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8 * k;
    for (final (bx, by) in const [(22.0, -30.0), (34.0, 22.0), (-40.0, 30.0)]) {
      canvas.drawOval(Rect.fromCenter(center: Offset((bx + 12) * k, (by + 15) * k), width: 30 * k, height: 8 * k),
          Paint()..color = const Color(0xFF3A140A).withValues(alpha: 0.35));
      for (var row = 0; row < 3; row++) {
        for (var col = 0; col < 3 - row; col++) {
          final rect = RRect.fromRectAndRadius(
              Rect.fromLTWH((bx + col * 8 + row * 4) * k, (by + 8 - row * 5) * k, 7.5 * k, 4.5 * k), Radius.circular(0.8 * k));
          canvas.drawRRect(rect, brick);
          canvas.drawRRect(rect, edge);
        }
      }
    }
    // The kiln (its fire flickers; see _moving).
    final kiln = Path()
      ..moveTo(2 * k, 44 * k)
      ..lineTo(2 * k, 26 * k)
      ..quadraticBezierTo(12 * k, 14 * k, 22 * k, 26 * k)
      ..lineTo(22 * k, 44 * k)
      ..close();
    canvas.drawShadow(kiln, Colors.black, 2 * k, false);
    canvas.drawPath(kiln, Paint()..color = const Color(0xFF8A4A2A));
    canvas.drawPath(
        kiln,
        Paint()
          ..color = const Color(0xFF4A2210)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2 * k);
  }

  static void _mountains(Canvas canvas, double r, double k, Color base) {
    const peaks = [(-34.0, 20.0, 34.0, 52.0), (18.0, 30.0, 40.0, 64.0), (-8.0, 52.0, 30.0, 46.0), (44.0, 56.0, 26.0, 40.0), (-50.0, 60.0, 24.0, 36.0)];
    final sorted = [...peaks]..sort((a, b) => a.$2.compareTo(b.$2));
    final snow = Colors.white.withValues(alpha: 0.95);
    for (final (dx, b, half, h) in sorted) {
      final x = dx * k, y = (b - 40) * k, w = half * k, hh = h * k;
      Path tri(List<Offset> pts) => Path()..addPolygon(pts, true);
      canvas.drawPath(tri([Offset(x - w, y + hh), Offset(x, y), Offset(x + w, y + hh)]), Paint()..color = _dark(base, 0.12));
      canvas.drawPath(tri([Offset(x, y), Offset(x + w, y + hh), Offset(x + w * 0.15, y + hh)]), Paint()..color = _dark(base, 0.32));
      canvas.drawPath(
          tri([
            Offset(x - w * 0.38, y + hh * 0.38),
            Offset(x, y),
            Offset(x + w * 0.38, y + hh * 0.38),
            Offset(x + w * 0.15, y + hh * 0.3),
            Offset(x, y + hh * 0.42),
            Offset(x - w * 0.15, y + hh * 0.3),
          ]),
          Paint()..color = snow);
      canvas.drawPath(tri([Offset(x, y), Offset(x + w * 0.38, y + hh * 0.38), Offset(x + w * 0.15, y + hh * 0.3)]),
          Paint()..color = const Color(0xFFC9D3E2));
    }
  }

  static void _pasture(Canvas canvas, double r, double k, Random rng, Color base) {
    final greens = [_dark(base, 0.15), _light(base, 0.15), _dark(base, 0.25)];
    for (var i = 0; i < 60; i++) {
      final p = Offset(rng.nextDouble() * 2 * r - r, rng.nextDouble() * 2 * r - r);
      final paint = Paint()
        ..color = greens[i % 3]
        ..strokeWidth = 1.2 * k
        ..style = PaintingStyle.stroke;
      canvas.drawLine(p, p + Offset(-2 * k, -6 * k), paint);
      canvas.drawLine(p, p + Offset(0, -7 * k), paint);
      canvas.drawLine(p, p + Offset(2 * k, -6 * k), paint);
    }
    const flowers = [Colors.white, Color(0xFFFFE14D), Color(0xFFFF9EC7)];
    for (var i = 0; i < 14; i++) {
      canvas.drawCircle(Offset(rng.nextDouble() * 1.6 * r - 0.8 * r, rng.nextDouble() * 1.6 * r - 0.8 * r), 1.8 * k,
          Paint()..color = flowers[i % 3]);
    }
    final post = Paint()..color = const Color(0xFF7A5530);
    for (var i = 0; i < 6; i++) {
      canvas.drawRect(Rect.fromLTWH((-55 + i * 18) * k, 30 * k, 2.5 * k, 14 * k), post);
    }
    final rail = Paint()
      ..color = const Color(0xFF8A6238)
      ..strokeWidth = 2 * k;
    canvas.drawLine(Offset(-55 * k, 34 * k), Offset(37 * k, 34 * k), rail);
    canvas.drawLine(Offset(-55 * k, 40 * k), Offset(37 * k, 40 * k), rail);
  }

  static void _desert(Canvas canvas, double r, double k, Color base) {
    for (var i = 0; i < 6; i++) {
      final y = -r + i * 30 * k;
      final dune = Path()
        ..moveTo(-r, y + 18 * k)
        ..quadraticBezierTo(-20 * k, y - 8 * k, 10 * k, y + 12 * k)
        ..quadraticBezierTo(40 * k, y + 32 * k, r, y + 6 * k)
        ..lineTo(r, y + 14 * k)
        ..quadraticBezierTo(40 * k, y + 26 * k, 10 * k, y + 20 * k)
        ..quadraticBezierTo(-20 * k, y + 14 * k, -r, y + 26 * k)
        ..close();
      canvas.drawPath(dune, Paint()..color = _dark(base, 0.1).withValues(alpha: 0.7));
      final crest = Path()
        ..moveTo(-r, y + 18 * k)
        ..quadraticBezierTo(-20 * k, y - 8 * k, 10 * k, y + 12 * k)
        ..quadraticBezierTo(40 * k, y + 32 * k, r, y + 6 * k);
      canvas.drawPath(
          crest,
          Paint()
            ..color = _light(base, 0.35)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2 * k);
    }
    // A rock and a cactus.
    canvas.drawOval(Rect.fromCenter(center: Offset(-30 * k, -24 * k), width: 24 * k, height: 14 * k), Paint()..color = const Color(0xFFA89070));
    canvas.drawOval(Rect.fromCenter(center: Offset(-32 * k, -26 * k), width: 18 * k, height: 10 * k), Paint()..color = const Color(0xFFC4AD8A));
    final x = 26 * k, y = 26 * k;
    canvas.drawOval(Rect.fromCenter(center: Offset(x + 4 * k, y + 16 * k), width: 20 * k, height: 6 * k),
        Paint()..color = const Color(0xFF7A5A20).withValues(alpha: 0.35));
    final cactus = Paint()
      ..color = const Color(0xFF4E8B3A)
      ..strokeWidth = 5 * k
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x - 3 * k, y - 10 * k, 7 * k, 26 * k), Radius.circular(3.5 * k)),
        Paint()..color = const Color(0xFF4E8B3A));
    canvas.drawPath(Path()
      ..moveTo(x - 3 * k, y + 2 * k)
      ..lineTo(x - 9 * k, y + 2 * k)
      ..lineTo(x - 9 * k, y - 8 * k), cactus);
    canvas.drawPath(Path()
      ..moveTo(x + 4 * k, y - 2 * k)
      ..lineTo(x + 9 * k, y - 2 * k)
      ..lineTo(x + 9 * k, y - 9 * k), cactus);
  }

  // --- What moves -------------------------------------------------------------------

  static void _moving(Canvas canvas, int id, Terrain t, double r, double time, Color base) {
    final k = r / 80;
    switch (t) {
      case Terrain.fields:
        _wheat(canvas, id, r, k, time, base);
      case Terrain.forest:
        _trees(canvas, id, r, k, time, base);
      case Terrain.hills:
        _smoke(canvas, id, k, time);
      case Terrain.mountains:
        _glints(canvas, id, r, k, time);
      case Terrain.pasture:
        _sheep(canvas, id, k, time);
      case Terrain.desert:
        _tumbleweed(canvas, id, r, k, time);
      default:
        break;
    }
  }

  static void _wheat(Canvas canvas, int id, double r, double k, double time, Color base) {
    final rng = Random(id * 131 + 7);
    final ear = Paint()
      ..color = _dark(base, 0.35)
      ..strokeWidth = 1.2 * k
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 40; i++) {
      final x = rng.nextDouble() * 2 * r - r, y = rng.nextDouble() * 2 * r - r;
      // A gust rolls across the field from left to right.
      final sway = sin(time * 2.2 - x / (14 * k)) * 2.2 * k;
      final path = Path()
        ..moveTo(x, y + 5 * k)
        ..quadraticBezierTo(x + sway * 0.4, y, x + sway + 2 * k, y - 4 * k);
      canvas.drawPath(path, ear);
    }
    // The gust itself: a light band sweeping over the wheat.
    final at = ((time * 0.12 + id * 0.37) % 1.6 - 0.3) * 2 * r - r;
    canvas.drawRect(
        Rect.fromLTWH(at - 0.4 * r, -r, 0.8 * r, 2 * r),
        Paint()
          ..shader = ui.Gradient.linear(Offset(at - 0.4 * r, 0), Offset(at + 0.4 * r, 0),
              [Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: 0.16), Colors.white.withValues(alpha: 0)], [0, 0.5, 1]));
  }

  static void _trees(Canvas canvas, int id, double r, double k, double time, Color base) {
    final rng = Random(id * 977 + 3);
    final trees = [
      for (var i = 0; i < 30; i++)
        (rng.nextDouble() * 1.7 * r - 0.85 * r, rng.nextDouble() * 1.65 * r - 0.8 * r, 0.8 + rng.nextDouble() * 0.45, rng.nextDouble() * 6.28)
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    final dark = _dark(base, 0.3), mid = base, light = _light(base, 0.2);
    final shadow = Paint()..color = const Color(0xFF0B2A12).withValues(alpha: 0.35);
    final trunk = Paint()..color = const Color(0xFF5A3A1C);
    for (final (x, y, s, phase) in trees) {
      final kk = k * s;
      canvas.drawOval(Rect.fromCenter(center: Offset(x + 3 * kk, y + 9 * kk), width: 16 * kk, height: 6 * kk), shadow);
      canvas.drawRect(Rect.fromLTWH(x - 1.2 * kk, y + 2 * kk, 2.4 * kk, 6 * kk), trunk);
      // The crown leans with the wind, from its foot.
      canvas.save();
      canvas.translate(x, y + 3 * kk);
      canvas.skew(sin(time * 1.6 + phase) * 0.07 + 0.02, 0);
      Path tri(double top, double half, double bottom, bool rightOnly) => Path()
        ..addPolygon([Offset(0, top), Offset(half, bottom), Offset(rightOnly ? 0 : -half, bottom)], true);
      canvas.drawPath(tri(-17 * kk, 8 * kk, 0, false), Paint()..color = mid);
      canvas.drawPath(tri(-17 * kk, 8 * kk, 0, true), Paint()..color = dark);
      canvas.drawPath(tri(-22 * kk, 6 * kk, -8 * kk, false), Paint()..color = light);
      canvas.drawPath(tri(-22 * kk, 6 * kk, -8 * kk, true), Paint()..color = mid);
      canvas.restore();
    }
  }

  static void _smoke(Canvas canvas, int id, double k, double time) {
    // The kiln's fire flickers, and smoke curls up from its top.
    final flicker = 0.75 + 0.25 * sin(time * 9 + id) * sin(time * 5.3);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(8 * k, 34 * k, 8 * k, 10 * k), Radius.circular(4 * k)),
        Paint()..color = Color.lerp(const Color(0xFFFF7A1A), const Color(0xFFFFD27A), flicker)!);
    for (var i = 0; i < 5; i++) {
      final p = (time * 0.3 + i / 5 + id * 0.13) % 1.0;
      final at = Offset(12 * k + sin(p * 4 + i) * 4 * k, 15 * k - p * 42 * k);
      canvas.drawCircle(at, (3 + p * 7) * k, Paint()..color = const Color(0xFFE8E2DC).withValues(alpha: 0.5 * (1 - p)));
    }
  }

  static void _glints(Canvas canvas, int id, double r, double k, double time) {
    final rng = Random(id * 53 + 11);
    for (var i = 0; i < 7; i++) {
      final x = rng.nextDouble() * 1.2 * r - 0.6 * r, y = rng.nextDouble() * 0.7 * r + 4 * k;
      final a = pow(max(0.0, sin(time * 1.8 + i * 1.7)), 6).toDouble();
      if (a < 0.02) continue;
      final s = (2 + 2 * a) * k;
      final glint = Paint()..color = Colors.white.withValues(alpha: a);
      canvas.drawPath(Path()..addPolygon([Offset(x, y - s * 1.6), Offset(x + s * 0.5, y), Offset(x, y + s * 1.6), Offset(x - s * 0.5, y)], true), glint);
      canvas.drawPath(Path()..addPolygon([Offset(x - s * 1.6, y), Offset(x, y + s * 0.5), Offset(x + s * 1.6, y), Offset(x, y - s * 0.5)], true), glint);
    }
    // Mist drifting past the peaks.
    final x = ((time * 0.04 + id * 0.21) % 1.5 - 0.25) * 2 * r - r;
    canvas.drawOval(Rect.fromCenter(center: Offset(x, 6 * k), width: 90 * k, height: 18 * k),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.28)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 5 * k));
  }

  static void _sheep(Canvas canvas, int id, double k, double time) {
    const homes = [(-30.0, -30.0, 1.1), (22.0, -40.0, 0.95), (34.0, 6.0, 1.15), (-14.0, 8.0, 1.0)];
    for (var i = 0; i < homes.length; i++) {
      final (hx, hy, s) = homes[i];
      // Each sheep wanders slowly round its spot, stopping now and then to graze.
      final t = time * 0.11 + i * 1.9 + id;
      final dx = cos(t) * 14, dy = sin(t * 1.3) * 7;
      final goingRight = -sin(t) >= 0;
      final grazing = sin(time * 0.6 + i * 2.3 + id) > 0.55;
      final x = (hx + dx) * k, y = (hy + dy) * k, kk = k * s;
      canvas.save();
      canvas.translate(x, y);
      if (!goingRight) canvas.scale(-1, 1);
      canvas.drawOval(Rect.fromCenter(center: Offset(2 * kk, 7 * kk), width: 18 * kk, height: 5 * kk),
          Paint()..color = const Color(0xFF1B3A0D).withValues(alpha: 0.3));
      final step = grazing ? 0.0 : sin(time * 7 + i) * 1.2 * kk;
      final leg = Paint()..color = const Color(0xFF333333);
      canvas.drawRect(Rect.fromLTWH(-5 * kk + step, 2 * kk, 1.6 * kk, 5 * kk), leg);
      canvas.drawRect(Rect.fromLTWH(3 * kk - step, 2 * kk, 1.6 * kk, 5 * kk), leg);
      canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: 16 * kk, height: 11 * kk), Paint()..color = const Color(0xFFF7F7F2));
      canvas.drawOval(
          Rect.fromCenter(center: Offset.zero, width: 16 * kk, height: 11 * kk),
          Paint()
            ..color = const Color(0xFFC9C9BC)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.8 * kk);
      final wool = Paint()..color = const Color(0xFFFFFFFA);
      canvas.drawCircle(Offset(-3 * kk, -3 * kk), 3 * kk, wool);
      canvas.drawCircle(Offset(2 * kk, -3.5 * kk), 3 * kk, wool);
      // Head up while walking, down in the grass while grazing.
      canvas.drawOval(Rect.fromCenter(center: Offset(8.5 * kk, (grazing ? 2.5 : -1.5) * kk), width: 6 * kk, height: 4.8 * kk),
          Paint()..color = const Color(0xFF2B2B2B));
      canvas.restore();
    }
  }

  static void _tumbleweed(Canvas canvas, int id, double r, double k, double time) {
    // Every so often a tumbleweed bounces across.
    final p = ((time + id * 3.1) % 16) / 16;
    if (p > 0.45) return;
    final q = p / 0.45;
    final x = -1.15 * r + q * 2.3 * r;
    final y = 0.3 * r - (sin(q * 18).abs()) * 7 * k;
    final rr = 6 * k;
    canvas.drawOval(Rect.fromCenter(center: Offset(x + 2 * k, 0.3 * r + rr), width: 12 * k, height: 3 * k),
        Paint()..color = const Color(0xFF7A5A20).withValues(alpha: 0.3));
    canvas.save();
    canvas.translate(x, y);
    canvas.rotate(q * 14);
    final twig = Paint()
      ..color = const Color(0xFF9C7A45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1 * k;
    canvas.drawCircle(Offset.zero, rr, twig);
    for (var i = 0; i < 5; i++) {
      final a = i * pi / 5;
      canvas.drawLine(Offset(cos(a), sin(a)) * rr, Offset(cos(a + pi * 0.8), sin(a + pi * 0.8)) * rr, twig);
    }
    canvas.restore();
  }
}
