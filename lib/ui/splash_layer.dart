import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../engine/events.dart';
import 'cards.dart';
import 'game_controller.dart';
import 'palette.dart';
import 'panels.dart';
import 'i18n.dart';

/// Shows the controller's big announcements one at a time over the board:
/// awards, steals and "hurry up". Each pops in, stays a few seconds and can be
/// tapped away.
class SplashLayer extends StatefulWidget {
  final GameController controller;
  const SplashLayer({super.key, required this.controller});

  @override
  State<SplashLayer> createState() => _SplashLayerState();
}

class _SplashLayerState extends State<SplashLayer> {
  Splash? _shown;
  Timer? _timer;

  GameController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    c.addListener(_onChange);
    _show(c.splash);
  }

  @override
  void dispose() {
    c.removeListener(_onChange);
    _timer?.cancel();
    super.dispose();
  }

  void _onChange() {
    final next = c.splash;
    if (identical(next, _shown) || !mounted) return;
    setState(() => _show(next));
  }

  void _show(Splash? next) {
    _shown = next;
    _timer?.cancel();
    if (next != null) {
      final stay = next is HurrySplash || next is BlockedSplash || next is BarbarianSplash ? 4 : 3;
      _timer = Timer(Duration(seconds: stay), c.dismissSplash);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _shown;
    return IgnorePointer(
      ignoring: s == null,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 280),
        switchInCurve: Curves.elasticOut,
        switchOutCurve: Curves.easeIn,
        transitionBuilder: (child, anim) => FadeTransition(
          opacity: anim,
          child: ScaleTransition(scale: Tween(begin: 0.6, end: 1.0).animate(anim), child: child),
        ),
        child: s == null
            ? const SizedBox.expand(key: ValueKey('none'))
            : GestureDetector(
                key: ObjectKey(s),
                behavior: HitTestBehavior.opaque,
                onTap: c.dismissSplash,
                child: Container(
                  color: Colors.black38,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.all(20),
                  child: switch (s) {
                    final AwardSplash a => _award(a),
                    final StealSplash t => _steal(t),
                    final HurrySplash h => _hurry(h),
                    final IslandSplash i => _island(i),
                    final BlockedSplash b => _blocked(b),
                    final BarbarianSplash b => _barbarians(b),
                    final MetropolisSplash m => _metropolis(m),
                  },
                ),
              ),
      ),
    );
  }

  Widget _card({required Color color, required List<Widget> children}) => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Material(
          color: color,
          elevation: 16,
          borderRadius: BorderRadius.circular(22),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ...children,
              const SizedBox(height: 12),
              Text(tr('Tap to close', 'Trykk for å lukke'), style: TextStyle(color: Palette.ink.withValues(alpha: 0.5), fontSize: 12)),
            ]),
          ),
        ),
      );

  Widget _big(String text, {Color color = Palette.ink, double size = 26}) => Text(text,
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: size, fontWeight: FontWeight.w900, color: color, height: 1.15));

  Widget _award(AwardSplash s) {
    final you = c.isNetworked && s.player == c.localSeat;
    final name = c.nameOf(s.player);
    final (icon, title, label) = switch (s.award) {
      Award.longestRoad => (GameIcons.road, tr('GREAT ROAD!', 'STORVEIEN!'), tr('Great Road', 'Storveien')),
      Award.largestArmy => (GameIcons.knight, tr('MIGHTIEST ARMY!', 'MEKTIGSTE HÆR!'), tr('Mightiest Army', 'Mektigste hær')),
      Award.harbormaster => (Icons.anchor, tr('HARBORMASTER!', 'HAVNESJEF!'), tr('the Harbormaster', 'Havnesjefen')),
    };
    return _card(color: Palette.gold, children: [
      Container(
        width: 96,
        height: 96,
        decoration: BoxDecoration(
          color: c.colorOf(s.player),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 5),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 8)],
        ),
        child: Icon(icon, size: 54, color: Palette.onColor(c.colorOf(s.player))),
      ),
      const SizedBox(height: 14),
      _big(title, size: 30),
      const SizedBox(height: 6),
      Text(
        you ? tr('You take $label!', 'Du tar $label!') : tr('$name takes $label!', '$name tar $label!'),
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Palette.darker(c.colorOf(s.player), 0.45)),
      ),
      const SizedBox(height: 4),
      Text(tr('+2 victory points', '+2 seierspoeng'), style: TextStyle(fontWeight: FontWeight.w700, color: Palette.ink)),
    ]);
  }

  Widget _blocked(BlockedSplash s) => _card(color: Palette.panel, children: [
        Container(
          width: 64,
          height: 64,
          decoration: const BoxDecoration(color: Color(0xFFFDECEA), shape: BoxShape.circle),
          child: const Icon(Icons.block, size: 38, color: Palette.tokenRed),
        ),
        const SizedBox(height: 10),
        _big(s.title, size: 22),
        const SizedBox(height: 8),
        Text(s.reason,
            textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, color: Palette.ink, height: 1.3)),
        if (s.missing != null) ...[
          const SizedBox(height: 12),
          Text(tr('You still need', 'Du trenger fortsatt'), style: TextStyle(fontWeight: FontWeight.w800, color: Palette.inkSoft)),
          const SizedBox(height: 6),
          Wrap(spacing: 8, children: [
            for (final MapEntry(key: r, value: n) in s.missing!.entries) ResourceCard(r, count: n, width: 40),
          ]),
        ],
      ]);

  Widget _barbarians(BarbarianSplash s) {
    final a = s.attack;
    final won = a.barbariansWon;
    String names(List<int> ps) => ps.map(c.nameOf).join(', ');
    return _card(color: won ? const Color(0xFFFFD9D6) : const Color(0xFFDDF0D8), children: [
      const Icon(GameIcons.barbarianShip, size: 60, color: Palette.barbarian),
      const SizedBox(height: 6),
      _big(won ? tr('THE BARBARIANS WIN!', 'BARBARENE VINNER!') : tr('THE ISLAND HOLDS!', 'ØYA HOLDER STAND!'), size: 28),
      const SizedBox(height: 8),
      Row(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.location_city, color: Palette.barbarian),
        Text(' ${a.strength}   ', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
        Text(tr('vs', 'mot'), style: TextStyle(color: Palette.inkSoft)),
        const Icon(Icons.shield, color: Palette.accent),
        Text(' ${a.defense}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
      ]),
      const SizedBox(height: 8),
      Text(
        won
            ? (a.players.isEmpty ? tr('Nobody had a city to lose.', 'Ingen hadde en by å miste.') : tr("${names(a.players)} lose${a.players.length == 1 ? 's' : ''} a city.", '${names(a.players)} mister en by.'))
            : s.defender != null
                ? tr('${c.nameOf(s.defender!)} is the Defender of the Island: +1 point!', '${c.nameOf(s.defender!)} er øyas forsvarer: +1 poeng!')
                : (a.players.isEmpty ? tr('The barbarians sail home.', 'Barbarene seiler hjem.') : tr('${names(a.players)} each draw a progress card.', '${names(a.players)} trekker hvert sitt fremskrittskort.')),
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 4),
      Text(tr('All knights are now inactive.', 'Alle riddere er nå inaktive.'), style: TextStyle(color: Palette.inkSoft)),
    ]);
  }

  Widget _metropolis(MetropolisSplash s) {
    final you = c.isNetworked && s.player == c.localSeat;
    return _card(color: Palette.track(s.track).withValues(alpha: 0.35), children: [
      Icon(Icons.castle, size: 64, color: Palette.darker(Palette.track(s.track), 0.2)),
      const SizedBox(height: 6),
      _big(tr('METROPOLIS!', 'STORBY!'), size: 30),
      const SizedBox(height: 6),
      Text(
        tr("${you ? 'You raise' : '${c.nameOf(s.player)} raises'} the ${trackName(s.track).toLowerCase()} metropolis", "${you ? 'Du bygger' : '${c.nameOf(s.player)} bygger'} storbyen for ${trackName(s.track).toLowerCase()}"),
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Palette.darker(c.colorOf(s.player), 0.45)),
      ),
      const SizedBox(height: 4),
      Text(tr('+2 victory points', '+2 seierspoeng'), style: TextStyle(fontWeight: FontWeight.w700)),
    ]);
  }

  Widget _island(IslandSplash s) {
    final you = c.isNetworked && s.player == c.localSeat;
    return _card(color: const Color(0xFFBFE3FF), children: [
      const Icon(Icons.sailing, size: 64, color: Palette.oceanBottom),
      const SizedBox(height: 8),
      _big(tr('NEW SHORES!', 'NYE KYSTER!'), size: 30),
      const SizedBox(height: 6),
      Text(you ? tr('You settled a new island!', 'Du bosatte deg på en ny øy!') : tr('${c.nameOf(s.player)} settled a new island!', '${c.nameOf(s.player)} bosatte seg på en ny øy!'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Palette.darker(c.colorOf(s.player), 0.45))),
      const SizedBox(height: 4),
      Text(tr('+2 victory points', '+2 seierspoeng'), style: TextStyle(fontWeight: FontWeight.w700)),
    ]);
  }

  Widget _steal(StealSplash s) {
    final r = s.resource;
    final iAmVictim = c.isNetworked && s.victim == c.localSeat;
    final iAmThief = c.isNetworked && s.thief == c.localSeat;
    final title = iAmVictim
        ? tr('${c.nameOf(s.thief)} robbed you!', '${c.nameOf(s.thief)} ranet deg!')
        : iAmThief
            ? tr('You robbed ${c.nameOf(s.victim)}!', 'Du ranet ${c.nameOf(s.victim)}!')
            : tr('${c.nameOf(s.thief)} robbed ${c.nameOf(s.victim)}!', '${c.nameOf(s.thief)} ranet ${c.nameOf(s.victim)}!');
    return _card(color: iAmVictim ? const Color(0xFFFFD9D6) : Palette.panel, children: [
      const Icon(Icons.local_police, size: 40, color: Palette.ink),
      const SizedBox(height: 6),
      _big(title, size: 24),
      const SizedBox(height: 14),
      if (r != null)
        ResourceCard(r, width: 110)
      else
        Container(
          width: 110,
          height: 154,
          decoration: BoxDecoration(
            color: Palette.oceanBottom,
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: Colors.white, width: 6),
            boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 3, offset: Offset(0, 2))],
          ),
          child: const Icon(Icons.question_mark, size: 60, color: Colors.white),
        ),
      const SizedBox(height: 12),
      Text(
        r == null ? tr('One card was stolen', 'Ett kort ble stjålet') : (iAmVictim ? tr('You lost 1 ${resourceName(r)}', 'Du mistet 1 ${resourceName(r)}') : tr('You got 1 ${resourceName(r)}', 'Du fikk 1 ${resourceName(r)}')),
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
      ),
    ]);
  }

  /// A comic-style alarm: a spinning stopwatch with sunburst rays,
  /// shockwaves and bouncing letters.
  Widget _hurry(HurrySplash s) => _HurryBurst(name: c.nameOf(s.from), avatar: PlayerAvatar(c.nameOf(s.from), c.colorOf(s.from), size: 40));
}

class _HurryBurst extends StatefulWidget {
  final String name;
  final Widget avatar;
  const _HurryBurst({required this.name, required this.avatar});

  @override
  State<_HurryBurst> createState() => _HurryBurstState();
}

class _HurryBurstState extends State<_HurryBurst> with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(vsync: this, duration: const Duration(seconds: 4))..forward();

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final word = tr('HURRY UP!', 'SKYND DEG!');
    return AnimatedBuilder(
      animation: _a,
      builder: (context, _) {
        final t = _a.value * 4; // seconds
        final pop = Curves.elasticOut.transform((t / 0.7).clamp(0.0, 1.0));
        return ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(
              width: 300,
              height: 260,
              child: CustomPaint(painter: _HurryPainter(t)),
            ),
            Transform.scale(
              scale: 0.4 + 0.6 * pop,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                for (var i = 0; i < word.length; i++)
                  Transform.translate(
                    offset: Offset(sin(t * 30 + i) * 1.5, -10 * max(0.0, sin(t * 9 - i * 0.55))),
                    child: Transform.rotate(
                      angle: sin(t * 7 + i * 0.8) * 0.12,
                      child: Text(word[i],
                          style: const TextStyle(
                            fontSize: 44,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFFFFE14D),
                            height: 1,
                            shadows: [
                              Shadow(color: Color(0xFFC62828), offset: Offset(3, 3)),
                              Shadow(color: Color(0xFF5A0E0E), offset: Offset(5, 5), blurRadius: 2),
                            ],
                          )),
                    ),
                  ),
              ]),
            ),
            const SizedBox(height: 14),
            Opacity(
              opacity: ((t - 0.4) / 0.4).clamp(0.0, 1.0),
              child: Container(
                padding: const EdgeInsets.fromLTRB(6, 6, 14, 6),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(30), boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 10)]),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  widget.avatar,
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(tr('${widget.name} is waiting for you', '${widget.name} venter på deg'),
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Palette.ink)),
                  ),
                ]),
              ),
            ),
            const SizedBox(height: 10),
            Text(tr('Tap to close', 'Trykk for å lukke'), style: const TextStyle(color: Colors.white70, fontSize: 12)),
          ]),
        );
      },
    );
  }
}

class _HurryPainter extends CustomPainter {
  final double t;
  _HurryPainter(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2 + 6);
    final grow = Curves.easeOutBack.transform((t / 0.5).clamp(0.0, 1.0));
    final r = 70.0 * grow;
    if (r <= 1) return;

    // Sunburst rays, turning.
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(t * 0.8);
    for (var i = 0; i < 16; i++) {
      final a0 = i / 16 * 2 * pi, a1 = (i + 0.5) / 16 * 2 * pi;
      final reach = r * 2.1;
      canvas.drawPath(
          Path()
            ..moveTo(0, 0)
            ..lineTo(cos(a0) * reach, sin(a0) * reach)
            ..lineTo(cos(a1) * reach, sin(a1) * reach)
            ..close(),
          Paint()
            ..shader = RadialGradient(colors: [
              (i.isEven ? const Color(0xFFFFB300) : const Color(0xFFFF6D00)).withValues(alpha: 0.95),
              const Color(0x00FF6D00),
            ]).createShader(Rect.fromCircle(center: Offset.zero, radius: reach)));
    }
    canvas.restore();

    // Shockwaves.
    for (var i = 0; i < 3; i++) {
      final k = ((t * 1.3 + i / 3) % 1);
      canvas.drawCircle(
          c,
          r * (1.05 + k * 0.9),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 6 * (1 - k)
            ..color = Colors.white.withValues(alpha: 0.8 * (1 - k)));
    }

    // The stopwatch shakes like an alarm clock.
    final shake = sin(t * 60) * 0.08 * (t < 3.6 ? 1 : 0);
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(shake);
    // Button and ears.
    final ink = Paint()..color = const Color(0xFF2B2B2B);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(0, -r * 1.12 - 4 * sin(t * 20).abs()), width: r * 0.36, height: r * 0.22), const Radius.circular(4)), ink);
    canvas.drawRect(Rect.fromCenter(center: Offset(0, -r * 0.98), width: r * 0.14, height: r * 0.16), ink);
    for (final side in [-1, 1]) {
      canvas.save();
      canvas.rotate(side * 0.7);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(0, -r * 1.02), width: r * 0.2, height: r * 0.14), const Radius.circular(3)), ink);
      canvas.restore();
    }
    // Face.
    canvas.drawCircle(Offset.zero, r, Paint()..color = const Color(0xFFC62828));
    canvas.drawCircle(Offset.zero, r * 0.86, Paint()..color = Colors.white);
    final tick = Paint()
      ..color = const Color(0xFF2B2B2B)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 12; i++) {
      final a = i / 12 * 2 * pi;
      final long = i % 3 == 0;
      canvas.drawLine(Offset(cos(a), sin(a)) * r * (long ? 0.62 : 0.7), Offset(cos(a), sin(a)) * r * 0.78, tick..strokeWidth = long ? 4 : 2);
    }
    // The hand races round, with a blur trail.
    final hand = t * 2 * pi * 1.6 - pi / 2;
    for (var k = 6; k >= 0; k--) {
      final a = hand - k * 0.12;
      canvas.drawLine(
          Offset.zero,
          Offset(cos(a), sin(a)) * r * 0.7,
          Paint()
            ..color = const Color(0xFFC62828).withValues(alpha: k == 0 ? 1 : 0.25 * (1 - k / 7))
            ..strokeWidth = k == 0 ? 5 : 4
            ..strokeCap = StrokeCap.round);
    }
    canvas.drawCircle(Offset.zero, r * 0.08, ink);
    canvas.restore();

    // Speed lines flying off both sides.
    for (var i = 0; i < 8; i++) {
      final k = (t * 2.2 + i * 0.37) % 1;
      final y = c.dy - r * 0.8 + (i / 7) * r * 1.6;
      for (final side in [-1.0, 1.0]) {
        final x0 = c.dx + side * (r * 1.2 + k * r * 0.9);
        canvas.drawLine(
            Offset(x0, y),
            Offset(x0 + side * r * 0.35, y),
            Paint()
              ..color = Colors.white.withValues(alpha: 0.85 * (1 - k))
              ..strokeWidth = 3
              ..strokeCap = StrokeCap.round);
      }
    }

    // Exclamation sparks popping at the corners.
    for (var i = 0; i < 4; i++) {
      final k = ((t * 1.1 + i * 0.25) % 1);
      final a = -pi / 4 + i * pi / 2 + 0.3 * sin(i * 3.0);
      final p = c + Offset(cos(a), sin(a)) * r * (1.25 + k * 0.4);
      final tp = TextPainter(
        text: TextSpan(text: '!', style: TextStyle(fontSize: 26 * (1 - k * 0.4), fontWeight: FontWeight.w900, color: const Color(0xFFFFE14D).withValues(alpha: 1 - k))),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, p - Offset(tp.width / 2, tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(_HurryPainter old) => old.t != t;
}
