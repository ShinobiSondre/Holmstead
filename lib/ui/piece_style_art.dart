import 'dart:math';

import 'package:flutter/material.dart';

import 'palette.dart';
import 'piece_styles.dart';

/// The drawings for the house styles other than the farmstead (that one is
/// in DetailedPieces). Everything is drawn on an 80-point tile: houses round
/// the corner at (0, 0), roads from (0, 0) to (80, 0) with "across" along y.
/// Things that stand up beside a road (lanterns, banners) are drawn in
/// [roadUpright], the right way up whichever way the road runs.
class PieceStyleArt {
  static Color _shade(Color c) => Palette.darker(c, 0.3);
  static Color _line(Color c) => Palette.darker(c, 0.55);
  static Color _light(Color c, double a) => Color.lerp(c, Colors.white, a)!;

  static Paint _fill(Color c) => Paint()..color = c;
  static Paint _stroke(Color c, double w) => Paint()
    ..color = c
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round;

  static void _both(Canvas canvas, Path p, Color fill, Color line, double w) {
    canvas.drawPath(p, _fill(fill));
    canvas.drawPath(p, _stroke(line, w));
  }

  static Path _poly(List<Offset> pts) => Path()..addPolygon(pts, true);

  static void _shadow(Canvas canvas, double w) => canvas.drawOval(
      Rect.fromCenter(center: Offset(w * 0.35, -1), width: w * 1.7, height: w * 0.56), _fill(Colors.black.withValues(alpha: 0.28)));

  /// A house ([city]: a city) in [style], at (0, 0).
  static void building(Canvas canvas, PieceStyle style, Color c, bool city) {
    switch (style) {
      case PieceStyle.future:
        city ? _futureCity(canvas, c) : _futureHouse(canvas, c);
      case PieceStyle.castle:
        city ? _castleCity(canvas, c) : _castleHouse(canvas, c);
      case PieceStyle.japan:
        city ? _japanCity(canvas, c) : _japanHouse(canvas, c);
      case PieceStyle.modern:
        city ? _modernCity(canvas, c) : _modernHouse(canvas, c);
      case PieceStyle.mushroom:
        city ? _mushroomCity(canvas, c) : _mushroomHouse(canvas, c);
      case PieceStyle.farm:
        break;
    }
  }

  /// A road in [style], from (0, 0) to (80, 0).
  static void road(Canvas canvas, PieceStyle style, Color c, int seed) {
    switch (style) {
      case PieceStyle.future:
        _futureRoad(canvas, c);
      case PieceStyle.castle:
        _castleRoad(canvas, c);
      case PieceStyle.japan:
        _japanRoad(canvas, c);
      case PieceStyle.modern:
        _modernRoad(canvas, c);
      case PieceStyle.mushroom:
        _mushroomRoad(canvas, c);
      case PieceStyle.farm:
        break;
    }
  }

  /// What stands up beside a road from [a] to [b] (screen points), drawn
  /// upright; [k] is the screen size of one design point.
  static void roadUpright(Canvas canvas, PieceStyle style, Color c, Offset a, Offset b, double k) {
    final d = b - a;
    final len = d.distance;
    if (len == 0) return;
    final n = Offset(-d.dy, d.dx) / len;
    Offset at(double t, double side) => Offset.lerp(a, b, t)! + n * side * k;
    void each(List<(double, double)> spots, void Function(Offset p) draw) {
      for (final (t, side) in spots) {
        final p = at(t, side);
        canvas.save();
        canvas.translate(p.dx, p.dy);
        canvas.scale(k);
        draw(Offset.zero);
        canvas.restore();
      }
    }

    switch (style) {
      case PieceStyle.castle:
        // Banners in the player's color.
        each(const [(0.3, 5.5), (0.7, 5.5)], (_) {
          canvas.drawLine(Offset.zero, const Offset(0, -9), _stroke(const Color(0xFF4A3018), 0.8));
          canvas.drawRect(const Rect.fromLTWH(0, -9, 3.4, 4.6), _fill(c));
        });
      case PieceStyle.japan:
        // Stone lanterns, lit.
        each(const [(0.25, 5.5), (0.75, 5.5)], (_) {
          canvas.drawLine(Offset.zero, const Offset(0, -6), _stroke(const Color(0xFF333333), 0.7));
          final r = RRect.fromRectAndRadius(const Rect.fromLTWH(-1.8, -10, 3.6, 4.4), const Radius.circular(1.4));
          canvas.drawRRect(r, _fill(c));
          canvas.drawRRect(r, _stroke(_line(c), 0.4));
          canvas.drawCircle(const Offset(0, -7.8), 1, _fill(const Color(0xFFFFF3B0)));
        });
      case PieceStyle.mushroom:
        // Little glowing mushrooms along the path.
        each(const [(0.15, -5), (0.35, 5), (0.55, -5), (0.75, 5)], (_) {
          canvas.drawCircle(const Offset(0, -1.8), 3, _fill(c.withValues(alpha: 0.25)));
          canvas.drawLine(Offset.zero, const Offset(0, -1.6), _stroke(const Color(0xFFF3E6C8), 0.8));
          canvas.drawOval(Rect.fromCenter(center: const Offset(0, -2), width: 3.2, height: 2), _fill(c));
        });
      case PieceStyle.future:
      case PieceStyle.modern:
      case PieceStyle.farm:
        break;
    }
  }

  // --- Futuristic: glass domes, a spire, a glowing track --------------------------

  static void _dome(Canvas canvas, Color c, Offset o) {
    final l = _line(c);
    final base = Rect.fromCenter(center: o + const Offset(0, 1), width: 24, height: 7.2);
    canvas.drawOval(base, _fill(const Color(0xFFCFD8E3)));
    canvas.drawOval(base, _stroke(const Color(0xFF56616E), 0.8));
    final dome = Path()
      ..moveTo(o.dx - 10, o.dy)
      ..arcToPoint(o + const Offset(10, 0), radius: const Radius.circular(10))
      ..close();
    canvas.drawPath(dome, _fill(const Color(0xFFBFE8FF).withValues(alpha: 0.8)));
    canvas.drawPath(dome, _stroke(l, 1));
    canvas.drawPath(
        Path()
          ..moveTo(o.dx - 10, o.dy)
          ..arcToPoint(o + const Offset(10, 0), radius: const Radius.circular(10)),
        _stroke(c, 2));
    canvas.drawPath(
        Path()
          ..moveTo(o.dx - 6, o.dy - 6)
          ..quadraticBezierTo(o.dx - 3, o.dy - 9, o.dx + 1, o.dy - 9.5),
        _stroke(Colors.white.withValues(alpha: 0.9), 1.4));
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(o.dx - 2, o.dy - 4, 4, 4), const Radius.circular(1)), _fill(c));
    canvas.drawCircle(o + const Offset(0, -2), 1, _fill(const Color(0xFFFFFBE0)));
    canvas.drawLine(o + const Offset(6, -6), o + const Offset(9, -14), _stroke(const Color(0xFF56616E), 0.8));
    canvas.drawCircle(o + const Offset(9, -14), 1.4, _fill(c));
  }

  static void _futureHouse(Canvas canvas, Color c) {
    _shadow(canvas, 12);
    _dome(canvas, c, Offset.zero);
  }

  static void _futureCity(Canvas canvas, Color c) {
    _shadow(canvas, 20);
    _dome(canvas, c, const Offset(8, 3));
    _both(canvas, _poly(const [Offset(-12, 4), Offset(-10, -26), Offset(-8, 4)]), const Color(0xFFDDE6F0), const Color(0xFF56616E), 0.8);
    canvas.drawPath(_poly(const [Offset(-10, -26), Offset(-8, 4), Offset(-9.2, 4)]), _fill(const Color(0xFFA9B6C4)));
    for (var i = 0; i < 4; i++) {
      canvas.drawRect(Rect.fromLTWH(-11, -20 + i * 5.0, 2, 1.4), _fill(c));
    }
    canvas.drawOval(Rect.fromCenter(center: const Offset(-10, -18), width: 10, height: 3.2), _stroke(c, 1.2));
    canvas.drawCircle(const Offset(-10, -27), 1.6, _fill(const Color(0xFFFFFBE0)));
    canvas.drawCircle(const Offset(-10, -27), 1.6, _stroke(c, 0.8));
  }

  static void _futureRoad(Canvas canvas, Color c) {
    const a = Offset(7, 0), b = Offset(73, 0);
    canvas.drawLine(a, b, _stroke(const Color(0xFF3A4250), 7));
    canvas.drawLine(a, b, _stroke(c.withValues(alpha: 0.35), 5));
    canvas.drawLine(a, b, _stroke(_light(c, 0.5), 1.4));
    for (var i = 1; i < 8; i++) {
      canvas.drawCircle(Offset(i * 10.0, 0), 1.2, _fill(const Color(0xFFFFFBE0)));
    }
  }

  // --- Castle: a stone keep, a castle with towers, a cobbled road -------------------

  static const _stone = Color(0xFFB8B0A2), _stoneDark = Color(0xFF8D8578), _mortar = Color(0xFF4A4238);

  static void _crenels(Canvas canvas, double x, double y, int n, double gap, Color fill) {
    for (var i = 0; i < n; i++) {
      final r = Rect.fromLTWH(x + i * gap, y, 2.2, 2.6);
      canvas.drawRect(r, _fill(fill));
      canvas.drawRect(r, _stroke(_mortar, 0.45));
    }
  }

  static void _flag(Canvas canvas, Offset foot, double height, double width, Color c) {
    final top = foot - Offset(0, height);
    canvas.drawLine(foot, top, _stroke(const Color(0xFF333333), 0.7));
    canvas.drawPath(
        Path()
          ..moveTo(top.dx, top.dy)
          ..relativeLineTo(width, 0)
          ..relativeLineTo(-width * 0.3, 1.5)
          ..relativeLineTo(width * 0.3, 1.5)
          ..relativeLineTo(-width, 0)
          ..close(),
        _fill(c));
  }

  static void _arch(Canvas canvas, Offset foot, double w, double h, Color c) {
    canvas.drawPath(
        Path()
          ..moveTo(foot.dx - w / 2, foot.dy)
          ..relativeLineTo(0, -h)
          ..arcToPoint(Offset(foot.dx + w / 2, foot.dy - h), radius: Radius.circular(w / 2))
          ..lineTo(foot.dx + w / 2, foot.dy)
          ..close(),
        _fill(c));
  }

  static void _castleHouse(Canvas canvas, Color c) {
    _shadow(canvas, 12);
    final b = _HouseBox(-3, 2, 10, 8, 11);
    b.draw(canvas, _stone, _stoneDark, _mortar);
    _crenels(canvas, b.flt.dx, b.flt.dy - 2.4, 3, 3.6, _stone);
    _arch(canvas, const Offset(-3, 2), 3, 2.5, const Color(0xFF3A2A1A));
    _flag(canvas, b.a2 + const Offset(-2, 1), 10, 5, c);
  }

  static void _castleCity(Canvas canvas, Color c) {
    _shadow(canvas, 22);
    final wall = const Rect.fromLTWH(-16, -6, 32, 10);
    canvas.drawRect(wall, _fill(_stone));
    canvas.drawRect(wall, _stroke(_mortar, 0.8));
    _crenels(canvas, -16, -8.4, 9, 3.8, _stone);
    for (final tx in const [-16.0, 14.0]) {
      final t = Rect.fromLTWH(tx - 2.5, -16, 7, 20);
      canvas.drawRect(t, _fill(const Color(0xFFA89F90)));
      canvas.drawRect(t, _stroke(_mortar, 0.8));
      _both(canvas, _poly([Offset(tx - 3.5, -16), Offset(tx + 1, -25), Offset(tx + 5.5, -16)]), c, _line(c), 0.7);
    }
    final keep = const Rect.fromLTWH(-5, -22, 10, 20);
    canvas.drawRect(keep, _fill(const Color(0xFFC2BAAC)));
    canvas.drawRect(keep, _stroke(_mortar, 0.8));
    _crenels(canvas, -5, -24.4, 3, 3.8, const Color(0xFFC2BAAC));
    _arch(canvas, const Offset(0, 4), 4.8, 2.6, const Color(0xFF3A2A1A));
    canvas.drawRect(const Rect.fromLTWH(-1, -16, 2, 3), _fill(const Color(0xFFFFD27A)));
    _flag(canvas, const Offset(0, -24), 9, 7, c);
  }

  static void _castleRoad(Canvas canvas, Color c) {
    canvas.drawLine(const Offset(7, 0), const Offset(73, 0), _stroke(const Color(0xFF6F675C), 9));
    final stone = _fill(const Color(0xFFA49B8C));
    for (var i = 2; i < 22; i++) {
      for (final j in const [-2.2, 0.0, 2.2]) {
        final t = i * 3.4 + (i.isOdd && j == 0 ? 1.7 : 0);
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(t - 1.4, j - 1, 2.8, 2), const Radius.circular(0.5)), stone);
      }
    }
  }

  // --- Japanese: curved roofs, a pagoda, a lantern path ----------------------------

  static void _jRoof(Canvas canvas, double x, double y, double w, double h, Color c) {
    _both(
        canvas,
        Path()
          ..moveTo(x - w - 3, y)
          ..quadraticBezierTo(x - w + 1, y - 1, x - w * 0.6, y - h)
          ..lineTo(x + w * 0.6, y - h)
          ..quadraticBezierTo(x + w - 1, y - 1, x + w + 3, y)
          ..quadraticBezierTo(x, y - 2, x - w - 3, y)
          ..close(),
        c,
        _line(c),
        0.8);
  }

  static void _japanHouseAt(Canvas canvas, Color c, Offset o) {
    const paper = Color(0xFFF3EAD6), wood = Color(0xFF4A3018);
    final r = Rect.fromLTWH(o.dx - 9, o.dy - 7, 18, 9);
    canvas.drawRect(r, _fill(paper));
    canvas.drawRect(r, _stroke(wood, 0.8));
    for (var i = 1; i < 4; i++) {
      canvas.drawLine(Offset(o.dx - 9 + i * 4.5, o.dy - 7), Offset(o.dx - 9 + i * 4.5, o.dy + 2), _stroke(wood, 0.5));
    }
    canvas.drawLine(Offset(o.dx - 9, o.dy - 3), Offset(o.dx + 9, o.dy - 3), _stroke(wood, 0.4));
    _jRoof(canvas, o.dx, o.dy - 7, 9, 6, c);
    canvas.drawRect(Rect.fromLTWH(o.dx - 11, o.dy + 2, 22, 1.6), _fill(const Color(0xFF7A5530)));
  }

  static void _japanHouse(Canvas canvas, Color c) {
    _shadow(canvas, 12);
    _japanHouseAt(canvas, c, Offset.zero);
  }

  static void _japanCity(Canvas canvas, Color c) {
    _shadow(canvas, 20);
    _japanHouseAt(canvas, c, const Offset(9, 3));
    const px = -9.0;
    final tiers = const [(8.0, 7.0), (6.4, 6.0), (5.0, 5.4)];
    for (var i = 0; i < tiers.length; i++) {
      final (w, _) = tiers[i];
      final by = 2 - i * 10.0;
      final r = Rect.fromLTWH(px - w * 0.7, by - 7, w * 1.4, 7);
      canvas.drawRect(r, _fill(const Color(0xFFF3EAD6)));
      canvas.drawRect(r, _stroke(const Color(0xFF4A3018), 0.7));
      canvas.drawRect(Rect.fromLTWH(px - 1, by - 5, 2, 3), _fill(const Color(0xFFFFD27A)));
      _jRoof(canvas, px, by - 7, w, 3.5, c);
    }
    canvas.drawLine(const Offset(px, -30), const Offset(px, -37), _stroke(const Color(0xFFD4A017), 1));
  }

  static void _japanRoad(Canvas canvas, Color c) {
    canvas.drawLine(const Offset(7, 0), const Offset(73, 0), _stroke(const Color(0xFFD9CFB8).withValues(alpha: 0.7), 8));
    for (var i = 1; i < 13; i++) {
      final r = Rect.fromCenter(center: Offset(i * 6.0 + 3, 0), width: 5.2, height: 3.6);
      canvas.drawOval(r, _fill(const Color(0xFF9A958C)));
      canvas.drawOval(r, _stroke(const Color(0xFF5A564F), 0.4));
    }
  }

  // --- Modern: white cubes, glass, a tower block, asphalt --------------------------

  static const _white = Color(0xFFF6F6F4), _whiteShade = Color(0xFFD6D6D2), _steel = Color(0xFF55595E), _glass = Color(0xFF8FC6E8);

  static void _modernHouseAt(Canvas canvas, Color c, Offset o) {
    final b = _HouseBox(o.dx - 3, o.dy + 2, 11, 9, 8);
    b.draw(canvas, _white, _whiteShade, _steel, roof: const Color(0xFFE8E8E4));
    final w = Rect.fromLTWH(b.fl.dx + 1, o.dy - 5, 5, 6);
    canvas.drawRect(w, _fill(_glass));
    canvas.drawRect(w, _stroke(_steel, 0.5));
    canvas.drawRect(Rect.fromLTWH(b.fl.dx + 6.5, o.dy - 6, 3.4, 8), _fill(c));
    _both(canvas, _poly([b.fr + const Offset(1, -2), b.sr + const Offset(-1, -2), b.sr + const Offset(-1, -6), b.fr + const Offset(1, -6)]), _glass, _steel, 0.4);
  }

  static void _modernHouse(Canvas canvas, Color c) {
    _shadow(canvas, 12);
    _modernHouseAt(canvas, c, Offset.zero);
  }

  static void _modernCity(Canvas canvas, Color c) {
    _shadow(canvas, 20);
    final b = _HouseBox(-9, 3, 10, 7, 24);
    b.draw(canvas, _white, _whiteShade, _steel, roof: const Color(0xFFE8E8E4));
    for (var i = 0; i < 5; i++) {
      canvas.drawRect(Rect.fromLTWH(b.fl.dx + 1.5, -1 - i * 4.4, 7, 2.4), _fill(_glass));
    }
    canvas.drawRect(Rect.fromLTWH(b.fl.dx, -21, 10, 1.6), _fill(c));
    _modernHouseAt(canvas, c, const Offset(9, 4));
  }

  static void _modernRoad(Canvas canvas, Color c) {
    canvas.drawLine(const Offset(7, 0), const Offset(73, 0), _stroke(const Color(0xFF4A4D52), 9));
    final dash = _stroke(c, 1.6)..strokeCap = StrokeCap.butt;
    for (var x = 9.0; x < 71; x += 7) {
      canvas.drawLine(Offset(x, 0), Offset(min(x + 4, 71), 0), dash);
    }
    for (final j in const [-4.0, 4.0]) {
      canvas.drawLine(Offset(7, j), Offset(73, j), _stroke(const Color(0xFFEEEEEE), 0.6));
    }
  }

  // --- Fantasy: mushroom houses, a giant toadstool, a glowing path ------------------

  static void _mushroom(Canvas canvas, Offset o, double s, Color c, {bool door = true}) {
    const stem = Color(0xFFF3E6C8), stemLine = Color(0xFF6B5638);
    _both(
        canvas,
        Path()
          ..moveTo(o.dx - 3.2 * s, o.dy)
          ..quadraticBezierTo(o.dx - 3.6 * s, o.dy - 6 * s, o.dx - 2 * s, o.dy - 8 * s)
          ..lineTo(o.dx + 2 * s, o.dy - 8 * s)
          ..quadraticBezierTo(o.dx + 3.6 * s, o.dy - 6 * s, o.dx + 3.2 * s, o.dy)
          ..close(),
        stem,
        stemLine,
        0.7);
    if (door) {
      _arch(canvas, o, 2.4 * s, 2.4 * s, const Color(0xFF6B4524));
      canvas.drawCircle(o + Offset(1.8 * s, -5 * s), 0.9 * s, _fill(const Color(0xFFFFD27A)));
      canvas.drawCircle(o + Offset(1.8 * s, -5 * s), 0.9 * s, _stroke(stemLine, 0.4));
    }
    _both(
        canvas,
        Path()
          ..moveTo(o.dx - 7 * s, o.dy - 7 * s)
          ..quadraticBezierTo(o.dx - 6 * s, o.dy - 15 * s, o.dx, o.dy - 15.5 * s)
          ..quadraticBezierTo(o.dx + 6 * s, o.dy - 15 * s, o.dx + 7 * s, o.dy - 7 * s)
          ..quadraticBezierTo(o.dx, o.dy - 5.6 * s, o.dx - 7 * s, o.dy - 7 * s)
          ..close(),
        c,
        _line(c),
        0.8);
    final spot = _fill(Colors.white.withValues(alpha: 0.92));
    for (final (dx, dy, r) in const [(-3.6, -10.5, 1.2), (0.6, -13.0, 1.4), (3.8, -10.0, 1.0), (-0.6, -9.0, 0.8)]) {
      canvas.drawCircle(o + Offset(dx * s, dy * s), r * s, spot);
    }
  }

  static void _mushroomHouse(Canvas canvas, Color c) {
    _shadow(canvas, 11);
    _mushroom(canvas, const Offset(-2, 2), 1.15, c);
    _mushroom(canvas, const Offset(8, 3), 0.55, c, door: false);
  }

  static void _mushroomCity(Canvas canvas, Color c) {
    _shadow(canvas, 20);
    _mushroom(canvas, const Offset(-7, 3), 1.9, c);
    _mushroom(canvas, const Offset(9, 3), 1.0, c);
    _mushroom(canvas, const Offset(2, 5), 0.55, c, door: false);
  }

  static void _mushroomRoad(Canvas canvas, Color c) {
    canvas.drawLine(const Offset(7, 0), const Offset(73, 0), _stroke(const Color(0xFF8A6A44).withValues(alpha: 0.55), 7));
    for (var i = 1; i < 15; i++) {
      final r = Rect.fromCenter(center: Offset(i * 5.0 + 2.5, i.isOdd ? 1 : -1), width: 4, height: 2.8);
      canvas.drawOval(r, _fill(const Color(0xFFB9AD98)));
      canvas.drawOval(r, _stroke(const Color(0xFF6B5F4C), 0.4));
    }
  }
}

/// A box-shaped building in three-quarter view, flat-roofed: the front faces
/// us, the side runs back to the right.
class _HouseBox {
  final double x, y, fw, sw, h;
  _HouseBox(this.x, this.y, this.fw, this.sw, this.h);

  Offset get fl => Offset(x - fw / 2, y);
  Offset get fr => Offset(x + fw / 2, y);
  Offset get flt => Offset(x - fw / 2, y - h);
  Offset get frt => Offset(x + fw / 2, y - h);
  Offset get sr => Offset(fr.dx + sw, y - sw / 2);
  Offset get srt => Offset(fr.dx + sw, y - sw / 2 - h);
  Offset get a2 => Offset(x + sw, y - h - sw / 2);

  void draw(Canvas canvas, Color wall, Color shade, Color line, {Color? roof}) {
    final edge = Paint()
      ..color = line
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..strokeJoin = StrokeJoin.round;
    void poly(List<Offset> pts, Color c) {
      final p = Path()..addPolygon(pts, true);
      canvas.drawPath(p, Paint()..color = c);
      canvas.drawPath(p, edge);
    }

    poly([fr, sr, srt, frt], shade);
    poly([fl, fr, frt, flt], wall);
    poly([flt, frt, srt, Offset(flt.dx + sw, flt.dy - sw / 2)], roof ?? shade);
  }
}
