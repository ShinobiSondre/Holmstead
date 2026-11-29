import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../engine/events.dart';
import '../engine/game.dart';
import '../engine/types.dart';
import 'cards.dart';
import 'game_controller.dart';
import 'knights_ui.dart';
import 'palette.dart';
import 'photos.dart';
import 'plus_effects.dart';
import '../store/plus.dart';
import 'pieces.dart';
import 'i18n.dart';

/// Player names in their own color, darkened when the color is too light to read.
Color readableColor(Color c) => c.computeLuminance() > 0.6 ? Palette.inkSoft : Palette.darker(c, 0.15);

class PanelBox extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  const PanelBox({super.key, required this.child, this.padding = const EdgeInsets.all(8)});

  @override
  Widget build(BuildContext context) => Container(
        padding: padding,
        decoration: BoxDecoration(
          color: Palette.panel,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Palette.panelBorder),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4, offset: Offset(0, 2))],
        ),
        child: child,
      );
}

/// A player's round badge: their picture if they set one, otherwise their
/// first letter, always ringed in their color.
class PlayerAvatar extends StatelessWidget {
  final String name;
  final Color color;
  final double size;

  /// A picture to show instead of the one known for [name].
  final Uint8List? photo;
  /// Draw the Plus effect regardless of what is known about [name].
  final bool plusOverride;
  const PlayerAvatar(this.name, this.color, {super.key, this.size = 42, this.photo, this.plusOverride = false});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: PhotoBook.instance,
        builder: (context, _) {
          final picture = photo ?? PhotoBook.instance.bytesOf(name);
          final avatar = Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(color: picture != null ? color : Palette.darker(color, 0.4), width: picture != null ? 2.5 : 2),
            ),
            child: picture != null
                ? ClipOval(
                    child: Image.memory(picture,
                        width: size, height: size, fit: BoxFit.cover, gaplessPlayback: true, filterQuality: FilterQuality.medium),
                  )
                : Text(name.isEmpty ? '?' : name[0].toUpperCase(),
                    style: TextStyle(color: Palette.onColor(color), fontWeight: FontWeight.w800, fontSize: size * 0.45)),
          );
          final effect = plusOverride ? Plus.instance.effect : PhotoBook.instance.effectOf(name);
          return effect == null ? avatar : PlusAura(size: size, effect: effect, child: avatar);
        },
      );
}

/// One player's box: name, victory points, card counts and awards. Only how
/// many cards a player holds is shown, never which ones.
class PlayerPanel extends StatelessWidget {
  final GameController controller;
  final int player;
  final bool compact;

  /// Smallest: picture, points and cards in hand, for tiny screens.
  final bool mini;

  /// Everything on one short line (players docked at the top or bottom).
  final bool dense;

  /// Just the picture, with points and cards as little badges; a glowing
  /// ring while it's their turn. Tap for everything else.
  final bool avatarOnly;
  const PlayerPanel(
      {super.key, required this.controller, required this.player, this.compact = false, this.mini = false, this.dense = false, this.avatarOnly = false});

  @override
  Widget build(BuildContext context) {
    final g = controller.game;
    final pl = g.players[player];
    final color = controller.colorOf(player);
    final viewer = controller.viewer;
    final isTurn = g.currentPlayer == player;
    final vp = g.victoryPoints(player, includeHidden: player == viewer && !controller.needsHandoff);
    final hasArmy = g.largestArmyHolder == player;
    final hasRoad = g.longestRoadHolder == player;

    if (avatarOnly) {
      final cards = controller.shownCardCount(player);
      final tooMany = cards > g.discardLimit(player);
      Widget badge(Widget child, Color bg) => Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(8),
              boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 2, offset: Offset(0, 1))],
            ),
            child: child,
          );
      return Tooltip(
        message: pl.name,
        child: GestureDetector(
          onTap: () => showPlayerDetails(context, controller, player),
          child: SizedBox(
            width: 54,
            height: 50,
            child: Stack(clipBehavior: Clip.none, children: [
              Positioned(
                left: 4,
                top: 6,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isTurn ? color : Palette.panel,
                    boxShadow: isTurn
                        ? [BoxShadow(color: color.withValues(alpha: 0.85), blurRadius: 10, spreadRadius: 2)]
                        : const [BoxShadow(color: Colors.black38, blurRadius: 3, offset: Offset(0, 1))],
                  ),
                  child: PlayerAvatar(pl.name, color, size: 36),
                ),
              ),
              // Points, top right.
              Positioned(
                right: 0,
                top: 0,
                child: badge(Text('$vp', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 12, height: 1.15)),
                    Palette.ink),
              ),
              // Cards in hand, bottom right (red when over the limit).
              Positioned(
                right: 0,
                bottom: 0,
                child: badge(
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(GameIcons.cards, size: 11, color: tooMany ? Colors.white : Palette.inkSoft),
                      Text('$cards',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, height: 1.15, color: tooMany ? Colors.white : Palette.ink)),
                    ]),
                    tooMany ? Palette.tokenRed : Palette.panel),
              ),
              // Great Road or Mightiest Army: a little trophy, bottom left.
              if (hasArmy || hasRoad)
                const Positioned(
                  left: 0,
                  bottom: 0,
                  child: Icon(Icons.emoji_events, size: 16, color: Palette.gold, shadows: [Shadow(color: Colors.black54, blurRadius: 2)]),
                ),
            ]),
          ),
        ),
      );
    }

    if (mini) {
      final cards = controller.shownCardCount(player);
      final tooMany = cards > g.discardLimit(player);
      return AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        padding: const EdgeInsets.fromLTRB(3, 3, 7, 3),
        decoration: BoxDecoration(
          color: Palette.panel,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: isTurn ? Palette.darker(color, 0.1) : Palette.panelBorder, width: isTurn ? 3 : 1),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 3, offset: Offset(0, 1))],
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          PlayerAvatar(pl.name, color, size: 28),
          const SizedBox(width: 5),
          Text('$vp', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: Palette.ink)),
          const SizedBox(width: 5),
          Icon(GameIcons.cards, size: 13, color: tooMany ? Palette.tokenRed : Palette.inkSoft),
          Text('$cards', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: tooMany ? Palette.tokenRed : Palette.ink)),
          if (hasArmy || hasRoad) ...[
            const SizedBox(width: 3),
            Icon(Icons.emoji_events, size: 13, color: Palette.gold),
          ],
        ]),
      );
    }

    final ck = g.ck;
    final statList = <Widget>[
      _Stat(GameIcons.cards, '${controller.shownCardCount(player)}', tooltip: tr('Cards in hand', 'Kort på hånden'),
          warn: controller.shownCardCount(player) > g.discardLimit(player),
          blink: controller.shownCardCount(player) > g.discardLimit(player) && g.phase != Phase.gameOver),
      if (ck == null) ...[
        _Stat(GameIcons.dev, '${pl.devCardCount}', tooltip: tr('Development cards', 'Utviklingskort')),
        _Stat(GameIcons.knight, '${pl.knightsPlayed}', tooltip: tr('Soldiers played (Mightiest Army)', 'Soldater spilt (Mektigste hær)'), gold: hasArmy),
      ] else ...[
        _Stat(GameIcons.dev, '${ck.hands[player].length}', tooltip: tr('Progress cards', 'Fremskrittskort')),
        _Stat(GameIcons.knight, '${g.knightStrength(player)}', tooltip: tr('Strength of active knights', 'Styrken til aktive riddere')),
      ],
      _Stat(GameIcons.road, '${pl.longestRoad}', tooltip: tr('Longest road (Great Road)', 'Storveien'), gold: hasRoad),
      if (g.settings.harbormaster)
        _Stat(Icons.anchor, '${g.harborPoints(player)}',
            tooltip: tr('Harbor points (Harbormaster from ${Rules.minHarborPoints})', 'Havnepoeng (Havnesjef fra ${Rules.minHarborPoints})'), gold: g.harbormasterHolder == player),
      if (g.isDuo)
        _Stat(Icons.token, '${g.tradeTokens[player]}', tooltip: tr('Trade tokens', 'Byttemerker')),
      if (g.isRivers)
        _Stat(Icons.paid, '${g.coins[player]}',
            tooltip: g.wealthiestHolder == player
                ? tr('Gold coins: the wealthiest settler (+1 point)', 'Gullmynter: den rikeste (+1 poeng)')
                : g.isPoor(player)
                    ? tr('Gold coins: a poor settler (-2 points)', 'Gullmynter: fattig nybygger (-2 poeng)')
                    : tr('Gold coins', 'Gullmynter'),
            gold: g.wealthiestHolder == player,
            warn: g.isPoor(player)),
      if (g.isFishermen) _Stat(Icons.phishing, '${g.fish[player].length}', tooltip: tr('Fish tokens', 'Fiskebrikker')),
      if (g.bootHolder == player) _Stat(Icons.hiking, '+1', tooltip: tr('The old boot: needs 1 more point to win', 'Den gamle støvelen: trenger 1 poeng til for å vinne'), warn: true),
      if (ck != null)
        for (final t in Track.values)
          if (ck.level(player, t) > 0)
            _Stat(GameIcons.track(t), '${ck.level(player, t)}',
                tooltip: '${trackName(t)}: ${improvementName(t, ck.level(player, t))}',
                gold: g.ck!.metropolis[t] != null && g.vertexOwner[g.ck!.metropolis[t]!] == player),
    ];
    final stats = Wrap(spacing: 8, runSpacing: 2, children: statList);

    if (dense) {
      return AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        padding: const EdgeInsets.fromLTRB(4, 3, 4, 3),
        decoration: BoxDecoration(
          color: Palette.panel,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: isTurn ? Palette.darker(color, 0.1) : Palette.panelBorder, width: isTurn ? 2.5 : 1),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 3, offset: Offset(0, 1))],
        ),
        child: Row(children: [
          PlayerAvatar(pl.name, color, size: 26),
          const SizedBox(width: 5),
          Flexible(
            flex: 2,
            child: Text(pl.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w800, color: readableColor(color), fontSize: 12)),
          ),
          const SizedBox(width: 6),
          Expanded(
            flex: 3,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(children: [
                for (final st in statList) Padding(padding: const EdgeInsets.only(right: 7), child: st),
              ]),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(color: Palette.ink, borderRadius: BorderRadius.circular(8)),
            child: Text('$vp', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 14, height: 1.1)),
          ),
        ]),
      );
    }

    // Only card counts are shown for players; what's in someone else's hand
    // stays hidden.
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      padding: EdgeInsets.all(compact ? 6 : 8),
      decoration: BoxDecoration(
        color: Palette.panel,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: isTurn ? Palette.darker(color, 0.1) : Palette.panelBorder, width: isTurn ? 3 : 1),
        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4, offset: Offset(0, 2))],
      ),
      child: Row(children: [
        PlayerAvatar(pl.name, color, size: compact ? 38 : 48),
        SizedBox(width: compact ? 6 : 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(pl.name,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w800, color: readableColor(color), fontSize: compact ? 12 : 14)),
            const SizedBox(height: 2),
            stats,
          ]),
        ),
        _VpBadge(vp, compact: compact),
      ]),
    );
  }
}

/// Everything about one player, from tapping their picture.
Future<void> showPlayerDetails(BuildContext context, GameController c, int player) => showDialog<void>(
      context: context,
      barrierColor: Colors.black26,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24),
        child: GestureDetector(
          onTap: () => Navigator.pop(context),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 340),
            child: AnimatedBuilder(animation: c, builder: (context, _) => PlayerPanel(controller: c, player: player)),
          ),
        ),
      ),
    );

class _Stat extends StatelessWidget {
  final IconData icon;
  final String value;
  final String tooltip;
  final bool gold;
  final bool warn;

  /// Grows and blinks (the card counter when a 7 would cost cards).
  final bool blink;
  const _Stat(this.icon, this.value, {required this.tooltip, this.gold = false, this.warn = false, this.blink = false});

  @override
  Widget build(BuildContext context) {
    final stat = _box();
    // Too many cards: the counter grows and blinks red, so a 7 doesn't
    // catch anyone out.
    return Tooltip(message: tooltip, child: blink ? _Blink(child: stat) : stat);
  }

  Widget _box() => Container(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
          decoration: BoxDecoration(
            color: gold ? Palette.gold : (warn && !blink ? const Color(0xFFFFD9D6) : Colors.transparent),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 14, color: Palette.inkSoft),
            const SizedBox(width: 2),
            Text(value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Palette.ink)),
          ]),
        );
}

/// Grows and blinks its child in red, again and again.
class _Blink extends StatefulWidget {
  final Widget child;
  const _Blink({required this.child});

  @override
  State<_Blink> createState() => _BlinkState();
}

class _BlinkState extends State<_Blink> with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))
    ..repeat(reverse: true);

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
          final t = Curves.easeInOut.transform(_a.value);
          return Transform.scale(
            scale: 1 + 0.3 * t,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Color.lerp(const Color(0xFFFFD9D6), Palette.tokenRed, t),
                borderRadius: BorderRadius.circular(6),
              ),
              child: child,
            ),
          );
        },
      );
}

class _VpBadge extends StatelessWidget {
  final int vp;
  final bool compact;
  const _VpBadge(this.vp, {this.compact = false});

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tr('Victory points', 'Seierspoeng'),
        child: Container(
          width: compact ? 30 : 38,
          padding: const EdgeInsets.symmetric(vertical: 3),
          decoration: BoxDecoration(color: Palette.ink, borderRadius: BorderRadius.circular(8)),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('$vp',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: compact ? 14 : 18, height: 1)),
            Text(tr('VP', 'P'), style: TextStyle(color: Colors.white70, fontSize: 9, fontWeight: FontWeight.w700)),
          ]),
        ),
      );
}

class BankPanel extends StatelessWidget {
  final GameController controller;
  final double cardWidth;

  /// Top to bottom, for a narrow column at the side.
  final bool vertical;
  const BankPanel({super.key, required this.controller, this.cardWidth = 24, this.vertical = false});

  @override
  Widget build(BuildContext context) {
    final g = controller.game;
    return PanelBox(
      padding: vertical ? const EdgeInsets.fromLTRB(6, 8, 6, 6) : const EdgeInsets.fromLTRB(8, 10, 12, 6),
      child: Flex(direction: vertical ? Axis.vertical : Axis.horizontal, mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.account_balance, size: 18, color: Palette.inkSoft),
        const SizedBox(width: 8, height: 8),
        for (final r in g.cardTypes) ...[
          ResourceCard(r, count: g.bank[r], width: cardWidth, dimmed: g.bank[r] == 0),
          const SizedBox(width: 8, height: 8),
        ],
        if (g.ck == null) ...[
          DevCardTile(icon: GameIcons.dev, label: tr('Development cards left', 'Utviklingskort igjen'), width: cardWidth),
          Padding(
            padding: vertical ? const EdgeInsets.only(top: 2) : const EdgeInsets.only(left: 4),
            child: Text('${g.devDeck.length}', style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
        ] else ...[
          for (final t in Track.values) ...[
            ProgressBack(t, width: cardWidth, count: g.ck!.decks[t]!.length),
            const SizedBox(width: 8, height: 8),
          ],
          const SizedBox(width: 4, height: 4),
          BarbarianTrack(g, size: cardWidth * 0.6),
        ],
        const SizedBox(width: 12, height: 10),
        Tooltip(
          message: tr('First to ${g.pointsToWin} victory points wins', 'Første til ${g.pointsToWin} seierspoeng vinner'),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.emoji_events, size: 18, color: Palette.gold),
            const SizedBox(width: 2),
            Text('${g.pointsToWin}', style: const TextStyle(fontWeight: FontWeight.w800)),
          ]),
        ),
      ]),
    );
  }
}

class GameLog extends StatelessWidget {
  final GameController controller;
  final int? maxEntries;
  const GameLog({super.key, required this.controller, this.maxEntries});

  @override
  Widget build(BuildContext context) {
    final events = controller.game.events.sublist(0, controller.shownEvents);
    final count = maxEntries == null ? events.length : events.length.clamp(0, maxEntries!);
    return ListView.builder(
      reverse: true,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      itemCount: count,
      itemBuilder: (context, i) {
        final e = events[events.length - 1 - i];
        if (e is TurnStarted) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              const Expanded(child: Divider()),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(tr('Turn ${e.turn}', 'Tur ${e.turn}'),
                    style: const TextStyle(fontSize: 11, color: Palette.inkSoft, fontWeight: FontWeight.w700)),
              ),
              const Expanded(child: Divider()),
            ]),
          );
        }
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Text.rich(TextSpan(children: describeEvent(e, controller)),
              style: const TextStyle(fontSize: 13, color: Palette.ink)),
        );
      },
    );
  }
}

List<InlineSpan> describeEvent(GameEvent e, GameController c) {
  InlineSpan name(int p) => TextSpan(
      text: c.nameOf(p), style: TextStyle(fontWeight: FontWeight.w800, color: readableColor(c.colorOf(p))));
  InlineSpan t(String s) => TextSpan(text: s);
  InlineSpan cards(ResourceSet s) =>
      WidgetSpan(alignment: PlaceholderAlignment.middle, child: ResourceSetView(s));
  InlineSpan piece(PieceKind k, int p) =>
      WidgetSpan(alignment: PlaceholderAlignment.middle, child: PieceIcon(k, c.colorOf(p), size: 16));

  switch (e) {
    case TurnStarted():
      return [];
    case StartingRoll(:final rounds, :final first):
      final spans = <InlineSpan>[];
      for (var i = 0; i < rounds.length; i++) {
        if (i > 0) spans.add(t(tr('\nTie! They roll again:', '\nLikt! De kaster igjen:')));
        rounds[i].forEach((p, d) {
          spans.addAll([
            t('\n'),
            name(p),
            t(tr(' rolled ', ' kastet ')),
            WidgetSpan(alignment: PlaceholderAlignment.middle, child: DieFace(d.$1, size: 16)),
            t(' '),
            WidgetSpan(alignment: PlaceholderAlignment.middle, child: DieFace(d.$2, size: 16)),
            TextSpan(text: '  ${d.$1 + d.$2}', style: const TextStyle(fontWeight: FontWeight.w800)),
          ]);
        });
      }
      return [t(tr('Rolling to see who starts:', 'Kaster for å se hvem som starter:')), ...spans, t('\n'), name(first), t(tr(' goes first!', ' starter!'))];
    case SpecialBuildStarted(:final owner):
      return [t(tr('Bonus build: everyone after ', 'Ekstra byggerunde: alle etter ')), name(owner), t(tr(' may build, one at a time', ' kan bygge, én om gangen'))];
    case DiceRolled(:final player, :final d1, :final d2):
      return [
        name(player),
        t(tr(' rolled ', ' kastet ')),
        WidgetSpan(alignment: PlaceholderAlignment.middle, child: DieFace(d1, size: 16)),
        t(' '),
        WidgetSpan(alignment: PlaceholderAlignment.middle, child: DieFace(d2, size: 16)),
        TextSpan(text: '  ${d1 + d2}', style: const TextStyle(fontWeight: FontWeight.w800)),
      ];
    case Produced(:final gains, :final startingResources):
      final spans = <InlineSpan>[];
      gains.forEach((p, set) {
        if (spans.isNotEmpty) spans.add(t('\n'));
        spans.addAll([name(p), t(startingResources ? tr(' got starting cards ', ' fikk startkort ') : tr(' got ', ' fikk ')), cards(set)]);
      });
      return spans;
    case ProductionBlocked(:final resource):
      return [t(tr('The bank ran out of ${resourceName(resource)}, so nobody got any.', 'Banken gikk tom for ${resourceName(resource)}, så ingen fikk noe.'))];
    case Built(:final player, :final kind):
      return [name(player), t(tr(' built ${pieceName(kind)} ', ' bygde ${pieceName(kind)} ')), piece(kind, player)];
    case DevCardBought(:final player):
      return [name(player), t(tr(' bought a development card', ' kjøpte et utviklingskort'))];
    case DevCardPlayed(:final player, :final card):
      return [name(player), t(tr(' played ', ' spilte ')), TextSpan(text: devCardName(card), style: const TextStyle(fontWeight: FontWeight.w700))];
    case BankTraded(:final player, :final gave, :final got):
      return [name(player), t(tr(' traded ', ' byttet ')), cards(gave), t(tr(' for ', ' mot ')), cards(got), t(tr(' with the bank', ' med banken'))];
    case TradeOffered(:final player, :final give, :final want):
      if (give.isEmpty) return [name(player), t(tr(' is looking for ', ' ser etter ')), cards(want)];
      return [name(player), t(tr(' offers ', ' tilbyr ')), cards(give), t(tr(' for ', ' mot ')), cards(want)];
    case TradeCountered(:final player, :final give, :final want):
      return [name(player), t(tr(' counters: ', ' foreslår: ')), cards(give), t(tr(' for ', ' mot ')), cards(want)];
    case PlayersTraded(:final from, :final to, :final fromGave, :final toGave):
      return [name(from), t(tr(' gave ', ' ga ')), cards(fromGave), t(tr(' to ', ' til ')), name(to), t(tr(' for ', ' mot ')), cards(toGave)];
    case Discarded(:final player, cards: final discarded):
      return [name(player), t(tr(' discarded ', ' kastet ')), cards(discarded)];
    case RobberMoved(:final player, :final pirate):
      return [name(player), t(pirate ? tr(' moved the pirate', ' flyttet piraten') : tr(' moved the robber', ' flyttet røveren'))];
    case GoldTaken(:final player, cards: final taken):
      return [name(player), t(tr(' took ', ' tok ')), cards(taken), t(tr(' from a gold field', ' fra et gullfelt'))];
    case ShipMoved(:final player):
      return [name(player), t(tr(' sailed a ship ', ' seilte et skip ')), piece(PieceKind.ship, player)];
    case IslandSettled(:final player):
      return [name(player), t(tr(' settled a new island! +${Rules.islandBonus} points', ' bosatte seg på en ny øy! +${Rules.islandBonus} poeng'))];
    case Stolen(:final thief, :final victim, :final resource):
      return [
        name(thief),
        t(tr(' stole ', ' stjal ')),
        if (e.visibleTo(c.viewer)) cards(ResourceSet.single(resource)) else t(tr('a card', 'et kort')),
        t(tr(' from ', ' fra ')),
        name(victim),
      ];
    case MonopolyTaken(:final player, :final resource):
      return [name(player), t(tr(' took ${e.total} ', ' tok ${e.total} ')), cards(ResourceSet.single(resource)), t(tr(' with Hoard', ' med Hamstring'))];
    case YearOfPlentyTaken(:final player, cards: final taken):
      return [name(player), t(tr(' took ', ' tok ')), cards(taken), t(tr(' with Bountiful Harvest', ' med Rik høst'))];
    case AwardChanged(:final award, :final player):
      final label = switch (award) {
        Award.longestRoad => tr('Great Road', 'Storveien'),
        Award.largestArmy => tr('Mightiest Army', 'Mektigste hær'),
        Award.harbormaster => tr('the Harbormaster', 'Havnesjefen'),
      };
      return player == null ? [t(tr('Nobody holds $label now', 'Ingen har $label nå'))] : [name(player), t(tr(' takes $label', ' tar $label'))];
    case GameWon(:final player, :final points):
      return [name(player), t(tr(' wins with $points victory points!', ' vinner med $points seierspoeng!'))];
    case NeutralBuilt(:final kind):
      return [t(kind == PieceKind.road
          ? tr('A neutral player got a free road', 'En nøytral spiller fikk en gratis vei')
          : tr('A neutral player got a free settlement', 'En nøytral spiller fikk et gratis hus'))];
    case TradeTokensChanged(:final player, :final change):
      return [name(player), t(change > 0
          ? tr(' got $change trade token${change == 1 ? '' : 's'}', ' fikk $change byttemerke${change == 1 ? '' : 'r'}')
          : tr(' spent ${-change} trade token${change == -1 ? '' : 's'}', ' brukte ${-change} byttemerke${change == -1 ? '' : 'r'}'))];
    case GuardHired(:final player):
      return [name(player), t(tr(' hired a knight 🛡️', ' leide en ridder 🛡️'))];
    case BarbariansLanded(:final count):
      return [t(count >= 3
          ? tr('⚔️ Barbarians have conquered a tile!', '⚔️ Barbarer har erobret en rute!')
          : tr('⚔️ A barbarian came ashore', '⚔️ En barbar gikk i land'))];
    case BarbariansDefeated(:final prisoners):
      return [
        for (final MapEntry(key: p, value: n) in prisoners.entries) ...[
          name(p),
          t(tr(' took $n prisoner${n == 1 ? '' : 's'} ', ' tok $n fange${n == 1 ? '' : 'r'} ')),
        ],
        t('🛡️'),
      ];
    case HexDiscovered(:final player, :final resource):
      return resource == null
          ? [name(player), t(tr(' explored the fog 🧭', ' utforsket tåken 🧭'))]
          : [name(player), t(tr(' discovered land and took ', ' oppdaget land og tok ')), cards(ResourceSet.single(resource))];
    case LairAttacked(:final player, :final strengthLeft):
      return [name(player), t(tr(' attacked a pirate lair ($strengthLeft left) ☠', ' angrep et piratrede ($strengthLeft igjen) ☠'))];
    case LairCaptured(:final player):
      return [name(player), t(tr(' captured a pirate lair! +2 points', ' tok et piratrede! +2 poeng'))];
    case CamelVoteStarted():
      return [t(tr('🐪 A camel is ready to move: everyone bids', '🐪 En kamel skal flytte seg: alle byr'))];
    case CamelBidMade(:final player, :final votes):
      return votes.total == 0
          ? [name(player), t(tr(' passed on the camel', ' stod over kamelen'))]
          : [name(player), t(tr(' bid ', ' bød ')), cards(votes), t(tr(' on the camel', ' på kamelen'))];
    case CamelVoteWon(:final player):
      return [name(player), t(tr(' won the camel vote', ' vant kamelavstemningen'))];
    case CamelPlaced(:final player):
      return [name(player), t(tr(' moved a caravan on 🐪', ' flyttet en karavane videre 🐪'))];
    case CoinsEarned(:final player, :final coins):
      return [name(player), t(tr(' got $coins gold coin${coins == 1 ? '' : 's'} 🪙', ' fikk $coins gullmynt${coins == 1 ? '' : 'er'} 🪙'))];
    case CoinsSpent(:final player, :final resource):
      return [name(player), t(tr(' bought 1 ', ' kjøpte 1 ')), cards(ResourceSet.single(resource)), t(tr(' with gold', ' for gull'))];
    case WealthChanged(:final player):
      return player == null
          ? [t(tr('Nobody is the wealthiest settler now', 'Ingen er den rikeste nå'))]
          : [name(player), t(tr(' is the wealthiest settler (+1 point)', ' er den rikeste (+1 poeng)'))];
    case FishCaught(:final player, :final tokens):
      return [name(player), t(tr(" caught $tokens fish token${tokens == 1 ? '' : 's'} 🐟", " fanget $tokens fiskebrikke${tokens == 1 ? '' : 'r'} 🐟"))];
    case BootCaught(:final player):
      return [name(player), t(tr(' fished up the old boot! They need a point more to win', ' fisket opp den gamle støvelen! Nå trengs ett poeng ekstra for å vinne'))];
    case BootPassed(:final from, :final to):
      return [name(from), t(tr(' passed the old boot to ', ' ga den gamle støvelen til ')), name(to)];
    case FishSpent(:final player, :final use):
      return [
        name(player),
        t(switch (use) {
          FishUse.chaseRobber => tr(' paid 2 fish to chase the robber off the island', ' betalte 2 fisk for å jage røveren bort fra øya'),
          FishUse.steal => tr(' paid 3 fish to steal a card', ' betalte 3 fisk for å stjele et kort'),
          FishUse.takeResource => tr(' paid 4 fish for a card from the bank', ' betalte 4 fisk for et kort fra banken'),
          FishUse.freeRoad => tr(' paid 5 fish for a road', ' betalte 5 fisk for en vei'),
          FishUse.devCard => tr(' paid 7 fish for a development card', ' betalte 7 fisk for et utviklingskort'),
        }),
      ];
    case EventDieRolled(:final gate):
      return gate == null
          ? [t(tr('Event die: the barbarian ship sails closer', 'Hendelsesterning: barbarskipet seiler nærmere'))]
          : [t(tr('Event die: the ${trackName(gate).toLowerCase()} city gate', 'Hendelsesterning: byporten for ${trackName(gate).toLowerCase()}'))];
    case BarbariansAdvanced(:final position):
      return [t(tr("The barbarians are ${Rules.barbarianDistance - position} step${Rules.barbarianDistance - position == 1 ? '' : 's'} away", 'Barbarene er ${Rules.barbarianDistance - position} steg unna'))];
    case BarbarianAttack(:final strength, :final defense, :final players):
      if (e.barbariansWon) {
        return [
          t(tr('The barbarians attack! $strength against $defense. They win', 'Barbarene angriper! $strength mot $defense. De vinner')),
          if (players.isNotEmpty) ...[t(tr(' and pillage ', ' og plyndrer ')), ...[for (final p in players) name(p)].expand((x) => [x, t(' ')])],
        ];
      }
      return [t(tr('The barbarians attack! $strength against $defense. the island holds', 'Barbarene angriper! $strength mot $defense. Øya holder stand'))];
    case CityPillaged(:final player):
      return [name(player), t(tr(' lost a city to the barbarians', ' mistet en by til barbarene'))];
    case DefenderAwarded(:final player):
      return [name(player), t(tr(' is the Defender of the Island: +1 point', ' er øyas forsvarer: +1 poeng'))];
    case ProgressDrawn(:final player, :final track, :final point):
      return [
        name(player),
        t(tr(' drew a ${trackName(track).toLowerCase()} progress card', ' trakk et fremskrittskort (${trackName(track).toLowerCase()})')),
        if (point != null) t(tr(': ${progressName(point)}, +1 point!', ': ${progressName(point)}, +1 poeng!')),
      ];
    case ProgressPlayed(:final player, :final card):
      return [name(player), t(tr(' played ', ' spilte ')), TextSpan(text: progressName(card), style: const TextStyle(fontWeight: FontWeight.w700))];
    case ProgressReturned(:final player):
      return [name(player), t(tr(' put a progress card back', ' la tilbake et fremskrittskort'))];
    case KnightActivated(:final player):
      return [name(player), t(tr(' activated a knight', ' aktiverte en ridder'))];
    case KnightPromoted(:final player, :final level):
      return [name(player), t(tr(" promoted a knight to ${level == 2 ? 'strong' : 'mighty'}", " gjorde en ridder ${level == 2 ? 'sterk' : 'mektig'}"))];
    case KnightMoved(:final player, :final from, :final to):
      return [name(player), t(from == to ? tr("'s knight chased the robber", " sin ridder jaget røveren") : tr(' moved a knight', ' flyttet en ridder'))];
    case KnightDisplaced(:final player, :final to):
      return [name(player), t(to == null ? tr("'s knight was sent home", " sin ridder ble sendt hjem") : tr("'s knight was chased off", " sin ridder ble jaget bort"))];
    case CityImproved(:final player, :final track, :final level):
      return [name(player), t(tr(' built the ${improvementName(track, level)} (${trackName(track).toLowerCase()} $level)', ' bygde ${improvementName(track, level)} (${trackName(track).toLowerCase()} $level)'))];
    case MetropolisChanged(:final track, :final player):
      return [name(player), t(tr(' raised the ${trackName(track).toLowerCase()} metropolis! +2 points', ' bygde storbyen for ${trackName(track).toLowerCase()}! +2 poeng'))];
    case CardsGiven(:final from, :final to, cards: final given):
      return [
        name(from),
        t(tr(' gave ', ' ga ')),
        if (e.visibleTo(c.viewer)) cards(given) else t(tr("${given.total} card${given.total == 1 ? '' : 's'}", '${given.total} kort')),
        t(tr(' to ', ' til ')),
        name(to),
      ];
    case ProgressGain(:final player, :final card, cards: final got):
      return [name(player), t(tr(' took ', ' tok ')), cards(got), t(tr(' with ${progressName(card)}', ' med ${progressName(card)}'))];
    case MerchantPlaced(:final player):
      return [name(player), t(tr(' placed the merchant', ' satte ut kjøpmannen'))];
    case NumbersSwapped():
      return [t(tr('The Inventor swapped two numbers', 'Oppfinneren byttet om to tall'))];
    case RoadRemoved(:final player):
      return [t(tr('A Diplomat removed a road of ', 'En diplomat fjernet en vei som tilhørte ')), name(player)];
    case ProgressTaken(:final thief, :final victim, :final card):
      return [
        name(thief),
        t(tr(' spied on ', ' spionerte på ')),
        name(victim),
        t(e.visibleTo(c.viewer) ? tr(' and took ${progressName(card)}', ' og tok ${progressName(card)}') : tr(' and took a progress card', ' og tok et fremskrittskort')),
      ];
  }
}
