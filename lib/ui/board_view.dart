import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../engine/board.dart';
import '../engine/game.dart';
import '../engine/types.dart';
import 'game_controller.dart';
import 'palette.dart';
import 'pieces.dart';

part 'board_effects.dart';

/// The hex board. Fits itself to the available space, supports pinch zoom,
/// and turns taps into placements on highlighted spots.
class BoardView extends StatefulWidget {
  final GameController controller;

  /// Space at the edges kept clear when the whole board is shown (under the
  /// buttons and instructions). Zoomed in, the board still uses every pixel.
  final EdgeInsets fitInsets;

  /// Set to whether the board is zoomed in, so the screen can make room.
  final ValueNotifier<bool>? zoomed;
  const BoardView({super.key, required this.controller, this.fitInsets = EdgeInsets.zero, this.zoomed});

  @override
  State<BoardView> createState() => _BoardViewState();
}

class _BoardViewState extends State<BoardView> with TickerProviderStateMixin {
  late final AnimationController _pulse =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat(reverse: true);

  /// Pinch zoom, and the zoom-in that comes before placing on a phone.
  final _zoom = TransformationController();
  /// Ticks while animations play on the board.
  late final AnimationController _fx =
      AnimationController(vsync: this, duration: const Duration(seconds: 1))..addListener(_onFxTick);

  late final AnimationController _zoomAnim =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 260));
  Animation<Matrix4>? _zoomTween;

  /// On phones the spots are small under a finger, so the first tap zooms in
  /// on that area and only a tap while zoomed in places the piece.
  static bool get _zoomBeforePlacing =>
      defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;
  static const _placeZoom = 2.3;

  @override
  void initState() {
    super.initState();
    _zoomAnim.addListener(() {
      final t = _zoomTween;
      if (t != null) _zoom.value = t.value;
    });
    _zoom.addListener(() {
      final z = widget.zoomed;
      if (z != null) z.value = _zoom.value.getMaxScaleOnAxis() > 1.05;
    });
  }

  void _onFxTick() {
    final c = widget.controller;
    final now = DateTime.now();
    if (c.effects.every((e) => e.done(now))) {
      c.pruneEffects();
      _fx.stop();
    }
  }

  /// A quick shake of the board while the robber lands.
  Offset _shake(double u) {
    final now = DateTime.now();
    for (final e in widget.controller.effects.reversed) {
      if (e.kind != EffectKind.robber) continue;
      final t = e.progress(now) / 0.3;
      if (t < 0 || t >= 1) continue;
      return Offset(sin(t * pi * 9) * (1 - t) * u * 0.07, cos(t * pi * 7) * (1 - t) * u * 0.03);
    }
    return Offset.zero;
  }

  @override
  void dispose() {
    _fx.dispose();
    _pulse.dispose();
    _zoomAnim.dispose();
    _zoom.dispose();
    super.dispose();
  }

  void _animateZoom(Matrix4 to) {
    _zoomTween = Matrix4Tween(begin: _zoom.value, end: to)
        .animate(CurvedAnimation(parent: _zoomAnim, curve: Curves.easeOutCubic));
    _zoomAnim.forward(from: 0);
  }

  /// Zooms in to [scale] with [focus] (in board-view pixels) in the middle,
  /// kept inside the board.
  void _zoomTo(Offset focus, Size size, double scale) {
    final tx = (size.width / 2 - focus.dx * scale).clamp(size.width - size.width * scale, 0.0);
    final ty = (size.height / 2 - focus.dy * scale).clamp(size.height - size.height * scale, 0.0);
    _animateZoom(Matrix4(scale, 0, 0, 0, 0, scale, 0, 0, 0, 0, 1, 0, tx, ty, 0, 1));
  }

  bool get _zoomedIn => _zoom.value.getMaxScaleOnAxis() > 1.6;

  /// Set while zoomed in by a placing tap. Once there's nothing left to
  /// place (piece built, turn over) the board zooms back out.
  bool _zoomedForPlacing = false;

  /// The board's size last time, to notice a fold, unfold or turn.
  Size? _lastSize;

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return LayoutBuilder(builder: (context, constraints) {
      final size = Size(constraints.maxWidth, constraints.maxHeight);
      // Folding or unfolding the phone (or turning it) changes the board's
      // size. A zoom made for the old size would point at the wrong spot.
      if (_lastSize != null && _lastSize != size && _zoom.value != Matrix4.identity()) {
        _zoomedForPlacing = false;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _zoom.value = Matrix4.identity();
        });
      }
      _lastSize = size;
      final geo = _BoardGeometry(c.game.board, size, widget.fitInsets);
      // Lets cards fly out of the hex that made them, zoomed in or not.
      c.hexOnScreen = (hex) {
        final box = this.context.findRenderObject() as RenderBox?;
        if (box == null || !box.attached || !box.hasSize || hex < 0 || hex >= c.game.board.hexes.length) return null;
        return box.localToGlobal(MatrixUtils.transformPoint(_zoom.value, geo.hexCenter(hex)));
      };
      final targets = c.targets;
      if (_zoomedForPlacing && targets.vertices.isEmpty && targets.edges.isEmpty) {
        _zoomedForPlacing = false;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _animateZoom(Matrix4.identity());
        });
      }
      if (c.effects.isNotEmpty && !_fx.isAnimating) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_fx.isAnimating) _fx.repeat();
        });
      }
      return InteractiveViewer(
        transformationController: _zoom,
        minScale: 1,
        maxScale: 3,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => _onTap(geo, targets, d.localPosition, size),
          child: AnimatedBuilder(
            animation: _fx,
            builder: (context, child) => Transform.translate(offset: _shake(geo.scale), child: child),
            child: Stack(children: [
              CustomPaint(
                size: size,
                painter: _BoardPainter(c.game, c.colors, geo, targets, _pulse, c.actingKnight, c.diceShow),
              ),
              IgnorePointer(
                child: CustomPaint(size: size, painter: _EffectsPainter(c, geo, _fx)),
              ),
            ]),
          ),
        ),
      );
    });
  }

  void _onTap(_BoardGeometry geo, BoardTargets targets, Offset pos, Size size) {
    final c = widget.controller;
    final b = c.game.board;
    final p = geo.toBoard(pos);

    // Placing on a phone: zoom in on the tapped area first.
    final placing = targets.vertices.isNotEmpty || targets.edges.isNotEmpty;
    if (_zoomBeforePlacing && placing && !_zoomedIn) {
      _zoomTo(pos, size, _placeZoom);
      _zoomedForPlacing = true;
      return;
    }

    int? nearest(Iterable<int> ids, Offset Function(int) at, double maxDist) {
      int? best;
      var bestD = maxDist;
      for (final id in ids) {
        final d = (at(id) - p).distance;
        if (d < bestD) {
          bestD = d;
          best = id;
        }
      }
      return best;
    }

    final v = nearest(targets.vertices, (id) => Offset(b.vertices[id].x, b.vertices[id].y), 0.45);
    if (v != null) return c.tapVertex(v);
    final e = nearest(targets.edges, (id) => geo.edgeMid(id), 0.45);
    if (e != null) return c.tapEdge(e);
    final h = nearest(targets.hexes, (id) => Offset(b.hexes[id].x, b.hexes[id].y), 0.9);
    if (h != null) return c.tapHex(h);
  }
}

/// Maps board units (hex circumradius = 1) to screen pixels.
class _BoardGeometry {
  final Board board;
  late final double scale;
  late final Offset origin;

  static const _margin = 1.15; // room for ports outside the coast

  _BoardGeometry(this.board, Size size, [EdgeInsets insets = EdgeInsets.zero]) {
    var minX = double.infinity, maxX = -double.infinity, minY = double.infinity, maxY = -double.infinity;
    for (final v in board.vertices) {
      minX = min(minX, v.x);
      maxX = max(maxX, v.x);
      minY = min(minY, v.y);
      maxY = max(maxY, v.y);
    }
    final w = maxX - minX + 2 * _margin, h = maxY - minY + 2 * _margin;
    // Fit inside the free part of the area; the rest is still drawn on.
    final free = Size(max(1, size.width - insets.horizontal), max(1, size.height - insets.vertical));
    scale = min(free.width / w, free.height / h);
    origin = Offset(insets.left + free.width / 2 - (minX + maxX) / 2 * scale,
        insets.top + free.height / 2 - (minY + maxY) / 2 * scale);
  }

  Offset toScreen(double x, double y) => origin + Offset(x * scale, y * scale);
  Offset toBoard(Offset screen) => (screen - origin) / scale;

  Offset vertex(int id) => toScreen(board.vertices[id].x, board.vertices[id].y);
  Offset hexCenter(int id) => toScreen(board.hexes[id].x, board.hexes[id].y);

  Offset edgeMid(int id) {
    final e = board.edges[id];
    final a = board.vertices[e.a], b = board.vertices[e.b];
    return Offset((a.x + b.x) / 2, (a.y + b.y) / 2);
  }

  Path hexPath(Hex h, double inset) {
    final path = Path();
    for (var i = 0; i < 6; i++) {
      final angle = (60 * i - 30) * pi / 180;
      final pt = toScreen(h.x + cos(angle) * inset, h.y + sin(angle) * inset);
      i == 0 ? path.moveTo(pt.dx, pt.dy) : path.lineTo(pt.dx, pt.dy);
    }
    return path..close();
  }
}

class _BoardPainter extends CustomPainter {
  final Game game;
  final List<Color> colors;
  final _BoardGeometry geo;
  final BoardTargets targets;
  final Animation<double> pulse;

  /// Knights & Barbarians: the knight picked to act, ringed.
  final int? selectedKnight;

  /// The dice still rolling: the numbers they hit aren't marked until they land.
  final DiceShow? dice;

  _BoardPainter(this.game, this.colors, this.geo, this.targets, this.pulse, this.selectedKnight, this.dice)
      : super(repaint: pulse);

  double get u => geo.scale;

  @override
  void paint(Canvas canvas, Size size) {
    final board = game.board;

    // The ocean fills the whole area: deep water with big rolling swells,
    // foam on their crests and light glinting on top.
    final now = (DateTime.now().millisecondsSinceEpoch % 100000000) / 1000.0;
    _ocean(canvas, size, now);

    // Sea hexes only keep a faint outline, so the waves run through them.
    for (final h in board.hexes) {
      if (!h.isSea) continue;
      canvas.drawPath(
          geo.hexPath(h, 0.99),
          Paint()
            ..color = Colors.white.withValues(alpha: 0.1)
            ..style = PaintingStyle.stroke
            ..strokeWidth = u * 0.025);
    }

    // Surf around the coast: a foam rim, and waves that roll in towards the
    // shore one after another.
    for (final h in board.hexes) {
      if (!h.isLand) continue;
      canvas.drawPath(geo.hexPath(h, 1.2), Paint()..color = Colors.white.withValues(alpha: 0.3));
    }
    for (final h in board.hexes) {
      if (!h.isLand) continue;
      for (var k = 0; k < 2; k++) {
        // 0 = far out, 1 = reaching the beach.
        final phase = ((now * 0.35 + k * 0.5 + (h.id % 5) * 0.07) % 1.0);
        final radius = 1.62 - 0.45 * phase;
        final strength = sin(phase * pi);
        canvas.drawPath(
          geo.hexPath(h, radius),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = u * (0.03 + 0.05 * phase)
            ..color = Colors.white.withValues(alpha: 0.32 * strength),
        );
      }
    }

    // Beach rim under the land.
    final sand = Paint()..color = Palette.sand;
    for (final h in board.hexes) {
      if (h.isLand) canvas.drawPath(geo.hexPath(h, 1.13), sand);
    }

    var rolled = game.hasRolled ? game.lastRoll : null;
    final d = dice;
    if (rolled != null && d != null && d.d1 == rolled.$1 && d.d2 == rolled.$2 &&
        DateTime.now().difference(d.start) < DiceShow.resultsAfter) {
      rolled = null;
    }
    final rolledTotal = rolled == null ? null : rolled.$1 + rolled.$2;

    for (final h in board.hexes) {
      if (h.isSea) continue;
      final path = geo.hexPath(h, 0.97);
      final color = Palette.terrain(h.terrain);
      canvas.drawPath(path, Paint()..color = color);
      canvas.drawPath(
          path,
          Paint()
            ..color = Palette.darker(color, 0.25)
            ..style = PaintingStyle.stroke
            ..strokeWidth = u * 0.05);
      final center = geo.hexCenter(h.id);
      if (h.terrain == Terrain.pasture) {
        PiecePainter.sheep(canvas, center - Offset(0, u * 0.5), u * 0.46, Palette.darker(color, 0.3).withValues(alpha: 0.75));
      } else {
        PiecePainter.icon(canvas, GameIcons.terrain(h.terrain), center - Offset(0, u * 0.5), u * 0.42,
            Palette.darker(color, 0.3).withValues(alpha: 0.7));
      }

      if (h.number != null) _drawToken(canvas, center + Offset(0, u * 0.08), h.number!);
      if (h.terrain == Terrain.lake) {
        PiecePainter.text(canvas, '2 3 11 12', center + Offset(0, u * 0.12),
            TextStyle(fontSize: u * 0.2, fontWeight: FontWeight.w900, color: Colors.white));
      }

      if (rolledTotal != null && h.number == rolledTotal && h.id != game.robberHex) {
        canvas.drawPath(
            geo.hexPath(h, 0.9),
            Paint()
              ..color = Colors.white.withValues(alpha: 0.85)
              ..style = PaintingStyle.stroke
              ..strokeWidth = u * 0.07);
      }
      if (h.id == game.robberHex) {
        canvas.drawPath(path, Paint()..color = Colors.black.withValues(alpha: 0.22));
        _drawRobber(canvas, center + Offset(-u * 0.42, u * 0.12));
      }
    }

    for (final port in board.ports) {
      _drawPort(canvas, port);
    }
    for (final f in board.fishingGrounds) {
      _drawFishingGround(canvas, f);
    }

    for (final e in board.edges) {
      final owner = game.edgeOwner[e.id];
      if (owner != null) PiecePainter.road(canvas, geo.vertex(e.a), geo.vertex(e.b), u * 0.15, colors[owner]);
      final captain = game.shipOwner[e.id];
      if (captain != null) {
        final a = geo.vertex(e.a), b = geo.vertex(e.b);
        PiecePainter.ship(canvas, Offset.lerp(a, b, 0.5)!, atan2(b.dy - a.dy, b.dx - a.dx), u * 0.28, colors[captain]);
      }
    }

    final pirate = game.pirateHex;
    if (pirate != null) {
      final at = geo.hexCenter(pirate);
      PiecePainter.ship(canvas, at, -0.52, u * 0.34, const Color(0xFF2B2B2B), sail: const Color(0xFF555555));
      PiecePainter.text(canvas, '☠', at + Offset(-u * 0.12, u * 0.06), TextStyle(fontSize: u * 0.26, color: Colors.white));
    }

    final ck = game.ck;
    for (final v in ck?.walls ?? const <int>{}) {
      PiecePainter.wall(canvas, geo.vertex(v), u * 0.2);
    }
    for (var v = 0; v < board.vertices.length; v++) {
      final owner = game.vertexOwner[v];
      if (owner == null) continue;
      final at = geo.vertex(v);
      if (game.vertexBuilding[v] == Building.city) {
        PiecePainter.city(canvas, at, u * 0.2, colors[owner]);
      } else {
        PiecePainter.settlement(canvas, at, u * 0.2, colors[owner]);
      }
    }
    if (ck != null) {
      for (final MapEntry(key: t, value: v) in ck.metropolis.entries) {
        final at = geo.vertex(v) + Offset(u * 0.2, -u * 0.26);
        canvas.drawCircle(at, u * 0.13, Paint()..color = Colors.white);
        PiecePainter.icon(canvas, Icons.castle, at, u * 0.2, Palette.track(t));
      }
      for (final MapEntry(key: v, value: k) in ck.knights.entries) {
        PiecePainter.knight(canvas, geo.vertex(v), u * 0.17, colors[k.owner], level: k.level, active: k.active);
      }
      final m = ck.merchantHex;
      if (m != null) {
        final at = geo.hexCenter(m) + Offset(u * 0.42, u * 0.12);
        canvas.drawCircle(at, u * 0.16, Paint()..color = colors[ck.merchantOwner!]);
        canvas.drawCircle(
            at,
            u * 0.16,
            Paint()
              ..color = Palette.ink
              ..style = PaintingStyle.stroke
              ..strokeWidth = u * 0.03);
        PiecePainter.icon(canvas, Icons.person, at, u * 0.22, Palette.onColor(colors[ck.merchantOwner!]));
      }
    }

    _drawTargets(canvas);
    final acting = selectedKnight;
    if (acting != null) {
      canvas.drawCircle(
          geo.vertex(acting),
          u * 0.26,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = u * 0.05);
    }
  }

  /// Deep water with big swells rolling diagonally across it. Each swell
  /// has a dark trough, a lighter face and a foamy crest that breaks into
  /// white caps here and there; sunlight glints between them.
  void _ocean(Canvas canvas, Size size, double now) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF4FA3E6), Color(0xFF2F7DCB), Color(0xFF1E5FA8)],
        ).createShader(rect),
    );

    final spacing = u * 1.15;
    final length = u * 3.4;
    final amp = u * 0.2;
    final step = max(4.0, u * 0.12);
    // The swells march down the screen and slope a little.
    final march = (now * u * 0.32) % spacing;
    final slope = 0.18;
    final rows = (size.height / spacing).ceil() + 3;

    double crest(double x, double base, int i) =>
        base +
        x * slope -
        sin((x / length) * 2 * pi + now * 0.9 + i * 1.3) * amp -
        sin((x / (length * 0.47)) * 2 * pi - now * 1.4 + i * 2.1) * amp * 0.35;

    for (var i = -2 - (size.width * slope / spacing).ceil(); i < rows; i++) {
      final base = i * spacing + march;
      final top = Path(), face = Path();
      var first = true;
      for (var x = -step; x <= size.width + step; x += step) {
        final y = crest(x, base, i);
        if (first) {
          top.moveTo(x, y);
          face.moveTo(x, y);
          first = false;
        } else {
          top.lineTo(x, y);
          face.lineTo(x, y);
        }
      }
      // The face of the swell: lighter just under the crest.
      for (var x = size.width + step; x >= -step; x -= step) {
        face.lineTo(x, crest(x, base, i) + spacing * 0.45);
      }
      face.close();
      canvas.drawPath(
        face,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.white.withValues(alpha: 0.16), Colors.white.withValues(alpha: 0)],
          ).createShader(Rect.fromLTWH(0, base - amp, size.width, spacing * 0.5 + amp * 2)),
      );
      // Shadow of the trough just in front of the crest.
      canvas.drawPath(
        top.shift(Offset(0, -u * 0.08)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = u * 0.14
          ..color = const Color(0xFF0D3B73).withValues(alpha: 0.18),
      );
      // Foam along the crest.
      canvas.drawPath(
        top,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = u * 0.045
          ..color = Colors.white.withValues(alpha: 0.42),
      );
      // White caps: where the crest is highest it breaks into spray.
      for (var x = 0.0; x <= size.width; x += u * 0.55) {
        final peak = sin((x / length) * 2 * pi + now * 0.9 + i * 1.3);
        if (peak < 0.7) continue;
        final y = crest(x, base, i);
        final k = (peak - 0.7) / 0.3;
        for (var d = 0; d < 4; d++) {
          final dx = (d - 1.5) * u * 0.09 + sin(now * 3 + d + x) * u * 0.02;
          final dy = -u * (0.03 + 0.05 * ((d * 7 + i) % 3) / 2) * k;
          canvas.drawCircle(Offset(x + dx, y + dy), u * (0.03 + 0.025 * k), Paint()..color = Colors.white.withValues(alpha: 0.55 * k));
        }
      }
    }

    // Glints of sunlight that come and go.
    final rng = Random(11);
    final glints = (size.width * size.height / (u * u) * 0.6).round().clamp(10, 160);
    final glint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = u * 0.03;
    for (var g = 0; g < glints; g++) {
      final x = rng.nextDouble() * size.width;
      final y = (rng.nextDouble() * (size.height + spacing) + now * u * 0.32) % (size.height + spacing) - spacing / 2;
      final on = sin(now * (1.2 + rng.nextDouble() * 1.5) + g);
      if (on < 0.6) continue;
      glint.color = Colors.white.withValues(alpha: 0.5 * (on - 0.6) / 0.4);
      canvas.drawLine(Offset(x - u * 0.08, y), Offset(x + u * 0.08, y), glint);
    }
  }

  void _drawToken(Canvas canvas, Offset c, int n) {
    final r = u * 0.3;
    canvas.drawCircle(c + Offset(0, u * 0.02), r, Paint()..color = Colors.black26);
    canvas.drawCircle(c, r, Paint()..color = Palette.token);
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..color = const Color(0xFFBFA77A)
          ..style = PaintingStyle.stroke
          ..strokeWidth = u * 0.025);
    final red = n == 6 || n == 8;
    final color = red ? Palette.tokenRed : Palette.ink;
    PiecePainter.text(canvas, '$n', c - Offset(0, u * 0.05),
        TextStyle(fontSize: u * (red ? 0.3 : 0.26), fontWeight: FontWeight.w800, color: color));
    final pips = 6 - (7 - n).abs();
    final pipR = u * 0.025;
    final startX = c.dx - (pips - 1) * pipR * 1.5;
    for (var i = 0; i < pips; i++) {
      canvas.drawCircle(Offset(startX + i * pipR * 3, c.dy + u * 0.17), pipR, Paint()..color = color);
    }
  }

  void _drawRobber(Canvas canvas, Offset c) {
    final paint = Paint()..color = const Color(0xFF3A3A3A);
    final body = Path()
      ..moveTo(c.dx - u * 0.14, c.dy + u * 0.2)
      ..quadraticBezierTo(c.dx - u * 0.12, c.dy - u * 0.05, c.dx - u * 0.05, c.dy - u * 0.1)
      ..lineTo(c.dx + u * 0.05, c.dy - u * 0.1)
      ..quadraticBezierTo(c.dx + u * 0.12, c.dy - u * 0.05, c.dx + u * 0.14, c.dy + u * 0.2)
      ..close();
    canvas.drawShadow(body, Colors.black, u * 0.05, false);
    canvas.drawPath(body, paint);
    canvas.drawCircle(c - Offset(0, u * 0.17), u * 0.09, paint);
  }

  /// Fishermen: a fishing ground off the coast, with its number.
  void _drawFishingGround(Canvas canvas, FishingGround f) {
    final b = game.board;
    final e = b.edges[f.edge];
    final land = b.hexes[e.hexes.firstWhere((h) => b.hexes[h].isLand)];
    final va = b.vertices[e.a], vb = b.vertices[e.b];
    final mid = Offset((va.x + vb.x) / 2, (va.y + vb.y) / 2);
    final out = mid - Offset(land.x, land.y);
    final dir = out / out.distance;
    final c = geo.toScreen(mid.dx + dir.dx * 0.6, mid.dy + dir.dy * 0.6);
    final net = Paint()
      ..color = Colors.white.withValues(alpha: 0.7)
      ..strokeWidth = u * 0.03;
    canvas.drawLine(geo.vertex(e.a), c, net);
    canvas.drawLine(geo.vertex(e.b), c, net);
    final r = u * 0.3;
    canvas.drawCircle(c, r, Paint()..color = const Color(0xFF1F6FB2));
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = u * 0.03);
    PiecePainter.icon(canvas, Icons.phishing, c - Offset(0, u * 0.1), u * 0.2, Colors.white);
    final red = f.number == 6 || f.number == 8;
    PiecePainter.text(canvas, '${f.number}', c + Offset(0, u * 0.11),
        TextStyle(fontSize: u * 0.2, fontWeight: FontWeight.w900, color: red ? const Color(0xFFFF8A80) : Colors.white));
  }

  void _drawPort(Canvas canvas, Port port) {
    final b = game.board;
    final e = b.edges[port.edge];
    final land = b.hexes[e.hexes.firstWhere((h) => b.hexes[h].isLand)];
    final va = b.vertices[e.a], vb = b.vertices[e.b];
    final mid = Offset((va.x + vb.x) / 2, (va.y + vb.y) / 2);
    final out = mid - Offset(land.x, land.y);
    final dir = out / out.distance;
    final c = geo.toScreen(mid.dx + dir.dx * 0.62, mid.dy + dir.dy * 0.62);

    final dock = Paint()
      ..color = const Color(0xFF8D6E4A)
      ..strokeWidth = u * 0.07
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(geo.vertex(e.a), c, dock);
    canvas.drawLine(geo.vertex(e.b), c, dock);

    final r = u * 0.3;
    final fill = port.resource == null ? Colors.white : Palette.resource(port.resource!);
    canvas.drawCircle(c + Offset(0, u * 0.02), r, Paint()..color = Colors.black26);
    canvas.drawCircle(c, r, Paint()..color = fill);
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..color = const Color(0xFF6D5436)
          ..style = PaintingStyle.stroke
          ..strokeWidth = u * 0.03);
    final ink = Palette.onColor(fill);
    if (port.resource == null) {
      PiecePainter.text(canvas, '3:1', c, TextStyle(fontSize: u * 0.2, fontWeight: FontWeight.w800, color: ink));
    } else {
      if (port.resource == Resource.sheep) {
        PiecePainter.sheep(canvas, c - Offset(0, u * 0.08), u * 0.26, ink);
      } else {
        PiecePainter.icon(canvas, GameIcons.resource(port.resource!), c - Offset(0, u * 0.08), u * 0.24, ink);
      }
      PiecePainter.text(canvas, '2:1', c + Offset(0, u * 0.13),
          TextStyle(fontSize: u * 0.14, fontWeight: FontWeight.w800, color: ink));
    }
  }

  void _drawTargets(Canvas canvas) {
    final t = pulse.value;
    final color = colors[game.currentPlayer];
    final glow = Paint()..color = Colors.white.withValues(alpha: 0.55 + 0.4 * t);
    final ring = Paint()
      ..color = Palette.darker(color, 0.2)
      ..style = PaintingStyle.stroke
      ..strokeWidth = u * 0.04;

    for (final id in targets.edges) {
      final e = game.board.edges[id];
      final a = geo.vertex(e.a), b = geo.vertex(e.b);
      canvas.drawLine(
          Offset.lerp(a, b, 0.22)!,
          Offset.lerp(a, b, 0.78)!,
          Paint()
            ..color = Colors.white.withValues(alpha: 0.45 + 0.4 * t)
            ..strokeWidth = u * 0.13
            ..strokeCap = StrokeCap.round);
    }
    for (final id in targets.vertices) {
      final c = geo.vertex(id);
      final r = u * (0.13 + 0.03 * t);
      canvas.drawCircle(c, r, glow);
      canvas.drawCircle(c, r, ring);
    }
    for (final id in targets.hexes) {
      canvas.drawPath(
          geo.hexPath(game.board.hexes[id], 0.88),
          Paint()
            ..color = Colors.white.withValues(alpha: 0.35 + 0.5 * t)
            ..style = PaintingStyle.stroke
            ..strokeWidth = u * 0.06);
    }
  }

  @override
  bool shouldRepaint(_BoardPainter old) => true;
}
