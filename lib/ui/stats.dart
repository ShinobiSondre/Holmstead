import 'package:flutter/material.dart';

import '../engine/events.dart';
import '../engine/game.dart';
import '../engine/types.dart';
import 'cards.dart';
import 'game_controller.dart';
import 'palette.dart';
import 'panels.dart';
import 'i18n.dart';

/// Numbers worked out from the game's events: how often each dice total came
/// up, and what each player gained, built and lost.
class GameStats {
  /// Index 2..12 is how often that total was rolled.
  final List<int> rolls = List.filled(13, 0);
  final List<PlayerStats> players;

  GameStats(Game g) : players = [for (var i = 0; i < g.playerCount; i++) PlayerStats()] {
    for (final e in g.events) {
      switch (e) {
        case DiceRolled(:final player, :final total):
          rolls[total]++;
          players[player].rolls++;
          if (total == 7) players[player].sevens++;
        case Produced(:final gains, :final startingResources):
          if (!startingResources) {
            gains.forEach((p, set) => players[p].produced.add(set));
          }
        case GoldTaken(:final player, :final cards):
          players[player].produced.add(cards);
        case Built(:final player, :final kind):
          players[player].built[kind] = (players[player].built[kind] ?? 0) + 1;
        case Stolen(:final thief, :final victim):
          players[thief].stole++;
          players[victim].robbed++;
        case DevCardBought(:final player):
          players[player].devCards++;
        case Discarded(:final player, :final cards):
          players[player].discarded += cards.total;
        case PlayersTraded(:final from, :final to):
          players[from].trades++;
          players[to].trades++;
        case BankTraded(:final player):
          players[player].bankTrades++;
        default:
          break;
      }
    }
  }

  int get totalRolls => rolls.fold(0, (a, b) => a + b);

  /// How often a total is expected with two dice, out of 36.
  static int ways(int total) => 6 - (7 - total).abs();
}

class PlayerStats {
  int rolls = 0, sevens = 0, stole = 0, robbed = 0, devCards = 0, discarded = 0, trades = 0, bankTrades = 0;
  final ResourceSet produced = ResourceSet();
  final Map<PieceKind, int> built = {};
}

Future<void> showStats(BuildContext context, GameController c) => showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(tr('Statistics', 'Statistikk')),
        contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        content: SizedBox(width: 420, child: SingleChildScrollView(child: StatsView(c))),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Close', 'Lukk')))],
      ),
    );

class StatsView extends StatelessWidget {
  final GameController c;
  const StatsView(this.c, {super.key});

  @override
  Widget build(BuildContext context) {
    final s = GameStats(c.game);
    final total = s.totalRolls;
    final most = s.rolls.reduce((a, b) => a > b ? a : b);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text(tr('Dice rolls ($total)', 'Terningkast ($total)'), style: const TextStyle(fontWeight: FontWeight.w800)),
      const SizedBox(height: 2),
      Text(tr('Bars show how often each number came up. The dots show what two dice would give on average.', 'Søylene viser hvor ofte hvert tall kom. Prikkene viser hva to terninger gir i snitt.'),
          style: TextStyle(fontSize: 12, color: Palette.inkSoft)),
      const SizedBox(height: 10),
      SizedBox(
        height: 150,
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (var n = 2; n <= 12; n++)
            Expanded(child: _Bar(n: n, count: s.rolls[n], most: most, expected: total * GameStats.ways(n) / 36)),
        ]),
      ),
      const Divider(height: 26),
      for (var p = 0; p < c.game.playerCount; p++) _playerRow(p, s.players[p]),
    ]);
  }

  Widget _playerRow(int p, PlayerStats ps) {
    final names = {
      PieceKind.road: (tr('road', 'vei'), tr('roads', 'veier')),
      PieceKind.settlement: (tr('settlement', 'hus'), tr('settlements', 'hus')),
      PieceKind.city: (tr('city', 'by'), tr('cities', 'byer')),
      PieceKind.ship: (tr('ship', 'skip'), tr('ships', 'skip')),
      PieceKind.knight: (tr('knight', 'ridder'), tr('knights', 'riddere')),
      PieceKind.cityWall: (tr('city wall', 'bymur'), tr('city walls', 'bymurer')),
    };
    final built = [
      for (final k in PieceKind.values)
        if ((ps.built[k] ?? 0) > 0) '${ps.built[k]} ${ps.built[k] == 1 ? names[k]!.$1 : names[k]!.$2}',
    ];
    String line(String label, Object value) => '$label $value';
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          PlayerAvatar(c.nameOf(p), c.colorOf(p), size: 24),
          const SizedBox(width: 8),
          Text(c.nameOf(p), style: TextStyle(fontWeight: FontWeight.w800, color: readableColor(c.colorOf(p)))),
          const Spacer(),
          Text(tr('${c.game.victoryPoints(p, includeHidden: c.game.phase == Phase.gameOver)} VP', '${c.game.victoryPoints(p, includeHidden: c.game.phase == Phase.gameOver)} poeng'),
              style: const TextStyle(fontWeight: FontWeight.w800)),
        ]),
        const SizedBox(height: 6),
        Row(children: [
          Text(tr('Got from rolls ', 'Fikk fra kast '), style: TextStyle(fontSize: 13)),
          if (ps.produced.isEmpty)
            Text(tr('nothing yet', 'ingenting ennå'), style: TextStyle(fontSize: 13, color: Palette.inkSoft))
          else
            ResourceSetView(ps.produced, size: 16),
        ]),
        const SizedBox(height: 4),
        Wrap(spacing: 14, runSpacing: 2, children: [
          for (final t in [
            line(tr('Rolls:', 'Kast:'), ps.rolls),
            line(tr('7s rolled:', '7-ere kastet:'), ps.sevens),
            line(tr('Stole:', 'Stjal:'), ps.stole),
            line(tr('Robbed:', 'Ranet:'), ps.robbed),
            line(tr('Discarded:', 'Kastet bort:'), ps.discarded),
            if (!c.game.isKnights) line(tr('Dev cards:', 'Utviklingskort:'), ps.devCards),
            line(tr('Trades:', 'Bytter:'), ps.trades + ps.bankTrades),
          ])
            Text(t, style: const TextStyle(fontSize: 12.5, color: Palette.inkSoft)),
        ]),
        if (built.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(tr("Built ${built.join(', ')}", "Bygde ${built.join(', ')}"), style: const TextStyle(fontSize: 12.5, color: Palette.inkSoft)),
          ),
      ]),
    );
  }
}

class _Bar extends StatelessWidget {
  final int n, count, most;
  final double expected;
  const _Bar({required this.n, required this.count, required this.most, required this.expected});

  @override
  Widget build(BuildContext context) {
    final red = n == 6 || n == 8;
    final scaleTop = most == 0 ? 1.0 : most.toDouble();
    final maxValue = expected > scaleTop ? expected : scaleTop;
    return LayoutBuilder(builder: (context, box) {
      final barArea = box.maxHeight - 34;
      final h = barArea * count / maxValue;
      final e = barArea * expected / maxValue;
      return Stack(alignment: Alignment.bottomCenter, children: [
        Column(mainAxisAlignment: MainAxisAlignment.end, children: [
          Text('$count', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          Container(
            height: h,
            margin: const EdgeInsets.symmetric(horizontal: 3),
            decoration: BoxDecoration(
              color: n == 7 ? Palette.ink : (red ? Palette.tokenRed : Palette.oceanBottom),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
            ),
          ),
          const SizedBox(height: 4),
          Text('$n', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: red ? Palette.tokenRed : Palette.ink)),
        ]),
        if (expected > 0)
          Positioned(
            bottom: 18 + e - 3,
            child: Container(
              width: 6,
              height: 6,
              decoration: const BoxDecoration(color: Palette.gold, shape: BoxShape.circle),
            ),
          ),
      ]);
    });
  }
}
