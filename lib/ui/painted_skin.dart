import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../engine/types.dart';
import 'detailed_tiles.dart';
import 'terrain_skin_art.dart';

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
  static final _assetsLoaded = ValueNotifier<bool>(false);
  static ValueListenable<bool> get assetsLoaded => _assetsLoaded;
  static ui.Image? _coastSheet;
  static ui.Image? _numberToken;
  static ui.Image? _paintedCardBack;

  static Future<void> _loadPaintedCardBack() async {
    try {
      final data = await rootBundle.load('assets/golden_valley_beta/card_back.png');
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      try {
        _paintedCardBack = (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    } catch (_) {
      // Keep the original face-down animation if optional artwork fails.
    }
  }

  static bool drawCardBack(Canvas canvas, RRect bounds, double opacity) {
    final skin = TileStyle.active;
    final art = TerrainSkinArt.back(skin) ?? (TileStyle.on ? _paintedCardBack : null);
    if (art == null) return false;
    canvas.save();
    canvas.clipRRect(bounds);
    canvas.drawImageRect(art, _all(art), bounds.outerRect,
      Paint()..filterQuality = FilterQuality.medium..color = Colors.white.withValues(alpha: opacity));
    canvas.restore();
    return true;
  }

  static ui.Image? _roadCobbles;
  static ui.Image? _roadBase;
  static ui.Image? _roadCenter;

  static bool get cobbleReady => on && _roadBase != null && _roadCenter != null;

  static bool get numberTokenReady => on && _numberToken != null;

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

  static Future<void> _loadNumberToken() async {
    try {
      final data = await rootBundle.load('assets/golden_valley_beta/number_token.png');
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      try {
        _numberToken = (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    } catch (_) {
      // Old artwork remains available if this optional asset cannot decode.
    }
  }

  static void numberToken(Canvas canvas, Offset center, double radius) {
    final img = _numberToken;
    if (img == null) return;
    canvas.drawImageRect(img, _all(img), Rect.fromCircle(center: center, radius: radius), _smooth);
  }

  static Future<void> _loadRoadCobbles() async {
    Future<ui.Image> load(String name) async {
      final data = await rootBundle.load('assets/golden_valley_beta/$name');
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      try {
        return (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    }
    try {
      _roadBase = await load('road_cobble_base.png');
      _roadCenter = await load('road_cobble_center.png');
      _roadCobbles = await load('road_cobbles.jpg');
    } catch (_) {
      // The previous road is used if the optional painted strips cannot load.
    }
  }

  // The stones are stored grey, so the player's own color comes through
  // clearly (only a touch lighter, so black and dark blue still show stones).
  static Color _roadTint(Color player) => Color.lerp(player, Colors.white, 0.12)!;

  // Road stones already colored per player. A color filter on a textured
  // mesh or path (connected roads, junctions) is ignored on some phones, so
  // those roads came out grey-white; the color is baked into the picture.
  static final _tinted = <(ui.Image, int), ui.Image>{};

  static ui.Image _tintedImage(ui.Image art, Color tint) {
    final key = (art, tint.toARGB32());
    final known = _tinted[key];
    if (known != null) return known;
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImage(art, Offset.zero, Paint()
      ..colorFilter = ColorFilter.mode(tint, BlendMode.modulate));
    final picture = recorder.endRecording();
    final image = picture.toImageSync(art.width, art.height);
    picture.dispose();
    return _tinted[key] = image;
  }

  /// One straight cobbled road from [a] to [b]; [k] of it laid (0 to 1),
  /// from [a], while it is being built.
  static void cobbleStrip(Canvas canvas, Offset a, Offset b, double unit, Color player, {double k = 1}) {
    final delta = b - a;
    final length = delta.distance;
    if (length <= 0 || k <= 0) return;
    final base = _roadBase!, inner = _roadCenter!;
    final h = unit * 0.188;
    final dst = Rect.fromLTWH(0, -h / 2, length, h);
    canvas.save();
    canvas.translate(a.dx, a.dy);
    canvas.rotate(atan2(delta.dy, delta.dx));
    if (k < 1) canvas.clipRect(Rect.fromLTWH(0, -h, length * k, h * 2));
    canvas.drawImageRect(base, _all(base), dst, _smooth);
    canvas.drawImageRect(inner, _all(inner), dst, Paint()
      ..filterQuality = FilterQuality.medium
      ..colorFilter = ColorFilter.mode(_roadTint(player), BlendMode.modulate));
    canvas.restore();
  }

  /// Paint one ribbon through the degree-two bends of a road chain. The
  /// parallel curbs are edge texels on the same mesh, not two end caps
  /// overlapped at an angle. The original road artwork supplies both layers.
  static void cobbleRibbon(Canvas canvas, List<Offset> chain, double unit, Color player) {
    if (chain.length < 2 || unit <= 0) return;
    if (chain.length == 2) {
      cobbleStrip(canvas, chain.first, chain.last, unit, player);
      return;
    }
    final base = _roadBase!, inner = _roadCenter!;
    final closed = chain.first == chain.last;
    final n = closed ? chain.length - 1 : chain.length;
    final points = <Offset>[];
    final tangents = <Offset>[];
    void put(Offset p, Offset d) {
      if (d.distanceSquared == 0) return;
      if (points.isNotEmpty && (points.last - p).distanceSquared < 0.000001) return;
      points.add(p);
      tangents.add(d / d.distance);
    }

    void bend(int i) {
      final v = chain[i];
      final incoming = v - chain[(i + n - 1) % n];
      final outgoing = chain[(i + 1) % n] - v;
      if (incoming.distanceSquared == 0 || outgoing.distanceSquared == 0) return;
      final a = incoming / incoming.distance, b = outgoing / outgoing.distance;
      final trim = min(unit * 0.22, min(incoming.distance, outgoing.distance) * 0.28);
      final start = v - a * trim, finish = v + b * trim;
      for (var j = 0; j <= 12; j++) {
        final t = j / 12, h = 1 - t;
        put(start * (h * h) + v * (2 * h * t) + finish * (t * t),
            (v - start) * h + (finish - v) * t);
      }
    }

    if (closed) {
      for (var i = 0; i < n; i++) {
        bend(i);
      }
      if (points.isEmpty) return;
      put(points.first, tangents.first);
    } else {
      put(chain.first, chain[1] - chain.first);
      for (var i = 1; i < n - 1; i++) {
        bend(i);
      }
      put(chain.last, chain.last - chain[n - 2]);
    }
    if (points.length < 2) return;

    final positions = <Offset>[], uv = <Offset>[];
    final half = unit * 0.094;
    var run = 0.0;
    for (var i = 0; i < points.length; i++) {
      if (i > 0) run += (points[i] - points[i - 1]).distance;
      final p = points[i], d = tangents[i];
      final normal = Offset(-d.dy, d.dx) * half;
      positions.addAll([p - normal, p + normal]);
      final x = 94 + run * base.width / unit;
      uv.addAll([Offset(x, 0), Offset(x, base.height - 1.0)]);
    }
    final mesh = ui.Vertices(ui.VertexMode.triangleStrip, positions, textureCoordinates: uv);
    final matrix = Float64List.fromList([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]);
    void draw(ui.Image art, Color? tint) {
      final paint = Paint()
        ..filterQuality = FilterQuality.medium
        ..shader = ImageShader(tint == null ? art : _tintedImage(art, tint), TileMode.mirror, TileMode.clamp, matrix);
      canvas.drawVertices(mesh, BlendMode.srcOver, paint);
    }
    draw(base, null);
    draw(inner, _roadTint(player));
  }

  /// One open-ended Y for three same-owner ribbons. Drawn over their butt
  /// ends, with no transverse curb at any mouth. Each curved curb meets the
  /// straight ribbon tangentially; only the road interior picks up player tint.
  static void cobbleFork(Canvas canvas, Offset center, List<Offset> arms, double unit, Color player) {
    if (unit <= 0 || arms.length != 3 || arms.any((d) => d.distanceSquared == 0)) return;
    final dirs = [for (final arm in arms) arm / arm.distance]
      ..sort((a, b) => atan2(a.dy, a.dx).compareTo(atan2(b.dy, b.dx)));
    final reach = unit * 0.235, handle = unit * 0.215;

    Path outline(double half) {
      final result = Path();
      Offset side(Offset d) => Offset(-d.dy, d.dx) * half;
      for (var i = 0; i < 3; i++) {
        final a = dirs[i], b = dirs[(i + 1) % 3];
        final start = center + a * reach - side(a);
        final lip = center + a * reach + side(a);
        final next = center + b * reach - side(b);
        if (i == 0) result.moveTo(start.dx, start.dy);
        result.lineTo(lip.dx, lip.dy);
        final p = lip - a * handle, q = next - b * handle;
        result.cubicTo(p.dx, p.dy, q.dx, q.dy, next.dx, next.dy);
      }
      return result..close();
    }

    final outer = outline(unit * 0.094), inner = outline(unit * 0.065);
    final light = Rect.fromCircle(center: center, radius: reach);
    canvas.drawPath(outer, Paint()..shader = const LinearGradient(
      begin: Alignment.topLeft, end: Alignment.bottomRight,
      colors: [Color(0xFFDEB584), Color(0xFFB28B60), Color(0xFF987450)],
    ).createShader(light));
    final image = _roadCobbles;
    final tint = _roadTint(player);
    final fill = Paint()..color = Color.lerp(const Color(0xFF9D8064), tint, 0.42)!;
    if (image != null) {
      final scale = unit * 0.143 / image.height;
      fill
        ..color = Colors.white
        ..filterQuality = FilterQuality.medium
        ..shader = ImageShader(_tintedImage(image, tint), TileMode.mirror, TileMode.mirror,
          Float64List.fromList([scale, 0, 0, 0, 0, scale, 0, 0, 0, 0, 1, 0,
            center.dx, center.dy, 0, 1]));
    }
    canvas.drawPath(inner, fill);
  }

  /// Follow the same rounded shoreline for both the painted surf and shallows.
  static Path roundedCoast(List<Offset> points, double unit) {
    final path = Path();
    if (points.length < 2) return path;
    final closed = points.first == points.last;
    final n = closed ? points.length - 1 : points.length;
    if (n < 3 && closed) return path;

    (Offset, Offset) ends(int i) {
      final corner = points[i];
      final before = points[(i + n - 1) % n] - corner;
      final after = points[(i + 1) % n] - corner;
      final trim = min(unit * 0.40, min(before.distance, after.distance) * 0.42);
      if (trim == 0) return (corner, corner);
      return (corner + before / before.distance * trim,
          corner + after / after.distance * trim);
    }
    final start = closed ? ends(0).$1 : points.first;
    path.moveTo(start.dx, start.dy);
    for (var i = closed ? 0 : 1; i < (closed ? n : n - 1); i++) {
      final (before, after) = ends(i);
      path.lineTo(before.dx, before.dy);
      path.quadraticBezierTo(points[i].dx, points[i].dy, after.dx, after.dy);
    }
    if (closed) {
      path.close();
    } else {
      path.lineTo(points.last.dx, points.last.dy);
    }
    return path;
  }

  static final _coastMatrix = Float64List.fromList(
      [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]);

  /// Lay a continuous, stationary ribbon of the original painted surf.
  /// Mirroring the same atlas panel lets the texture meet without butt seams.
  static void coast(Canvas canvas, List<Offset> points, double unit) {
    final sheet = _coastSheet;
    if (sheet == null || unit <= 0) return;
    final paint = Paint()
      ..shader = ImageShader(sheet, TileMode.clamp, TileMode.clamp, _coastMatrix)
      ..color = Colors.white.withValues(alpha: 0.76)
      ..filterQuality = FilterQuality.medium;
    for (final metric in roundedCoast(points, unit).computeMetrics()) {
      final positions = <Offset>[], uv = <Offset>[];
      final closed = points.first == points.last;
      final first = metric.getTangentForOffset(0);
      if (first == null) continue;
      final repeats = max(2, 2 * (metric.length / (unit * 2.5)).round());
      final stepCount = repeats * max(8, (metric.length / repeats / (unit * 0.035)).ceil());
      for (var i = 0; i <= stepCount; i++) {
        final t = i / stepCount;
        final tangent = closed && i == stepCount ? first
            : metric.getTangentForOffset(metric.length * t)!;
        final d = tangent.vector;
        final land = Offset(-d.dy, d.dx);
        final phase = (t * repeats) % 2;
        final x = 1.5 + (phase <= 1 ? phase : 2 - phase) * 1020;
        positions.addAll([tangent.position - land * (unit * 0.27),
            tangent.position + land * (unit * 0.055)]);
        uv.addAll([Offset(x, 1.5), Offset(x, 126.5)]);
      }
      canvas.drawVertices(ui.Vertices(ui.VertexMode.triangleStrip, positions,
          textureCoordinates: uv), BlendMode.srcOver, paint);
    }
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

  static const _pieces = ['settlement', 'settlement_tint', 'city', 'city_tint', 'ship', 'ship_tint', 'road', 'robber'];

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
        final codec = await ui.instantiateImageCodec(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        );
        try {
          final image = (await codec.getNextFrame()).image;
          _images[name]?.dispose();
          _images[name] = image;
        } finally {
          codec.dispose();
        }
      }
      await Future.wait([_loadCoast(), _loadNumberToken(), _loadRoadCobbles(), _loadPaintedCardBack()]);
    } catch (_) {
      // No pictures (tests without assets): the drawn tiles stay.
    } finally {
      _loading = false;
      if (ready) _assetsLoaded.value = true;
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
    // No clip: the picture's own transparency is already the hex, and a
    // clip per tile costs a stencil pass on every frame.
    canvas.save();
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
    if (cobbleReady) {
      final tip = Offset.lerp(a, b, k)!;
      cobbleStrip(canvas, a, tip, (b - a).distance, color);
      return;
    }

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
    // Include the sprite's clear border while keeping the visible cloak
    // the same height and its hem planted on the shared ground shadow.
    final h = u * 0.69;
    final w = h * img.width / img.height;
    canvas.drawImageRect(img, _all(img), Rect.fromLTWH(c.dx - w / 2, c.dy - h * 0.66, w, h), _smooth);
  }

  // Cache only a few view sizes. The seeded anchors stay put between frames,
  // but sizes and directions vary and there's no tiled grid to pan or stretch.
  static final _oceanFields = <Size, List<_SeaStroke>>{};

  static List<_SeaStroke> _oceanStrokes(Size size) {
    final known = _oceanFields[size];
    if (known != null) return known;
    if (_oceanFields.length == 4) _oceanFields.remove(_oceanFields.keys.first);
    final rng = Random(72931);
    final target = (size.width * size.height / 2350).round().clamp(32, 260).toInt();
    final spacing = sqrt(size.width * size.height / target) * 0.37;
    final marks = <_SeaStroke>[];
    for (var attempt = 0; marks.length < target && attempt < target * 18; attempt++) {
      final x = rng.nextDouble() * size.width;
      final y = rng.nextDouble() * size.height;
      if (marks.any((m) =>
          (m.x - x) * (m.x - x) + (m.y - y) * (m.y - y) < spacing * spacing)) continue;
      final nx = x / size.width, ny = y / size.height;
      final current = sin(nx * 6.1 - ny * 2.7) * 0.64 + cos(ny * 8 + nx * 1.4) * 0.36;
      marks.add(_SeaStroke(x, y, rng.nextDouble(), rng.nextDouble(),
          rng.nextDouble() * 2 * pi, rng.nextDouble(), rng.nextDouble(), current));
    }
    return _oceanFields[size] = marks;
  }

  /// Native gradients below the waves: broad changes in depth and hue help
  /// the sea read as an open surface without a photograph or repeating fill.
  static void _seaDepth(Canvas canvas, Rect rect, double light, double t) {
    final w = rect.width, h = rect.height;
    final paint = Paint();
    // (position, extent, direction, pigment, opacity, slow phase)
    const flows = [
      (0.15, 0.34, 1.0, 0.57, -0.55, Color(0xFF4AA99E), 0.21, 0.3),
      (0.84, 0.65, 1.16, 0.63, -0.41, Color(0xFF238E87), 0.19, 1.9),
      (0.77, 0.14, 1.16, 0.58, 0.38, Color(0xFF071D35), 0.34, 3.1),
      (0.07, 0.91, 1.26, 0.60, -0.24, Color(0xFF092B46), 0.37, 4.7),
      (0.42, 0.59, 0.94, 0.44, 0.19, Color(0xFF7DBCB2), 0.10, 2.5),
    ];
    const unit = Rect.fromLTWH(-1, -1, 2, 2);
    for (final (px, py, sx, sy, angle, color, alpha, phase) in flows) {
      final shift = sin(t * 0.12 + phase);
      canvas.save();
      canvas.translate(rect.left + w * px + 4 * shift, rect.top + h * py + 7 * shift);
      canvas.rotate(angle);
      canvas.scale(w * sx * 0.5, h * sy * 0.5);
      canvas.drawCircle(Offset.zero, 1, paint..shader = RadialGradient(
        radius: 0.50,
        colors: [
          color.withValues(alpha: alpha * (0.66 + light * 0.34)),
          color.withValues(alpha: alpha * 0.35),
          color.withValues(alpha: 0),
        ],
        stops: const [0.06, 0.59, 1],
      ).createShader(unit));
      canvas.restore();
    }
  }

  /// Open water is entirely resolution-independent: native light washes,
  /// tapered troughs and curved crests. The painted surf is drawn separately.
  static void sea(Canvas canvas, Rect rect, double t, double light) {
    if (rect.isEmpty) return;
    final frames = _seaFrames(rect.size, light);
    final src = Rect.fromLTWH(0, 0, frames[0].width.toDouble(), frames[0].height.toDouble());
    if (!TileStyle.moving.value) {
      canvas.drawImageRect(frames[0], src, rect, _smooth);
      return;
    }
    // Fade from one baked moment of the swell to the next, round and round.
    final k = (t / _seaStep) % frames.length;
    final i = k.floor(), f = k - i;
    canvas.drawImageRect(frames[i], src, rect, _smooth);
    canvas.drawImageRect(frames[(i + 1) % frames.length], src, rect,
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = Color.fromRGBO(0, 0, 0, f));
  }

  // Seconds between two baked moments of the sea, and how many there are.
  static const _seaStep = 2.6, _seaMoments = 3;
  static (Size, int, List<ui.Image>)? _seaBaked;

  /// The open sea drawn as vectors is a few hundred curved strokes; drawing
  /// them every frame made the whole game lag. They are drawn into pictures
  /// once ([_seaMoments] moments of the swell) and only redone when the
  /// screen size or the daylight changes.
  static List<ui.Image> _seaFrames(Size size, double light) {
    final lightKey = (light * 20).round();
    final baked = _seaBaked;
    if (baked != null && baked.$1 == size && baked.$2 == lightKey) return baked.$3;
    if (baked != null) {
      for (final img in baked.$3) {
        img.dispose();
      }
    }
    final views = ui.PlatformDispatcher.instance.views;
    final dpr = views.isEmpty ? 2.0 : views.first.devicePixelRatio;
    // Soft water: no need for more than two pixels per point.
    final ratio = min(min(dpr, 2.0), 2048 / max(size.longestSide, 1));
    final w = max(1, (size.width * ratio).round()), h = max(1, (size.height * ratio).round());
    final frames = <ui.Image>[];
    for (var m = 0; m < _seaMoments; m++) {
      final recorder = ui.PictureRecorder();
      final c = Canvas(recorder)..scale(ratio);
      _seaAt(c, Offset.zero & size, m * _seaStep, lightKey / 20);
      final picture = recorder.endRecording();
      frames.add(picture.toImageSync(w, h));
      picture.dispose();
    }
    _seaBaked = (size, lightKey, frames);
    return frames;
  }

  static void _seaAt(Canvas canvas, Rect rect, double elapsed, double light) {
    canvas.save();
    canvas.clipRect(rect);
    _seaDepth(canvas, rect, light, elapsed);

    final trough = Paint(), crest = Paint(), rim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final p = Path();
    for (final m in _oceanStrokes(rect.size)) {
      final phase = elapsed * (0.43 + m.rate * 0.31) + m.phase;
      final swell = sin(phase);
      final glow = 0.50 + 0.50 * sin(phase - 0.75);
      final x = rect.left + m.x + cos(phase) * (4.1 + m.depth * 3.5);
      final y = rect.top + m.y + swell * (2.0 + m.depth * 3.0);
      final brush = 0.63 + 1.41 * m.depth;
      final width = 8 + 46 * m.length * m.length;
      final rise = (1.05 + 4.6 * m.depth) * (1 + 0.13 * swell);
      final skew = (m.angle - 0.52) * min(width * 0.28, 9) + m.current * width * 0.25;
      final lean = (m.shine - 0.45) * width * 0.20;
      final opacity = (0.56 + 0.44 * light) * (0.53 + 0.31 * m.depth + 0.16 * (m.current + 1) / 2);
      final face = Color.lerp(const Color(0xFF418886), const Color(0xFF86B9AD), m.depth)!;

      // A dark body sits downstream of each bright upper ridge. Very short
      // strokes have smaller bodies, where there is just enough room for one.
      p..reset()
        ..moveTo(x - width * 0.55, y + 1)
        ..cubicTo(x - width * 0.22 + lean, y - rise + 3, x + width * 0.17, y + skew + 1, x + width * 0.51, y + skew + 1.5)
        ..cubicTo(x + width * 0.13, y + skew + 2 + brush * 2.6, x - width * 0.28, y + 2 + brush * 1.7, x - width * 0.55, y + 1)
        ..close();
      canvas.drawPath(p, trough..color = const Color(0xFF06273D).withValues(alpha: opacity * (0.24 + glow * 0.15)));

      p..reset()
        ..moveTo(x - width * 0.52, y)
        ..cubicTo(x - width * 0.19 + lean, y - rise - 0.8, x + width * 0.17, y + skew - rise * 0.53, x + width * 0.52, y + skew)
        ..cubicTo(x + width * 0.11, y + skew - rise * 0.53 + brush, x - width * 0.22 + lean, y - rise + brush * 1.8, x - width * 0.52, y)
        ..close();
      canvas.drawPath(p, crest..color = face.withValues(alpha: opacity * (0.16 + 0.22 * glow)));

      // A few short broken catches of reflected light, never bright foam.
      if (m.shine > 0.74 && m.length > 0.27) {
        p..reset()
          ..moveTo(x - width * 0.30, y - rise * 0.42)
          ..quadraticBezierTo(x - width * 0.08 + lean, y - rise * 0.85,
            x + width * 0.13, y + skew * 0.59 - rise * 0.57);
        canvas.drawPath(p, rim
          ..strokeWidth = 0.48 + 0.44 * m.depth
          ..color = const Color(0xFFA8C8B7).withValues(alpha: opacity * (0.10 + 0.19 * glow)));
        if (m.shine > 0.92) {
          p..reset()
            ..moveTo(x + width * 0.20, y + skew * 0.69 - rise * 0.40)
            ..quadraticBezierTo(x + width * 0.31, y + skew * 0.83 - rise * 0.21,
              x + width * 0.40, y + skew * 0.93 - rise * 0.11);
          canvas.drawPath(p, rim);
        }
      }
    }
    canvas.restore();
  }

  /// A diffuse shallows band follows all exposed edges at once, allowing the
  /// sea to show through and avoiding rectangular seams between wave sprites.
  static void shallows(Canvas canvas, Path coastline, double unit) {
    if (unit <= 0) return;
    // A soft band made of a few see-through strokes, widest and faintest
    // outside. (A blur filter here re-blurred the whole coast every frame.)
    final band = Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    const layers = [(0.62, 0x1A36ADAA), (0.48, 0x2236ADAA), (0.36, 0x2A2FB7AE), (0.24, 0x302FB7AE)];
    for (final (width, color) in layers) {
      canvas.drawPath(coastline, band
        ..strokeWidth = unit * width
        ..color = Color(color));
    }
  }


}


class _SeaStroke {
  const _SeaStroke(this.x, this.y, this.length, this.depth, this.phase,
      this.angle, this.shine, this.current);
  final double x, y, length, depth, phase, angle, shine, current;
  double get rate => 0.72 * length + 0.28 * angle;
}
