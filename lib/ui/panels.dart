import 'dart:math';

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
          return plusOverride || PhotoBook.instance.isPlus(name) ? PlusAura(size: size, child: avatar) : avatar;
        },
      );
}

/// One player's box: name, victory points, card counts and awards. Only how
/// many cards a player holds is shown, never which ones.
class PlayerPanel extends StatelessWidget {
  final GameController controller;
  final int player;
  final bool compact;
  const PlayerPanel({super.key, required this.controller, required this.player, this.compact = false});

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

    final ck = g.ck;
    final stats = Wrap(spacing: 8, runSpacing: 2, children: [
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
    ]);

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
  const BankPanel({super.key, required this.controller, this.cardWidth = 24});

  @override
  Widget build(BuildContext context) {
    final g = controller.game;
    return PanelBox(
      padding: const EdgeInsets.fromLTRB(8, 10, 12, 6),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.account_balance, size: 18, color: Palette.inkSoft),
        const SizedBox(width: 8),
        for (final r in g.cardTypes) ...[
          ResourceCard(r, count: g.bank[r], width: cardWidth, dimmed: g.bank[r] == 0),
          const SizedBox(width: 8),
        ],
        if (g.ck == null) ...[
          DevCardTile(icon: GameIcons.dev, label: tr('Development cards left', 'Utviklingskort igjen'), width: cardWidth),
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Text('${g.devDeck.length}', style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
        ] else ...[
          for (final t in Track.values) ...[
            ProgressBack(t, width: cardWidth, count: g.ck!.decks[t]!.length),
            const SizedBox(width: 8),
          ],
          const SizedBox(width: 4),
          BarbarianTrack(g, size: cardWidth * 0.6),
        ],
        const SizedBox(width: 12),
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


/// Holmstead Plus players: a slowly turning rainbow ring with twinkling
/// sparkles round their picture.
class PlusAura extends StatefulWidget {
  final double size;
  final Widget child;
  const PlusAura({super.key, required this.size, required this.child});

  @override
  State<PlusAura> createState() => _PlusAuraState();
}

class _PlusAuraState extends State<PlusAura> with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(vsync: this, duration: const Duration(seconds: 4))..repeat();

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    return SizedBox(
      width: s,
      height: s,
      child: AnimatedBuilder(
        animation: _a,
        builder: (context, child) => CustomPaint(
          foregroundPainter: _AuraPainter(_a.value),
          child: child,
        ),
        child: widget.child,
      ),
    );
  }
}

class _AuraPainter extends CustomPainter {
  final double t;
  _AuraPainter(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = (r * 0.12).clamp(2.0, 5.0)
      ..shader = SweepGradient(
        transform: GradientRotation(t * 2 * pi),
        colors: const [Color(0xFFFFD54F), Color(0xFFFF6FD8), Color(0xFF7C4DFF), Color(0xFF40C4FF), Color(0xFF69F0AE), Color(0xFFFFD54F)],
      ).createShader(Rect.fromCircle(center: c, radius: r));
    canvas.drawCircle(c, r - ring.strokeWidth / 2, ring);
    // Three sparkles circling and twinkling.
    for (var i = 0; i < 3; i++) {
      final a = (t + i / 3) * 2 * pi;
      final twinkle = (sin((t * 3 + i * 0.37) * 2 * pi) + 1) / 2;
      final p = c + Offset(cos(a), sin(a)) * r * 0.98;
      final k = r * 0.16 * (0.5 + twinkle * 0.7);
      final star = Path()
        ..moveTo(p.dx, p.dy - k)
        ..quadraticBezierTo(p.dx, p.dy, p.dx + k, p.dy)
        ..quadraticBezierTo(p.dx, p.dy, p.dx, p.dy + k)
        ..quadraticBezierTo(p.dx, p.dy, p.dx - k, p.dy)
        ..quadraticBezierTo(p.dx, p.dy, p.dx, p.dy - k);
      canvas.drawPath(star, Paint()..color = Colors.white.withValues(alpha: 0.6 + twinkle * 0.4));
    }
  }

  @override
  bool shouldRepaint(_AuraPainter old) => old.t != t;
}
