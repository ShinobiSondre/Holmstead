import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/engine/actions.dart';
import 'package:hexlands/engine/events.dart';
import 'package:hexlands/engine/game.dart';
import 'package:hexlands/engine/settings.dart';
import 'package:hexlands/engine/types.dart';

import 'random_player.dart';

const duo = GameSettings(twoPlayer: true);

Game toMain(int seed) {
  final g = Game.create(playerNames: ['A', 'B'], seed: seed, settings: duo);
  final rng = Random(seed);
  while (g.phase != Phase.main) {
    final (p, a) = randomMove(g, rng);
    g.apply(p, a);
  }
  return g;
}

void main() {
  test('two neutral settlements are on the board from the start', () {
    final g = Game.create(playerNames: ['A', 'B'], seed: 4, settings: duo);
    expect(g.isDuo, isTrue);
    expect(g.vertexOwner.where((o) => o == 2).length, 1);
    expect(g.vertexOwner.where((o) => o == 3).length, 1);
    expect(g.tradeTokens, [5, 5]);
  });

  test('each turn has two rolls with different totals', () {
    for (var seed = 1; seed <= 10; seed++) {
      final g = Game.create(playerNames: ['A', 'B'], seed: seed, settings: duo);
      final rng = Random(seed);
      while (g.phase != Phase.roll) {
        final (p, a) = randomMove(g, rng);
        g.apply(p, a);
      }
      final before = g.events.length;
      expect(g.apply(g.currentPlayer, const RollDice()), isNull);
      final rolls = g.events.sublist(before).whereType<DiceRolled>().toList();
      expect(rolls.length, 2);
      expect(rolls[0].d1 + rolls[0].d2, isNot(rolls[1].d1 + rolls[1].d2));
    }
  });

  test('building a road gives a neutral player one too', () {
    final g = toMain(3);
    final p = g.currentPlayer;
    g.players[p].hand.add(Costs.road);
    g.bank.subtract(Costs.road);
    final neutralRoads = g.edgeOwner.where((o) => o != null && o >= 2).length;
    final spot = g.legalRoadSpots(p).first;
    expect(g.apply(p, PlaceRoad(spot)), isNull);
    expect(g.edgeOwner.where((o) => o != null && o >= 2).length, neutralRoads + 1);
  });

  test('the robber can be sent home for a token', () {
    final g = toMain(5);
    final p = g.currentPlayer;
    final desert = g.board.hexes.firstWhere((h) => h.terrain == Terrain.desert).id;
    g.robberHex = (desert + 1) % g.board.hexes.length;
    final tokens = g.tradeTokens[p];
    expect(g.apply(p, const RobberToDesert()), isNull);
    expect(g.robberHex, desert);
    expect(g.tradeTokens[p], tokens - g.tokenCost(p));
    expect(g.apply(p, const RobberToDesert()), isNotNull, reason: 'one token action a turn');
  });
}
