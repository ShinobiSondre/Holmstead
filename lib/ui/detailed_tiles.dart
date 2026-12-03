import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../engine/types.dart';
import '../net/saved_games.dart';
import '../store/plus.dart';
import 'palette.dart';

/// The three stops in the local board skin picker.
enum BoardSkin { simple, flat, painted }

class TileStyle extends ChangeNotifier implements ValueListenable<bool> {
  static final instance = TileStyle();
  static const _preferenceKey = 'boardSkin';
  BoardSkin _preferred = BoardSkin.simple;

  /// Painted replaces the former Plus-only detailed skin; Flat is free.
  static bool get canUse => Plus.instance.owned;
  static BoardSkin get active =>
      instance._preferred == BoardSkin.painted && !canUse
          ? BoardSkin.simple
          : instance._preferred;
  static bool get flat => active == BoardSkin.flat;
  static bool get on => active == BoardSkin.painted;

  // An older bool preference is treated as a painting choice only when
  // explicitly recorded as enabled. New installs start on Simple.
  @visibleForTesting
  static BoardSkin fromFlags(Map<String, Object?> flags) {
    final saved = flags[_preferenceKey];
    for (final skin in BoardSkin.values) {
      if (saved == skin.name) return skin;
    }
    return flags['detailedTiles'] == true ? BoardSkin.painted : BoardSkin.simple;
  }

  // Keep ValueListenable<bool> for callers that only care about Painted.
  @override
  bool get value => _preferred == BoardSkin.painted;
  set value(bool enabled) =>
      _change(enabled ? BoardSkin.painted : BoardSkin.simple);

  void _change(BoardSkin skin) {
    if (_preferred == skin) return;
    _preferred = skin;
    notifyListeners();
  }

  /// The coastline is static, but the open sea continues to move.
  static final moving = ValueNotifier<bool>(true);

  /// Land decorations remain static.
  static const decor = false;

  Future<void> load() async => _change(fromFlags(await SavedGames.flags()));

  Future<void> select(BoardSkin skin) async {
    if (skin == BoardSkin.painted && !canUse) return;
    _change(skin);
    await SavedGames.setFlags({
      _preferenceKey: skin.name,
      // Preserve the nearest equivalent when opening an older app build.
      'detailedTiles': skin == BoardSkin.painted,
    });
  }

  void set(bool enabled) =>
      select(enabled ? BoardSkin.painted : BoardSkin.simple);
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
    // Still tiles: a fixed moment in each tile's life (workers mid-path, smoke up).
    if (!TileStyle.decor) time = 4.0;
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

  // The clay tile is drawn on a 150-pixel design (q = r / 150): red hills with
  // layered strata, a quarry face, a path down to the brickyard and a brick
  // beehive kiln with a tall chimney.
  static const _kiln = Offset(78, 66);
  static const _pathA = Offset(-78, -12), _pathC = Offset(-40, 40), _pathB = Offset(8, 66);

  static void _hills(Canvas canvas, double r, double k, Random rng, Color base) {
    final q = r / 150;
    Offset o(double x, double y) => Offset(x * q, y * q);
    Paint fill(Color c) => Paint()..color = c;
    Paint line(Color c, double w) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * q;

    // Rolling hills of clay, lit from the top left, with strata.
    for (final (dx, dy, rx, ry) in const [(-60.0, -70.0, 110.0, 60.0), (70.0, -85.0, 95.0, 52.0), (-100.0, 30.0, 72.0, 46.0), (15.0, -25.0, 80.0, 38.0)]) {
      final rect = Rect.fromCenter(center: o(dx, dy), width: 2 * rx * q, height: 2 * ry * q);
      canvas.drawOval(
          rect,
          Paint()
            ..shader = ui.Gradient.radial(o(dx - rx * 0.3, dy - ry * 0.4), rx * 0.8 * q, [_light(base, 0.22), base, _dark(base, 0.2)], [0, 0.6, 1]));
      for (var i = 1; i <= 3; i++) {
        final y = dy + i * ry * 0.22;
        canvas.drawPath(
            Path()
              ..moveTo((dx - rx * 0.85) * q, y * q)
              ..quadraticBezierTo(dx * q, (y - ry * 0.25) * q, (dx + rx * 0.85) * q, y * q),
            line(const Color(0xFF8F3C1C).withValues(alpha: 0.35), 1.6));
      }
    }
    // The cart path from the quarry down to the yard, and the dug clay.
    canvas.drawPath(
        Path()
          ..moveTo(_pathA.dx * q, _pathA.dy * q)
          ..quadraticBezierTo(_pathC.dx * q, _pathC.dy * q, _pathB.dx * q, _pathB.dy * q),
        line(const Color(0xFFE3B48A).withValues(alpha: 0.85), 12)..strokeCap = StrokeCap.round);
    canvas.drawOval(Rect.fromCenter(center: o(-84, -14), width: 40 * q, height: 16 * q), fill(const Color(0xFF8F3C1C)));
    canvas.drawOval(Rect.fromCenter(center: o(-86, -17), width: 28 * q, height: 10 * q), fill(const Color(0xFFB5532B)));
    // The brickyard and stacks of fired bricks.
    canvas.drawOval(Rect.fromCenter(center: o(40, 72), width: 184 * q, height: 72 * q), fill(const Color(0xFFD9A77A)));
    void bricks(double x, double y, int cols, int rows) {
      const w = 9.0, h = 5.0;
      canvas.drawOval(Rect.fromCenter(center: o(x + cols * w / 2 + 3, y + h + 3), width: (cols * w + 8) * q, height: 8 * q),
          fill(const Color(0xFF3A140A).withValues(alpha: 0.3)));
      for (var row = 0; row < rows; row++) {
        for (var c = 0; c < cols - row; c++) {
          final rr = RRect.fromRectAndRadius(Rect.fromLTWH((x + c * w + row * w / 2) * q, (y - row * (h - 0.5)) * q, (w - 1) * q, h * q), Radius.circular(q));
          canvas.drawRRect(rr, fill(const Color(0xFFA63E1F)));
          canvas.drawRRect(rr, line(const Color(0xFF5C1E0C), 0.8));
        }
      }
    }

    bricks(-50, 66, 6, 3);
    bricks(-15, 92, 5, 2);
    _drawKiln(canvas, q);
    // The quarry face, showing the clay's layers.
    canvas.drawPath(Path()..addPolygon([o(-130, -20), o(-118, -60), o(-50, -66), o(-36, -18)], true), fill(const Color(0xFF9E4422)));
    const bands = [Color(0xFFB5532B), Color(0xFFD9895A), Color(0xFFA84826), Color(0xFFE0A070), Color(0xFFB85A30), Color(0xFF9E4422)];
    for (var i = 0; i < bands.length; i++) {
      canvas.drawRect(Rect.fromLTWH((-122 + i * 1.5) * q, (-60 + i * 7) * q, (78 - i * 1.5) * q, 7 * q), fill(bands[i]));
    }
  }

  static void _drawKiln(Canvas canvas, double q) {
    final kx = _kiln.dx, ky = _kiln.dy;
    const w = 28.0, h = 46.0;
    Offset o(double x, double y) => Offset(x * q, y * q);
    Paint fill(Color c) => Paint()..color = c;
    Paint line(Color c, double sw) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = sw * q;
    const mortar = Color(0xFF3E1A0A);

    canvas.drawOval(Rect.fromCenter(center: o(kx + 6, ky + 4), width: 2 * (w + 14) * q, height: 18 * q), fill(const Color(0xFF3A140A).withValues(alpha: 0.35)));
    // Stone footing.
    final foot = Path()..addPolygon([o(kx - w - 4, ky), o(kx + w + 4, ky), o(kx + w + 2, ky - 7), o(kx - w - 2, ky - 7)], true);
    canvas.drawPath(foot, fill(const Color(0xFF8C8173)));
    canvas.drawPath(foot, line(const Color(0xFF4A4038), 1));
    for (var i = 0; i < 7; i++) {
      final x = kx - w - 2 + i * (2 * w + 4) / 7;
      canvas.drawLine(o(x, ky - 7), o(x + 1, ky), line(const Color(0xFF5A5048), 0.8));
    }
    // The chimney, behind the dome.
    final cx0 = kx + 16, top = ky - h - 30;
    final chim = Path()..addPolygon([o(cx0 - 7, ky - 20), o(cx0 - 5, top), o(cx0 + 5, top), o(cx0 + 7, ky - 20)], true);
    canvas.drawPath(
        chim,
        Paint()
          ..shader = ui.Gradient.linear(o(cx0 - 7, 0), o(cx0 + 7, 0), const [Color(0xFFB0603A), Color(0xFF8A4424), Color(0xFF5E2A14)], const [0, 0.6, 1]));
    canvas.drawPath(chim, line(mortar, 1.2));
    for (var j = 1; j <= 8; j++) {
      final y = ky - 20 - j * (ky - 20 - top) / 9;
      canvas.drawLine(o(cx0 - 6.6 + j * 0.2, y), o(cx0 + 6.6 - j * 0.2, y), line(mortar.withValues(alpha: 0.45), 0.7));
    }
    final cap = Rect.fromLTWH((cx0 - 7.5) * q, (top - 4) * q, 15 * q, 4.5 * q);
    canvas.drawRect(cap, fill(const Color(0xFF6E3018)));
    canvas.drawRect(cap, line(mortar, 1));
    canvas.drawOval(Rect.fromCenter(center: o(cx0, top - 4), width: 10 * q, height: 3.2 * q), fill(const Color(0xFF1A0A04)));
    // The brick dome.
    final dome = Path()
      ..moveTo((kx - w) * q, (ky - 7) * q)
      ..lineTo((kx - w) * q, (ky - 14) * q)
      ..cubicTo((kx - w) * q, (ky - h - 8) * q, (kx + w) * q, (ky - h - 8) * q, (kx + w) * q, (ky - 14) * q)
      ..lineTo((kx + w) * q, (ky - 7) * q)
      ..close();
    canvas.drawPath(
        dome,
        Paint()
          ..shader = ui.Gradient.radial(o(kx - w * 0.3, ky - h * 0.7), 2 * w * 0.9 * q, const [Color(0xFFC9764A), Color(0xFF9E4F2C), Color(0xFF6E3018)], const [0, 0.55, 1]));
    canvas.save();
    canvas.clipPath(dome);
    for (var j = 1; j <= 6; j++) {
      final f = j / 7, yy = ky - 10 - f * (h - 2), half = w * 1.05;
      canvas.drawPath(
          Path()
            ..moveTo((kx - half) * q, (yy + 3) * q)
            ..quadraticBezierTo(kx * q, (yy - 2) * q, (kx + half) * q, (yy + 3) * q),
          line(mortar.withValues(alpha: 0.4), 0.9));
      const n = 5;
      for (var i = 0; i < n; i++) {
        final x = kx - half + (i + (j.isOdd ? 0.5 : 0)) * 2 * half / n;
        final d = (x - kx).abs() / w;
        canvas.drawLine(o(x, yy - 0.5 + d * 3), o(x, yy + 3 + d * 2), line(mortar.withValues(alpha: 0.25), 0.7));
      }
    }
    canvas.drawPath(
        Path()
          ..moveTo((kx - w * 0.7) * q, (ky - 24) * q)
          ..quadraticBezierTo((kx - w * 0.55) * q, (ky - h + 2) * q, (kx - w * 0.1) * q, (ky - h - 1) * q),
        line(const Color(0xFFF2B488).withValues(alpha: 0.55), 2.5)..strokeCap = StrokeCap.round);
    canvas.restore();
    canvas.drawPath(dome, line(mortar, 1.5));
    // The arched firebox (its fire burns in _clayWorks).
    const aw = 10.0;
    final ac = ky - 14;
    final arch = Path()
      ..moveTo((kx - aw) * q, (ky - 7) * q)
      ..lineTo((kx - aw) * q, ac * q)
      ..arcToPoint(o(kx + aw, ac), radius: Radius.circular(aw * q))
      ..lineTo((kx + aw) * q, (ky - 7) * q)
      ..close();
    canvas.drawPath(
        arch,
        Paint()
          ..shader = ui.Gradient.radial(o(kx, ky - 12), 14 * q, const [Color(0xFFFFF2A8), Color(0xFFFFB13B), Color(0xFFC2410C)], const [0, 0.4, 1]));
    for (var i = 0; i < 7; i++) {
      final a = pi + i * pi / 6;
      canvas.drawLine(o(kx + aw * cos(a), ac + aw * sin(a)), o(kx + (aw + 4) * cos(a), ac + (aw + 4) * sin(a)), line(mortar, 0.9));
    }
    canvas.drawPath(
        Path()
          ..moveTo((kx - aw - 4) * q, (ky - 7) * q)
          ..lineTo((kx - aw - 4) * q, ac * q)
          ..arcToPoint(o(kx + aw + 4, ac), radius: Radius.circular((aw + 4) * q))
          ..lineTo((kx + aw + 4) * q, (ky - 7) * q),
        line(mortar, 1.3));
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH((kx - 7) * q, (ky - 10) * q, 14 * q, 3 * q), Radius.circular(1.5 * q)), fill(const Color(0xFF3A1A08)));
    // Firewood stacked beside it.
    for (var row = 0; row < 3; row++) {
      for (var c = 0; c < 3 - row; c++) {
        final at = o(kx - w - 18 + c * 6 + row * 3, ky - 3 - row * 5);
        canvas.drawCircle(at, 2.8 * q, fill(const Color(0xFFB98552)));
        canvas.drawCircle(at, 2.8 * q, line(const Color(0xFF5A3A1C), 0.8));
        canvas.drawCircle(at, q, fill(const Color(0xFF7A5530)));
      }
    }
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
        _clayWorks(canvas, id, r / 150, time);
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
    // Sunlight drifting over the canopy.
    final sun = Paint()
      ..color = const Color(0xFFFFF6C0).withValues(alpha: 0.10)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 4 * k);
    for (var i = 0; i < 2; i++) {
      final at = Offset(sin(time * 0.21 + i * 2 + id) * r * 0.6, cos(time * 0.17 + i * 3) * r * 0.5);
      canvas.drawOval(Rect.fromCenter(center: at, width: r, height: r * 0.7), sun);
    }
    // A gust sweeps across; trees near it bend further.
    final gustX = ((time * 0.18 + id * 0.4) % 1.8 - 0.4) * 2 * r - r;
    final fronts = [Paint()..color = base, Paint()..color = _light(base, 0.1), Paint()..color = _light(base, 0.22)];
    final sides = [Paint()..color = _dark(base, 0.3), Paint()..color = _dark(base, 0.22), Paint()..color = _dark(base, 0.12)];
    final shadow = Paint()..color = const Color(0xFF0B2A12).withValues(alpha: 0.35);
    final trunk = Paint()..color = const Color(0xFF5A3A1C);
    // Three tiers per tree: bottom, half width, top, and the tier's number.
    const tiers = [(0.0, 8.0, -9.0, 0), (-6.0, 6.6, -15.0, 1), (-12.0, 5.0, -21.0, 2)];
    for (final (x, y, s, phase) in trees) {
      final kk = k * s;
      final d = (x - gustX) / (26 * k);
      final g = 1 + 2.2 * exp(-d * d);
      canvas.drawOval(Rect.fromCenter(center: Offset(x + 3 * kk, y + 9 * kk), width: 16 * kk, height: 6 * kk), shadow);
      canvas.drawRect(Rect.fromLTWH(x - 1.2 * kk, y + 2 * kk, 2.4 * kk, 6 * kk), trunk);
      // The higher the tier, the further and a little later it bends.
      for (final (bot, half, top, n) in tiers) {
        final lag = sin(time * 1.5 + phase - n * 0.35) * 0.045 * g + 0.025 * g;
        canvas.save();
        canvas.translate(x + lag * n * 4 * kk, y + 3 * kk + bot * kk);
        canvas.skew(lag * (1 + n * 0.5), 0);
        final h = (top - bot) * kk, w = half * kk;
        canvas.drawPath(Path()..addPolygon([Offset(0, h), Offset(w, 0), Offset(-w, 0)], true), fronts[n]);
        canvas.drawPath(Path()..addPolygon([Offset(0, h), Offset(w, 0), Offset.zero], true), sides[n]);
        canvas.restore();
      }
    }
    // Now and then a few birds take off and fly away.
    final p = (time * 0.07 + id * 0.5) % 1.0;
    if (p < 0.35) {
      final q = p / 0.35;
      final wing = Paint()
        ..color = const Color(0xFF222222).withValues(alpha: min(1.0, (1 - q) * 2))
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1 * k;
      for (var b = 0; b < 4; b++) {
        final bx = (-10 + b * 7 + q * 60 + sin(b) * 4) * k, by = (-10 - q * 70 - b * 3) * k;
        final flap = sin(time * 14 + b * 1.3) * 2.5 * k;
        canvas.drawPath(
            Path()
              ..moveTo(bx - 4 * k, by - flap)
              ..quadraticBezierTo(bx - 2 * k, by - 2 * k, bx, by)
              ..quadraticBezierTo(bx + 2 * k, by - 2 * k, bx + 4 * k, by - flap),
            wing);
      }
    }
  }

  static void _clayWorks(Canvas canvas, int id, double q, double time) {
    final t = time + id * 2.7;
    final kx = _kiln.dx, ky = _kiln.dy;
    Offset o(double x, double y) => Offset(x * q, y * q);
    // The fire flickers and lights the ground in front of the kiln.
    final fl = 0.6 + 0.4 * (sin(t * 7.3) * sin(t * 4.1 + 1)).abs();
    canvas.drawOval(Rect.fromCenter(center: o(kx, ky - 3), width: 52 * q, height: 20 * q),
        Paint()..color = const Color(0xFFFFB13B).withValues(alpha: 0.35 * fl));
    final h1 = 6 + 4 * fl, h2 = 7 + 5 * sin(t * 5.7 + 2).abs();
    canvas.drawPath(
        Path()
          ..moveTo((kx - 6) * q, (ky - 10) * q)
          ..quadraticBezierTo((kx - 4) * q, (ky - 10 - h1) * q, (kx - 1) * q, (ky - 12) * q)
          ..quadraticBezierTo((kx + 2) * q, (ky - 10 - h2) * q, (kx + 6) * q, (ky - 10) * q)
          ..close(),
        Paint()..color = const Color(0xF2FFE27A));
    for (var i = 0; i < 5; i++) {
      final p = (t * 0.8 + i * 0.21) % 1.0;
      if (p >= 0.6) continue;
      final s = p / 0.6;
      canvas.drawCircle(o(kx + sin(i * 2.1 + s * 5) * 5, ky - 14 - s * 16), 1.2 * q, Paint()..color = const Color(0xFFFFD27A).withValues(alpha: 1 - s));
    }
    // Smoke from the chimney: dark at first, lighter and wider as it drifts off.
    final chx = kx + 16, chy = ky - 82;
    for (var i = 0; i < 10; i++) {
      final p = (t * 0.2 + i / 10) % 1.0;
      final c = Color.fromARGB(255, (90 + 150 * p).round(), (85 + 145 * p).round(), (80 + 140 * p).round());
      canvas.drawCircle(o(chx + p * 45 + sin(p * 6 + i) * 4, chy - p * 80), (3.5 + p * 13) * q,
          Paint()..color = c.withValues(alpha: 0.6 * pow(1 - p, 1.2).toDouble()));
    }
    // A worker wheels clay down to the yard, then walks the empty barrow back.
    final cyc = (t * 0.09) % 1.0;
    final going = cyc < 0.5;
    final u = going ? cyc / 0.5 : 1 - (cyc - 0.5) / 0.5;
    final e = u * u * (3 - 2 * u);
    final pos = _pathA * ((1 - e) * (1 - e)) + _pathC * (2 * (1 - e) * e) + _pathB * (e * e);
    final step = sin(t * 9) * 1.6;
    final dirt = Paint()..color = const Color(0xFF3A140A).withValues(alpha: 0.3);
    Paint stroke(Color c, double w) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = w;
    canvas.save();
    canvas.translate(pos.dx * q, (pos.dy - 5) * q);
    canvas.scale(1.8 * q * (going ? 1 : -1), 1.8 * q);
    canvas.drawOval(Rect.fromCenter(center: const Offset(0, 5), width: 14, height: 3.2), dirt);
    canvas.drawCircle(const Offset(7, 3.5), 1.8, Paint()..color = const Color(0xFF333333));
    final tub = Path()..addPolygon(const [Offset(2, 0), Offset(10, 0), Offset(8, 3), Offset(3, 3)], true);
    canvas.drawPath(tub, Paint()..color = const Color(0xFF6B7B8A));
    canvas.drawPath(tub, stroke(const Color(0xFF333333), 0.5));
    if (going) canvas.drawOval(Rect.fromCenter(center: const Offset(6, -0.5), width: 7.6, height: 3.2), Paint()..color = const Color(0xFFB5532B));
    canvas.drawLine(const Offset(2, 1), const Offset(-2, -1), stroke(const Color(0xFF5A3A1C), 0.9));
    _worker(canvas, const Offset(-3, 0), step, const Color(0xFF2F6FDE), stroke);
    canvas.drawPath(
        Path()
          ..moveTo(-4.6, -7.6)
          ..quadraticBezierTo(-2.6, -10, -0.6, -7.6)
          ..close(),
        Paint()..color = const Color(0xFFC9A227));
    canvas.restore();
    // Another swings a pick at the quarry face; dust puffs up on each strike.
    final sw = (t * 0.7) % 1.0;
    final ang = (-60 + 95 * (sw < 0.8 ? sw / 0.8 : 1 - (sw - 0.8) / 0.2)) * pi / 180;
    const px = -95.0, py = -14.0;
    canvas.save();
    canvas.translate(px * q, py * q);
    canvas.scale(1.8 * q);
    canvas.drawOval(Rect.fromCenter(center: const Offset(0, 5), width: 8, height: 2.4), dirt);
    _worker(canvas, Offset.zero, 1.5, const Color(0xFFC0392B), stroke, still: true);
    canvas.translate(0, -3);
    canvas.rotate(ang);
    canvas.drawLine(Offset.zero, const Offset(0, -8), stroke(const Color(0xFF6B4524), 1));
    canvas.drawPath(
        Path()
          ..moveTo(-3, -8)
          ..quadraticBezierTo(0, -9.5, 3, -8),
        stroke(const Color(0xFF777777), 1.3));
    canvas.restore();
    if (sw < 0.2) {
      final s = sw / 0.2;
      for (var i = 0; i < 4; i++) {
        canvas.drawCircle(o(px - 14 + i * 5 + s * 6, py - 18 - s * 12), (2 + s * 6) * q, Paint()..color = const Color(0xFFE0A070).withValues(alpha: 0.5 * (1 - s)));
      }
    }
  }

  /// A small figure standing at [at] (feet at y = 5): legs, shirt, head.
  static void _worker(Canvas canvas, Offset at, double step, Color shirt, Paint Function(Color, double) stroke, {bool still = false}) {
    final legs = stroke(const Color(0xFF3B3B5C), 1.3);
    final x = at.dx;
    if (still) {
      canvas.drawLine(Offset(x, 1), Offset(x - step, 5), legs);
      canvas.drawLine(Offset(x, 1), Offset(x + step, 5), legs);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x - 1.7, -5, 3.4, 6.5), const Radius.circular(1)), Paint()..color = shirt);
      canvas.drawCircle(Offset(x, -6.8), 1.9, Paint()..color = const Color(0xFFF1C9A5));
      return;
    }
    canvas.drawLine(Offset(x, 1), Offset(x - 1 + step, 5), legs);
    canvas.drawLine(Offset(x, 1), Offset(x - step, 5), legs);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x - 1.6, -5, 3.4, 6.5), const Radius.circular(1)), Paint()..color = shirt);
    canvas.drawCircle(Offset(x + 0.4, -6.8), 1.9, Paint()..color = const Color(0xFFF1C9A5));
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
