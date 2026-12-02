import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../engine/types.dart';
import 'detailed_tiles.dart';

/// Holmstead Plus: the "Detailed skin (Beta)". Hand-painted tiles (the
/// Golden Valley art) and painted houses, cities and roads that take any
/// player color: the pieces are stored grey and tinted when drawn.
///
/// Switched on with the detailed skin ([TileStyle]). Until the pictures have
/// loaded, the board falls back to the drawn detailed tiles.
class PaintedSkin {
  static final _images = <String, ui.Image>{};
  static bool _loading = false;

  static const _tiles = {
    Terrain.forest: 'forest',
    Terrain.fields: 'fields',
    Terrain.mountains: 'mountains',
    Terrain.hills: 'hills',
    Terrain.pasture: 'pasture',
    Terrain.desert: 'desert',
  };

  /// Whether the pictures are in.
  static bool get ready => _images.length == _tiles.length + 4;

  /// Whether the board draws the painted skin right now.
  static bool get on => TileStyle.on && ready;

  static bool supports(Terrain t) => _tiles.containsKey(t);

  /// Loads the pictures (once). Safe to call again.
  static Future<void> load() async {
    if (_loading || ready) return;
    _loading = true;
    try {
      for (final name in [..._tiles.values, 'settlement', 'city', 'road', 'robber']) {
        final data = await rootBundle.load('assets/skin_beta/$name.png');
        final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
        _images[name] = (await codec.getNextFrame()).image;
      }
    } catch (_) {
      // No pictures (tests without assets): the drawn tiles stay.
    } finally {
      _loading = false;
    }
  }

  static final _smooth = Paint()..filterQuality = FilterQuality.medium;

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

  /// A painted house ([city]: the big house) standing on [at], in [color].
  /// [size] is the width of a tile (the detailed pieces' scale).
  static void building(Canvas canvas, Offset at, double size, Color color, bool city) {
    final img = _images[city ? 'city' : 'settlement'];
    if (img == null) return;
    final h = size * (city ? 0.62 : 0.5);
    final w = h * img.width / img.height;
    final dst = Rect.fromLTWH(at.dx - w / 2, at.dy - h * 0.62, w, h);
    canvas.drawOval(
        Rect.fromCenter(center: at + Offset(0, h * 0.3), width: w * 0.9, height: h * 0.22),
        Paint()..color = const Color(0x55000000));
    canvas.drawImageRect(img, Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()), dst, _tint(color));
  }

  // The road picture: a wooden bar lying from lower left to upper right.
  static const _barAngle = -27 * pi / 180, _barLength = 190.0;

  /// A painted road from [a] to [b] in [color]; [k] of it laid (0 to 1).
  static void road(Canvas canvas, Offset a, Offset b, Color color, {double k = 1}) {
    final img = _images['road'];
    if (img == null) return;
    final d = b - a;
    var angle = atan2(d.dy, d.dx);
    // Point it the same way as the bar (left to right).
    if (angle > pi / 2) angle -= pi;
    if (angle <= -pi / 2) angle += pi;
    final flip = angle > 0;
    if (flip) angle = -angle;
    final scale = d.distance * 0.78 / _barLength;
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
    final h = u * 0.72;
    final w = h * img.width / img.height;
    canvas.drawImageRect(img, Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
        Rect.fromLTWH(c.dx - w / 2, c.dy - h * 0.7, w, h), _smooth);
  }
}
