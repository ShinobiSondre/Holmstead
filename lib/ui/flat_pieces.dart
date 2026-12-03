import 'dart:ui';

/// The Flat skin's game pieces: large, matte, geometric shapes whose owner
/// colours stay readable over both warm terrain and blue water.
class FlatPieces {
  static const _cream = Color(0xFFF7E3B4);
  static const _warmShade = Color(0xFFAE8C60);
  static const _ink = Color(0xFF27383A);
  static const _shadow = Color(0x552C2920);

  static Color _tint(Color color, Color toward, double amount) =>
      Color.lerp(color, toward, amount)!.withValues(alpha: color.a);
  static Color _detail(Color color, Color detail) =>
      detail.withValues(alpha: detail.a * color.a);
  static Paint _fill(Color color) => Paint()..color = color;

  static void _shape(
    Canvas canvas,
    Color color,
    List<Offset> points, {
    Color? outline,
    double weight = 0.08,
  }) {
    final path = Path()..addPolygon(points, true);
    canvas.drawPath(path, _fill(color));
    if (outline != null) {
      canvas.drawPath(
        path,
        Paint()
          ..color = outline
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = weight,
      );
    }
  }

  static void _rounded(Canvas canvas, Rect box, double r, Color color) =>
      canvas.drawRRect(
        RRect.fromRectAndRadius(box, Radius.circular(r)),
        _fill(color),
      );

  static void _ground(
    Canvas canvas,
    double width,
    double height,
    double y, [
    Color color = const Color(0xFFFFFFFF),
  ]) {
    canvas.drawOval(
      Rect.fromCenter(center: Offset(0, y), width: width, height: height),
      _fill(_detail(color, _shadow)),
    );
  }

  static void _cottage(Canvas canvas, Color roof) {
    final dark = _tint(roof, _ink, 0.39);
    _shape(canvas, _detail(roof, _warmShade), const [
      Offset(0.49, -0.25),
      Offset(0.91, -0.40),
      Offset(0.91, 0.43),
      Offset(0.49, 0.68),
    ], outline: dark);
    _shape(canvas, _detail(roof, _cream), const [
      Offset(-0.76, -0.21),
      Offset(0.49, -0.25),
      Offset(0.49, 0.68),
      Offset(-0.76, 0.68),
    ], outline: dark);
    _shape(canvas, _tint(roof, _ink, 0.22), const [
      Offset(-0.12, -0.94),
      Offset(0.35, -1.10),
      Offset(1.01, -0.33),
      Offset(0.55, -0.14),
    ], outline: dark);
    _shape(canvas, roof, const [
      Offset(-0.89, -0.18),
      Offset(-0.12, -0.94),
      Offset(0.55, -0.14),
    ], outline: dark);
    _rounded(canvas, const Rect.fromLTWH(-0.25, 0.16, 0.30, 0.53), 0.05, dark);
    _rounded(canvas, const Rect.fromLTWH(-0.64, 0.06, 0.20, 0.23), 0.04, dark);
  }

  static void settlement(Canvas canvas, Offset c, double s, Color color) {
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.scale(s, s);
    _ground(canvas, 2.10, 0.40, 0.67, color);
    _cottage(canvas, color);
    canvas.restore();
  }

  static void city(Canvas canvas, Offset c, double s, Color color) {
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.scale(s, s);
    final dark = _tint(color, _ink, 0.39);
    _ground(canvas, 2.75, 0.46, 0.67, color);
    // A lower hall and a tall square tower distinguish cities at a glance.
    canvas.save();
    canvas.translate(-0.47, 0.10);
    canvas.scale(0.88, 0.88);
    _cottage(canvas, color);
    canvas.restore();
    _shape(canvas, _detail(color, _warmShade), const [
      Offset(0.83, -0.63),
      Offset(1.16, -0.78),
      Offset(1.16, 0.42),
      Offset(0.83, 0.68),
    ], outline: dark);
    _shape(canvas, _detail(color, _cream), const [
      Offset(0.12, -0.66),
      Offset(0.83, -0.63),
      Offset(0.83, 0.68),
      Offset(0.12, 0.68),
    ], outline: dark);
    _shape(canvas, _tint(color, _ink, 0.23), const [
      Offset(0.08, -0.79),
      Offset(0.41, -0.99),
      Offset(1.20, -0.94),
      Offset(0.87, -0.72),
    ], outline: dark);
    _shape(canvas, color, const [
      Offset(0.04, -0.62),
      Offset(0.04, -0.91),
      Offset(0.24, -0.91),
      Offset(0.24, -0.77),
      Offset(0.37, -0.77),
      Offset(0.37, -0.90),
      Offset(0.58, -0.90),
      Offset(0.58, -0.76),
      Offset(0.72, -0.76),
      Offset(0.72, -0.89),
      Offset(0.91, -0.89),
      Offset(0.91, -0.60),
    ], outline: dark);
    _rounded(canvas, const Rect.fromLTWH(0.41, -0.41, 0.16, 0.24), 0.04, dark);
    _rounded(canvas, const Rect.fromLTWH(0.35, 0.23, 0.29, 0.45), 0.05, dark);
    canvas.restore();
  }

  static void road(
    Canvas canvas,
    Offset from,
    Offset to,
    double width,
    Color color,
  ) {
    Paint stripe(Color c, double w) => Paint()
      ..color = c
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      from + Offset(0, width * 0.19),
      to + Offset(0, width * 0.19),
      stripe(_detail(color, _shadow), width * 1.50),
    );
    canvas.drawLine(from, to, stripe(_tint(color, _ink, 0.47), width * 1.37));
    canvas.drawLine(from, to, stripe(color, width * 0.91));
    canvas.drawLine(
      from - Offset(0, width * 0.15),
      to - Offset(0, width * 0.15),
      stripe(_tint(color, _cream, 0.32), width * 0.25),
    );
  }

  static void ship(
    Canvas canvas,
    Offset c,
    double angle,
    double s,
    Color color,
    Color sail,
  ) {
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(angle);
    canvas.scale(s, s);
    final dark = _tint(color, _ink, 0.47);
    final hull = const [
      Offset(-1.23, -0.23),
      Offset(-0.75, -0.43),
      Offset(0.62, -0.43),
      Offset(1.35, 0),
      Offset(0.63, 0.43),
      Offset(-0.75, 0.43),
      Offset(-1.23, 0.23),
    ];
    canvas.save();
    canvas.translate(0, 0.12);
    _shape(canvas, _detail(color, _shadow), hull);
    canvas.restore();
    _shape(canvas, color, hull, outline: dark, weight: 0.11);
    _shape(canvas, _detail(color, _cream), const [
      Offset(-0.96, -0.15),
      Offset(-0.65, -0.26),
      Offset(0.59, -0.26),
      Offset(1.02, 0),
      Offset(0.59, 0.26),
      Offset(-0.65, 0.26),
      Offset(-0.96, 0.15),
    ]);
    _rounded(canvas, const Rect.fromLTWH(-0.14, -0.49, 0.18, 0.95), 0.04, dark);
    _shape(canvas, sail.withValues(alpha: sail.a * color.a), const [
      Offset(-0.10, -0.69),
      Offset(0.56, -0.03),
      Offset(-0.10, 0.38),
    ], outline: dark);
    canvas.restore();
  }

  static void knight(
    Canvas canvas,
    Offset c,
    double s,
    Color color, {
    required int level,
    required bool active,
  }) {
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.scale(s, s);
    _ground(canvas, 1.60, 0.42, 0.73, color);
    const crest = [
      Offset(-0.82, -0.68),
      Offset(0.82, -0.68),
      Offset(0.75, 0.30),
      Offset(0.38, 0.67),
      Offset(0, 0.88),
      Offset(-0.38, 0.67),
      Offset(-0.75, 0.30),
    ];
    final dark = _tint(color, _ink, 0.48);
    final trim = _detail(color, active ? _cream : const Color(0xFFB7B3A0));
    _shape(
      canvas,
      active ? color : _tint(color, _warmShade, 0.40),
      crest,
      outline: dark,
      weight: 0.15,
    );
    final count = level.clamp(1, 3);
    for (var i = 0; i < count; i++) {
      final x = (i - (count - 1) / 2) * 0.31;
      _shape(canvas, trim, [
        Offset(x, -0.38),
        Offset(x + 0.12, -0.08),
        Offset(x, 0.22),
        Offset(x - 0.12, -0.08),
      ]);
    }
    canvas.restore();
  }

  static void wall(Canvas canvas, Offset c, double s) {
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.scale(s, s);
    _rounded(canvas, const Rect.fromLTWH(-1.55, 0.22, 3.10, 0.70), 0.12, _ink);
    _rounded(
      canvas,
      const Rect.fromLTWH(-1.44, 0.30, 2.88, 0.52),
      0.07,
      const Color(0xFFB5A583),
    );
    for (final x in const [-0.99, -0.35, 0.35, 0.99]) {
      _rounded(
        canvas,
        Rect.fromLTWH(x - 0.08, 0.29, 0.16, 0.27),
        0.03,
        const Color(0xFF796F58),
      );
    }
    canvas.restore();
  }

  static void robber(
    Canvas canvas,
    Offset c,
    double unit, {
    double squash = 1,
  }) {
    canvas.save();
    canvas.translate(c.dx, c.dy + unit * 0.20);
    // Anchor the figure's feet while preserving the existing landing squash.
    canvas.scale(unit / squash, unit * squash);
    _ground(canvas, 0.41, 0.13, 0);
    _shape(
      canvas,
      _ink,
      const [
        Offset(-0.18, -0.01),
        Offset(-0.13, -0.25),
        Offset(-0.08, -0.33),
        Offset(0.08, -0.33),
        Offset(0.13, -0.25),
        Offset(0.18, -0.01),
      ],
      outline: const Color(0xFFF4DAA3),
      weight: 0.032,
    );
    _shape(canvas, const Color(0xFF415154), const [
      Offset(0, -0.32),
      Offset(0.08, -0.32),
      Offset(0.13, -0.25),
      Offset(0.17, -0.02),
      Offset(0.06, -0.02),
    ]);
    _shape(
      canvas,
      _ink,
      const [
        Offset(0.01, -0.51),
        Offset(0.12, -0.42),
        Offset(0.11, -0.30),
        Offset(-0.10, -0.30),
        Offset(-0.11, -0.40),
      ],
      outline: const Color(0xFFF4DAA3),
      weight: 0.025,
    );
    _rounded(
      canvas,
      const Rect.fromLTWH(-0.063, -0.389, 0.126, 0.045),
      0.016,
      const Color(0xFFF4DAA3),
    );
    canvas.restore();
  }
}
