import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../engine/types.dart';
import 'game_controller.dart';
import 'cards.dart';
import 'i18n.dart';
import 'golden_valley_ui.dart';
import 'detailed_tiles.dart';
import 'palette.dart';
import 'panels.dart';
import 'pieces.dart';

double _out(double t) => 1 - pow(1 - t.clamp(0.0, 1.0), 3).toDouble();

/// Runs [onTick] every frame while [active] says there is something to show.
mixin _Ticking<T extends StatefulWidget> on State<T>, SingleTickerProviderStateMixin<T> {
  Ticker? _made;
  Ticker get _ticker => _made ??= createTicker((_) {
        if (!mounted) return;
        if (!active()) _ticker.stop();
        setState(() {});
      });

  bool active();

  void wake() {
    if (mounted && !_ticker.isActive && active()) _ticker.start();
  }

  @override
  void dispose() {
    _made?.dispose();
    super.dispose();
  }
}

// --- Cards and emojis flying across the screen --------------------------------

/// Cards flying from the board (or another player, or the bank) to the
/// player who got them, outlined in that player's color, and the emojis
/// players send. Sits over the whole game screen and never takes taps.
class FxLayer extends StatefulWidget {
  final GameController controller;

  /// Where player [p]'s box is on screen (global), if it is showing.
  final Rect? Function(int p) panelRect;

  /// Where the bank is on screen (global).
  final Rect? Function() bankRect;
  const FxLayer({super.key, required this.controller, required this.panelRect, required this.bankRect});

  @override
  State<FxLayer> createState() => _FxLayerState();
}

class _FxLayerState extends State<FxLayer> with SingleTickerProviderStateMixin<FxLayer>, _Ticking<FxLayer> {
  final _key = GlobalKey();
  GameController get c => widget.controller;

  @override
  bool active() {
    c.pruneFlights();
    final now = DateTime.now();
    final win = c.victoryAt;
    return c.flights.isNotEmpty ||
        c.emotes.isNotEmpty ||
        c.cardShows.isNotEmpty ||
        (c.turnShow != null && !c.turnShow!.done(now)) ||
        (win != null && now.difference(win) < _FireworksPainter.length);
  }

  @override
  void initState() {
    super.initState();
    c.addListener(wake);
  }

  @override
  void didUpdateWidget(FxLayer old) {
    super.didUpdateWidget(old);
    if (old.controller != c) {
      old.controller.removeListener(wake);
      c.addListener(wake);
    }
  }

  @override
  void dispose() {
    c.removeListener(wake);
    super.dispose();
  }

  /// Where cards land: on the player's picture.
  Offset? _playerPoint(int p, RenderBox me) {
    final r = widget.panelRect(p);
    if (r == null) return null;
    return me.globalToLocal(Offset(r.left + min(28.0, r.width / 2), r.center.dy));
  }

  Offset? _bankPoint(RenderBox me) {
    final r = widget.bankRect();
    return r == null ? null : me.globalToLocal(r.center);
  }

  @override
  Widget build(BuildContext context) {
    // Positions come from the last frame's layout, which is settled by now.
    final me = _key.currentContext?.findRenderObject() as RenderBox?;
    final children = <Widget>[];
    _emoteTaps.clear();
    if (me != null && me.hasSize && me.attached) {
      final now = DateTime.now();
      for (final f in c.flights) {
        children.addAll(_flight(f, now, me, me.size));
      }
      for (final e in c.emotes) {
        children.addAll(_emote(e, now, me, me.size));
      }
      for (final s in c.cardShows) {
        children.addAll(_cardShow(s, now, me, me.size));
      }
      final turn = c.turnShow;
      if (turn != null && !turn.done(now)) children.add(_turnBanner(turn, now, me.size));
      final win = c.victoryAt;
      if (win != null && now.difference(win) < _FireworksPainter.length) {
        children.add(Positioned.fill(
          child: CustomPaint(
            painter: _FireworksPainter(now.difference(win).inMicroseconds / 1e6, c.colorOf(c.victor ?? 0)),
          ),
        ));
      }
    } else if (c.flights.isNotEmpty || c.emotes.isNotEmpty || c.cardShows.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    }
    // Only someone else's emoji can be tapped (to send one back); the rest
    // of the layer lets every touch through.
    return Stack(clipBehavior: Clip.none, children: [
      IgnorePointer(
        child: SizedBox.expand(key: _key, child: Stack(clipBehavior: Clip.none, children: children)),
      ),
      ..._emoteTaps,
    ]);
  }

  /// Tap targets over the emojis others sent, rebuilt every frame.
  final List<Widget> _emoteTaps = [];

  List<Widget> _flight(CardFlight f, DateTime now, RenderBox me, Size size) {
    final t = f.progress(now);
    if (t < 0) return const [];
    final dst = f.toBank ? (_bankPoint(me) ?? size.center(Offset.zero)) : _playerPoint(f.player, me);
    if (dst == null) return const [];
    final color = c.colorOf(f.player);
    final out = <Widget>[];

    if (t < 1) {
      Offset? src;
      if (f.toBank) {
        src = _playerPoint(f.player, me);
      } else if (f.fromBank) {
        src = _bankPoint(me);
      } else if (f.hex != null) {
        final g = c.hexOnScreen?.call(f.hex!);
        if (g != null) src = me.globalToLocal(g);
      } else if (f.fromPlayer != null) {
        src = _playerPoint(f.fromPlayer!, me);
      }
      src ??= size.center(Offset.zero);

      // Three or more cards fan out first, then stream across one by one.
      final fan = f.of >= 3;
      final spread = (f.index - (f.of - 1) / 2);
      var from = src;
      double u = t;
      if (fan) {
        const fanEnd = 0.25;
        final a = spread * 0.32;
        final fanned = src + Offset(sin(a), -cos(a)) * 46;
        if (t < fanEnd) {
          from = Offset.lerp(src, fanned, _out(t / fanEnd))!;
          u = 0;
        } else {
          from = fanned;
          u = (t - fanEnd) / (1 - fanEnd);
        }
      }
      final ease = Curves.easeInOutCubic.transform(u);
      // A curved path that bows away from the straight line.
      final mid = Offset.lerp(from, dst, 0.5)!;
      final d = dst - from;
      final normal = d.distance == 0 ? Offset.zero : Offset(-d.dy, d.dx) / d.distance;
      final ctrl = mid + normal * (d.distance * 0.25) * (spread.isNegative ? -1 : 1);
      final p = _bezier(from, ctrl, dst, ease);
      final scale = u < 0.4 ? 0.6 + 0.65 * _out(u / 0.4) : 1.25 - 0.55 * ((u - 0.4) / 0.6);
      final turn = spread * 0.22 * (1 - u) + sin(u * pi) * 0.35;
      // A short glowing trail in the player's color.
      for (var k = 1; k <= 3; k++) {
        final tu = (ease - k * 0.05).clamp(0.0, 1.0);
        if (tu <= 0 || u == 0) continue;
        final q = _bezier(from, ctrl, dst, tu);
        out.add(Positioned(
          left: q.dx - 5,
          top: q.dy - 5,
          child: Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: color.withValues(alpha: 0.35 / k), shape: BoxShape.circle),
          ),
        ));
      }
      out.add(Positioned(
        left: p.dx - 17,
        top: p.dy - 24,
        child: Transform.rotate(angle: turn, child: Transform.scale(scale: scale, child: _card(f.resource, color))),
      ));
    } else {
      // Landed: a ring pops on the picture; the last card of a group shows "+N".
      final a = t - 1;
      if (a < 0.3) {
        final k = a / 0.3;
        final r = 14 + 26 * _out(k);
        out.add(Positioned(
          left: dst.dx - r,
          top: dst.dy - r,
          child: Container(
            width: r * 2,
            height: r * 2,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: color.withValues(alpha: 1 - k), width: 4 * (1 - k) + 0.5),
            ),
          ),
        ));
      }
      if (f.index == f.of - 1 && !f.toBank) out.addAll(_gainBadge(dst, a / 1.2, f, color));
    }
    return out;
  }

  /// "+N" rising from a player's picture, bigger and with sparkles for a haul.
  List<Widget> _gainBadge(Offset at, double k, CardFlight f, Color color) {
    if (k >= 1) return const [];
    final big = f.of >= 3;
    final pop = k < 0.2 ? Curves.easeOutBack.transform(k / 0.2) : 1.0;
    final alpha = k > 0.7 ? (1 - k) / 0.3 : 1.0;
    final p = at + Offset(18, -18 - 30 * _out(k));
    final out = <Widget>[];
    if (big && k < 0.6) {
      final kk = k / 0.6;
      for (var i = 0; i < 10; i++) {
        final a = i * pi / 5;
        final q = at + Offset(cos(a), sin(a)) * (14 + 44 * _out(kk));
        out.add(Positioned(
          left: q.dx - 6,
          top: q.dy - 6,
          child: Opacity(
            opacity: 1 - kk,
            child: Icon(Icons.star, size: 12, color: i.isEven ? Palette.gold : color),
          ),
        ));
      }
    }
    out.add(Positioned(
      left: p.dx - 30,
      top: p.dy - 16,
      width: 60,
      height: 32,
      child: Opacity(
        opacity: alpha.clamp(0.0, 1.0),
        child: Transform.scale(
          scale: pop * (big ? 1.25 : 1),
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white, width: 2),
                boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 4, offset: Offset(0, 2))],
              ),
              child: Text('+${f.of}',
                  style: TextStyle(color: Palette.onColor(color), fontWeight: FontWeight.w900, fontSize: 15)),
            ),
          ),
        ),
      ),
    ));
    return out;
  }

  static Offset _bezier(Offset a, Offset b, Offset c, double t) {
    final m = 1 - t;
    return a * (m * m) + b * (2 * m * t) + c * (t * t);
  }

  /// A small card, outlined in the color of the player getting it.
  Widget _card(Resource? r, Color player) {
    final fill = r == null ? Palette.oceanBottom : Palette.resource(r);
    final skin = GoldenValleyUi.skin(context);
    final illustrated = skin != BoardSkin.simple;
    final flat = r == null
        ? const Icon(Icons.question_mark, color: Colors.white, size: 20)
        : Center(child: ResourceIcon(r, color: Palette.onColor(fill), size: 20));
    return Container(
      width: 34,
      height: 48,
      decoration: BoxDecoration(
        color: fill,
        image: r == null ? PaintedCardArt.back(null, skin: skin) : null,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: player, width: 3.5),
        boxShadow: [
          BoxShadow(color: player.withValues(alpha: 0.7), blurRadius: 10),
          const BoxShadow(color: Colors.black38, blurRadius: 3, offset: Offset(0, 2)),
        ],
      ),
      child: illustrated
          ? (r == null ? null : ClipRRect(borderRadius: BorderRadius.circular(2.5),
              child: PaintedCardArt.resource(r, skin: skin, fallback: flat)))
          : flat,
    );
  }

  List<Widget> _cardShow(CardShow s, DateTime now, RenderBox me, Size size) {
    final t = s.progress(now);
    if (t < 0 || t >= 1) return const [];
    final who = _playerPoint(s.player, me) ?? Offset(size.width / 2, size.height - 60);
    final color = c.colorOf(s.player);
    final out = <Widget>[];

    if (!s.played) {
      // Bought: face down from the bank to the buyer, spinning once.
      final from = _bankPoint(me) ?? size.center(Offset.zero);
      final u = Curves.easeInOutCubic.transform((t / 0.85).clamp(0.0, 1.0));
      final mid = Offset.lerp(from, who, 0.5)! + const Offset(0, -60);
      final p = _bezier(from, mid, who, u);
      final scale = t < 0.3 ? 0.6 + 0.9 * _out(t / 0.3) : 1.5 - 0.9 * ((t - 0.3) / 0.7);
      final alpha = t > 0.88 ? (1 - t) / 0.12 : 1.0;
      out.add(Positioned(
        left: p.dx - 24,
        top: p.dy - 34,
        child: Opacity(
          opacity: alpha.clamp(0.0, 1.0),
          child: Transform.scale(
            scale: scale,
            child: Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.002)
                ..rotateY(u * pi * 2),
              child: _devBack(48, s.color, color),
            ),
          ),
        ),
      ));
      if (t > 0.85) {
        final k = (t - 0.85) / 0.15;
        out.add(Positioned(
          left: who.dx - 30,
          top: who.dy - 30,
          child: Opacity(
            opacity: 1 - k,
            child: Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: s.color, width: 4)),
            ),
          ),
        ));
      }
      return out;
    }

    // Played: up from the player to the middle, flip to show it, then fade.
    final centre = size.center(Offset.zero) + const Offset(0, -30);
    final rise = Curves.easeOutCubic.transform((t / 0.22).clamp(0.0, 1.0));
    final p = Offset.lerp(who, centre, rise)!;
    final flip = ((t - 0.18) / 0.16).clamp(0.0, 1.0); // 0 = back, 1 = face
    final angle = (1 - flip) * pi;
    final scale = (0.4 + 0.75 * rise) * (t > 0.82 ? 1 + 0.25 * (t - 0.82) / 0.18 : 1);
    final alpha = t > 0.82 ? (1 - (t - 0.82) / 0.18) : 1.0;
    const w = 120.0, h = 168.0;

    // Light rays behind the card once it is face up.
    if (flip > 0.5) {
      final k = ((t - 0.3) / 0.6).clamp(0.0, 1.0);
      for (var i = 0; i < 12; i++) {
        final a = i * pi / 6 + t * 1.2;
        final len = 70 + 40 * sin(k * pi);
        out.add(Positioned(
          left: p.dx - len,
          top: p.dy - 3,
          child: Opacity(
            opacity: (0.5 * alpha * sin(k * pi)).clamp(0.0, 1.0),
            child: Transform.rotate(
              angle: a,
              child: Container(
                width: len * 2,
                height: 6,
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [
                    Palette.gold.withValues(alpha: 0),
                    Palette.gold,
                    Palette.gold.withValues(alpha: 0),
                  ]),
                ),
              ),
            ),
          ),
        ));
      }
    }
    final face = angle < pi / 2;
    out.add(Positioned(
      left: p.dx - w / 2,
      top: p.dy - h / 2,
      child: Opacity(
        opacity: alpha.clamp(0.0, 1.0),
        child: Transform.scale(
          scale: scale,
          child: Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.0015)
              ..rotateY(angle),
            child: face
                ? _devFace(w, h, s, color)
                : Transform(alignment: Alignment.center, transform: Matrix4.rotationY(pi), child: _devBack(w, s.color, color)),
          ),
        ),
      ),
    ));
    return out;
  }

  /// "Kari's turn" sweeping across the screen in her color.
  Widget _turnBanner(TurnShow s, DateTime now, Size size) {
    final t = s.progress(now);
    final color = c.colorOf(s.player);
    final x = t < 0.2
        ? -size.width * (1 - Curves.easeOutCubic.transform(t / 0.2))
        : t > 0.78
            ? size.width * Curves.easeInCubic.transform((t - 0.78) / 0.22)
            : 0.0;
    final you = c.isNetworked && s.player == c.localSeat;
    return Positioned(
      left: x,
      width: size.width,
      top: size.height * 0.36,
      child: Container(
        height: 72,
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [
            color.withValues(alpha: 0),
            color.withValues(alpha: 0.92),
            color.withValues(alpha: 0.92),
            color.withValues(alpha: 0),
          ], stops: const [0, 0.2, 0.8, 1]),
        ),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Container(
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3)),
            child: PlayerAvatar(c.nameOf(s.player), color, size: 50),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              you ? tr('Your turn!', 'Din tur!') : tr("${c.nameOf(s.player)}'s turn", '${c.nameOf(s.player)} sin tur'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w900,
                color: Palette.onColor(color),
                shadows: const [Shadow(color: Colors.black38, blurRadius: 6, offset: Offset(0, 2))],
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _devBack(double w, Color fill, Color player) => Container(
        width: w,
        height: w * 1.4,
        decoration: BoxDecoration(
          color: fill,
          image: PaintedCardArt.back(fill, skin: GoldenValleyUi.skin(context)),
          borderRadius: BorderRadius.circular(w * 0.12),
          border: Border.all(color: player, width: w * 0.06),
          boxShadow: [BoxShadow(color: player.withValues(alpha: 0.6), blurRadius: 12)],
        ),
        child: GoldenValleyUi.skin(context) != BoardSkin.simple ? null : Icon(GameIcons.dev, color: Colors.white, size: w * 0.55),
      );

  Widget _devFace(double w, double h, CardShow s, Color player) => Container(
        width: w,
        height: h,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: Colors.white,
          image: GoldenValleyUi.enabled(context) ? PaintedCardArt.specialFace(s.color) : null,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: player, width: 5),
          boxShadow: [
            BoxShadow(color: s.color.withValues(alpha: 0.7), blurRadius: 24, spreadRadius: 2),
            const BoxShadow(color: Colors.black38, blurRadius: 8, offset: Offset(0, 4)),
          ],
        ),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(color: s.color, shape: BoxShape.circle),
            child: Icon(s.icon, color: Colors.white, size: 38),
          ),
          const SizedBox(height: 10),
          Text(s.title ?? '',
              textAlign: TextAlign.center,
              maxLines: 2,
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900,
                color: GoldenValleyUi.enabled(context) ? GoldenValleyUi.parchment : Palette.ink, height: 1.1)),
          const SizedBox(height: 4),
          Text(c.nameOf(s.player),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: GoldenValleyUi.enabled(context) ? GoldenValleyUi.parchment : Palette.darker(player, 0.35))),
        ]),
      );

  List<Widget> _emote(EmoteShow e, DateTime now, RenderBox me, Size size) {
    final t = e.progress(now);
    if (t < 0 || t >= 1) return const [];
    final start = _playerPoint(e.player, me) ?? Offset(size.width / 2, size.height - 80);
    final towards = Offset.lerp(start, size.center(Offset.zero), 0.38)!;
    final base = Offset.lerp(start, towards, _out(t / 0.5))!;
    final appear = t < 0.18 ? Curves.elasticOut.transform(t / 0.18) : 1.0;
    final alpha = t > 0.8 ? (1 - t) / 0.2 : 1.0;
    final color = c.colorOf(e.player);

    // Each emoji moves in its own way.
    var dx = 0.0, dy = sin(t * pi * 3) * 6, turn = 0.0, scale = 1.0;
    final extras = <Widget>[];
    switch (e.emoji) {
      case 1: // laughing: shakes
        turn = sin(t * pi * 18) * 0.25;
      case 2: // cool: slides in tilted
        dx = (1 - _out(t / 0.3)) * -60;
        turn = -0.2 * (1 - _out(t / 0.4));
      case 3: // party: confetti
        extras.addAll(_burst(base, t, 14, (i) => [Palette.gold, color, Colors.pinkAccent, Colors.lightBlueAccent][i % 4], shape: BoxShape.rectangle));
      case 4: // in love: hearts float up
        extras.addAll(_floaters(base, t, '❤️', 5));
      case 5: // thinking: slow tilt
        turn = sin(t * pi * 2) * 0.3;
      case 6: // scared: trembling zoom
        scale = 1 + 0.25 * sin(t * pi);
        dx = sin(t * pi * 40) * 3;
      case 7: // sad: tears fall
        extras.addAll(_drops(base, t));
      case 8: // angry: shaking with a red glow
        dx = sin(t * pi * 30) * 4;
        extras.add(_glow(base, Colors.redAccent, 0.6 + 0.4 * sin(t * pi * 8)));
      case 9: // sleepy: z's rise
        extras.addAll(_floaters(base + const Offset(18, -10), t, 'z', 3, text: true));
        turn = sin(t * pi * 2) * 0.12;
      case 10: // thumbs up: a big pop
        scale = 1 + 0.35 * sin(min(t / 0.35, 1.0) * pi);
      case 11: // clapping: quick pulses
        scale = 1 + 0.15 * sin(t * pi * 14).abs();
        extras.addAll(_burst(base, t, 8, (_) => Palette.gold));
      case 12: // please: gentle sway
        turn = sin(t * pi * 3) * 0.15;
      case 13: // fire: flickers and glows
        scale = 1 + 0.08 * sin(t * pi * 20);
        extras.add(_glow(base, Colors.orange, 0.7 + 0.3 * sin(t * pi * 12)));
      case 14: // poo: drops and bounces
        dy = -(1 - _out(t / 0.4)) * 60 + (sin(min(t / 0.5, 1.0) * pi * 3).abs() * -12 * (1 - min(t / 0.5, 1.0)));
      case 15: // fingers crossed: wiggle
        turn = sin(t * pi * 10) * 0.18;
      default: // happy: bouncing
        dy = -sin(t * pi * 4).abs() * 14;
    }

    final at = base + Offset(dx, dy);
    if (e.player != c.viewer && t < 0.95) {
      _emoteTaps.add(Positioned(
        left: at.dx - 44,
        top: at.dy - 44,
        width: 88,
        height: 104,
        child: GestureDetector(
          key: ValueKey('emote-${e.player}-${e.emoji}'),
          behavior: HitTestBehavior.opaque,
          onTap: () => showEmojiPicker(context, c, answering: e),
        ),
      ));
    }
    return [
      if (extras.isNotEmpty)
        Positioned.fill(
          child: Opacity(opacity: alpha.clamp(0.0, 1.0), child: Stack(clipBehavior: Clip.none, children: extras)),
        ),
      Positioned(
        left: at.dx - 36,
        top: at.dy - 36,
        width: 72,
        height: 88,
        child: Opacity(
          opacity: alpha.clamp(0.0, 1.0),
          child: Transform.scale(
            scale: appear * scale,
            child: Transform.rotate(
              angle: turn,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  width: 64,
                  height: 64,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(color: color, width: 4),
                    boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 8, offset: Offset(0, 3))],
                  ),
                  child: Text(emojis[e.emoji], style: const TextStyle(fontSize: 38, height: 1.1)),
                ),
                const SizedBox(height: 2),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(8)),
                  child: Text(c.nameOf(e.player),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Palette.onColor(color))),
                ),
              ]),
            ),
          ),
        ),
      ),
    ];
  }

  List<Widget> _burst(Offset at, double t, int n, Color Function(int) color, {BoxShape shape = BoxShape.circle}) {
    if (t > 0.6) return const [];
    final k = t / 0.6;
    return [
      for (var i = 0; i < n; i++)
        Positioned(
          left: at.dx + cos(i * 2 * pi / n + 0.4) * (30 + 60 * _out(k)) - 4,
          top: at.dy + sin(i * 2 * pi / n + 0.4) * (30 + 60 * _out(k)) + 30 * k * k - 4,
          child: Transform.rotate(
            angle: k * 6 + i,
            child: Container(
              width: 8,
              height: shape == BoxShape.rectangle ? 5 : 8,
              decoration: BoxDecoration(color: color(i).withValues(alpha: 1 - k), shape: shape),
            ),
          ),
        ),
    ];
  }

  List<Widget> _floaters(Offset at, double t, String what, int n, {bool text = false}) => [
        for (var i = 0; i < n; i++)
          if (t > i * 0.12)
            Builder(builder: (_) {
              final k = ((t - i * 0.12) / 0.6).clamp(0.0, 1.0);
              return Positioned(
                left: at.dx + (i - n / 2) * 14 + sin(k * pi * 2 + i) * 8 - 8,
                top: at.dy - 30 - 60 * k,
                child: Opacity(
                  opacity: 1 - k,
                  child: Text(what,
                      style: text
                          ? TextStyle(fontSize: 14 + 6.0 * i, fontWeight: FontWeight.w900, color: Colors.white)
                          : const TextStyle(fontSize: 16)),
                ),
              );
            }),
      ];

  List<Widget> _drops(Offset at, double t) => [
        for (var i = 0; i < 4; i++)
          if (t > 0.15 + i * 0.12)
            Builder(builder: (_) {
              final k = ((t - 0.15 - i * 0.12) / 0.45).clamp(0.0, 1.0);
              return Positioned(
                left: at.dx + (i.isEven ? -14.0 : 12.0) - 3,
                top: at.dy + 6 + 50 * k * k,
                child: Opacity(
                  opacity: 1 - k,
                  child: Container(
                    width: 6,
                    height: 9,
                    decoration: const BoxDecoration(
                      color: Colors.lightBlueAccent,
                      borderRadius: BorderRadius.vertical(bottom: Radius.circular(4), top: Radius.circular(1)),
                    ),
                  ),
                ),
              );
            }),
      ];

  Widget _glow(Offset at, Color color, double strength) => Positioned(
        left: at.dx - 52,
        top: at.dy - 52,
        child: Container(
          width: 104,
          height: 104,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(colors: [color.withValues(alpha: 0.55 * strength), color.withValues(alpha: 0)]),
          ),
        ),
      );
}

// --- Dice ------------------------------------------------------------------------

/// The dice in the corner of the board. After a roll they tumble in from
/// the side, bounce, land on the result and show the total in the roller's
/// color for a moment; otherwise they just show the last roll.
class DiceRollShow extends StatefulWidget {
  final GameController controller;

  /// Strongholds: the event die, shown once the dice have landed.
  final Widget? eventDie;
  const DiceRollShow({super.key, required this.controller, this.eventDie});

  @override
  State<DiceRollShow> createState() => _DiceRollShowState();
}

class _DiceRollShowState extends State<DiceRollShow> with SingleTickerProviderStateMixin<DiceRollShow>, _Ticking<DiceRollShow> {
  GameController get c => widget.controller;

  @override
  bool active() {
    final d = c.diceShow;
    return d != null && !d.done(DateTime.now());
  }

  @override
  void initState() {
    super.initState();
    c.addListener(wake);
    wake();
  }

  @override
  void dispose() {
    c.removeListener(wake);
    super.dispose();
  }

  static const _size = 34.0;

  @override
  Widget build(BuildContext context) {
    final g = c.game;
    final roll = g.hasRolled ? g.lastRoll : null;
    if (roll == null) return const SizedBox.shrink();
    final now = DateTime.now();
    final d = c.diceShow;
    // Only animate the roll that is showing now (not an old one).
    final show = d != null && !d.done(now) && d.d1 == roll.$1 && d.d2 == roll.$2 ? d : null;
    final ms = show?.elapsedMs(now) ?? 1e9;
    const land = 1150.0;
    final rolling = ms < land;
    final k = (ms / land).clamp(0.0, 1.0);
    final rng = Random((ms / 85).floor() * 13 + roll.$1 * 7 + roll.$2);
    final knights = g.isKnights;

    Widget die(int value, int which) {
      final face = rolling ? rng.nextInt(6) + 1 : value;
      final (fill, pips) = knights
          ? (which == 0 ? (Palette.redDie, Colors.white) : (Palette.yellowDie, Palette.ink))
          : (Colors.white, Palette.ink);
      if (show == null) return DieFace(value, size: _size, color: fill, pips: pips);
      final spin = rolling ? (1 - k) * (1 - k) * 12 * (which == 0 ? 1 : -1) : 0.0;
      // Bounces that get smaller until the die rests.
      final hop = rolling ? -(sin(k * pi * 3).abs()) * 60 * (1 - k) : 0.0;
      // Thrown in from the left, the second die a little behind the first.
      final drift = rolling ? -(1 - _out(k)) * (which == 0 ? 170 : 130) : 0.0;
      final grow = rolling ? 1.35 - 0.35 * k : (ms < land + 160 ? 1 + 0.2 * sin((ms - land) / 160 * pi) : 1.0);
      return Transform.translate(
        offset: Offset(drift, hop),
        child: Transform.rotate(
          angle: spin,
          child: Transform.scale(
            scale: grow,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                boxShadow: rolling
                    ? [BoxShadow(color: Colors.black.withValues(alpha: 0.35), blurRadius: 10, offset: const Offset(0, 6))]
                    : const [],
              ),
              child: DieFace(face, size: _size, color: fill, pips: pips),
            ),
          ),
        ),
      );
    }

    // The total pops up over the dice once they land, then fades.
    final total = roll.$1 + roll.$2;
    final seven = total == 7;
    final color = c.colorOf(show?.player ?? g.currentPlayer);
    final since = ms - land;
    final pillShown = show != null && since > 40;
    final pop = pillShown ? Curves.elasticOut.transform((since / 500).clamp(0.0, 1.0)) : 0.0;
    final pillFade = since > 1000 ? (1 - (since - 1000) / 250).clamp(0.0, 1.0) : 1.0;

    return IgnorePointer(
      ignoring: show != null,
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
        if (pillShown)
          Opacity(
            opacity: pillFade,
            child: Transform.scale(
              scale: pop,
              alignment: Alignment.bottomCenter,
              child: Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                decoration: BoxDecoration(
                  color: seven ? Palette.tokenRed : color,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: Colors.white, width: 3),
                  boxShadow: [BoxShadow(color: (seven ? Palette.tokenRed : color).withValues(alpha: 0.6), blurRadius: 14)],
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (seven) ...[
                    const Icon(Icons.local_police, color: Colors.white, size: 22),
                    const SizedBox(width: 4),
                  ],
                  Text('$total',
                      style: TextStyle(
                          fontSize: 28, fontWeight: FontWeight.w900, height: 1.1, color: seven ? Colors.white : Palette.onColor(color))),
                ]),
              ),
            ),
          ),
        Row(mainAxisSize: MainAxisSize.min, children: [
          die(roll.$1, 0),
          const SizedBox(width: 6),
          die(roll.$2, 1),
          if (widget.eventDie != null && !rolling) ...[const SizedBox(width: 6), widget.eventDie!],
        ]),
      ]),
    );
  }
}

/// A die that tumbles through random faces and then lands on [value] after
/// [settleAfter], with a little bounce.
class RollingDie extends StatefulWidget {
  final int value;
  final Duration settleAfter;
  final double size;
  final Color color, pips;
  const RollingDie(this.value,
      {super.key, required this.settleAfter, this.size = 30, this.color = Colors.white, this.pips = Palette.ink});

  @override
  State<RollingDie> createState() => _RollingDieState();
}

class _RollingDieState extends State<RollingDie> with SingleTickerProviderStateMixin<RollingDie>, _Ticking<RollingDie> {
  final _start = DateTime.now();

  double get _ms => DateTime.now().difference(_start).inMicroseconds / 1000;

  @override
  bool active() => _ms < widget.settleAfter.inMilliseconds + 400;

  @override
  void initState() {
    super.initState();
    wake();
  }

  @override
  Widget build(BuildContext context) {
    final ms = _ms;
    final settle = widget.settleAfter.inMilliseconds.toDouble();
    if (ms < settle) {
      final rng = Random((ms / 80).floor() * 31 + widget.value);
      return Transform.rotate(
        angle: sin(ms / 60) * 0.5,
        child: DieFace(rng.nextInt(6) + 1, size: widget.size, color: widget.color, pips: widget.pips),
      );
    }
    final k = ((ms - settle) / 400).clamp(0.0, 1.0);
    return Transform.scale(
      scale: 1 + 0.35 * sin(k * pi) * (1 - k),
      child: DieFace(widget.value, size: widget.size, color: widget.color, pips: widget.pips),
    );
  }
}

// --- Picking an emoji -----------------------------------------------------------

/// The emoji to pick from. Tapping someone's emoji ([answering]) opens it
/// to send one back, with theirs first.
Future<void> showEmojiPicker(BuildContext context, GameController c, {EmoteShow? answering}) {
  final order = [
    if (answering != null) answering.emoji,
    for (var i = 0; i < emojis.length; i++) if (i != answering?.emoji) i,
  ];
  return showModalBottomSheet(
      context: context,
      backgroundColor: Palette.panel,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 10),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(
                answering == null
                    ? tr('How do you feel?', 'Hvordan har du det?')
                    : tr('Answer ${c.nameOf(answering.player)}', 'Svar ${c.nameOf(answering.player)}'),
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
            const SizedBox(height: 10),
            Wrap(alignment: WrapAlignment.center, spacing: 6, runSpacing: 6, children: [
              for (final i in order)
                InkWell(
                  key: ValueKey('pick-emoji-$i'),
                  borderRadius: BorderRadius.circular(14),
                  onTap: () {
                    Navigator.of(context).pop();
                    c.emote(i);
                  },
                  child: Container(
                    width: 58,
                    height: 58,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: GoldenValleyUi.enabled(context) ? GoldenValleyUi.buttonIvory : Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                          color: GoldenValleyUi.enabled(context)
                              ? (i == answering?.emoji ? GoldenValleyUi.paleBrass : GoldenValleyUi.brass)
                              : (i == answering?.emoji ? Palette.accent : Palette.panelBorder),
                          width: i == answering?.emoji ? 3 : 1),
                    ),
                    child: Text(emojis[i], style: const TextStyle(fontSize: 32)),
                  ),
                ),
            ]),
          ]),
        ),
      ),
    );
}

/// Fireworks over the screen when someone wins: rockets climb and burst into
/// sparks, many in the winner's color, that drift down and fade.
class _FireworksPainter extends CustomPainter {
  final double t;
  final Color winner;
  _FireworksPainter(this.t, this.winner);

  static const length = Duration(seconds: 9);
  static const _gap = 0.42, _climb = 0.9, _burst = 1.6;

  @override
  void paint(Canvas canvas, Size size) {
    final count = (t / _gap).floor();
    for (var i = max(0, count - 7); i <= count; i++) {
      final age = t - i * _gap;
      if (age < 0 || i * _gap > length.inSeconds - 2.5) continue;
      final rng = Random(i * 7919 + 13);
      final x = size.width * (0.15 + 0.7 * rng.nextDouble());
      final top = size.height * (0.15 + 0.3 * rng.nextDouble());
      final palette = [winner, winner, Palette.gold, Colors.white, Colors.pinkAccent, Colors.lightBlueAccent, Colors.lightGreenAccent];
      final color = palette[rng.nextInt(palette.length)];
      if (age < _climb) {
        // The rocket climbing with a short trail.
        final k = Curves.easeOut.transform(age / _climb);
        final y = size.height + 20 - (size.height + 20 - top) * k;
        for (var j = 0; j < 5; j++) {
          canvas.drawCircle(Offset(x + sin(age * 20 + j) * 1.5, y + j * 7), 2.5 - j * 0.4,
              Paint()..color = Palette.gold.withValues(alpha: 1 - j * 0.18));
        }
        continue;
      }
      final b = (age - _climb) / _burst;
      if (b >= 1) continue;
      final n = 26 + rng.nextInt(10);
      for (var j = 0; j < n; j++) {
        final a = j * 2 * pi / n + rng.nextDouble() * 0.2;
        final speed = 70 + rng.nextDouble() * 60;
        final r = speed * _FxOut.out(b);
        final p = Offset(x + cos(a) * r, top + sin(a) * r + 60 * b * b);
        final sparkle = 0.7 + 0.3 * sin(age * 30 + j);
        canvas.drawCircle(p, 2.6 * (1 - b) + 0.6, Paint()..color = color.withValues(alpha: (1 - b) * sparkle));
      }
      if (b < 0.15) {
        canvas.drawCircle(Offset(x, top), 40 * b / 0.15, Paint()..color = Colors.white.withValues(alpha: 0.5 * (1 - b / 0.15)));
      }
    }
  }

  @override
  bool shouldRepaint(_FireworksPainter old) => true;
}

class _FxOut {
  static double out(double t) => 1 - pow(1 - t.clamp(0.0, 1.0), 3).toDouble();
}
