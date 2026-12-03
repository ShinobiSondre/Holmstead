import 'package:flutter/material.dart';

import '../engine/types.dart';
import 'detailed_tiles.dart';
import 'flat_pieces.dart';
import 'golden_valley_ui.dart';
import 'palette.dart';

/// Drawing helpers shared by the board and the small piece icons in the UI.
class PiecePainter {
  static void settlement(Canvas canvas, Offset c, double s, Color color) {
    if (TileStyle.flat) return FlatPieces.settlement(canvas, c, s, color);
    final path = Path()
      ..moveTo(c.dx - s, c.dy + s * 0.8)
      ..lineTo(c.dx - s, c.dy - s * 0.15)
      ..lineTo(c.dx, c.dy - s)
      ..lineTo(c.dx + s, c.dy - s * 0.15)
      ..lineTo(c.dx + s, c.dy + s * 0.8)
      ..close();
    _fillAndOutline(canvas, path, color, s);
  }

  static void city(Canvas canvas, Offset c, double s, Color color) {
    if (TileStyle.flat) return FlatPieces.city(canvas, c, s, color);
    final path = Path()
      ..moveTo(c.dx - s * 1.25, c.dy + s * 0.85)
      ..lineTo(c.dx - s * 1.25, c.dy - s * 0.35)
      ..lineTo(c.dx - s * 0.6, c.dy - s * 1.0)
      ..lineTo(c.dx + s * 0.05, c.dy - s * 0.35)
      ..lineTo(c.dx + s * 0.05, c.dy - s * 0.05)
      ..lineTo(c.dx + s * 1.25, c.dy - s * 0.05)
      ..lineTo(c.dx + s * 1.25, c.dy + s * 0.85)
      ..close();
    _fillAndOutline(canvas, path, color, s);
  }

  /// Strongholds: a round shield with one ring per level. Active
  /// knights shine gold around the edge; inactive ones are greyed.
  static void knight(Canvas canvas, Offset c, double s, Color color, {int level = 1, bool active = false}) {
    if (TileStyle.flat) return FlatPieces.knight(canvas, c, s, color, level: level, active: active);
    final shield = Path()..addOval(Rect.fromCircle(center: c, radius: s));
    canvas.drawShadow(shield, Colors.black, s * 0.3, false);
    canvas.drawCircle(c, s, Paint()..color = active ? Palette.gold : const Color(0xFF9E9E9E));
    canvas.drawCircle(c, s * 0.8, Paint()..color = color);
    final ink = Palette.darker(color, 0.55);
    for (var i = 0; i < level; i++) {
      canvas.drawCircle(
          c,
          s * (0.62 - i * 0.18),
          Paint()
            ..color = ink
            ..style = PaintingStyle.stroke
            ..strokeWidth = s * 0.09);
    }
    icon(canvas, Icons.shield, c, s * 0.75, Palette.onColor(color).withValues(alpha: active ? 1 : 0.45));
  }

  /// A low stone wall under a city.
  static void wall(Canvas canvas, Offset c, double s) {
    if (TileStyle.flat) return FlatPieces.wall(canvas, c, s);
    final r = RRect.fromRectAndRadius(Rect.fromCenter(center: c + Offset(0, s * 0.55), width: s * 3.1, height: s * 0.7),
        Radius.circular(s * 0.15));
    canvas.drawRRect(r, Paint()..color = const Color(0xFF8D8D8D));
    canvas.drawRRect(
        r,
        Paint()
          ..color = const Color(0xFF4E4E4E)
          ..style = PaintingStyle.stroke
          ..strokeWidth = s * 0.1);
    for (var i = -1; i <= 1; i++) {
      final x = c.dx + i * s * 0.9;
      canvas.drawLine(Offset(x, c.dy + s * 0.25), Offset(x, c.dy + s * 0.85),
          Paint()
            ..color = const Color(0xFF4E4E4E)
            ..strokeWidth = s * 0.07);
    }
  }

  static void road(Canvas canvas, Offset a, Offset b, double width, Color color) {
    final from = Offset.lerp(a, b, 0.14)!, to = Offset.lerp(a, b, 0.86)!;
    if (TileStyle.flat) return FlatPieces.road(canvas, from, to, width, color);
    canvas.drawLine(
        from,
        to,
        Paint()
          ..color = Palette.darker(color, 0.55)
          ..strokeWidth = width * 1.45
          ..strokeCap = StrokeCap.round);
    canvas.drawLine(
        from,
        to,
        Paint()
          ..color = color
          ..strokeWidth = width
          ..strokeCap = StrokeCap.round);
  }

  static const _deck = Color(0xFFC49662);
  static const _wood = Color(0xFF55381F);

  /// A ship seen from above, centred on [c] and pointing along [angle]
  /// (radians), so it lies along a sea edge like a road does. About 2.6 * [s] long.
  static void ship(Canvas canvas, Offset c, double angle, double s, Color color, {Color sail = Colors.white}) {
    if (TileStyle.flat) return FlatPieces.ship(canvas, c, angle, s, color, sail);
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(angle);
    final hull = Path()
      ..moveTo(-1.25 * s, 0)
      ..quadraticBezierTo(-0.9 * s, -0.55 * s, 0, -0.5 * s)
      ..quadraticBezierTo(0.9 * s, -0.5 * s, 1.35 * s, 0)
      ..quadraticBezierTo(0.9 * s, 0.5 * s, 0, 0.5 * s)
      ..quadraticBezierTo(-0.9 * s, 0.55 * s, -1.25 * s, 0)
      ..close();
    _fillAndOutline(canvas, hull, color, s * 0.9);
    final deck = Path()
      ..moveTo(-0.95 * s, 0)
      ..quadraticBezierTo(-0.7 * s, -0.33 * s, 0, -0.3 * s)
      ..quadraticBezierTo(0.7 * s, -0.3 * s, 1.0 * s, 0)
      ..quadraticBezierTo(0.7 * s, 0.3 * s, 0, 0.3 * s)
      ..quadraticBezierTo(-0.7 * s, 0.33 * s, -0.95 * s, 0)
      ..close();
    canvas.drawPath(deck, Paint()..color = _deck);
    canvas.drawPath(
        deck,
        Paint()
          ..color = _wood
          ..style = PaintingStyle.stroke
          ..strokeWidth = s * 0.06);
    // The sail, furled across the mast.
    final furled = Rect.fromLTRB(0.12 * s, -0.62 * s, 0.32 * s, 0.62 * s);
    canvas.drawRect(furled, Paint()..color = sail);
    canvas.drawRect(
        furled,
        Paint()
          ..color = Palette.darker(color, 0.5)
          ..style = PaintingStyle.stroke
          ..strokeWidth = s * 0.08);
    canvas.drawCircle(Offset(0.22 * s, 0), s * 0.14, Paint()..color = _wood);
    canvas.restore();
  }

  static void flatRobber(Canvas canvas, Offset c, double unit, {double squash = 1}) =>
      FlatPieces.robber(canvas, c, unit, squash: squash);

  static void _fillAndOutline(Canvas canvas, Path path, Color color, double s) {
    canvas.drawShadow(path, Colors.black, s * 0.25, false);
    canvas.drawPath(path, Paint()..color = color);
    canvas.drawPath(
        path,
        Paint()
          ..color = Palette.darker(color, 0.55)
          ..style = PaintingStyle.stroke
          ..strokeWidth = s * 0.16
          ..strokeJoin = StrokeJoin.round);
  }

  static void icon(Canvas canvas, IconData icon, Offset center, double size, Color color) {
    text(canvas, String.fromCharCode(icon.codePoint), center,
      TextStyle(fontFamily: icon.fontFamily, package: icon.fontPackage, fontSize: size, color: color));
  }

  /// A sheep seen from the side: a fluffy woolly body, a darker head with an
  /// ear and an eye, and four legs. [size] matches an icon of that size.
  static void sheep(Canvas canvas, Offset center, double size, Color color) {
    final s = size;
    final c = center + Offset(-0.03 * s, 0);
    // Drawn solid into a layer and faded as a whole, so overlapping puffs
    // don't show darker where they overlap.
    final see = color.a;
    final solid = color.withValues(alpha: 1);
    if (see < 1) {
      canvas.saveLayer(Rect.fromCenter(center: center, width: s * 1.6, height: s * 1.4), Paint()..color = Colors.black.withValues(alpha: see));
    }
    final wool = Paint()..color = solid;
    final skin = Paint()..color = Palette.darker(solid, 0.45);

    // Legs first, so the wool hangs over them.
    for (final x in const [-0.24, -0.12, 0.06, 0.17]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(c.dx + x * s, c.dy + 0.1 * s, 0.065 * s, 0.27 * s), Radius.circular(0.03 * s)),
        skin,
      );
    }
    // Woolly body: a cloud of puffs around an oval.
    canvas.drawOval(Rect.fromCenter(center: c, width: 0.62 * s, height: 0.4 * s), wool);
    for (final (x, y, r) in const [
      (-0.27, -0.02, 0.15),
      (-0.16, -0.15, 0.15),
      (0.0, -0.18, 0.15),
      (0.15, -0.12, 0.14),
      (0.2, 0.04, 0.13),
      (0.07, 0.13, 0.14),
      (-0.1, 0.13, 0.14),
      (-0.25, 0.1, 0.13),
    ]) {
      canvas.drawCircle(c + Offset(x * s, y * s), r * s, wool);
    }
    // Head, ear and eye.
    final head = c + Offset(0.35 * s, -0.04 * s);
    canvas.save();
    canvas.translate(head.dx, head.dy);
    canvas.rotate(0.35);
    canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: 0.2 * s, height: 0.29 * s), skin);
    canvas.restore();
    canvas.save();
    canvas.translate(head.dx - 0.08 * s, head.dy - 0.1 * s);
    canvas.rotate(-0.5);
    canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: 0.15 * s, height: 0.07 * s), skin);
    canvas.restore();
    canvas.drawCircle(head + Offset(0.03 * s, -0.04 * s), 0.028 * s, wool);
    if (see < 1) canvas.restore();
  }

  // Number labels and icons recur across tiles and animation frames.
  // Bound the cache so resizing the board or changing palettes can't grow it.
  static final _labels = <(String, TextStyle), TextPainter>{};

  static void text(Canvas canvas, String text, Offset center, TextStyle style) {
    final key = (text, style);
    final tp = _labels.remove(key) ??
        (TextPainter(text: TextSpan(text: text, style: style), textDirection: TextDirection.ltr)..layout());
    _labels[key] = tp;
    if (_labels.length > 256) _labels.remove(_labels.keys.first)?.dispose();
    tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
  }
}

/// A small settlement / city / road / ship icon in a player's color.
class PieceIcon extends StatelessWidget {
  final PieceKind kind;
  final Color color;
  final double size;
  const PieceIcon(this.kind, this.color, {super.key, this.size = 26});

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _PieceIconPainter(kind, color));
}

class _PieceIconPainter extends CustomPainter {
  final PieceKind kind;
  final Color color;
  _PieceIconPainter(this.kind, this.color) : super(repaint: TileStyle.instance);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final s = size.width;
    switch (kind) {
      case PieceKind.road:
        PiecePainter.road(canvas, Offset(s * 0.05, s * 0.85), Offset(s * 0.95, s * 0.15), s * 0.2, color);
      case PieceKind.settlement:
        PiecePainter.settlement(canvas, c, s * 0.36, color);
      case PieceKind.city:
        PiecePainter.city(canvas, c + Offset(0, s * 0.05), s * 0.34, color);
      case PieceKind.ship:
        PiecePainter.ship(canvas, c, -0.52, s * 0.33, color);
      case PieceKind.knight:
        PiecePainter.knight(canvas, c, s * 0.4, color, active: true);
      case PieceKind.cityWall:
        PiecePainter.city(canvas, c - Offset(0, s * 0.08), s * 0.3, color);
        PiecePainter.wall(canvas, c + Offset(0, s * 0.02), s * 0.3);
    }
  }

  @override
  bool shouldRepaint(_PieceIconPainter old) => old.kind != kind || old.color != color;
}

/// One die face with pips.
class DieFace extends StatelessWidget {
  final int value;
  final double size;

  /// Strongholds: the red and yellow dice.
  final Color color, pips;
  const DieFace(this.value, {super.key, this.size = 30, this.color = Colors.white, this.pips = Palette.ink});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: color,
          image: GoldenValleyUi.enabled(context) ? DecorationImage(
            image: const AssetImage('${GoldenValleyUi.path}/die.png'), fit: BoxFit.fill,
            colorFilter: color == Colors.white ? null : ColorFilter.mode(color.withValues(alpha: 0.62), BlendMode.multiply),
          ) : null,
          borderRadius: BorderRadius.circular(size * 0.2),
          border: Border.all(color: Palette.panelBorder),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 2, offset: Offset(0, 1))],
        ),
        child: CustomPaint(painter: _PipPainter(value, pips)),
      );
}

class _PipPainter extends CustomPainter {
  final int value;
  final Color color;
  _PipPainter(this.value, this.color);

  static const _layouts = {
    1: [(1, 1)],
    2: [(0, 0), (2, 2)],
    3: [(0, 0), (1, 1), (2, 2)],
    4: [(0, 0), (2, 0), (0, 2), (2, 2)],
    5: [(0, 0), (2, 0), (1, 1), (0, 2), (2, 2)],
    6: [(0, 0), (2, 0), (0, 1), (2, 1), (0, 2), (2, 2)],
  };

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / 4;
    final paint = Paint()..color = color;
    for (final (x, y) in _layouts[value] ?? const <(int, int)>[]) {
      canvas.drawCircle(Offset(cell * (x + 1), cell * (y + 1)), size.width * 0.09, paint);
    }
  }

  @override
  bool shouldRepaint(_PipPainter old) => old.value != value || old.color != color;
}

/// A resource's picture as a widget: the sheep is drawn by hand, the rest
/// are icons.
class ResourceIcon extends StatelessWidget {
  final Resource resource;
  final double size;
  final Color color;
  const ResourceIcon(this.resource, {super.key, required this.size, required this.color});

  @override
  Widget build(BuildContext context) => resource == Resource.sheep
      ? CustomPaint(size: Size.square(size), painter: _SheepPainter(color))
      : Icon(GameIcons.resource(resource), size: size, color: color);
}

class _SheepPainter extends CustomPainter {
  final Color color;
  _SheepPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) => PiecePainter.sheep(canvas, size.center(Offset.zero), size.width, color);

  @override
  bool shouldRepaint(_SheepPainter old) => old.color != color;
}
