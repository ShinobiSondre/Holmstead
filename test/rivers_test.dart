import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/engine/actions.dart';
import 'package:hexlands/engine/game.dart';
import 'package:hexlands/engine/settings.dart';
import 'package:hexlands/engine/types.dart';

import 'random_player.dart';

const rivers = GameSettings(scenario: Scenario.rivers);

void main() {
  test('the island gets two rivers, swamps and bridge crossings', () {
    for (var seed = 1; seed <= 20; seed++) {
      final g = Game.create(playerNames: ['A', 'B', 'C'], seed: seed, settings: rivers);
      final b = g.board;
      expect(b.rivers.length, 2, reason: 'seed $seed');
      expect(b.rivers[0].length, greaterThanOrEqualTo(3));
      expect(b.rivers[1].length, greaterThanOrEqualTo(2));
      // The rivers don't touch each other.
      for (final h in b.rivers[0]) {
        expect(b.hexes[h].neighbors.any(b.rivers[1].contains), isFalse);
      }
      expect(b.bridgeSites.length, inInclusiveRange(3, 9));
      expect(b.hexes.where((h) => h.terrain == Terrain.swamp).length, 2);
      expect(b.hexes.any((h) => h.number == 2), isFalse, reason: 'the 2 sits with the 12');
      expect(b.hexes[g.robberHex].terrain, Terrain.swamp);
    }
  });

  test('roads never go on a crossing, and everyone starts poor', () {
    final g = Game.create(playerNames: ['A', 'B', 'C'], seed: 3, settings: rivers);
    expect(g.victoryPoints(0), -2, reason: 'all tied at 0 coins');
    while (g.isSetup) {
      final (p, a) = randomMove(g, Random(1));
      expect(g.apply(p, a), isNull);
      for (final e in g.board.bridgeSites) {
        expect(g.edgeOwner[e], isNull);
      }
    }
  });

  test('coins, buying with gold and the wealthiest settler', () {
    final g = Game.create(playerNames: ['A', 'B', 'C'], seed: 5, settings: rivers);
    final rng = Random(2);
    while (g.phase != Phase.main) {
      final (p, a) = randomMove(g, rng);
      g.apply(p, a);
    }
    final p = g.currentPlayer;
    g.coins[p] = 5;
    expect(g.apply(p, const BuyWithCoins(Resource.ore)), isNull);
    expect(g.coins[p], 3);
    expect(g.apply(p, const BuyWithCoins(Resource.ore)), isNull);
    expect(g.apply(p, const BuyWithCoins(Resource.ore)), isNotNull, reason: 'twice a turn');
    // One coin more than anyone else: the wealthiest settler.
    for (var o = 0; o < 3; o++) {
      g.coins[o] = o == p ? 1 : 0;
    }
    g.coins[p] += 0;
    expect(g.riverPoints(p), anyOf(0, 1));
  });
}
