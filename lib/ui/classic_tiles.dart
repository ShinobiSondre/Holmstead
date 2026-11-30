import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../engine/types.dart';
import '../net/saved_games.dart';
import '../store/plus.dart';

/// Holmstead Plus: the "Classic board" skin. Painted, top-down tiles in a
/// cream frame, like a printed board game lying on the table: dense sunlit
/// woods, grassy pastures with flocks, patchwork wheat, red-brown clay
/// hills, grey-purple mountains, rippled sand.
///
/// Every tile is painted once into a picture (three variants per terrain,
/// so neighbours differ) and then just drawn, so it costs nothing per frame.
class ClassicTiles extends ValueNotifier<bool> {
  ClassicTiles() : super(false);
  static final instance = ClassicTiles();

  /// Whether the board draws the classic tiles right now.
  static bool get on => instance.value && Plus.instance.owned;

  Future<void> load() async {
    final v = (await SavedGames.flags())['classicTiles'];
    if (v is bool) value = v;
  }

  void set(bool on) {
    value = on;
    SavedGames.setFlags({'classicTiles': on});
  }

  static const _kinds = {Terrain.forest, Terrain.pasture, Terrain.fields, Terrain.hills, Terrain.mountains, Terrain.desert};
  static bool supports(Terrain t) => _kinds.contains(t);

  /// The cream frame around each painted tile.
  static const frame = Color(0xFFECDCAE);

  /// Painted tiles, by terrain and variant, at [_px] pixels square.
  static final _images = <String, ui.Image>{};
  static const _px = 360;
  static const _variants = 3;

  /// Draws tile [id] of terrain [t]: the cream frame filling [hex] (the
  /// whole tile) and the painting inside [inner], centred at [c] with
  /// radius [r] (of the painting).
  static void paint(Canvas canvas, int id, Terrain t, Path hex, Path inner, Offset c, double r) {
    canvas.drawPath(hex, Paint()..color = frame);
    canvas.drawPath(
        hex,
        Paint()
          ..color = const Color(0xFF6E552D).withValues(alpha: 0.5)
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * 0.02);
    final img = _image(t, id % _variants);
    canvas.save();
    canvas.clipPath(inner);
    canvas.drawImageRect(img, Rect.fromLTWH(0, 0, _px.toDouble(), _px.toDouble()), Rect.fromCircle(center: c, radius: r * 1.06),
        Paint()..filterQuality = FilterQuality.medium);
    canvas.restore();
    canvas.drawPath(
        inner,
        Paint()
          ..color = const Color(0xFF50371A).withValues(alpha: 0.4)
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * 0.015);
  }

  static ui.Image _image(Terrain t, int variant) {
    final key = '${t.name}-$variant';
    final have = _images[key];
    if (have != null) return have;
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec);
    // Painted in a 200 x 200 square: centre (100, 100), radius 100.
    canvas.scale(_px / 200);
    _Painter(canvas, Random(t.index * 97 + variant * 13 + 5)).paint(t);
    final pic = rec.endRecording();
    final img = pic.toImageSync(_px, _px);
    pic.dispose();
    return _images[key] = img;
  }
}

class _Painter {
  final Canvas c;
  final Random rng;
  _Painter(this.c, this.rng);

  static const cx = 100.0, cy = 100.0, r = 100.0;
  double R() => rng.nextDouble();
  Color hsl(double h, double s, double l, [double a = 1]) =>
      HSLColor.fromAHSL(a.clamp(0, 1), h % 360, (s / 100).clamp(0, 1), (l / 100).clamp(0, 1)).toColor();
  void circle(double x, double y, double rad, Color col) => c.drawCircle(Offset(x, y), rad, Paint()..color = col);
  Offset inside([double reach = 1.05]) {
    final a = R() * pi * 2, d = sqrt(R()) * r * reach;
    return Offset(cx + cos(a) * d, cy + sin(a) * d);
  }

  void fill(Color col) => c.drawRect(const Rect.fromLTWH(0, 0, 200, 200), Paint()..color = col);

  void paint(Terrain t) {
    switch (t) {
      case Terrain.forest:
        _forest();
      case Terrain.pasture:
        _pasture();
      case Terrain.fields:
        _fields();
      case Terrain.hills:
        _hills();
      case Terrain.mountains:
        _mountains();
      default:
        _desert();
    }
    // Warm light from the top left, a soft darker rim like printed card.
    c.drawRect(
        const Rect.fromLTWH(0, 0, 200, 200),
        Paint()
          ..shader = ui.Gradient.linear(const Offset(0, 0), const Offset(200, 200),
              [const Color(0x33FFF0AA), const Color(0x26143228)]));
    c.drawRect(
        const Rect.fromLTWH(0, 0, 200, 200),
        Paint()
          ..shader = ui.Gradient.radial(const Offset(cx, cy), r * 1.05, [const Color(0x00000000), const Color(0x4D5A4620)], [0.58, 1]));
  }

  // Woods: many small sunlit treetops packed close, a few dark pines and
  // some autumn trees, each with a soft shadow.
  void _forest() {
    fill(const Color(0xFF3F6424));
    for (var i = 0; i < 900; i++) {
      final p = Offset(R() * 200, R() * 200);
      circle(p.dx, p.dy, 1 + R() * 2.3, hsl(80 + R() * 30, 40 + R() * 20, 25 + R() * 20, 0.6));
    }
    final trees = <(Offset, double, bool, bool)>[];
    for (var i = 0; i < 230; i++) {
      trees.add((inside(1.12), 5 + R() * 5, R() < 0.12, R() < 0.08));
    }
    trees.sort((a, b) => a.$1.dy.compareTo(b.$1.dy));
    for (final (p, sz, pine, autumn) in trees) {
      c.save();
      c.translate(p.dx + sz * 0.35, p.dy + sz * 0.4);
      c.rotate(0.6);
      c.drawOval(Rect.fromCenter(center: Offset.zero, width: sz * 1.9, height: sz * 1.6), Paint()..color = const Color(0x52142808));
      c.restore();
      if (pine) {
        for (var layer = 0; layer < 3; layer++) {
          final rr = sz * (1.05 - layer * 0.28);
          final path = Path();
          for (var k = 0; k < 16; k++) {
            final a = k * pi / 8 + layer * 0.3, rad = k.isOdd ? rr * 0.55 : rr;
            final pt = Offset(p.dx + cos(a) * rad - layer * rr * 0.07, p.dy + sin(a) * rad - layer * rr * 0.09);
            k == 0 ? path.moveTo(pt.dx, pt.dy) : path.lineTo(pt.dx, pt.dy);
          }
          c.drawPath(path..close(), Paint()..color = hsl(135 + R() * 15, 32 + R() * 12, 18 + layer * 9 + R() * 4));
        }
        continue;
      }
      final h0 = autumn ? (R() < 0.5 ? 26 + R() * 8 : 44 + R() * 8) : 92 + R() * 22 - 11;
      final s = autumn ? 78.0 : 50 + R() * 15, l = autumn ? 44.0 : 28 + R() * 6;
      final n = (sz * 2.2).round();
      for (var k = 0; k < n; k++) {
        final a = R() * pi * 2, d = sqrt(R()) * sz * 0.85;
        final q = Offset(p.dx + cos(a) * d, p.dy + sin(a) * d);
        final lit = max(0.0, ((p.dx - q.dx) + (p.dy - q.dy)) / (sz * 1.5));
        circle(q.dx, q.dy, sz * (0.17 + R() * 0.12), hsl(h0 + lit * 10, s, l + lit * 28 + R() * 6));
      }
      for (var k = 0; k < 4; k++) {
        final a = pi * 1.25 + R() - 0.5, d = sz * (0.2 + R() * 0.4);
        circle(p.dx + cos(a) * d, p.dy + sin(a) * d, sz * 0.09, hsl(h0 + 14, s + 12, l + 38, 0.75));
      }
    }
  }

  // Pasture: soft green, blades of grass, little flocks.
  void _pasture() {
    c.drawRect(
        const Rect.fromLTWH(0, 0, 200, 200),
        Paint()
          ..shader = ui.Gradient.radial(const Offset(cx - 30, cy - 30), r * 1.1, [const Color(0xFFA9D65C), const Color(0xFF6EA533)]));
    final grass = Paint()..strokeWidth = 0.6;
    for (var i = 0; i < 1400; i++) {
      final p = Offset(R() * 200, R() * 200);
      grass.color = hsl(80 + R() * 25, 40 + R() * 20, 35 + R() * 30, 0.35);
      c.drawLine(p, p + Offset(R() * 2 - 1, -2 - R() * 3), grass);
    }
    for (var g = 0; g < 3; g++) {
      final f = inside(0.55);
      for (var i = 0; i < 6; i++) {
        final s = f + Offset(R() * 16, R() * 10);
        c.drawOval(Rect.fromCenter(center: s + const Offset(1, 1.4), width: 5.2, height: 3.4), Paint()..color = const Color(0x40000000));
        c.drawOval(Rect.fromCenter(center: s, width: 5.2, height: 3.6), Paint()..color = const Color(0xFFF4F1DF));
      }
    }
  }

  // Fields: patches of wheat in rows going different ways, haystacks.
  void _fields() {
    fill(const Color(0xFFC9952B));
    for (var p = 0; p < 4; p++) {
      final at = inside(0.55);
      c.save();
      c.translate(at.dx, at.dy);
      c.rotate(R() * 3);
      final w = r * (0.8 + R() * 0.6), h = r * (0.5 + R() * 0.4);
      for (var y = -h / 2; y < h / 2; y += 3) {
        c.drawRect(Rect.fromLTWH(-w / 2, y, w, 2.2), Paint()..color = hsl(42 + R() * 8, 70 + R() * 15, 48 + R() * 16));
      }
      c.restore();
    }
    for (var i = 0; i < 600; i++) {
      c.drawRect(Rect.fromLTWH(R() * 200, R() * 200, 0.8, 2.5), Paint()..color = Color.fromRGBO(110 + (R() * 40).round(), 70, 20, 0.3));
    }
    for (var i = 0; i < 3; i++) {
      final p = inside(0.6);
      circle(p.dx, p.dy, 5, const Color(0xFFE9C35A));
      c.drawCircle(p, 5, Paint()
        ..color = const Color(0x99785014)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8);
    }
  }

  // Hills: red-brown earth, dug pits, stacks of bricks.
  void _hills() {
    c.drawRect(
        const Rect.fromLTWH(0, 0, 200, 200),
        Paint()..shader = ui.Gradient.linear(const Offset(0, 0), const Offset(200, 200), [const Color(0xFFA4643C), const Color(0xFF6E3C22)]));
    for (var i = 0; i < 300; i++) {
      final p = Offset(R() * 200, R() * 200);
      c.save();
      c.translate(p.dx, p.dy);
      c.rotate(R() * 3);
      c.drawOval(Rect.fromCenter(center: Offset.zero, width: 8 + R() * 24, height: 4 + R() * 10),
          Paint()..color = hsl(15 + R() * 15, 40 + R() * 25, 22 + R() * 30, 0.45));
      c.restore();
    }
    for (var i = 0; i < 3; i++) {
      final p = inside(0.5);
      c.drawOval(Rect.fromCenter(center: p, width: 20, height: 12), Paint()..color = const Color(0x8C28140A));
    }
    for (var i = 0; i < 2; i++) {
      final p = inside(0.45);
      for (var b = 0; b < 6; b++) {
        c.drawRect(Rect.fromLTWH(p.dx + (b % 3) * 6, p.dy - (b ~/ 3) * 3, 5, 3),
            Paint()..color = b.isOdd ? const Color(0xFFB4482C) : const Color(0xFFC55A34));
      }
    }
  }

  // Mountains: grey-purple rock, many peaks with snow on top.
  void _mountains() {
    fill(const Color(0xFF6D6A8E));
    for (var i = 0; i < 150; i++) {
      final px = R() * 200, py = R() * 200, w = 10 + R() * 22;
      c.drawPath(
          Path()
            ..moveTo(px, py)
            ..lineTo(px + w * 0.45, py - w * 0.6)
            ..lineTo(px + w, py + R() * 4)
            ..close(),
          Paint()..color = hsl(245 + R() * 20, 14 + R() * 14, 38 + R() * 22));
      c.drawPath(
          Path()
            ..moveTo(px + w * 0.3, py - w * 0.38)
            ..lineTo(px + w * 0.45, py - w * 0.6)
            ..lineTo(px + w * 0.58, py - w * 0.36)
            ..lineTo(px + w * 0.45, py - w * 0.42)
            ..close(),
          Paint()..color = Colors.white.withValues(alpha: 0.5 + R() * 0.4));
    }
    final streak = Paint()
      ..color = const Color(0x66E6E6FF)
      ..strokeWidth = 1;
    for (var i = 0; i < 60; i++) {
      final p = Offset(R() * 200, R() * 200);
      c.drawLine(p, p + Offset(4 + R() * 6, 6 + R() * 6), streak);
    }
  }

  // Desert: fine sand, wind ripples, dry shrubs.
  void _desert() {
    fill(const Color(0xFFD9C08B));
    for (var i = 0; i < 1500; i++) {
      c.drawRect(Rect.fromLTWH(R() * 200, R() * 200, 1.5, 1.5),
          Paint()..color = Color.fromRGBO(150 + (R() * 70).round(), 120 + (R() * 50).round(), 70 + (R() * 40).round(), R() * 0.25));
    }
    final ripple = Paint()
      ..color = const Color(0x5996703C)
      ..strokeWidth = 1.3
      ..style = PaintingStyle.stroke;
    for (var i = 0; i < 14; i++) {
      final p = Offset(R() * 200, R() * 200);
      c.drawPath(Path()
        ..moveTo(p.dx, p.dy)
        ..quadraticBezierTo(p.dx + 14, p.dy - 5, p.dx + 28, p.dy), ripple);
    }
    final shrub = Paint()
      ..color = const Color(0xB35A3C1E)
      ..strokeWidth = 1;
    for (var i = 0; i < 4; i++) {
      final p = inside(0.6);
      for (var b = 0; b < 5; b++) {
        c.drawLine(p, p + Offset(cos(b * 1.3) * 6, sin(b * 1.3) * 4 - 3), shrub);
      }
    }
  }
}
