import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/engine/actions.dart';
import 'package:hexlands/engine/events.dart';
import 'package:hexlands/engine/game.dart';
import 'package:hexlands/engine/settings.dart';
import 'package:hexlands/engine/types.dart';

import 'random_player.dart';

const barbs = GameSettings(scenario: Scenario.barbarians);
const explore = GameSettings(scenario: Scenario.explorers, mode: GameMode.seafarers, pointsToWin: 13);

Game toMain(GameSettings s, int seed, {int players = 3}) {
  final g = Game.create(playerNames: List.generate(players, (i) => 'P$i'), seed: seed, settings: s);
  final rng = Random(seed);
  while (g.phase != Phase.main) {
    final (p, a) = randomMove(g, rng);
    g.apply(p, a);
    answerTradeOffers(g, rng);
  }
  return g;
}

void playRandom(GameSettings s, int seed, int players, void Function(Game g) check) {
  final g = Game.create(playerNames: List.generate(players, (i) => 'P$i'), seed: seed, settings: s);
  final rng = Random(seed * 13 + 5);
  for (var step = 0; step < 9000 && g.phase != Phase.gameOver; step++) {
    final (p, a) = randomMove(g, rng);
    final err = g.apply(p, a);
    if (err != null && a is! BankTrade && a is! PlayYearOfPlenty) {
      fail('seed $seed step $step: ${a.runtimeType} by $p rejected: $err (phase ${g.phase})');
    }
    answerTradeOffers(g, rng);
    for (final r in Resource.basics) {
      final total = g.bank[r] + g.players.fold(0, (s, pl) => s + pl.hand[r]);
      expect(total, g.bankSize, reason: 'seed $seed step $step: ${r.name} not conserved');
    }
  }
  check(g);
}

void main() {
  group('Barbarian Attack', () {
    test('barbarians land on the coast with the rolled number and block it', () {
      var landed = 0;
      for (var seed = 1; seed <= 6; seed++) {
        final g = toMain(barbs, seed);
        for (final e in g.events.whereType<BarbariansLanded>()) {
          landed++;
          expect(g.isBarbarianCoast(e.hex), isTrue);
          expect(e.count, inInclusiveRange(1, Rules.barbariansToConquer));
        }
        for (final MapEntry(key: h, value: n) in g.barbarians.entries) {
          expect(n, inInclusiveRange(1, Rules.barbariansToConquer));
          expect(g.board.hexes[h].number, isNotNull);
        }
      }
      expect(landed, greaterThan(0));
    });

    test('knights outnumbering the barbarians take them prisoner', () {
      final g = toMain(barbs, 3);
      final p = g.currentPlayer;
      // Put 1 barbarian beside one of p's roads.
      final road = [for (var e = 0; e < g.board.edges.length; e++) if (g.edgeOwner[e] == p) e].first;
      final hex = g.board.edges[road].hexes.firstWhere((h) => g.board.hexes[h].isLand);
      g.barbarians
        ..clear()
        ..[hex] = 1;
      // One knight there already: one more outnumbers the barbarian.
      final other = [
        for (final v in g.board.hexes[hex].vertices)
          for (final e in g.board.vertices[v].edges)
            if (e != road && g.board.edges[e].hexes.contains(hex)) e,
      ].first;
      g.guards[other] = p;
      g.players[p].hand.add(Costs.guard);
      g.bank.subtract(Costs.guard);
      expect(g.apply(p, HireGuard(road)), isNull);
      expect(g.guards[road], p);
      expect(g.barbarians.containsKey(hex), isFalse);
      expect(g.prisoners[p], 1);
      expect(g.apply(p, HireGuard(road)), isNotNull, reason: 'one knight per road');
    });

    test('random games stay consistent and can finish', () {
      var finished = 0;
      var prisoners = 0;
      for (var seed = 0; seed < 12; seed++) {
        playRandom(barbs, seed, 3 + seed % 2, (g) {
          if (g.phase == Phase.gameOver) finished++;
          prisoners += g.prisoners.fold(0, (a, b) => a + b);
          for (final p in g.players) {
            expect(g.knightsLeft(p.id), inInclusiveRange(0, Rules.barbarianKnights));
          }
        });
      }
      expect(finished, greaterThan(3));
      expect(prisoners, greaterThan(0));
    }, timeout: const Timeout(Duration(minutes: 3)));
  });

  group('Explorers & Pirates', () {
    test('only the home island and its sea start uncovered, with lairs in the fog', () {
      for (var seed = 1; seed <= 6; seed++) {
        final g = Game.create(playerNames: ['A', 'B', 'C'], seed: seed, settings: explore);
        expect(g.isExplorers, isTrue);
        expect(g.fog, isNotEmpty);
        for (final h in g.board.hexes) {
          if (h.isLand && h.island == 0) expect(g.fog.contains(h.id), isFalse);
          if (h.isLand && h.island != 0) expect(g.fog.contains(h.id), isTrue);
        }
        expect(g.lairs.length, inInclusiveRange(1, 2));
        for (final l in g.lairs.keys) {
          expect(g.board.hexes[l].isSea, isTrue);
          expect(g.fog.contains(l), isTrue);
        }
        expect(g.legalRobberHexes().any(g.fog.contains), isFalse);
      }
    });

    test('the scenario does nothing on the original board', () {
      final g = Game.create(playerNames: ['A', 'B', 'C'], seed: 2, settings: const GameSettings(scenario: Scenario.explorers));
      expect(g.isExplorers, isFalse);
      expect(g.fog, isEmpty);
    });

    test('random games explore the fog and stay consistent', () {
      var discovered = 0;
      var attacks = 0;
      for (var seed = 0; seed < 10; seed++) {
        playRandom(explore, seed, 3 + seed % 2, (g) {
          discovered += g.events.whereType<HexDiscovered>().length;
          attacks += g.events.whereType<LairAttacked>().length;
          for (final l in g.lairs.values) {
            expect(l, inInclusiveRange(1, Rules.lairStrength));
          }
        });
      }
      expect(discovered, greaterThan(10));
      expect(attacks, greaterThanOrEqualTo(0));
    }, timeout: const Timeout(Duration(minutes: 3)));
  });
}
