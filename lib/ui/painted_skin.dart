import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../engine/types.dart';
import 'detailed_tiles.dart';

/// Holmstead Plus: the "Detailed skin (Beta)". The hand-painted Golden
/// Valley art: painted tiles, a moving painted sea, and painted houses,
/// cities, ships and roads in any player color. Houses keep their cream
/// stone walls; only the roofs (and a ship's sails) take the color. Those
/// parts are stored grey in a second picture and tinted when drawn.
///
/// Switched on with the detailed skin ([TileStyle]). Until the pictures have
/// loaded, the board falls back to the drawn detailed tiles.
class PaintedSkin {
  static final _images = <String, ui.Image>{};
  static bool _loading = false;
  static ui.Image? _coastSheet;

  static bool get coastReady => on && _coastSheet != null;

  static Future<void> _loadCoast() async {
    try {
      final data = await rootBundle.load('assets/golden_valley_beta/shore.png');
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      try {
        final img = (await codec.getNextFrame()).image;
        if (img.width == 4096 && img.height == 512) {
          _coastSheet = img;
        } else {
          img.dispose();
        }
      } finally {
        codec.dispose();
      }
    } catch (_) {
      // Missing optional art leaves the existing coastline unchanged.
    }
  }

  /// Sand is toward [landCenter]; the sheet's upper side blends into the sea.
  static void coast(Canvas canvas, Offset a, Offset b, Offset landCenter, double time, int seed) {
    final sheet = _coastSheet;
    if (sheet == null) return;

    final edge = b - a;
    final mid = (a + b) / 2.0;
    final toward = landCenter - mid;
    if (edge.distanceSquared == 0 || toward.distanceSquared == 0) return;
    final width = edge.distance;
    final cross = edge.dx * toward.dy - edge.dy * toward.dx;
    final angle = atan2(edge.dy, edge.dx) + (cross >= 0 ? 0.0 : pi);
    final frame = TileStyle.moving.value ? ((time * 8).floor() + seed * 3) % 16 : seed % 16;
    final src = Rect.fromLTWH((frame % 4) * 1024.0, (frame ~/ 4) * 128.0, 1024, 128);
    final position = mid - toward / toward.distance * (width * 0.14);

    canvas.save();
    canvas.translate(position.dx, position.dy);
    canvas.rotate(angle);
    canvas.drawImageRect(sheet, src,
        Rect.fromCenter(center: Offset.zero, width: width * 1.10, height: width * 0.40), _smooth);
    canvas.restore();
  }

  static const _tiles = {
    Terrain.forest: 'tile_forest',
    Terrain.fields: 'tile_fields',
    Terrain.mountains: 'tile_mountains',
    Terrain.hills: 'tile_hills',
    Terrain.pasture: 'tile_pasture',
    Terrain.desert: 'tile_desert',
    Terrain.gold: 'tile_gold',
    Terrain.lake: 'tile_lake',
    Terrain.swamp: 'tile_swamp',
    Terrain.oasis: 'tile_oasis',
  };

  static const _pieces = ['settlement', 'settlement_tint', 'city', 'city_tint', 'ship', 'ship_tint', 'road', 'robber', 'sea'];

  /// Whether the pictures are in.
  static bool get ready => _images.length == _tiles.length + _pieces.length;

  /// Whether the board draws the painted skin right now.
  static bool get on => TileStyle.on && ready;

  static bool supports(Terrain t) => _tiles.containsKey(t);

  /// Loads the pictures (once). Safe to call again.
  static Future<void> load() async {
    if (_loading || ready) return;
    _loading = true;
    try {
      for (final name in [..._tiles.values, ..._pieces]) {
        final data = await rootBundle.load('assets/skin_beta/$name.png');
        final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
        _images[name] = (await codec.getNextFrame()).image;
      }
      await _loadCoast();
    } catch (_) {
      // No pictures (tests without assets): the drawn tiles stay.
    } finally {
      _loading = false;
    }
  }

  static final _smooth = Paint()..filterQuality = FilterQuality.medium;

  static Rect _all(ui.Image img) => Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble());

  /// Draws tile [id] of terrain [t] filling [hex]. Every other tile is
  /// mirrored, so neighbours of the same kind differ.
  static void tile(Canvas canvas, int id, Terrain t, Path hex) {
    final img = _images[_tiles[t]];
    if (img == null) return;
    final box = hex.getBounds();
    // The picture is a pointy-top hex filling its square from top to bottom.
    final s = img.height.toDouble();
    final w = s * sqrt(3) / 2;
    final src = Rect.fromLTWH((img.width - w) / 2, 0, w, s);
    canvas.save();
    canvas.clipPath(hex);
    if (id.isOdd) {
      canvas.translate(box.center.dx * 2, 0);
      canvas.scale(-1, 1);
    }
    canvas.drawImageRect(img, src, box, _smooth);
    canvas.restore();
  }

  static Paint _tint(Color c) => Paint()
    ..filterQuality = FilterQuality.medium
    ..colorFilter = ColorFilter.mode(c, BlendMode.modulate);

  /// [name] and its tinted parts ([name]_tint, in [color]) into [dst].
  static void _two(Canvas canvas, String name, Rect dst, Color color) {
    final img = _images[name], tint = _images['${name}_tint'];
    if (img == null) return;
    canvas.drawImageRect(img, _all(img), dst, _smooth);
    if (tint != null) canvas.drawImageRect(tint, _all(tint), dst, _tint(color));
  }

  /// A painted house ([city]: the town) standing on [at], its roofs in
  /// [color]. [size] is the width of a tile (the detailed pieces' scale).
  static void building(Canvas canvas, Offset at, double size, Color color, bool city) {
    final img = _images[city ? 'city' : 'settlement'];
    if (img == null) return;
    final w = size * (city ? 0.74 : 0.56);
    final h = w * img.height / img.width;
    canvas.drawOval(Rect.fromCenter(center: at + Offset(0, h * 0.3), width: w * 0.9, height: h * 0.22),
        Paint()..color = const Color(0x44000000));
    _two(canvas, city ? 'city' : 'settlement', Rect.fromLTWH(at.dx - w / 2, at.dy - h * 0.62, w, h), color);
  }

  /// A painted ship on [at], its sails in [color], rocking gently. [face]:
  /// 1 sails right, -1 left.
  static void ship(Canvas canvas, Offset at, double u, Color color, double now, {int face = 1, int seed = 0}) {
    final img = _images['ship'];
    if (img == null) return;
    final w = u * 0.62;
    final h = w * img.height / img.width;
    canvas.save();
    canvas.translate(at.dx, at.dy + sin(now * 1.7 + seed) * u * 0.012);
    canvas.rotate(sin(now * 1.3 + seed * 1.7) * 0.04);
    // The picture's bow points left.
    if (face > 0) canvas.scale(-1, 1);
    _two(canvas, 'ship', Rect.fromLTWH(-w / 2, -h * 0.72, w, h), color);
    canvas.restore();
  }

  // The road picture: a wooden plank lying from lower left to upper right.
  static const _barAngle = -18.5 * pi / 180, _barLength = 208.0;

  /// A painted road from [a] to [b] in [color]; [k] of it laid (0 to 1).
  static void road(Canvas canvas, Offset a, Offset b, Color color, {double k = 1}) {
    final img = _images['road'];
    if (img == null) return;
    final d = b - a;
    var angle = atan2(d.dy, d.dx);
    // Point it the same way as the plank (left to right).
    if (angle > pi / 2) angle -= pi;
    if (angle <= -pi / 2) angle += pi;
    final flip = angle > 0;
    if (flip) angle = -angle;
    final scale = d.distance * 0.8 / _barLength;
    final mid = Offset.lerp(a, b, 0.5)!;
    canvas.save();
    canvas.translate(mid.dx, mid.dy);
    if (flip) canvas.scale(-1, 1);
    canvas.rotate(angle);
    canvas.scale(scale);
    if (k < 1) {
      canvas.clipRect(Rect.fromLTRB(-_barLength / 2 - 20, -200, -_barLength / 2 + _barLength * k, 200));
    }
    canvas.rotate(-_barAngle);
    canvas.drawImage(img, Offset(-img.width / 2, -img.height / 2), _tint(color));
    canvas.restore();
  }

  /// The painted robber standing on [c].
  static void robber(Canvas canvas, Offset c, double u) {
    final img = _images['robber'];
    if (img == null) return;
    final h = u * 0.62;
    final w = h * img.width / img.height;
    canvas.drawImageRect(img, _all(img), Rect.fromLTWH(c.dx - w / 2, c.dy - h * 0.7, w, h), _smooth);
  }

  /// The painted sea over [rect], moving: two layers of the painted water
  /// drifting different ways, so the waves seem to roll. [light] darkens it
  /// at night (1: full day).
  static void sea(Canvas canvas, Rect rect, double t, double light) {
    final img = _images['sea'];
    if (img == null) return;
    // About five wave tiles across a phone.
    final k = max(rect.shortestSide / 5, 120) / img.width;
    // Move by (dx, dy), turn and scale (a column-major 4 x 4 matrix).
    Float64List at(double scale, double dx, double dy, double turn) {
      final c = cos(turn) * scale, s = sin(turn) * scale;
      return Float64List.fromList([c, s, 0, 0, -s, c, 0, 0, 0, 0, 1, 0, dx, dy, 0, 1]);
    }

    canvas.drawRect(
        rect,
        Paint()
          ..filterQuality = FilterQuality.medium
          ..shader = ImageShader(img, TileMode.repeated, TileMode.repeated, at(k, t * 9, t * 4 + sin(t * 0.5) * 6, 0)));
    canvas.drawRect(
        rect,
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = Colors.white.withValues(alpha: 0.38)
          ..shader = ImageShader(img, TileMode.repeated, TileMode.repeated, at(k * 1.37, -t * 6, -t * 7, 0.35)));
    if (light < 0.98) {
      canvas.drawRect(rect, Paint()..color = const Color(0xFF06142B).withValues(alpha: (1 - light) * 0.75));
    }
  }
}
