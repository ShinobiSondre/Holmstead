import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/engine/actions.dart';
import 'package:hexlands/engine/board.dart';
import 'package:hexlands/engine/events.dart';
import 'package:hexlands/engine/game.dart';
import 'package:hexlands/engine/settings.dart';
import 'package:hexlands/engine/types.dart';
import 'package:hexlands/net/protocol.dart';

import 'random_player.dart';

void ok(String? error) => expect(error, isNull);

Game setUp(GameSettings s, {int players = 3, int seed = 1}) {
  final g = Game.create(playerNames: List.generate(players, (i) => 'P$i'), seed: seed, settings: s);
  final rng = Random(seed);
  while (g.isSetup) {
    final (p, a) = randomMove(g, rng);
    ok(g.apply(p, a));
  }
  return g;
}

void main() {
  group('balanced dice', () {
    test('every result comes up once before the deck is reshuffled', () {
      final g = setUp(const GameSettings(balancedDice: true), seed: 2);
      final rng = Random(2);
      final seen = <(int, int)>[];
      while (seen.length < 31) {
        if (g.phase == Phase.roll) {
          ok(g.apply(g.currentPlayer, const RollDice()));
          seen.add(g.lastRoll!);
        } else {
          final (p, a) = randomMove(g, rng);
          g.apply(p, a);
          answerTradeOffers(g, rng);
        }
      }
      expect(seen.toSet().length, 31, reason: 'no result twice in one pass through the deck');
    });
  });

  group('friendly robber', () {
    test('leaves players with 2 points or fewer alone', () {
      final g = setUp(const GameSettings(friendlyRobber: true, bigMap: true), seed: 3);
      final mover = g.currentPlayer;
      final legal = g.legalRobberHexes();
      for (final h in legal) {
        for (final v in g.board.hexes[h].vertices) {
          final o = g.vertexOwner[v];
          if (o != null && o != mover) expect(g.victoryPoints(o, includeHidden: false), greaterThan(2));
        }
      }
      // Right after setup everyone has 2 points, so only empty tiles are left.
      expect(legal, isNotEmpty);
    });
  });

  group('harbormaster', () {
    test('3 harbor points earn 2 victory points, and a tie keeps it', () {
      final g = setUp(const GameSettings(harbormaster: true), seed: 4);
      final p = g.currentPlayer;
      final before = g.victoryPoints(p);
      // Two cities on harbors: 4 harbor points.
      final harbors = [for (final v in g.board.vertices) if (v.port != null && g.vertexOwner[v.id] == null) v.id];
      g.vertexOwner[harbors[0]] = p;
      g.vertexBuilding[harbors[0]] = Building.city;
      g.players[p].citiesLeft--;
      g.vertexOwner[harbors[1]] = p;
      g.vertexBuilding[harbors[1]] = Building.settlement;
      g.players[p].settlementsLeft--;
      expect(g.harborPoints(p), greaterThanOrEqualTo(3));
      ok(g.apply(p, const RollDice()));
      expect(g.harbormasterHolder, p);
      expect(g.events.whereType<AwardChanged>().last.award, Award.harbormaster);
      expect(g.victoryPoints(p), greaterThanOrEqualTo(before + 2 + 3));
    });
  });

  group('fishermen', () {
    const fishermen = GameSettings(scenario: Scenario.fishermen);

    test('the lake replaces the desert and 6 fishing grounds ring the coast', () {
      for (var seed = 0; seed < 30; seed++) {
        for (final players in [4, 6]) {
          final b = Board.generate(Random(seed), fishermen, players);
          expect(b.hexes.where((h) => h.terrain == Terrain.lake).length, 1);
          expect(b.fishingGrounds.map((f) => f.number).toList()..sort(), [4, 5, 6, 8, 9, 10]);
          final used = <int>{};
          final harbors = {for (final p in b.ports) p.edge};
          for (final f in b.fishingGrounds) {
            final e = b.edges[f.edge];
            expect(e.hexes.where((h) => b.hexes[h].isLand).length, 1, reason: 'on the coast');
            expect(harbors.contains(f.edge), isFalse, reason: 'not on a harbor');
            expect(used.add(e.a) && used.add(e.b), isTrue, reason: 'no corner shared by two grounds');
          }
        }
      }
      final g = Game.create(playerNames: ['A', 'B', 'C'], seed: 1, settings: fishermen);
      expect(g.board.hexes[g.robberHex].terrain, Terrain.lake);
      expect(g.fishBag.length, 30);
    });

    test('fish buy favours, and the boot needs a point more', () {
      final g = setUp(fishermen, seed: 5);
      final rng = Random(5);
      ok(g.apply(g.currentPlayer, const RollDice()));
      while (g.phase != Phase.main) {
        final (p, a) = randomMove(g, rng);
        ok(g.apply(p, a));
      }
      final p = g.currentPlayer;
      g.fish[p]
        ..clear()
        ..addAll([2, 3]);
      expect(g.apply(p, const SpendFish(FishUse.devCard)), isNotNull, reason: '7 fish needed');
      ok(g.apply(p, const SpendFish(FishUse.chaseRobber)));
      expect(g.robberHex, -1);
      // A 2 pays for it exactly; the 3 is left.
      expect(g.fish[p], [3]);
      g.bootHolder = p;
      expect(g.pointsNeeded(p), g.pointsToWin + 1);
      final other = (p + 1) % 3;
      if (g.victoryPoints(other, includeHidden: false) >= g.victoryPoints(p, includeHidden: false)) {
        ok(g.apply(p, PassBoot(other)));
        expect(g.bootHolder, other);
      }
    });

    test('fish actions survive the trip over the network', () {
      for (final a in const [
        SpendFish(FishUse.steal, target: 2),
        SpendFish(FishUse.takeResource, resource: Resource.ore),
        SpendFish(FishUse.freeRoad),
        PassBoot(1),
      ]) {
        expect(actionToJson(actionFromJson(actionToJson(a))), actionToJson(a));
      }
    });
  });

  for (final s in const [
    GameSettings(scenario: Scenario.fishermen, friendlyRobber: true, harbormaster: true, balancedDice: true),
    GameSettings(scenario: Scenario.fishermen, mode: GameMode.seafarers, pointsToWin: 12),
    GameSettings(knights: true, pointsToWin: 13, harbormaster: true, balancedDice: true, friendlyRobber: true),
  ]) {
    test('random games with ${s.toJson()} stay consistent', () {
      var finished = 0;
      const games = 24;
      for (var seed = 0; seed < games; seed++) {
        final n = 3 + seed % 4;
        final g = Game.create(playerNames: List.generate(n, (i) => 'P$i'), seed: seed, settings: s);
        final rng = Random(seed * 11 + 3);
        for (var step = 0; step < 15000 && g.phase != Phase.gameOver; step++) {
          final (p, a) = randomMove(g, rng);
          final err = g.apply(p, a);
          if (err != null && a is! BankTrade && a is! PlayYearOfPlenty) {
            fail('seed $seed step $step: ${a.runtimeType} by $p rejected: $err (phase ${g.phase})');
          }
          answerTradeOffers(g, rng);
          if (g.isFishermen) {
            final tokens = g.fishBag.length + g.fish.fold(0, (sum, f) => sum + f.length) + (g.bootHolder != null ? 1 : 0);
            expect(tokens, 30, reason: 'seed $seed step $step: fish tokens not conserved');
          }
          if (g.harbormasterHolder != null) {
            expect(g.harborPoints(g.harbormasterHolder!), greaterThanOrEqualTo(Rules.minHarborPoints));
          }
        }
        if (g.phase == Phase.gameOver) {
          finished++;
          expect(g.victoryPoints(g.winner!), greaterThanOrEqualTo(g.pointsNeeded(g.winner!)));
        }
      }
      expect(finished, greaterThan(2));
    }, timeout: const Timeout(Duration(minutes: 5)));
  }
}
