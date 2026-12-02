import 'dart:math';

import 'package:flutter/material.dart';
import 'golden_valley_ui.dart';
import 'package:flutter/scheduler.dart';

import '../engine/types.dart';
import 'palette.dart';
import 'pieces.dart';

/// Seconds since the widget appeared, ticking every frame.
mixin _Clock<T extends StatefulWidget> on State<T>, SingleTickerProviderStateMixin<T> {
  final seconds = ValueNotifier<double>(0);
  late final Ticker _ticker = createTicker((e) => seconds.value = e.inMicroseconds / 1e6)..start();

  @override
  void initState() {
    super.initState();
    _ticker;
  }

  @override
  void dispose() {
    _ticker.dispose();
    seconds.dispose();
    super.dispose();
  }
}

/// The start screen's living background: a sea with rolling waves, hex
/// islands drifting past, a little sailing boat and twinkling light.
class HomeBackdrop extends StatefulWidget {
  const HomeBackdrop({super.key});

  @override
  State<HomeBackdrop> createState() => _HomeBackdropState();
}

class _HomeBackdropState extends State<HomeBackdrop> with SingleTickerProviderStateMixin<HomeBackdrop>, _Clock<HomeBackdrop> {
  @override
  Widget build(BuildContext context) {
    final original = RepaintBoundary(child: CustomPaint(painter: _SeaPainter(seconds), size: Size.infinite));
    if (!GoldenValleyUi.enabled(context)) return original;
    return Stack(fit: StackFit.expand, children: [
      Image.asset('${GoldenValleyUi.path}/home.jpg', fit: BoxFit.cover,
        color: const Color(0x33000000), colorBlendMode: BlendMode.srcOver,
        errorBuilder: (_, _, _) => original),
      const IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
          colors: [Color(0x9C092832), Color(0x66092832), Color(0x00092832)],
          stops: [0, 0.14, 0.34]),
      ))),
    ]);
  }
}

class _SeaPainter extends CustomPainter {
  final ValueNotifier<double> time;
  _SeaPainter(this.time) : super(repaint: time);

  static const _tiles = [
    Terrain.forest, Terrain.hills, Terrain.pasture, Terrain.fields, Terrain.mountains,
    Terrain.forest, Terrain.fields, Terrain.pasture, Terrain.hills, Terrain.mountains,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final t = time.value;
    final w = size.width, h = size.height;
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF6BB8F0), Palette.oceanTop, Palette.oceanBottom, Color(0xFF1F5C9E)],
          stops: [0, 0.35, 0.75, 1],
        ).createShader(Offset.zero & size),
    );

    // Soft light dancing on the water.
    final rng = Random(3);
    for (var i = 0; i < 40; i++) {
      final x = rng.nextDouble() * w, y = rng.nextDouble() * h;
      final tw = 0.5 + 0.5 * sin(t * (0.8 + rng.nextDouble()) + i);
      canvas.drawCircle(Offset(x, y), 1.2 + 1.8 * tw, Paint()..color = Colors.white.withValues(alpha: 0.05 + 0.18 * tw * tw));
    }

    // Hex islands drifting slowly upward and turning.
    for (var i = 0; i < _tiles.length; i++) {
      final r = Random(100 + i);
      final size0 = 26 + r.nextDouble() * 34;
      final speed = 8 + r.nextDouble() * 10;
      final x = (r.nextDouble() * (w + 80) - 40) + sin(t * 0.3 + i) * 18;
      final span = h + size0 * 3;
      final y = h + size0 - ((t * speed + r.nextDouble() * span) % span);
      final spin = t * (r.nextBool() ? 0.12 : -0.12) + i;
      _hex(canvas, Offset(x, y), size0, spin, Palette.terrain(_tiles[i]).withValues(alpha: 0.55), _tiles[i]);
    }

    // A small boat bobbing across the middle of the sea.
    final boatX = ((t * 22) % (w + 120)) - 60;
    final boatY = h * 0.62 + sin(t * 1.6) * 5;
    _boat(canvas, Offset(boatX, boatY), sin(t * 1.6 + 0.6) * 0.08);

    // Rolling waves along the bottom, back to front.
    for (var layer = 0; layer < 4; layer++) {
      final base = h - 40 + layer * 16.0 - 60;
      final amp = 7.0 + layer * 2;
      final len = 120.0 + layer * 40;
      final speed = (layer.isEven ? 1 : -1) * (18.0 + layer * 8);
      final path = Path()..moveTo(0, h);
      for (var x = 0.0; x <= w + 8; x += 8) {
        final y = base + sin((x + t * speed) / len * 2 * pi) * amp + sin((x * 1.7 - t * speed * 0.6) / len * 2 * pi) * amp * 0.35;
        path.lineTo(x, y);
      }
      path
        ..lineTo(w, h)
        ..close();
      final shade = Color.lerp(const Color(0xFF3F8FDA), const Color(0xFF1A4F8C), layer / 3)!;
      canvas.drawPath(path, Paint()..color = shade.withValues(alpha: 0.75));
      // White foam on each crest.
      final foam = Path();
      for (var x = 0.0; x <= w + 8; x += 8) {
        final y = base + sin((x + t * speed) / len * 2 * pi) * amp + sin((x * 1.7 - t * speed * 0.6) / len * 2 * pi) * amp * 0.35;
        x == 0 ? foam.moveTo(x, y) : foam.lineTo(x, y);
      }
      canvas.drawPath(
        foam,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Colors.white.withValues(alpha: 0.35 - layer * 0.06),
      );
    }
  }

  void _hex(Canvas canvas, Offset c, double r, double spin, Color color, Terrain terrain) {
    final path = Path();
    for (var i = 0; i < 6; i++) {
      final a = spin + i * pi / 3;
      final p = c + Offset(cos(a), sin(a)) * r;
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    path.close();
    canvas.drawPath(path.shift(const Offset(3, 5)), Paint()..color = Colors.black.withValues(alpha: 0.12));
    canvas.drawPath(path, Paint()..color = color);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = Palette.sand.withValues(alpha: 0.6),
    );
    final ink = Colors.white.withValues(alpha: 0.55);
    if (terrain == Terrain.pasture) {
      PiecePainter.sheep(canvas, c, r * 0.9, ink);
    } else {
      PiecePainter.icon(canvas, GameIcons.terrain(terrain), c, r * 0.85, ink);
    }
  }

  void _boat(Canvas canvas, Offset c, double tilt) {
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(tilt);
    final hull = Path()
      ..moveTo(-22, 0)
      ..lineTo(22, 0)
      ..lineTo(15, 9)
      ..lineTo(-15, 9)
      ..close();
    canvas.drawPath(hull, Paint()..color = const Color(0xFF6D4C2F));
    canvas.drawLine(const Offset(0, 0), const Offset(0, -30), Paint()
      ..color = const Color(0xFF4E342E)
      ..strokeWidth = 2.5);
    final sail = Path()
      ..moveTo(2, -28)
      ..quadraticBezierTo(20, -16, 2, -3)
      ..close();
    canvas.drawPath(sail, Paint()..color = Colors.white.withValues(alpha: 0.95));
    final sail2 = Path()
      ..moveTo(-2, -24)
      ..quadraticBezierTo(-14, -14, -2, -5)
      ..close();
    canvas.drawPath(sail2, Paint()..color = Colors.white.withValues(alpha: 0.8));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SeaPainter old) => false;
}

/// The Holmstead logo: seven hex tiles drop in one after another to form an
/// island, which then floats gently, with a shine sweeping over the name.
class HolmsteadLogo extends StatefulWidget {
  const HolmsteadLogo({super.key});

  @override
  State<HolmsteadLogo> createState() => _HolmsteadLogoState();
}

class _HolmsteadLogoState extends State<HolmsteadLogo> with SingleTickerProviderStateMixin<HolmsteadLogo>, _Clock<HolmsteadLogo> {
  @override
  Widget build(BuildContext context) {
    final painted = GoldenValleyUi.enabled(context);
    final moving = !painted || !MediaQuery.disableAnimationsOf(context);
    return ValueListenableBuilder<double>(
        valueListenable: seconds,
        builder: (context, seconds, _) {
          final t = moving ? seconds : 2.4;
          // The shine runs from fully off the left to fully off the right,
          // then waits off screen, so every sweep starts and ends cleanly.
          final shine = -0.3 + 1.6 * ((t % 3.5) / 1.6);
          final showing = moving && shine < 1.3;
          double at(double v) => v.clamp(0.0, 1.0);
          const clear = Color(0x00FFFFFF);
          final title = Transform.translate(
            offset: Offset(0, sin(t * 1.4 - 0.6) * 2),
            child: ShaderMask(
              blendMode: BlendMode.srcATop,
              shaderCallback: (rect) => LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: showing ? [clear, clear, Palette.gold.withValues(alpha: 0.95), clear, clear] : [clear, clear],
                stops: showing ? [0, at(shine - 0.18), at(shine), at(shine + 0.18), 1] : [0, 1],
              ).createShader(rect),
              child: const Text('Holmstead',
                  style: TextStyle(
                    fontSize: 38,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                    letterSpacing: 1,
                    shadows: [Shadow(color: Colors.black26, blurRadius: 8, offset: Offset(0, 3))],
                  )),
            ),
          );
          return Column(mainAxisSize: MainAxisSize.min, children: [
            RepaintBoundary(child: SizedBox(width: 110, height: 100,
                child: painted ? _LanternIsland(t: t, moving: moving) : CustomPaint(painter: _IslandPainter(t)))),
            const SizedBox(height: 4),
            title,
          ]);
        },
      );
  }
}

class _IslandPainter extends CustomPainter {
  final double t;
  _IslandPainter(this.t);

  static const _layout = [
    (0.0, 0.0, Terrain.mountains),
    (1.0, 0.0, Terrain.forest),
    (-1.0, 0.0, Terrain.fields),
    (0.5, -0.866, Terrain.pasture),
    (-0.5, -0.866, Terrain.hills),
    (0.5, 0.866, Terrain.fields),
    (-0.5, 0.866, Terrain.forest),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 6.4;
    final bob = sin(t * 1.4) * 3;
    final centre = size.center(Offset(0, bob));
    for (var i = 0; i < _layout.length; i++) {
      final (x, y, terrain) = _layout[i];
      // Each tile drops in from above, a little after the one before.
      final k = ((t - 0.15 - i * 0.12) / 0.45).clamp(0.0, 1.0);
      if (k <= 0) continue;
      final drop = (1 - Curves.bounceOut.transform(k)) * -60;
      final wave = k >= 1 ? sin(t * 2.2 - (x + y) * 1.4) * 2.2 : 0.0;
      final c = centre + Offset(x * r * 1.75, y * r * 1.75) + Offset(0, drop + wave);
      Path hexAt(double rad) {
        final path = Path();
        for (var j = 0; j < 6; j++) {
          final a = pi / 6 + j * pi / 3;
          final p = c + Offset(cos(a), sin(a)) * rad;
          j == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
        }
        return path..close();
      }

      canvas.drawPath(hexAt(r), Paint()..color = Palette.sand.withValues(alpha: k));
      canvas.drawPath(hexAt(r * 0.86), Paint()..color = Palette.terrain(terrain).withValues(alpha: k));
      final ink = Palette.darker(Palette.terrain(terrain), 0.35).withValues(alpha: 0.8 * k);
      if (terrain == Terrain.pasture) {
        PiecePainter.sheep(canvas, c, r * 0.9, ink);
      } else {
        PiecePainter.icon(canvas, GameIcons.terrain(terrain), c, r * 0.8, ink);
      }
    }
  }

  @override
  bool shouldRepaint(_IslandPainter old) => old.t != t;
}

class _LanternIsland extends StatelessWidget {
  final double t;
  final bool moving;
  const _LanternIsland({required this.t, required this.moving});

  @override
  Widget build(BuildContext context) {
    const r = 18.0;
    final centre = Offset(55, 50 + (moving ? sin(t * 1.1) * 1.25 : 0));
    return Stack(clipBehavior: Clip.none, children: [
      Positioned.fill(child: CustomPaint(painter: _IslandRipples(t, moving))),
      for (final i in const [4, 3, 2, 0, 1, 6, 5])
        if (t >= 0.05 + i * 0.11)
          _tile(i, centre, r),
    ]);
  }

  Widget _tile(int i, Offset centre, double r) {
    final (x, y, terrain) = _IslandPainter._layout[i];
    final progress = ((t - 0.05 - i * 0.11) / 0.55).clamp(0.0, 1.0);
    final drop = -17 * (1 - Curves.easeOutCubic.transform(progress));
    final c = centre + Offset(x * r * sqrt(3), y * r * sqrt(3) + drop);
    return Positioned(left: c.dx - r, top: c.dy - r, width: 2 * r, height: 2 * r,
      key: ValueKey(i),
      child: CustomPaint(
        painter: const _MiniTileEdge(),
        child: Padding(
          // The miniature needs a visible seam at phone size; do not let
          // neighboring images touch or read as one continuous rectangle.
          padding: const EdgeInsets.all(3),
          child: Image.asset('assets/skin_beta/tile_${terrain.name}.png',
            fit: BoxFit.fill, filterQuality: FilterQuality.medium,
            excludeFromSemantics: true),
        ),
      ),
    );
  }
}

class _MiniTileEdge extends CustomPainter {
  const _MiniTileEdge();

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 1.4;
    final hex = Path();
    for (var i = 0; i < 6; i++) {
      final a = pi / 6 + i * pi / 3;
      final point = c + Offset(cos(a), sin(a)) * radius;
      i == 0 ? hex.moveTo(point.dx, point.dy) : hex.lineTo(point.dx, point.dy);
    }
    hex.close();
    canvas.drawPath(hex.shift(const Offset(0, 1.6)), Paint()..color = const Color(0xBF132528));
    canvas.drawPath(hex, Paint()..color = const Color(0xFF324D47));
    canvas.drawPath(hex, Paint()
      ..color = const Color(0xFFC3B28A)
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 0.95
      ..style = PaintingStyle.stroke);
  }

  @override
  bool shouldRepaint(_MiniTileEdge old) => false;

}

class _IslandRipples extends CustomPainter {
  final double t;
  final bool moving;
  _IslandRipples(this.t, this.moving);

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset(0, moving ? sin(t * 1.3) * 2 : 0));
    final sea = Rect.fromCenter(center: centre.translate(0, 5), width: 104, height: 79);
    canvas.drawOval(sea, Paint()..shader = RadialGradient(colors: [
      const Color(0xBB143E45), const Color(0x66196063), const Color(0x000F464C),
    ]).createShader(sea));
    for (var i = 0; i < 3; i++) {
      final wave = moving ? (t * 0.30 + i / 3) % 1 : i / 3;
      final ripple = Rect.fromCenter(center: centre.translate(0, 7),
          width: 70 + wave * 38, height: 39 + wave * 31);
      canvas.drawArc(ripple, 0.12, 2.90, false, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFF9DDCCC).withValues(alpha: 0.28 * sin(pi * wave)));
    }
  }

  @override
  bool shouldRepaint(_IslandRipples old) => old.t != t || old.moving != moving;
}
