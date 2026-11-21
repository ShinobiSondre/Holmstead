import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../net/saved_games.dart';
import '../store/plus.dart';
import 'i18n.dart';

/// The weather over the island (Holmstead Plus). Each phone picks its own.
enum WeatherKind { off, changing, sunny, cloudy, fog, rain, storm, snow }

String weatherName(WeatherKind k) => switch (k) {
      WeatherKind.off => tr('Off', 'Av'),
      WeatherKind.changing => tr('Changing', 'Skiftende'),
      WeatherKind.sunny => tr('Sunny', 'Sol'),
      WeatherKind.cloudy => tr('Cloudy', 'Overskyet'),
      WeatherKind.fog => tr('Fog', 'Tåke'),
      WeatherKind.rain => tr('Rain', 'Regn'),
      WeatherKind.storm => tr('Thunderstorm', 'Torden'),
      WeatherKind.snow => tr('Snow', 'Snø'),
    };

IconData weatherIcon(WeatherKind k) => switch (k) {
      WeatherKind.off => Icons.block,
      WeatherKind.changing => Icons.autorenew,
      WeatherKind.sunny => Icons.wb_sunny,
      WeatherKind.cloudy => Icons.cloud,
      WeatherKind.fog => Icons.foggy,
      WeatherKind.rain => Icons.water_drop,
      WeatherKind.storm => Icons.thunderstorm,
      WeatherKind.snow => Icons.ac_unit,
    };

class Weather extends ValueNotifier<WeatherKind> {
  Weather() : super(WeatherKind.off);
  static final instance = Weather();

  /// Whether the board draws weather right now.
  static bool get on => instance.value != WeatherKind.off && Plus.instance.owned;

  Future<void> load() async {
    final v = (await SavedGames.flags())['weather'];
    if (v is String) value = WeatherKind.values.firstWhere((k) => k.name == v, orElse: () => WeatherKind.off);
  }

  void set(WeatherKind k) {
    value = k;
    SavedGames.setFlags({'weather': k.name});
  }

  /// "Changing" weather moves through a day of it, two minutes a spell,
  /// blending over ten seconds.
  static const _spells = [
    WeatherKind.sunny,
    WeatherKind.cloudy,
    WeatherKind.rain,
    WeatherKind.storm,
    WeatherKind.rain,
    WeatherKind.cloudy,
    WeatherKind.sunny,
    WeatherKind.fog,
  ];
  static const _spell = 120.0, _blend = 10.0;

  /// Draws the weather over the land: [land] is the island's outline (the
  /// beaches included; the sea is left as it is), [spots] the middles of the
  /// land tiles (where lightning strikes), [u] the size of a tile, [now] in seconds.
  static void paint(Canvas canvas, Path land, List<Offset> spots, double u, double now) {
    final kind = instance.value;
    final area = land.getBounds();
    if (area.isEmpty) return;
    canvas.save();
    canvas.clipPath(land);
    if (kind == WeatherKind.changing) {
      final at = now % (_spell * _spells.length);
      final i = (at / _spell).floor();
      final into = at - i * _spell;
      final next = _spells[(i + 1) % _spells.length];
      final fade = into > _spell - _blend ? (into - (_spell - _blend)) / _blend : 0.0;
      _paint(canvas, _spells[i], 1 - fade, area, spots, u, now);
      if (fade > 0) _paint(canvas, next, fade, area, spots, u, now);
    } else {
      _paint(canvas, kind, 1, area, spots, u, now);
    }
    canvas.restore();
  }

  static void _paint(Canvas canvas, WeatherKind k, double a, Rect area, List<Offset> spots, double u, double now) {
    // The look was drawn on tiles 80 points across: k scales it to the board.
    final s = u / 80;
    switch (k) {
      case WeatherKind.sunny:
        _sunny(canvas, a, area, s, now);
      case WeatherKind.cloudy:
        _tint(canvas, area, const Color(0xFF5B6B80), 0.18 * a);
        _clouds(canvas, area, s, now, 6, 0.85 * a, 0.22 * a, 22, 5, Colors.white);
      case WeatherKind.fog:
        _fog(canvas, a, area, s, now);
      case WeatherKind.rain:
        _tint(canvas, area, const Color(0xFF2C3E57), 0.28 * a);
        _clouds(canvas, area, s, now, 4, 0.35 * a, 0.18 * a, 26, 11, Colors.white, top: 0.35);
        _rain(canvas, area, s, now, a, 160, 1, 0.25, 900, 22);
      case WeatherKind.storm:
        _tint(canvas, area, const Color(0xFF141E30), 0.5 * a);
        _clouds(canvas, area, s, now, 6, 0.28 * a, 0.25 * a, 40, 13, const Color(0xFF3A4658), top: 0.35);
        _rain(canvas, area, s, now, a, 240, 2, 0.45, 1200, 28);
        _lightning(canvas, a, area, spots, s, now);
      case WeatherKind.snow:
        _tint(canvas, area, const Color(0xFFCFE3F5), 0.2 * a);
        _snow(canvas, area, s, now, a);
      case WeatherKind.off:
      case WeatherKind.changing:
        break;
    }
  }

  /// How many particles for this much land: the counts were set for the
  /// 660 by 620 preview at tile size 80.
  static int _count(int n, Rect area, double s) => max(8, (n * area.width * area.height / (660 * 620 * s * s)).round());

  static void _tint(Canvas canvas, Rect area, Color c, double a) => canvas.drawRect(area, Paint()..color = c.withValues(alpha: a));

  static void _sunny(Canvas canvas, double a, Rect area, double s, double now) {
    _tint(canvas, area, const Color(0xFFFFB84D), 0.07 * a);
    // Rays from the sun at the top left.
    final from = area.topLeft - Offset(20 * s, 20 * s);
    final len = area.longestSide * 1.3;
    for (var i = 0; i < 7; i++) {
      final ang = (-5 + i * 14 + sin(now * 0.4 + i) * 3) * pi / 180;
      final op = (0.35 + 0.25 * sin(now * 0.8 + i * 1.7)) * a;
      canvas.save();
      canvas.translate(from.dx, from.dy);
      canvas.rotate(ang);
      canvas.drawPath(
          Path()..addPolygon([Offset.zero, Offset(len, -30 * s), Offset(len, 30 * s)], true),
          Paint()
            ..shader = ui.Gradient.linear(Offset.zero, Offset(len, 0),
                [const Color(0xFFFFF6C8).withValues(alpha: 0.35 * op), const Color(0x00FFF6C8)]));
      canvas.restore();
    }
    final r = area.longestSide * 0.75;
    canvas.drawCircle(
        area.topLeft,
        r,
        Paint()
          ..shader = ui.Gradient.radial(area.topLeft, r, [
            const Color(0xFFFFF3B0).withValues(alpha: 0.55 * a),
            const Color(0xFFFFD27A).withValues(alpha: 0.15 * a),
            const Color(0x00FFD27A),
          ], [0, 0.5, 1]));
    // Shadows of clouds drifting over the land.
    _clouds(canvas, area, s, now, 3, 0, 0.16 * a, 14, 3, Colors.white);
  }

  static void _clouds(Canvas canvas, Rect area, double s, double now, int n, double op, double shade, double speed, int seed, Color color,
      {double top = 1}) {
    final rng = Random(seed);
    final w = area.width + 300 * s;
    final blur = Paint()..maskFilter = MaskFilter.blur(BlurStyle.normal, 10 * s);
    final shadow = Paint()
      ..color = const Color(0xFF0B1A30).withValues(alpha: shade)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 22 * s);
    for (var i = 0; i < n; i++) {
      final y = area.top + (rng.nextDouble() * (area.height * top + 40 * s)) - 40 * s;
      final x = area.left + (rng.nextDouble() * w + now * speed * s * (0.7 + rng.nextDouble() * 0.6)) % w - 150 * s;
      final sc = (0.8 + rng.nextDouble() * 0.7) * s;
      if (shade > 0) canvas.drawOval(Rect.fromCenter(center: Offset(x + 40 * s, y + 60 * s), width: 180 * sc, height: 90 * sc), shadow);
      if (op <= 0) continue;
      blur.color = color.withValues(alpha: op);
      for (final (dx, dy, r) in const [(-40.0, 10.0, 34.0), (0.0, -8.0, 44.0), (42.0, 6.0, 36.0), (14.0, 18.0, 38.0)]) {
        canvas.drawCircle(Offset(x + dx * sc, y + dy * sc), r * sc, blur);
      }
    }
  }

  static void _fog(Canvas canvas, double a, Rect area, double s, double now) {
    _tint(canvas, area, const Color(0xFFDFE6EC), (0.28 + 0.06 * sin(now * 0.5)) * a);
    final rng = Random(7);
    final w = area.width + 400 * s;
    final paint = Paint()..maskFilter = MaskFilter.blur(BlurStyle.normal, 22 * s);
    for (var i = 0; i < 9; i++) {
      final y = area.top + rng.nextDouble() * area.height;
      final sp = (8 + rng.nextDouble() * 12) * (i.isOdd ? 1 : -1) * s;
      final x = area.left + (rng.nextDouble() * area.width + now * sp) % w - 200 * s;
      final rx = (160 + rng.nextDouble() * 100) * s, ry = (30 + rng.nextDouble() * 25) * s;
      paint.color = const Color(0xFFF4F7FA).withValues(alpha: (0.45 + rng.nextDouble() * 0.25) * a);
      canvas.drawOval(Rect.fromCenter(center: Offset(x, y), width: 2 * rx, height: 2 * ry), paint);
    }
  }

  static void _rain(Canvas canvas, Rect area, double s, double now, double a, int n, int seed, double slant, double speed, double length) {
    final rng = Random(seed);
    final drop = Paint()
      ..color = const Color(0xFFDBE8F5).withValues(alpha: 0.55 * a)
      ..strokeWidth = 1.3 * s;
    final h = area.height + 40 * s, w = area.width + 100 * s;
    for (var i = 0, m = _count(n, area, s); i < m; i++) {
      final x0 = rng.nextDouble() * w, y0 = rng.nextDouble() * area.height;
      final v = speed * (0.8 + rng.nextDouble() * 0.4) * s;
      final y = (y0 + now * v) % h - 20 * s;
      final x = (x0 - (y - y0) * slant) % w - 50 * s;
      final at = area.topLeft + Offset(x, y);
      canvas.drawLine(at, at + Offset(length * slant * s, -length * s), drop);
    }
    // Splashes where the drops land.
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = s;
    for (var i = 0, m = _count(n ~/ 6, area, s); i < m; i++) {
      final p = (now * 1.6 + i * 0.37) % 1.0;
      final at = area.topLeft + Offset(rng.nextDouble() * area.width, rng.nextDouble() * area.height);
      ring.color = Colors.white.withValues(alpha: 0.6 * (1 - p) * a);
      canvas.drawOval(Rect.fromCenter(center: at, width: (4 + p * 18) * s, height: (2 + p * 8) * s), ring);
    }
  }

  static void _lightning(Canvas canvas, double a, Rect area, List<Offset> spots, double s, double now) {
    if (spots.isEmpty) return;
    // A strike now and then: every 7 seconds, at a random moment in the first three.
    const every = 7.0;
    final n = (now / every).floor();
    final rng = Random(n);
    final p = now - n * every - rng.nextDouble() * 3;
    if (p < 0 || p >= 0.45) return;
    final flash = p < 0.06 ? 0.75 : (p < 0.12 ? 0.0 : (p < 0.18 ? 0.45 : max(0.0, 0.25 - (p - 0.18))));
    _tint(canvas, area, const Color(0xFFEEF4FF), flash * a);
    if (p >= 0.3) return;
    final hit = spots[rng.nextInt(spots.length)];
    final start = Offset(hit.dx + (rng.nextDouble() * 160 - 80) * s, area.top - 10 * s);
    final pts = <Offset>[start];
    const steps = 9;
    for (var i = 1; i < steps; i++) {
      final f = i / steps;
      pts.add(Offset(start.dx + (hit.dx - start.dx) * f + (rng.nextDouble() * 44 - 22) * s, start.dy + (hit.dy - start.dy) * f));
    }
    pts.add(hit);
    final bolt = Path()..addPolygon(pts, false);
    final b = pts[4];
    final branch = Path()..addPolygon([b, b + Offset(30 * s, 30 * s), b + Offset(22 * s, 55 * s), b + Offset(45 * s, 80 * s)], false);
    Paint line(Color c, double w, {double blur = 0}) {
      final paint = Paint()
        ..color = c.withValues(alpha: c.a * a)
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * s
        ..strokeJoin = StrokeJoin.round;
      if (blur > 0) paint.maskFilter = MaskFilter.blur(BlurStyle.normal, blur * s);
      return paint;
    }

    canvas.drawPath(bolt, line(const Color(0x80CFE3FF), 9, blur: 10));
    canvas.drawPath(bolt, line(const Color(0xCCFFFFFF), 6, blur: 4));
    canvas.drawPath(bolt, line(Colors.white, 3));
    canvas.drawPath(branch, line(Colors.white, 1.8));
    canvas.drawCircle(
        hit,
        22 * s,
        Paint()
          ..color = const Color(0xFFFFF6C8).withValues(alpha: 0.6 * a)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 10 * s));
  }

  static void _snow(Canvas canvas, Rect area, double s, double now, double a) {
    final rng = Random(21);
    final flake = Paint();
    final h = area.height + 20 * s;
    for (var i = 0, m = _count(170, area, s); i < m; i++) {
      final x0 = rng.nextDouble() * area.width, y0 = rng.nextDouble() * area.height, sz = 1.2 + rng.nextDouble() * 2.2;
      final y = (y0 + now * (25 + sz * 14) * s) % h - 10 * s;
      final x = (x0 + (sin(now * 0.9 + i) * 12 + now * 6) * s) % area.width;
      flake.color = Colors.white.withValues(alpha: (0.6 + sz * 0.1) * a);
      canvas.drawCircle(area.topLeft + Offset(x, y), sz * s, flake);
    }
  }
}
