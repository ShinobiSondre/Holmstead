import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../engine/game.dart';
import '../engine/types.dart';
import 'detailed_tiles.dart';
import 'palette.dart';
import 'piece_style_art.dart';
import 'painted_skin.dart';
import 'piece_styles.dart';
import 'pieces.dart';

/// Holmstead Plus, part of the detailed skin: timber farmsteads in the
/// player's color, a hall with a flagged tower for a city, gravel roads
/// fenced in the player's color, and now and then a horse and hay cart
/// driving out along a player's roads. Drawn on an 80-point tile and scaled.
class DetailedPieces {
  static bool get on => TileStyle.on;

  /// Still parts are recorded once per piece and color, in the 80-point
  /// design, and scaled when drawn: zooming and panning reuse them.
  static final _cache = <String, ui.Picture>{};

  static ui.Picture _cached(String key, void Function(Canvas canvas) draw) {
    return _cache.putIfAbsent(key, () {
      final rec = ui.PictureRecorder();
      draw(Canvas(rec));
      return rec.endRecording();
    });
  }

  static Color _shade(Color c) => Palette.darker(c, 0.3);
  static Color _line(Color c) => Palette.darker(c, 0.55);

  static Paint _fill(Color c) => Paint()..color = c;
  static Paint _stroke(Color c, double w) => Paint()
    ..color = c
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeJoin = StrokeJoin.round;

  static double _time(double now) => TileStyle.decor ? now : 4.0;

  /// How much bigger than the 80-point design the pieces are drawn.
  static const _houseScale = 1.35, _roadWidth = 1.4, _cartScale = 1.3;

  // --- Houses --------------------------------------------------------------------

  /// A farmstead at vertex [c]; [u] is the tile size.
  static void settlement(Canvas canvas, Offset c, double u, Color color, double now) {
    final k = u / 80 * _houseScale;
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.scale(k);
    canvas.drawPicture(_cached('s${color.toARGB32()}', (cv) => _settlement(cv, color)));
    final a2 = _Box(-4, 2, 11, 9, 8, 6).a2;
    _smoke(canvas, Offset(a2.dx - 2.5, a2.dy - 6), _time(now));
    canvas.restore();
  }

  /// A city at vertex [c]: a long hall and a tower with a flag.
  static void city(Canvas canvas, Offset c, double u, Color color, double now) {
    final k = u / 80 * _houseScale;
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.scale(k);
    canvas.drawPicture(_cached('c${color.toARGB32()}', (cv) => _city(cv, color)));
    // The flag flutters.
    const tx = -14.0, ty = 1.0;
    final t = _time(now);
    final w = sin(t * 5) * 0.8;
    canvas.drawPath(
        Path()
          ..moveTo(tx + 1.5, ty - 37)
          ..quadraticBezierTo(tx + 4.5, ty - 37 + w, tx + 7.5, ty - 35.5 + w * 0.6)
          ..lineTo(tx + 1.5, ty - 33.7)
          ..close(),
        _fill(color));
    canvas.restore();
  }

  static void _settlement(Canvas canvas, Color c) {
    final d = _shade(c), l = _line(c);
    _shadow(canvas, 12);
    final p = _Box(-4, 2, 11, 9, 8, 6)..draw(canvas, c, d, l);
    const timber = Color(0xFF4A2A14);
    for (final dx in const [-4.0, 4.0]) {
      canvas.drawLine(Offset(-4 + dx / 1.6, 2), Offset(-4 + dx / 1.6, -6), _stroke(timber, 0.9));
    }
    canvas.drawLine(const Offset(-9.5, -2), const Offset(1.5, -2), _stroke(timber, 0.9));
    canvas.drawRect(const Rect.fromLTWH(-5.4, -3, 2.8, 5), _fill(timber));
    _window(canvas, p.side(0.45, 4.5), 2.6, 2.8, lit: true);
    _chimney(canvas, Offset(p.a2.dx - 2.5, p.a2.dy + 3));
    // A bit of fence and a hay bale.
    final fence = _stroke(const Color(0xFF8A6238), 0.9);
    canvas.drawLine(const Offset(8, 3), const Offset(15, 0), fence);
    canvas.drawLine(const Offset(8, 5), const Offset(15, 2), fence);
    final hay = Rect.fromCenter(center: const Offset(12, 4.5), width: 5.2, height: 3.2);
    canvas.drawOval(hay, _fill(const Color(0xFFE6C25A)));
    canvas.drawOval(hay, _stroke(const Color(0xFFA0822A), 0.5));
  }

  static void _city(Canvas canvas, Color c) {
    final d = _shade(c), l = _line(c);
    _shadow(canvas, 20);
    final p = _Box(-6, 3, 12, 20, 9, 6)..draw(canvas, c, d, l);
    for (final f in const [0.25, 0.55, 0.85]) {
      _window(canvas, p.side(f, 4.8), 2.4, 3, lit: f == 0.55);
    }
    canvas.drawPath(
        Path()
          ..moveTo(-8.5, 3)
          ..lineTo(-8.5, -1)
          ..arcToPoint(const Offset(-3.5, -1), radius: const Radius.circular(2.5))
          ..lineTo(-3.5, 3)
          ..close(),
        _fill(const Color(0xFF4A2A14)));
    // The tower.
    const tx = -14.0, ty = 1.0;
    Path poly(List<Offset> pts) => Path()..addPolygon(pts, true);
    final front = poly(const [Offset(tx - 4, ty), Offset(tx + 4, ty), Offset(tx + 4, ty - 18), Offset(tx - 4, ty - 18)]);
    final side = poly(const [Offset(tx + 4, ty), Offset(tx + 7, ty - 2), Offset(tx + 7, ty - 20), Offset(tx + 4, ty - 18)]);
    final roof = poly(const [Offset(tx - 5, ty - 18), Offset(tx + 1.5, ty - 30), Offset(tx + 8, ty - 20), Offset(tx + 4, ty - 18)]);
    for (final (path, color) in [(side, d), (front, c), (roof, const Color(0xFF6B3A22))]) {
      canvas.drawPath(path, _fill(color));
      canvas.drawPath(path, _stroke(l, 1.1));
    }
    _window(canvas, const Offset(tx, ty - 11), 2.4, 3.2, lit: true);
    canvas.drawLine(const Offset(tx + 1.5, ty - 30), const Offset(tx + 1.5, ty - 37), _stroke(const Color(0xFF333333), 0.8));
    // A low stone wall in front.
    for (var i = 0; i < 7; i++) {
      final r = RRect.fromRectAndRadius(Rect.fromLTWH(-12 + i * 4.6, 6 - i * 0.6, 4.2, 2.6), const Radius.circular(0.8));
      canvas.drawRRect(r, _fill(const Color(0xFF9A9184)));
      canvas.drawRRect(r, _stroke(const Color(0xFF5A5248), 0.5));
    }
  }

  static void _shadow(Canvas canvas, double w) => canvas.drawOval(
      Rect.fromCenter(center: Offset(w * 0.35, -1), width: w * 1.7, height: w * 0.56), _fill(Colors.black.withValues(alpha: 0.28)));

  static void _window(Canvas canvas, Offset at, double w, double h, {bool lit = false}) {
    const frame = Color(0xFFF4E9D8);
    canvas.drawRect(Rect.fromCenter(center: at, width: w + 1.2, height: h + 1.2), _fill(frame));
    canvas.drawRect(Rect.fromCenter(center: at, width: w, height: h), _fill(lit ? const Color(0xFFFFD27A) : const Color(0xFF2D3E55)));
    canvas.drawLine(at - Offset(0, h / 2), at + Offset(0, h / 2), _stroke(frame, 0.6));
    canvas.drawLine(at - Offset(w / 2, 0), at + Offset(w / 2, 0), _stroke(frame, 0.6));
  }

  static void _chimney(Canvas canvas, Offset at) {
    final r = Rect.fromLTWH(at.dx - 1.8, at.dy - 7, 3.6, 7);
    canvas.drawRect(r, _fill(const Color(0xFF7A4A3A)));
    canvas.drawRect(r, _stroke(const Color(0xFF3A1A10), 0.8));
    canvas.drawRect(Rect.fromLTWH(at.dx - 2.4, at.dy - 8, 4.8, 1.6), _fill(const Color(0xFF3A1A10)));
  }

  static void _smoke(Canvas canvas, Offset at, double t) {
    for (var i = 0; i < 6; i++) {
      final p = (t * 0.35 + i / 6) % 1.0;
      canvas.drawCircle(Offset(at.dx + p * 9 + sin(p * 6 + i) * 1.2, at.dy + 6 - p * 20), 1 + p * 3,
          _fill(const Color(0xFFEEEEEE).withValues(alpha: 0.65 * (1 - p))));
    }
  }

  // --- Roads ---------------------------------------------------------------------

  /// A gravel road with wheel ruts, fenced on both sides in the player's color.
  /// In another house style ([style]), that style's road.
  static void road(Canvas canvas, int edge, Offset a, Offset b, Color color, {PieceStyle style = PieceStyle.farm}) {
    if (style == PieceStyle.farm && PaintedSkin.cobbleReady) {
      return PaintedSkin.cobbleStrip(canvas, a, b, (b - a).distance, color);
    }
    if (style == PieceStyle.farm && PaintedSkin.ready) return PaintedSkin.road(canvas, a, b, color);
    final d = b - a;
    final k = d.distance / 80; // An edge is as long as a tile is wide (80 in the design).
    canvas.save();
    canvas.translate(a.dx, a.dy);
    canvas.rotate(atan2(d.dy, d.dx));
    canvas.scale(k, k * _roadWidth);
    canvas.drawPicture(_roadPicture(edge, color, style));
    canvas.restore();
    if (style != PieceStyle.farm) PieceStyleArt.roadUpright(canvas, style, color, a, b, k);
  }

  static ui.Picture _roadPicture(int edge, Color color, PieceStyle style) => style == PieceStyle.farm
      ? _cached('r${edge % 64}:${color.toARGB32()}', (cv) => _road(cv, edge, color))
      : _cached('r${style.name}:${color.toARGB32()}', (cv) => PieceStyleArt.road(cv, style, color, edge));

  /// A road being laid: the fenced gravel road appears from [a] towards [b],
  /// [k] of the way (0 to 1).
  static void roadGrowing(Canvas canvas, int edge, Offset a, Offset b, Color color, double k, {PieceStyle style = PieceStyle.farm}) {
    // The Golden Valley roads: the same cobbles (in the player's color) it
    // will be once it has landed.
    if (style == PieceStyle.farm && PaintedSkin.cobbleReady) {
      return PaintedSkin.cobbleStrip(canvas, a, b, (b - a).distance, color, k: k);
    }
    if (style == PieceStyle.farm && PaintedSkin.ready) return PaintedSkin.road(canvas, a, b, color, k: k);
    final d = b - a;
    final scale = d.distance / 80;
    canvas.save();
    canvas.translate(a.dx, a.dy);
    canvas.rotate(atan2(d.dy, d.dx));
    canvas.scale(scale, scale * _roadWidth);
    canvas.clipRect(Rect.fromLTRB(-10, -12, 80 * k, 12));
    canvas.drawPicture(_roadPicture(edge, color, style));
    canvas.restore();
  }

  /// The road from (0, 0) to (80, 0).
  static void _road(Canvas canvas, int edge, Color c) {
    final l = _line(c);
    const a = Offset.zero, b = Offset(80, 0), n = Offset(0, 1);
    final from = Offset.lerp(a, b, 0.08)!, to = Offset.lerp(a, b, 0.92)!;
    canvas.drawLine(
        from,
        to,
        Paint()
          ..color = const Color(0xFFC9B48A)
          ..strokeWidth = 9
          ..strokeCap = StrokeCap.round);
    final rng = Random(edge * 7919 + 13);
    final speck = _fill(const Color(0xFF9A8460));
    for (var i = 0; i < 26; i++) {
      final t = 0.1 + rng.nextDouble() * 0.8, j = rng.nextDouble() * 7 - 3.5;
      canvas.drawCircle(Offset.lerp(a, b, t)! + n * j, 0.5, speck);
    }
    for (final j in const [-1.6, 1.6]) {
      canvas.drawLine(from + n * j, to + n * j, _stroke(const Color(0xFFA08860), 0.7));
    }
    // The fences: a dark rail, a colored rail, and posts.
    final f0 = Offset.lerp(a, b, 0.12)!, f1 = Offset.lerp(a, b, 0.88)!;
    const posts = 10;
    for (final j in const [-5.0, 5.0]) {
      final off = n * j;
      canvas.drawLine(f0 + off, f1 + off, _stroke(l, 2.4));
      canvas.drawLine(f0 + off, f1 + off, _stroke(c, 1.4));
      for (var i = 0; i <= posts; i++) {
        final p = Offset.lerp(f0, f1, i / posts)! + off;
        // Posts stand upright on screen, whichever way the road runs; close
        // enough at this size to draw them square.
        final r = Rect.fromCenter(center: p, width: 2, height: 2.6);
        canvas.drawRect(r, _fill(c));
        canvas.drawRect(r, _stroke(l, 0.5));
      }
    }
  }

  /// Which way a ship on the edge from [a] to [b] sails: along the edge, and
  /// on an upright edge, left or right by the edge, for variety.
  static int shipFace(Offset a, Offset b, int edge) {
    final dx = b.dx - a.dx;
    if (dx.abs() < (b - a).distance * 0.2) return edge.isEven ? 1 : -1;
    return dx > 0 ? 1 : -1;
  }

  // --- Ships --------------------------------------------------------------------

  /// A Viking longship on the middle of a sea edge, seen from the side:
  /// shields and a striped sail in the player's color, oars rowing, the sail
  /// filling, rocking on the waves. [face]: 1 sails right, -1 left.
  static void ship(Canvas canvas, Offset at, double u, Color c, double now, {int face = 1, int seed = 0}) {
    if (PaintedSkin.ready) return PaintedSkin.ship(canvas, at, u, c, _time(now), face: face, seed: seed);
    final k = u / 80;
    final t = _time(now);
    final ph = seed * 2.1;
    final l = _line(c);
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.scale(k);
    // Rings on the water round the hull, and its shadow.
    for (var i = 0; i < 2; i++) {
      final p = (t * 0.5 + i / 2 + seed * 0.3) % 1.0;
      canvas.drawOval(Rect.fromCenter(center: const Offset(0, 2), width: 2 * (16 + p * 10), height: 2 * (3 + p * 2)),
          _stroke(Colors.white.withValues(alpha: 0.5 * (1 - p)), 0.8));
    }
    canvas.drawOval(Rect.fromCenter(center: const Offset(0, 1.5), width: 34, height: 6), _fill(const Color(0xFF0B2A4A).withValues(alpha: 0.35)));
    canvas.scale(face.toDouble(), 1);
    canvas.translate(0, sin(t * 1.6 + ph));
    canvas.rotate(sin(t * 1.3 + ph) * 3 * pi / 180);
    // Oars, rowing.
    const wood = Color(0xFF8A6238);
    for (var i = 0; i < 5; i++) {
      canvas.save();
      canvas.translate(-10 + i * 5.0, -2);
      canvas.rotate((30 + sin(t * 3 + ph) * 18) * pi / 180);
      canvas.drawLine(Offset.zero, const Offset(0, 9), _stroke(wood, 0.9));
      canvas.drawOval(Rect.fromCenter(center: const Offset(0, 9), width: 1.8, height: 3.6), _fill(wood));
      canvas.restore();
    }
    // The hull: long and low, a dragon's head at the bow, a curl at the stern.
    final hull = Path()
      ..moveTo(-17, -3)
      ..quadraticBezierTo(-20, -7, -22, -13)
      ..quadraticBezierTo(-20, -12, -19, -9)
      ..quadraticBezierTo(-17, -5, -14, -4)
      ..lineTo(14, -4)
      ..quadraticBezierTo(18, -6, 20, -11)
      ..lineTo(22, -16)
      ..quadraticBezierTo(25, -15, 23, -12)
      ..quadraticBezierTo(21, -6, 17, -1)
      ..quadraticBezierTo(8, 2, 0, 2)
      ..quadraticBezierTo(-10, 2, -17, -3)
      ..close();
    canvas.drawPath(hull, _fill(const Color(0xFF7A4A24)));
    canvas.drawPath(hull, _stroke(const Color(0xFF3A2210), 0.8));
    canvas.drawPath(
        Path()
          ..moveTo(-16, -2)
          ..quadraticBezierTo(0, 1, 16, -2),
        _stroke(const Color(0xFF3A2210), 0.5));
    canvas.drawCircle(const Offset(23.4, -14.4), 0.7, _fill(const Color(0xFFFFD27A)));
    // Shields along the side.
    for (var i = 0; i < 6; i++) {
      final o = Offset(-11 + i * 4.4, -4.2);
      canvas.drawCircle(o, 1.9, _fill(i.isEven ? c : const Color(0xFFF1E4C8)));
      canvas.drawCircle(o, 1.9, _stroke(l, 0.5));
      canvas.drawCircle(o, 0.5, _fill(const Color(0xFF555555)));
    }
    // Mast, yard and the striped square sail, filling with the wind.
    const mast = Color(0xFF5A3A1C);
    canvas.drawLine(const Offset(0, -4), const Offset(0, -30), _stroke(mast, 1.2));
    canvas.drawLine(const Offset(-11, -27), const Offset(11, -27), _stroke(mast, 1));
    final b = sin(t * 2.1 + ph) * 1.2;
    final sail = Path()
      ..moveTo(-11, -27)
      ..lineTo(11, -27)
      ..quadraticBezierTo(12.5 + b, -18, 11, -10)
      ..lineTo(-11, -10)
      ..quadraticBezierTo(-9.5 + b, -18, -11, -27)
      ..close();
    canvas.drawPath(sail, _fill(const Color(0xFFF1E4C8)));
    canvas.save();
    canvas.clipPath(sail);
    for (var i = 0; i < 5; i++) {
      canvas.drawRect(Rect.fromLTWH(-11 + i * 4.4, -28, 2.2, 19), _fill(c));
    }
    canvas.restore();
    canvas.drawPath(sail, _stroke(l, 0.6));
    final f = sin(t * 6 + ph);
    canvas.drawPath(
        Path()
          ..moveTo(0, -30)
          ..lineTo(6, -29 + f)
          ..lineTo(0, -28)
          ..close(),
        _fill(c));
    canvas.restore();
  }

  // --- Carts ---------------------------------------------------------------------

  /// Every minute and a half or so, a player's horse and cart drives out from
  /// one of their houses along their roads, and back home.
  /// Players drawn in another house style ([styles]) have no horse carts.
  static void carts(Canvas canvas, Game game, Offset Function(int vertex) at, List<Color> colors, double u, double now,
      {List<PieceStyle> styles = const []}) {
    if (!TileStyle.decor) return;
    _styles = styles;
    // Decoration only: if anything goes wrong here, the houses, cities and
    // everything else on the board must still be drawn.
    canvas.save();
    try {
      _carts(canvas, game, at, colors, u, now);
    } catch (e, st) {
      cartTrouble = true;
      debugPrint('Carts: $e\n$st');
    }
    canvas.restore();
  }

  /// Set if drawing the carts ever failed (for the tests).
  static bool cartTrouble = false;

  static List<PieceStyle> _styles = const [];

  static void _carts(Canvas canvas, Game game, Offset Function(int vertex) at, List<Color> colors, double u, double now) {
    final board = game.board;
    final k = u / 80;
    const period = 90.0, speed = 14.0;
    for (var p = 0; p < game.playerCount; p++) {
      if (p < _styles.length && _styles[p] != PieceStyle.farm) continue;
      final shift = now + p * 23.0;
      final trip = (shift / period).floor();
      final into = shift - trip * period;
      // The player's roads, by the corners they meet at.
      final roads = <int, List<int>>{};
      for (final e in board.edges) {
        if (game.edgeOwner[e.id] != p) continue;
        roads.putIfAbsent(e.a, () => []).add(e.id);
        roads.putIfAbsent(e.b, () => []).add(e.id);
      }
      if (roads.isEmpty) continue;
      final rng = Random(trip * 31 + p);
      final homes = [for (final v in roads.keys) if (game.vertexOwner[v] == p) v];
      final starts = homes.isEmpty ? roads.keys.toList() : homes;
      var v = starts[rng.nextInt(starts.length)];
      final route = <int>[v];
      final used = <int>{};
      for (var step = 0; step < 4; step++) {
        final next = [for (final e in roads[v] ?? const <int>[]) if (!used.contains(e)) e];
        if (next.isEmpty) break;
        final e = next[rng.nextInt(next.length)];
        used.add(e);
        final edge = board.edges[e];
        v = edge.a == v ? edge.b : edge.a;
        route.add(v);
      }
      if (route.length < 2) continue;
      // Back home unless the trip ended at one of the player's houses.
      if (game.vertexOwner[route.last] != p) route.addAll(route.reversed.skip(1).toList());
      final pts = [for (final v in route) at(v)];
      var left = into * speed * k;
      for (var i = 0; i + 1 < pts.length; i++) {
        final len = (pts[i + 1] - pts[i]).distance;
        if (left <= len) {
          final pos = Offset.lerp(pts[i], pts[i + 1], left / len)!;
          final d = pts[i + 1] - pts[i];
          _cart(canvas, pos - Offset(0, k), atan2(d.dy, d.dx), k * _cartScale, colors[p], now * 9 + p);
          break;
        }
        left -= len;
      }
    }
  }

  static void _cart(Canvas canvas, Offset at, double angle, double k, Color color, double step) {
    const horse = Color(0xFF7A4A24), mane = Color(0xFF2A1A10), wood = Color(0xFF3A2210);
    final flip = cos(angle) < 0;
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.rotate(flip ? angle + pi : angle);
    canvas.scale(flip ? -k : k, k);
    canvas.drawOval(Rect.fromCenter(center: const Offset(-2, 3.5), width: 22, height: 4), _fill(Colors.black.withValues(alpha: 0.3)));
    for (final (x, ph) in const [(3.4, 0.0), (4.6, pi), (8.6, pi), (9.6, 0.0)]) {
      canvas.drawLine(Offset(x, 0), Offset(x + sin(step + ph) * 1.2, 3.4), _stroke(mane, 1));
    }
    final body = Rect.fromCenter(center: const Offset(6.5, -1), width: 9.2, height: 4.8);
    canvas.drawOval(body, _fill(horse));
    canvas.drawOval(body, _stroke(mane, 0.4));
    final neck = Path()..addPolygon(const [Offset(9.6, -2.2), Offset(12, -5.4), Offset(13.8, -4.8), Offset(11.2, -1)], true);
    canvas.drawPath(neck, _fill(horse));
    canvas.drawPath(neck, _stroke(mane, 0.4));
    canvas.save();
    canvas.translate(13.6, -5);
    canvas.rotate(25 * pi / 180);
    canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: 3.4, height: 2), _fill(horse));
    canvas.restore();
    canvas.drawLine(const Offset(9.4, -2.6), const Offset(11.8, -5.8), _stroke(mane, 1.1));
    canvas.drawLine(const Offset(12, -5.6), const Offset(12.2, -7), _stroke(mane, 0.6));
    canvas.drawPath(
        Path()
          ..moveTo(2, -1.6)
          ..quadraticBezierTo(0.4, -1, 0.6, 1.4),
        _stroke(mane, 0.9));
    canvas.drawLine(const Offset(-1, -0.6), const Offset(4, -0.8), _stroke(const Color(0xFF5A3A1C), 0.6));
    const box = Rect.fromLTWH(-11, -2.4, 9.5, 3);
    canvas.drawRect(box, _fill(const Color(0xFF8A6238)));
    canvas.drawRect(box, _stroke(wood, 0.5));
    canvas.drawOval(Rect.fromCenter(center: const Offset(-7.6, -2.8), width: 6.8, height: 3), _fill(const Color(0xFFE6C25A)));
    // The driver, in the player's color.
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-3.6, -6.4, 2.4, 3.6), const Radius.circular(0.8)), _fill(color));
    canvas.drawCircle(const Offset(-2.4, -7.4), 1.2, _fill(const Color(0xFFF1C9A5)));
    canvas.drawLine(const Offset(-3.8, -8), const Offset(-1, -8), _stroke(const Color(0xFF5A3A1C), 0.7));
    // A turning wheel.
    const hub = Offset(-6.5, 1.2);
    canvas.drawCircle(hub, 2.4, _stroke(wood, 0.8));
    for (var i = 0; i < 4; i++) {
      final a = step * 0.8 + i * pi / 4;
      final r = Offset(cos(a), sin(a)) * 2.3;
      canvas.drawLine(hub + r, hub - r, _stroke(wood, 0.4));
    }
    canvas.restore();
  }

  /// Draws a house or city the detailed way, or the plain way when the
  /// detailed skin is off. [s] is the plain piece's size.
  static void building(Canvas canvas, Offset at, double u, double s, Color color, Building kind, double now,
      {PieceStyle style = PieceStyle.farm}) {
    final city = kind == Building.city;
    if (!on) {
      if (city) {
        PiecePainter.city(canvas, at, s, color);
      } else {
        PiecePainter.settlement(canvas, at, s, color);
      }
      return;
    }
    // The plain piece is u * 0.2: grow or shrink with it (pieces landing).
    final size = s / 0.2;
    if (style != PieceStyle.farm) {
      canvas.save();
      canvas.translate(at.dx, at.dy);
      canvas.scale(size / 80 * _houseScale);
      canvas.drawPicture(_cached('${city ? 'C' : 'S'}${style.name}:${color.toARGB32()}', (cv) => PieceStyleArt.building(cv, style, color, city)));
      canvas.restore();
      return;
    }
    if (PaintedSkin.ready) return PaintedSkin.building(canvas, at, size, color, city);
    if (city) {
      DetailedPieces.city(canvas, at, size, color, now);
    } else {
      settlement(canvas, at, size, color, now);
    }
  }
}

/// A house in three-quarter view: the gable end faces us, the long side runs
/// back to the right. Points are in the 80-point design.
class _Box {
  final double x, y, fw, sw, h, rise;
  _Box(this.x, this.y, this.fw, this.sw, this.h, this.rise);

  double get sd => sw * 0.5;
  Offset get fl => Offset(x - fw / 2, y);
  Offset get fr => Offset(x + fw / 2, y);
  Offset get flt => Offset(x - fw / 2, y - h);
  Offset get frt => Offset(x + fw / 2, y - h);
  Offset get a => Offset(x, y - h - rise);
  Offset get sr => Offset(fr.dx + sw, y - sd);
  Offset get srt => Offset(fr.dx + sw, y - sd - h);
  Offset get a2 => Offset(a.dx + sw, a.dy - sd);

  /// A point on the side wall, [f] of the way back and [up] above the ground.
  Offset side(double f, double up) => Offset(fr.dx + sw * f, fr.dy - sw * 0.5 * f - up);

  void draw(Canvas canvas, Color wall, Color shade, Color line,
      {Color roof = const Color(0xFF6B3A22), Color roofEdge = const Color(0xFF4A2414), bool tiles = true}) {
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
    poly([fl, fr, frt, a, flt], wall);
    const ov = 2.2;
    poly([a - const Offset(0, 1), a2 - const Offset(0, 1), srt + const Offset(ov, ov), frt + const Offset(ov, ov)], roof);
    canvas.drawPath(
        Path()..addPolygon([flt + const Offset(-ov, ov), a - const Offset(0, 1), frt + const Offset(ov, ov)], false),
        Paint()
          ..color = roofEdge
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6
          ..strokeJoin = StrokeJoin.round);
    if (!tiles) return;
    final rows = Paint()
      ..color = roofEdge
      ..strokeWidth = 0.8;
    for (var i = 1; i <= 4; i++) {
      final f = i / 5;
      canvas.drawLine(Offset.lerp(a, frt, f)!, Offset.lerp(a2, srt, f)!, rows);
    }
  }
}
