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

  // Light blue, so the yellow runner stands out.
  Widget _hurry(HurrySplash s) => _card(color: const Color(0xFFBFE3FF), children: [
        Image.asset('assets/images/hurry_runner.gif', width: 240, gaplessPlayback: true),
        const SizedBox(height: 10),
        _Shake(child: Text(tr('HURRY UP!!!', 'SKYND DEG!!!'),
            style: TextStyle(fontSize: 40, fontWeight: FontWeight.w900, color: Palette.tokenRed, letterSpacing: 1))),
        const SizedBox(height: 6),
        Row(mainAxisSize: MainAxisSize.min, children: [
          PlayerAvatar(c.nameOf(s.from), c.colorOf(s.from), size: 36),
          const SizedBox(width: 8),
          Flexible(
            child: Text(tr('${c.nameOf(s.from)} is waiting for you', '${c.nameOf(s.from)} venter på deg'),
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          ),
        ]),
      ]);
}

/// Wiggles its child side to side, for the hurry-up text.
class _Shake extends StatefulWidget {
  final Widget child;
  const _Shake({required this.child});

  @override
  State<_Shake> createState() => _ShakeState();
}

class _ShakeState extends State<_Shake> with SingleTickerProviderStateMixin {
  late final AnimationController _a =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 420))..repeat();

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _a,
        child: widget.child,
        builder: (context, child) {
          final t = _a.value * 2 * pi;
          return Transform.translate(
            offset: Offset(sin(t * 2) * 6, 0),
            child: Transform.rotate(angle: sin(t) * 0.05, child: Transform.scale(scale: 1 + 0.06 * sin(t), child: child)),
          );
        },
      );
}
