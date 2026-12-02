part of 'board_view.dart';

/// Draws the controller's board animations on top of the board: a burst
/// where something is built, a shockwave where the robber lands, a card
/// flying out of a robbed hex, and points rising from where they were won.
class _EffectsPainter extends CustomPainter {
  final GameController c;
  final _BoardGeometry geo;

  _EffectsPainter(this.c, this.geo, Listenable tick) : super(repaint: tick);

  double get u => geo.scale;

  Color _color(int p) => p >= 0 && p < c.pieceColors.length ? c.pieceColors[p] : Palette.gold;

  Offset? _at(BoardEffect e) {
    if (e.vertex != null) return geo.vertex(e.vertex!);
    if (e.edge != null) {
      final m = geo.edgeMid(e.edge!);
      return geo.toScreen(m.dx, m.dy);
    }
    if (e.hex != null) return geo.hexCenter(e.hex!);
    return null;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final now = DateTime.now();
    for (final e in c.effects) {
      final t = e.progress(now);
      if (t < 0 || t >= 1) continue;
      switch (e.kind) {
        case EffectKind.build:
          final at = _at(e);
          if (at == null) break;
          final seed = e.vertex ?? (e.edge ?? 0) + 1000;
          if (e.piece == null) {
            _build(canvas, at, t, _color(e.player), seed);
          } else if (t < BoardEffect.landing) {
            _falling(canvas, e, at, t / BoardEffect.landing, _color(e.player));
          } else {
            final k = (t - BoardEffect.landing) / (1 - BoardEffect.landing);
            _dust(canvas, at, k, e.piece!, seed);
            _build(canvas, at, k, _color(e.player), seed);
          }
        case EffectKind.robber:
          if (e.hex == null) break;
          if (e.amount == 1 && _BoardPainter._usesPaintedRobber) {
            if (e.fromHex != null && t < BoardEffect.landing) {
              _sailingPirate(canvas, e.fromHex!, e.hex!, t / BoardEffect.landing);
            } else {
              final k = e.fromHex == null ? t : (t - BoardEffect.landing) / (1 - BoardEffect.landing);
              _pirateArrival(canvas, geo.hexCenter(e.hex!), k);
            }
          } else if (e.fromHex != null && e.amount == 0) {
            if (t < BoardEffect.landing) {
              _hop(canvas, e.fromHex!, e.hex!, t / BoardEffect.landing);
            } else {
              _robber(canvas, e.hex!, (t - BoardEffect.landing) / (1 - BoardEffect.landing),
                  painted: _BoardPainter._usesPaintedRobber);
            }
          } else {
            _robber(canvas, e.hex!, t, painted: e.amount == 0 && _BoardPainter._usesPaintedRobber);
          }
        case EffectKind.roadGlow:
          _roadGlow(canvas, e.player, t);
        case EffectKind.steal:
          if (e.hex != null) _steal(canvas, geo.hexCenter(e.hex!), t, _color(e.player), _color(e.victim));
        case EffectKind.points:
          _points(canvas, _at(e), size, t, e.amount, _color(e.player));
        case EffectKind.hit:
          if (e.hex != null) _hit(canvas, e.hex!, t, blocked: e.amount == 1);
      }
    }
  }

  static double _out(double t) => 1 - pow(1 - t.clamp(0.0, 1.0), 3).toDouble();

  /// A piece on its way down: houses and cities drop from above and grow a
  /// shadow as they come; roads draw themselves from one end; ships drop
  /// into the water.
  void _falling(Canvas canvas, BoardEffect e, Offset at, double k, Color color) {
    final g = Curves.easeIn.transform(k);
    switch (e.piece!) {
      case PieceKind.road:
        final edge = c.game.board.edges[e.edge!];
        final a = geo.vertex(edge.a), b = geo.vertex(edge.b);
        final grow = Curves.easeOut.transform(k);
        final tip = Offset.lerp(a, b, grow)!;
        if (DetailedPieces.on) {
          DetailedPieces.roadGrowing(canvas, e.edge!, a, b, color, grow, style: PieceStyles.forPlayer(c, e.player));
        } else {
          PiecePainter.road(canvas, a, tip, u * 0.15, color);
        }
        canvas.drawCircle(tip, u * 0.12, Paint()..color = Colors.white.withValues(alpha: 0.7));
        return;
      case PieceKind.ship:
        final edge = c.game.board.edges[e.edge!];
        final a = geo.vertex(edge.a), b = geo.vertex(edge.b);
        canvas.drawOval(Rect.fromCenter(center: at, width: u * 0.5 * g, height: u * 0.18 * g),
            Paint()..color = Colors.black.withValues(alpha: 0.25 * g));
        if (DetailedPieces.on) {
          DetailedPieces.ship(canvas, at - Offset(0, u * 1.2 * (1 - g)), u * (1.3 - 0.3 * g), color,
              DateTime.now().millisecondsSinceEpoch / 1000.0, face: DetailedPieces.shipFace(a, b, e.edge!), seed: e.edge!);
        } else {
          PiecePainter.ship(canvas, at - Offset(0, u * 1.2 * (1 - g)), atan2(b.dy - a.dy, b.dx - a.dx), u * 0.28 * (1.3 - 0.3 * g), color);
        }
        return;
      default:
        canvas.drawOval(Rect.fromCenter(center: at + Offset(0, u * 0.12), width: u * 0.5 * g, height: u * 0.16 * g),
            Paint()..color = Colors.black.withValues(alpha: 0.3 * g));
        final p = at - Offset(0, u * 1.4 * (1 - g));
        final size = u * 0.2 * (1.35 - 0.35 * g);
        DetailedPieces.building(canvas, p, u, size, color, e.piece == PieceKind.city ? Building.city : Building.settlement,
            DateTime.now().millisecondsSinceEpoch / 1000.0,
            style: PieceStyles.forPlayer(c, e.player));
    }
  }

  /// A puff of dust where a piece lands (spray, for a ship).
  void _dust(Canvas canvas, Offset at, double k, PieceKind piece, int seed) {
    if (k > 0.6) return;
    final kk = k / 0.6;
    final rng = Random(seed);
    final water = piece == PieceKind.ship;
    for (var i = 0; i < 12; i++) {
      final dir = (i.isEven ? 1 : -1) * (0.4 + rng.nextDouble());
      final p = at + Offset(dir * u * 0.45 * _out(kk), u * 0.12 - u * (water ? 0.35 : 0.15) * sin(kk * pi) * rng.nextDouble());
      canvas.drawCircle(
        p,
        u * (0.04 + 0.05 * rng.nextDouble()) * (1 - kk * 0.5),
        Paint()..color = (water ? Colors.white : const Color(0xFFCBB48A)).withValues(alpha: 0.8 * (1 - kk)),
      );
    }
  }

  final _seaRoutes = <(int, int), List<int>>{};

  List<int> _seaRoute(int from, int to) => _seaRoutes.putIfAbsent((from, to), () {
    final board = c.game.board;
    final visits = <int>[from], prev = <int, int>{from: -1};
    for (var i = 0; i < visits.length; i++) {
      final at = visits[i];
      if (at == to) {
        final route = <int>[];
        for (var p = at; p >= 0; p = prev[p]!) {
          route.add(p);
        }
        return route.reversed.toList();
      }
      for (final next in board.hexes[at].neighbors) {
        if (prev.containsKey(next) || !board.hexes[next].isSea || c.game.fog.contains(next)) continue;
        prev[next] = at;
        visits.add(next);
      }
    }
    return const [];
  });

  void _sailingPirate(Canvas canvas, int from, int to, double k) {
    final now = DateTime.now().millisecondsSinceEpoch / 1000.0;
    final route = _seaRoute(from, to);
    if (route.length < 2 || !TileStyle.moving.value) {
      // Disconnected or unrevealed waters should never show a ship over land.
      final at = geo.hexCenter(k < 0.5 ? from : to);
      final f = (k * 2 - 1).abs();
      canvas.saveLayer(Rect.fromCenter(center: at, width: u * 1.6, height: u * 2),
          Paint()..color = Colors.white.withValues(alpha: f));
      _BoardPainter._paintedPirate(canvas, at, u, now);
      canvas.restore();
      return;
    }
    final p = Curves.easeInOut.transform(k) * (route.length - 1);
    final i = p.floor().clamp(0, route.length - 2).toInt();
    final a = geo.hexCenter(route[i]), b = geo.hexCenter(route[i + 1]);
    final at = Offset.lerp(a, b, p - i)!;
    // Same orientation as the settled marker: no last-frame sprite flip.
    _BoardPainter._paintedPirate(canvas, at, u, now);
  }

  void _pirateArrival(Canvas canvas, Offset at, double t) {
    if (!TileStyle.moving.value) return;
    final p = _out(t);
    final ripple = Rect.fromCenter(center: at + Offset(0, u * 0.17),
        width: u * (0.77 + p * 1.21), height: u * (0.35 + p * 0.22));
    canvas.drawOval(ripple, Paint()
      ..color = const Color(0xFFB5D9D6).withValues(alpha: 0.62 * (1 - t))
      ..style = PaintingStyle.stroke
      ..strokeWidth = u * 0.045 * (1 - t));
  }

  /// The robber jumping from its old hex to the new one in an arc.
  void _hop(Canvas canvas, int from, int to, double k) {
    if (_BoardPainter._usesPaintedRobber) {
      final a = _BoardPainter._robberAnchor(geo.hexCenter(from), u);
      final b = _BoardPainter._robberAnchor(geo.hexCenter(to), u);
      final ground = Offset.lerp(a, b, Curves.easeInOut.transform(k))!;
      final rise = sin(k * pi);
      _BoardPainter._paintedRobber(canvas, ground - Offset(0, rise * u * 1.3), ground, u, rise: rise);
      return;
    }
    final a = geo.hexCenter(from) + Offset(-u * 0.42, u * 0.12);
    final b = geo.hexCenter(to) + Offset(-u * 0.42, u * 0.12);
    final p = Offset.lerp(a, b, Curves.easeInOut.transform(k))!;
    final lift = sin(k * pi) * u * 1.3;
    canvas.drawOval(Rect.fromCenter(center: p + Offset(0, u * 0.2), width: u * 0.36 * (1 - 0.4 * sin(k * pi)), height: u * 0.1),
        Paint()..color = Colors.black.withValues(alpha: 0.3));
    _BoardPainter.robberFigure(canvas, p - Offset(0, lift), u, squash: 1 + 0.15 * sin(k * pi));
  }

  /// The roads of whoever takes Great Road glow gold, with light running
  /// along them.
  void _roadGlow(Canvas canvas, int player, double t) {
    final fade = t < 0.15 ? t / 0.15 : (t > 0.8 ? (1 - t) / 0.2 : 1.0);
    final glow = Paint()
      ..color = Palette.gold.withValues(alpha: 0.55 * fade * (0.7 + 0.3 * sin(t * pi * 8)))
      ..strokeWidth = u * 0.32
      ..strokeCap = StrokeCap.round
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.08);
    final b = c.game.board;
    var i = 0;
    for (final e in b.edges) {
      if (c.game.edgeOwner[e.id] != player) continue;
      final a = geo.vertex(e.a), z = geo.vertex(e.b);
      canvas.drawLine(a, z, glow);
      final k = (t * 3 + i * 0.17) % 1.0;
      canvas.drawCircle(Offset.lerp(a, z, k)!, u * 0.08, Paint()..color = Colors.white.withValues(alpha: 0.9 * fade));
      i++;
    }
  }

  /// A pop of light, two rings and sparks flying out in the builder's color.
  void _build(Canvas canvas, Offset at, double t, Color color, int seed) {
    final fade = 1 - t;
    // The flash.
    final pop = t < 0.25 ? Curves.easeOutBack.transform(t / 0.25) : 1.0;
    canvas.drawCircle(
      at,
      u * 0.42 * pop,
      Paint()
        ..shader = RadialGradient(colors: [
          Colors.white.withValues(alpha: 0.9 * fade),
          color.withValues(alpha: 0.55 * fade),
          color.withValues(alpha: 0),
        ]).createShader(Rect.fromCircle(center: at, radius: u * 0.42 * pop + 0.01)),
    );
    // Rings.
    canvas.drawCircle(
      at,
      u * (0.15 + 0.8 * _out(t)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = u * 0.09 * fade
        ..color = color.withValues(alpha: fade),
    );
    final t2 = ((t - 0.15) / 0.85).clamp(0.0, 1.0);
    if (t2 > 0) {
      canvas.drawCircle(
        at,
        u * (0.1 + 0.6 * _out(t2)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = u * 0.05 * (1 - t2)
          ..color = Palette.gold.withValues(alpha: 1 - t2),
      );
    }
    // Sparks.
    final rng = Random(seed);
    for (var i = 0; i < 12; i++) {
      final angle = i * pi / 6 + rng.nextDouble() * 0.4;
      final reach = u * (0.55 + rng.nextDouble() * 0.45) * _out(t);
      final p = at + Offset(cos(angle) * reach, sin(angle) * reach - u * 0.15 * t);
      _spark(canvas, p, u * 0.07 * fade, (i.isEven ? color : Palette.gold).withValues(alpha: fade));
    }
  }

  void _spark(Canvas canvas, Offset p, double r, Color color) {
    if (r <= 0) return;
    final path = Path()
      ..moveTo(p.dx, p.dy - r * 1.6)
      ..quadraticBezierTo(p.dx, p.dy, p.dx + r * 1.6, p.dy)
      ..quadraticBezierTo(p.dx, p.dy, p.dx, p.dy + r * 1.6)
      ..quadraticBezierTo(p.dx, p.dy, p.dx - r * 1.6, p.dy)
      ..quadraticBezierTo(p.dx, p.dy, p.dx, p.dy - r * 1.6)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  /// The hex flashes red, shockwaves roll out and dust flies up.
  void _robber(Canvas canvas, int hexId, double t, {bool painted = false}) {
    final hex = c.game.board.hexes[hexId];
    final at = geo.hexCenter(hexId);
    final fade = 1 - t;
    if (!painted) {
      // Classic landing flashes cover the hex; the painted number should
      // instead stay readable beneath the smaller edge and dust effects.
      final flash = fade * (0.5 + 0.5 * cos(t * pi * 4)).abs();
      canvas.drawPath(geo.hexPath(hex, 0.97),
          Paint()..color = const Color(0xFFD32F2F).withValues(alpha: 0.5 * flash));
    }
    canvas.drawPath(
      geo.hexPath(hex, 0.97),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = u * (painted ? 0.045 : 0.08) * fade
        ..color = (painted ? const Color(0xFFC59055) : const Color(0xFFB71C1C)).withValues(alpha: fade),
    );
    // Shockwaves.
    for (var i = 0; i < 3; i++) {
      final ti = ((t - i * 0.14) / 0.7).clamp(0.0, 1.0);
      if (ti <= 0 || ti >= 1) continue;
      canvas.drawCircle(
        at,
        u * (0.35 + 1.25 * _out(ti)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = u * 0.07 * (1 - ti)
          ..color = Colors.black.withValues(alpha: 0.55 * (1 - ti)),
      );
    }
    // Dust kicked up around the robber's feet.
    final rng = Random(hexId);
    for (var i = 0; i < 16; i++) {
      final angle = rng.nextDouble() * 2 * pi;
      final reach = u * (0.3 + rng.nextDouble() * 0.6) * _out(t);
      final lift = u * 0.35 * sin(t * pi) * rng.nextDouble();
      final p = at + Offset(cos(angle) * reach, sin(angle) * reach * 0.5 - lift + u * 0.15);
      canvas.drawCircle(p, u * (0.05 + rng.nextDouble() * 0.06) * fade,
          Paint()..color = const Color(0xFF6D5D4B).withValues(alpha: 0.7 * fade));
    }
  }

  /// A card flies up out of the robbed hex, spinning, toward the thief.
  void _steal(Canvas canvas, Offset at, double t, Color thief, Color victim) {
    final rise = _out(t);
    final p = at + Offset(u * 0.3 * sin(t * pi), -u * (0.2 + 1.3 * rise));
    final alpha = t > 0.75 ? (1 - t) / 0.25 : 1.0;
    final scale = t < 0.2 ? Curves.easeOutBack.transform(t / 0.2) : 1.0;
    // A trail in the victim's color.
    for (var i = 1; i <= 4; i++) {
      final tt = (t - i * 0.04).clamp(0.0, 1.0);
      final q = at + Offset(u * 0.3 * sin(tt * pi), -u * (0.2 + 1.3 * _out(tt)));
      canvas.drawCircle(q, u * 0.08 * (1 - i / 5) * alpha, Paint()..color = victim.withValues(alpha: 0.5 * alpha));
    }
    canvas.save();
    canvas.translate(p.dx, p.dy);
    canvas.rotate(sin(t * pi * 3) * 0.5);
    canvas.scale(scale);
    final card = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset.zero, width: u * 0.42, height: u * 0.58), Radius.circular(u * 0.07));
    canvas.drawRRect(card.shift(Offset(u * 0.03, u * 0.04)), Paint()..color = Colors.black.withValues(alpha: 0.25 * alpha));
    final paintedCard = PaintedSkin.drawCardBack(canvas, card, alpha);
    if (!paintedCard) canvas.drawRRect(card, Paint()..color = Palette.oceanBottom.withValues(alpha: alpha));
    canvas.drawRRect(
      card,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = u * 0.05
        ..color = thief.withValues(alpha: alpha),
    );
    if (!paintedCard) {
      PiecePainter.text(canvas, '?', Offset.zero,
          TextStyle(fontSize: u * 0.36, fontWeight: FontWeight.w900, color: Colors.white.withValues(alpha: alpha)));
    }
    canvas.restore();
  }

  /// "+1 ★" rising in the player's color, with a burst of little stars.
  void _points(Canvas canvas, Offset? from, Size size, double t, int amount, Color color) {
    final big = from == null; // awards: from the middle of the board, larger
    final base = from ?? size.center(Offset.zero);
    final k = big ? 1.5 : 1.0;
    final p = base - Offset(0, u * (0.45 + 1.0 * _out(t)) * k);
    final alpha = t > 0.72 ? (1 - t) / 0.28 : 1.0;
    final scale = (t < 0.18 ? Curves.easeOutBack.transform(t / 0.18) : 1.0) * k;
    final good = amount > 0;
    final fill = good ? color : const Color(0xFF616161);

    // Burst of stars at the start.
    if (t < 0.45) {
      final bt = t / 0.45;
      for (var i = 0; i < 8; i++) {
        final a = i * pi / 4 + 0.3;
        final q = p + Offset(cos(a), sin(a)) * u * 0.55 * k * _out(bt);
        _spark(canvas, q, u * 0.06 * k * (1 - bt), Palette.gold.withValues(alpha: 1 - bt));
      }
    }

    canvas.save();
    canvas.translate(p.dx, p.dy);
    canvas.scale(scale);
    final label = '${good ? '+' : '−'}${amount.abs()}';
    final tp = TextPainter(
      text: TextSpan(
          text: label,
          style: TextStyle(fontSize: u * 0.34, fontWeight: FontWeight.w900, color: Palette.onColor(fill).withValues(alpha: alpha))),
      textDirection: TextDirection.ltr,
    )..layout();
    final star = u * 0.3;
    final w = tp.width + star + u * 0.32, h = max(tp.height, star) + u * 0.14;
    final pill = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: w, height: h), Radius.circular(h / 2));
    canvas.drawRRect(pill.shift(Offset(0, u * 0.04)), Paint()..color = Colors.black.withValues(alpha: 0.3 * alpha));
    canvas.drawRRect(pill, Paint()..color = fill.withValues(alpha: alpha));
    canvas.drawRRect(
      pill,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = u * 0.045
        ..color = (good ? Palette.gold : Colors.white).withValues(alpha: alpha),
    );
    final left = -w / 2 + u * 0.12;
    tp.paint(canvas, Offset(left, -tp.height / 2));
    PiecePainter.icon(canvas, good ? Icons.star : Icons.star_border, Offset(left + tp.width + star / 2 + u * 0.04, 0), star,
        (good ? Palette.gold : Colors.white).withValues(alpha: alpha));
    canvas.restore();
  }

  /// A number the dice hit: the hex glows, the token jumps and rings of
  /// light spread out. Under the robber it shakes red instead.
  void _hit(Canvas canvas, int hexId, double t, {required bool blocked}) {
    final hex = c.game.board.hexes[hexId];
    final n = hex.number;
    if (n == null) return;
    final fade = 1 - t;
    final glow = blocked ? const Color(0xFFD32F2F) : Palette.gold;
    canvas.drawPath(geo.hexPath(hex, 0.95), Paint()..color = glow.withValues(alpha: 0.4 * fade * (0.6 + 0.4 * cos(t * pi * 6))));

    var at = geo.hexCenter(hexId) + Offset(0, u * 0.08);
    if (blocked) at += Offset(sin(t * pi * 16) * u * 0.05 * fade, 0);
    final r = u * 0.3;

    if (!blocked) {
      // Rings and rays of light.
      for (var i = 0; i < 2; i++) {
        final ti = ((t - i * 0.15) / 0.7).clamp(0.0, 1.0);
        if (ti <= 0 || ti >= 1) continue;
        canvas.drawCircle(
          at,
          r * (1 + 2.6 * _out(ti)),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = u * 0.06 * (1 - ti)
            ..color = Palette.gold.withValues(alpha: 1 - ti),
        );
      }
      if (t < 0.7) {
        final k = t / 0.7;
        final rays = Paint()
          ..strokeWidth = u * 0.035 * (1 - k)
          ..strokeCap = StrokeCap.round
          ..color = Colors.white.withValues(alpha: 1 - k);
        for (var i = 0; i < 10; i++) {
          final a = i * pi / 5 + t * 1.5;
          final dir = Offset(cos(a), sin(a));
          canvas.drawLine(at + dir * r * (1.2 + 0.6 * k), at + dir * r * (1.6 + 1.4 * k), rays);
        }
      }
    }

    // The token itself jumps up big and settles back.
    final jump = t < 0.4 ? sin(t / 0.4 * pi) : 0.0;
    final s = 1 + 0.65 * jump;
    final lift = Offset(0, -u * 0.18 * jump);
    final c0 = at + lift;
    if (jump > 0 || blocked) {
      canvas.drawCircle(c0 + Offset(0, u * 0.04), r * s, Paint()..color = Colors.black.withValues(alpha: 0.3));
      canvas.drawCircle(c0, r * s, Paint()..color = Palette.token);
      canvas.drawCircle(
        c0,
        r * s,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = u * 0.05
          ..color = blocked ? const Color(0xFFD32F2F) : Palette.gold,
      );
      final red = n == 6 || n == 8;
      PiecePainter.text(canvas, '$n', c0,
          TextStyle(fontSize: u * (red ? 0.32 : 0.28) * s, fontWeight: FontWeight.w900, color: red ? Palette.tokenRed : Palette.ink));
    }
    if (blocked) {
      final x = Paint()
        ..strokeWidth = u * 0.06
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFFD32F2F).withValues(alpha: fade);
      final d = r * 0.75;
      canvas.drawLine(c0 + Offset(-d, -d), c0 + Offset(d, d), x);
      canvas.drawLine(c0 + Offset(d, -d), c0 + Offset(-d, d), x);
    }
  }

  @override
  bool shouldRepaint(_EffectsPainter old) => true;
}
