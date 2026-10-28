import 'package:flutter/material.dart';

import '../engine/types.dart';
import 'palette.dart';

/// Drawing helpers shared by the board and the small piece icons in the UI.
class PiecePainter {
  static void settlement(Canvas canvas, Offset c, double s, Color color) {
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

  /// Knights & Barbarians: a round shield with one ring per level. Active
  /// knights shine gold around the edge; inactive ones are greyed.
  static void knight(Canvas canvas, Offset c, double s, Color color, {int level = 1, bool active = false}) {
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
    final tp = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(fontFamily: icon.fontFamily, package: icon.fontPackage, fontSize: size, color: color),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
  }

  static void text(Canvas canvas, String text, Offset center, TextStyle style) {
    final tp = TextPainter(text: TextSpan(text: text, style: style), textDirection: TextDirection.ltr)..layout();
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
  _PieceIconPainter(this.kind, this.color);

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

  /// Knights & Barbarians: the red and yellow dice.
  final Color color, pips;
  const DieFace(this.value, {super.key, this.size = 30, this.color = Colors.white, this.pips = Palette.ink});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: color,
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
