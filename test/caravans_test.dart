import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/engine/actions.dart';
import 'package:hexlands/engine/card_tracker.dart';
import 'package:hexlands/engine/game.dart';
import 'package:hexlands/engine/settings.dart';
import 'package:hexlands/engine/types.dart';

import 'random_player.dart';

const caravans = GameSettings(scenario: Scenario.caravans, pointsToWin: 12);

Game toMain(int seed, {int players = 3}) {
  final g = Game.create(playerNames: List.generate(players, (i) => 'P$i'), seed: seed, settings: caravans);
  final rng = Random(seed);
  while (g.phase != Phase.main) {
    final (p, a) = randomMove(g, rng);
    g.apply(p, a);
    answerTradeOffers(g, rng);
  }
  return g;
}

void main() {
  test('the oasis sits in the middle with three arrows, and the robber waits off the board', () {
    for (var seed = 1; seed <= 10; seed++) {
      final g = Game.create(playerNames: ['A', 'B', 'C'], seed: seed, settings: caravans);
      final oasis = g.board.oasisHex!;
      expect(g.board.hexes[oasis].terrain, Terrain.oasis);
      expect(g.board.hexes[oasis].number, isNull);
      expect(g.board.hexes.where((h) => h.terrain == Terrain.desert), isEmpty);
      expect(g.board.oasisArrows.length, 3);
      expect(g.robberHex, -1);
      expect(g.legalRobberHexes(), isNot(contains(oasis)));
      expect(g.camelSpots().length, 3);
    }
  });

  test('a new settlement starts a vote at the end of the turn; the top bid places the camel', () {
    final g = toMain(2);
    final p = g.currentPlayer;
    // Pretend a settlement was built this turn.
    g.pendingCamels = 1;
    expect(g.apply(p, const EndTurn()), isNull);
    expect(g.phase, Phase.camelVote);
    expect(g.camelVoters.first, p);
    final other = (p + 1) % 3;
    final third = (p + 2) % 3;
    g.players[other].hand.add(ResourceSet.of(sheep: 2));
    g.bank.subtract(ResourceSet.of(sheep: 2));
    final bankSheep = g.bank[Resource.sheep];
    expect(g.apply(other, CamelBid(ResourceSet())), isNotNull, reason: 'not their turn to bid yet');
    expect(g.apply(p, CamelBid(ResourceSet())), isNull);
    expect(g.apply(other, CamelBid(ResourceSet.of(ore: 1))), isNotNull, reason: 'only wool and grain');
    expect(g.apply(other, CamelBid(ResourceSet.of(sheep: 2))), isNull);
    expect(g.bank[Resource.sheep], bankSheep + 2);
    expect(g.apply(third, CamelBid(ResourceSet())), isNull);
    expect(g.phase, Phase.camelPlace);
    expect(g.camelPlacer, other);
    final spot = g.camelSpots().first;
    expect(g.apply(p, PlaceCamel(spot)), isNotNull);
    expect(g.apply(other, PlaceCamel(spot)), isNull);
    expect(g.camels[spot], isNotNull);
    expect(g.camelsLeft, Rules.camels - 1);
    // The turn then passes on as normal.
    expect(g.phase, Phase.roll);
    expect(g.currentPlayer, (p + 1) % 3);
  });

  test('a tie leaves the camel to the player whose turn it was', () {
    final g = toMain(5);
    final p = g.currentPlayer;
    g.pendingCamels = 1;
    expect(g.apply(p, const EndTurn()), isNull);
    for (var i = 0; i < 3; i++) {
      expect(g.apply(g.camelVoters.first, CamelBid(ResourceSet())), isNull);
    }
    expect(g.camelPlacer, p);
  });

  test('random caravan games follow the rules and keep cards conserved', () {
    var finished = 0;
    var camelsPlaced = 0;
    for (var seed = 0; seed < 20; seed++) {
      final players = 3 + seed % 2;
      final g = Game.create(playerNames: List.generate(players, (i) => 'P$i'), seed: seed, settings: caravans);
      final rng = Random(seed * 7 + 1);
      final tracker = CardTracker(players, 0);
      for (var step = 0; step < 9000 && g.phase != Phase.gameOver; step++) {
        final (p, a) = randomMove(g, rng);
        final err = g.apply(p, a);
        if (err != null && a is! BankTrade && a is! PlayYearOfPlenty) {
          fail('seed $seed step $step: ${a.runtimeType} by $p rejected: $err (phase ${g.phase})');
        }
        answerTradeOffers(g, rng);
        for (final r in Resource.basics) {
          final total = g.bank[r] + g.players.fold(0, (s, pl) => s + pl.hand[r]);
          expect(total, Rules.bankPerResource, reason: 'seed $seed step $step: ${r.name} not conserved');
        }
      }
      tracker.sync(g.events);
      if (!tracker.approximate) {
        for (final r in Resource.values) {
          final range = tracker.range(0, r);
          expect(g.players[0].hand[r], inInclusiveRange(range.min, range.max));
        }
      }
      camelsPlaced += g.camels.length;
      expect(g.camels.length + g.camelsLeft, Rules.camels);
      if (g.phase == Phase.gameOver) finished++;
    }
    expect(camelsPlaced, greaterThan(20));
    expect(finished, greaterThan(5));
  }, timeout: const Timeout(Duration(minutes: 3)));
}
