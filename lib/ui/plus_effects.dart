import 'dart:math';

import 'package:flutter/material.dart';

import 'i18n.dart';

/// Picture effects Plus players choose from. Each id is sent to the other
/// phones with the player's picture, so everyone sees the same effect.
class PlusEffect {
  final String id;
  final String nameEn, nameNo;
  const PlusEffect(this.id, this.nameEn, this.nameNo);

  String get name => tr(nameEn, nameNo);

  static const fallback = 'orbit';

  static const all = <PlusEffect>[
    PlusEffect('orbit', 'Orbiting stars', 'Stjerner i bane'),
    PlusEffect('rainbow', 'Rainbow ring', 'Regnbuering'),
    PlusEffect('halo', 'Golden halo', 'Gyllen glorie'),
    PlusEffect('aurora', 'Northern lights', 'Nordlys'),
    PlusEffect('embers', 'Hearth embers', 'Glør'),
    PlusEffect('holo', 'Holo foil', 'Hologram'),
    PlusEffect('crown', 'Island crown', 'Øykrone'),
    PlusEffect('waves', 'Sea ripples', 'Bølgeringer'),
  ];

  static bool known(String id) => all.any((e) => e.id == id);
}

/// A Plus player's picture with their effect: parts drawn behind the picture
/// (glows, rays, ripples) and parts on top (rings, stars, sparks, shine).
class PlusAura extends StatefulWidget {
  final double size;
  final String effect;
  final Widget child;
  const PlusAura({super.key, required this.size, required this.effect, required this.child});

  @override
  State<PlusAura> createState() => _PlusAuraState();
}

class _PlusAuraState extends State<PlusAura> with SingleTickerProviderStateMixin {
  // One long loop; effects use the elapsed seconds.
  late final AnimationController _a = AnimationController(vsync: this, duration: const Duration(seconds: 60))..repeat();

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final id = PlusEffect.known(widget.effect) ? widget.effect : PlusEffect.fallback;
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _a,
        builder: (context, child) {
          final t = still ? 1.3 : _a.value * 60;
          return CustomPaint(
            painter: _AuraPainter(id, t, behind: true),
            foregroundPainter: _AuraPainter(id, t, behind: false),
            child: child,
          );
        },
        child: widget.child,
      ),
    );
  }
}

class _AuraPainter extends CustomPainter {
  final String id;
  final double t;
  final bool behind;
  _AuraPainter(this.id, this.t, {required this.behind});

  static const _tau = 2 * pi;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    switch (id) {
      case 'rainbow':
        if (!behind) _rainbow(canvas, c, r);
      case 'halo':
        behind ? _haloBehind(canvas, c, r) : _rim(canvas, c, r, const Color(0xFFF2B630), max(1.5, r * 0.07));
      case 'aurora':
        behind ? _auroraBehind(canvas, c, r) : _rim(canvas, c, r, const Color(0xD9B4FFDC), max(1.0, r * 0.05));
      case 'embers':
        behind ? _embersBehind(canvas, c, r) : _embersFront(canvas, c, r);
      case 'holo':
        if (!behind) _holo(canvas, c, r);
      case 'crown':
        if (!behind) _crown(canvas, c, r);
      case 'waves':
        behind ? _wavesBehind(canvas, c, r) : _wavesFront(canvas, c, r);
      default:
        if (!behind) _orbit(canvas, c, r);
    }
  }

  void _rim(Canvas canvas, Offset c, double r, Color color, double w) => canvas.drawCircle(
      c,
      r - w / 2,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w
        ..color = color);

  void _star(Canvas canvas, Offset p, double k, double alpha, [Color color = Colors.white]) {
    if (k <= 0) return;
    final path = Path()
      ..moveTo(p.dx, p.dy - k)
      ..quadraticBezierTo(p.dx, p.dy, p.dx + k, p.dy)
      ..quadraticBezierTo(p.dx, p.dy, p.dx, p.dy + k)
      ..quadraticBezierTo(p.dx, p.dy, p.dx - k, p.dy)
      ..quadraticBezierTo(p.dx, p.dy, p.dx, p.dy - k);
    canvas.drawPath(path, Paint()..color = color.withValues(alpha: alpha.clamp(0.0, 1.0)));
  }

  void _rainbow(Canvas canvas, Offset c, double r) {
    final w = max(2.0, r * 0.12);
    canvas.drawCircle(
        c,
        r - w / 2,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w
          ..shader = SweepGradient(
            transform: GradientRotation(t * _tau / 4),
            colors: const [Color(0xFFFFD54F), Color(0xFFFF6FD8), Color(0xFF7C4DFF), Color(0xFF40C4FF), Color(0xFF69F0AE), Color(0xFFFFD54F)],
          ).createShader(Rect.fromCircle(center: c, radius: r)));
    for (var i = 0; i < 3; i++) {
      final a = (t / 4 + i / 3) * _tau;
      final tw = (sin((t * 0.75 + i * 0.37) * _tau) + 1) / 2;
      _star(canvas, c + Offset(cos(a), sin(a)) * r * 0.98, r * 0.16 * (0.5 + tw * 0.7), 0.6 + tw * 0.4);
    }
  }

  void _orbit(Canvas canvas, Offset c, double r) {
    _rim(canvas, c, r, Colors.white.withValues(alpha: 0.55), max(1.0, r * 0.04));
    const tracks = [(1.18, 3, 0.5, 0.35), (1.36, 2, -0.33, -0.5)];
    for (final (rr, n, speed, tilt) in tracks) {
      for (var i = 0; i < n; i++) {
        for (var k = 6; k >= 0; k--) {
          final a = (t * speed + i / n) * _tau - k * 0.07 * speed.sign;
          final p = c + Offset(cos(a) * r * rr, sin(a) * r * rr * (1 - tilt.abs() * 0.35));
          if (k == 0) {
            _star(canvas, p, r * 0.17, 1);
          } else {
            canvas.drawCircle(p, r * 0.05 * (1 - k / 8), Paint()..color = const Color(0xFFBEE1FF).withValues(alpha: 0.45 * (1 - k / 7)));
          }
        }
      }
    }
  }

  void _haloBehind(Canvas canvas, Offset c, double r) {
    final breathe = 0.5 + 0.5 * sin(t * 2);
    canvas.drawCircle(
        c,
        r * 1.6,
        Paint()
          ..shader = RadialGradient(colors: [
            const Color(0xFFFFC850).withValues(alpha: 0.55 + 0.25 * breathe),
            const Color(0x00FFC850),
          ], stops: const [0.5, 1]).createShader(Rect.fromCircle(center: c, radius: r * 1.6)));
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(t * 0.25);
    for (var i = 0; i < 12; i++) {
      canvas.rotate(_tau / 12);
      final tip = r * (1.45 + 0.1 * sin(t * 3 + i));
      final ray = Path()
        ..moveTo(-r * 0.09, r * 0.95)
        ..lineTo(0, tip)
        ..lineTo(r * 0.09, r * 0.95)
        ..close();
      canvas.drawPath(
          ray,
          Paint()
            ..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xD9FFE68C), Color(0x00FFE68C)])
                .createShader(Rect.fromLTRB(-r * 0.1, r * 0.95, r * 0.1, tip)));
    }
    canvas.restore();
  }

  void _auroraBehind(Canvas canvas, Offset c, double r) {
    for (var layer = 0; layer < 3; layer++) {
      final path = Path();
      for (var a = 0.0; a <= _tau + 0.01; a += 0.06) {
        final wob = r * (1.12 + layer * 0.12 + 0.06 * sin(a * 5 + t * (1.4 + layer)));
        final p = c + Offset(cos(a), sin(a)) * wob;
        a == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = r * (0.22 - layer * 0.05)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, max(1.0, r * 0.06))
            ..shader = SweepGradient(
              transform: GradientRotation(t * (0.15 + layer * 0.07) * (layer.isOdd ? -1 : 1) * _tau / 4),
              colors: const [Color(0x0069F0AE), Color(0xBF69F0AE), Color(0x007C4DFF), Color(0xB37C4DFF), Color(0x9940C4FF), Color(0x0069F0AE)],
              stops: const [0, 0.2, 0.45, 0.6, 0.85, 1],
            ).createShader(Rect.fromCircle(center: c, radius: r * 1.5)));
    }
  }

  void _embersBehind(Canvas canvas, Offset c, double r) {
    final at = c + Offset(0, r * 0.6);
    canvas.drawCircle(
        at,
        r * 1.4,
        Paint()
          ..shader = const RadialGradient(colors: [Color(0x73FF7828), Color(0x00FF7828)], stops: [0.15, 1])
              .createShader(Rect.fromCircle(center: at, radius: r * 1.4)));
  }

  void _embersFront(Canvas canvas, Offset c, double r) {
    _rim(canvas, c, r, const Color(0xFFFF9A3C), max(1.5, r * 0.07));
    for (var i = 0; i < 26; i++) {
      final seed = i * 97.13;
      final life = (t * 0.45 + seed) % 1;
      final side = sin(seed * 12.9) * 0.9;
      final p = Offset(c.dx + side * r + sin(t * 2 + seed) * r * 0.12, c.dy + r * 0.95 - life * r * 1.9);
      final a = sin(life * pi);
      canvas.drawCircle(p, max(0.8, r * 0.05 * (1 - life * 0.6)),
          Paint()..color = Color.fromARGB((a * 255).round(), 255, (150 + 90 * (1 - life)).round(), 60));
    }
  }

  void _holo(Canvas canvas, Offset c, double r) {
    canvas.save();
    canvas.clipPath(Path()..addOval(Rect.fromCircle(center: c, radius: r)));
    final sweep = ((t * 0.35) % 1.6) - 0.3;
    final x0 = c.dx - r + sweep * r * 2.5;
    canvas.drawRect(
        Rect.fromCircle(center: c, radius: r),
        Paint()
          ..blendMode = BlendMode.screen
          ..shader = const LinearGradient(colors: [
            Color(0x00FFFFFF),
            Color(0x73FF6FD8),
            Color(0xBFFFFFFF),
            Color(0x7340C4FF),
            Color(0x00FFFFFF),
          ], stops: [0, 0.35, 0.5, 0.65, 1])
              .createShader(Rect.fromPoints(Offset(x0 - r * 0.6, c.dy - r), Offset(x0 + r * 0.6, c.dy + r))));
    canvas.restore();
    final w = max(2.0, r * 0.09);
    canvas.drawCircle(
        c,
        r - w / 2,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w
          ..shader = SweepGradient(
            transform: GradientRotation(-t * 0.5),
            colors: const [Color(0xFFFF6FD8), Color(0xFFFFD54F), Color(0xFF69F0AE), Color(0xFF40C4FF), Color(0xFFB388FF), Color(0xFFFF6FD8)],
          ).createShader(Rect.fromCircle(center: c, radius: r)));
  }

  void _crown(Canvas canvas, Offset c, double r) {
    _rim(canvas, c, r, const Color(0xFFF2B630), max(1.5, r * 0.08));
    final bob = sin(t * 2.2) * r * 0.05;
    final w = r * 0.85, h = r * 0.48;
    final at = Offset(c.dx, c.dy - r * 1.02 + bob);
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.rotate(sin(t * 1.1) * 0.06);
    final crown = Path()
      ..moveTo(-w / 2, h * 0.25)
      ..lineTo(-w / 2, -h * 0.35)
      ..lineTo(-w / 4, -h * 0.02)
      ..lineTo(0, -h * 0.6)
      ..lineTo(w / 4, -h * 0.02)
      ..lineTo(w / 2, -h * 0.35)
      ..lineTo(w / 2, h * 0.25)
      ..close();
    canvas.drawPath(
        crown,
        Paint()
          ..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFF3B0), Color(0xFFF2B630), Color(0xFFB77D0A)])
              .createShader(Rect.fromLTRB(-w / 2, -h * 0.6, w / 2, h * 0.25)));
    canvas.drawPath(
        crown,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = max(1.0, r * 0.03)
          ..color = const Color(0xFF7A5200));
    canvas.drawCircle(Offset(0, h * 0.08), r * 0.07, Paint()..color = const Color(0xFFE0443E));
    canvas.restore();
    final glint = (t * 0.6) % 1;
    if (glint < 0.25) _star(canvas, at + Offset(w * 0.32, -h * 0.3), r * 0.14 * sin(glint / 0.25 * pi), 1);
  }

  void _wavesBehind(Canvas canvas, Offset c, double r) {
    for (var i = 0; i < 3; i++) {
      final k = (t * 0.4 + i / 3) % 1;
      canvas.drawCircle(
          c,
          r * (1.02 + k * 0.6),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = max(1.0, r * 0.06 * (1 - k * 0.5))
            ..color = const Color(0xFFA0DCFF).withValues(alpha: 0.7 * (1 - k)));
    }
  }

  void _wavesFront(Canvas canvas, Offset c, double r) {
    final path = Path();
    for (var a = 0.0; a <= _tau + 0.01; a += 0.05) {
      final rr = r * (1 + 0.035 * sin(a * 9 - t * 3));
      final p = c + Offset(cos(a), sin(a)) * rr;
      a == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = max(1.5, r * 0.07)
          ..color = const Color(0xFFF4FBFF));
  }

  @override
  bool shouldRepaint(_AuraPainter old) => old.t != t || old.id != id;
}
