import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/engine/actions.dart';
import 'package:hexlands/engine/board.dart';
import 'package:hexlands/engine/events.dart';
import 'package:hexlands/engine/game.dart';
import 'package:hexlands/engine/settings.dart';
import 'package:hexlands/engine/types.dart';

import 'random_player.dart';

void ok(String? error) => expect(error, isNull);

Game setUp56({int players = 5, int seed = 1, GameSettings settings = const GameSettings()}) {
  final g = Game.create(playerNames: List.generate(players, (i) => 'P$i'), seed: seed, settings: settings);
  final rng = Random(seed);
  while (g.isSetup) {
    final (p, a) = randomMove(g, rng);
    ok(g.apply(p, a));
  }
  return g;
}

void main() {
  group('5-6 players', () {
    test('the board is the 30-tile island of the extension', () {
      for (var seed = 0; seed < 30; seed++) {
        final b = Board.generate(Random(seed), const GameSettings(), 6);
        expect(b.hexes.length, 30);
        expect(b.hexes.where((h) => h.terrain == Terrain.desert).length, 2);
        expect(b.hexes.where((h) => h.number != null).length, 28);
        expect(b.ports.length, 11);
        // Rows of 3, 4, 5, 6, 5, 4, 3.
        final rows = <int, int>{};
        for (final h in b.hexes) {
          rows[h.r] = (rows[h.r] ?? 0) + 1;
        }
        expect([for (var r = -3; r <= 3; r++) rows[r]], [3, 4, 5, 6, 5, 4, 3]);
        // One connected island.
        final seen = <int>{0};
        final todo = [0];
        while (todo.isNotEmpty) {
          for (final n in b.hexes[todo.removeLast()].neighbors) {
            if (seen.add(n)) todo.add(n);
          }
        }
        expect(seen.length, 30);
        // Red numbers never touch.
        bool red(int? n) => n == 6 || n == 8;
        for (final h in b.hexes) {
          if (red(h.number)) expect(h.neighbors.any((n) => red(b.hexes[n].number)), isFalse, reason: 'seed $seed');
        }
      }
    });

    test('big boards and seafarers lay out for 6 players', () {
      for (var seed = 0; seed < 15; seed++) {
        for (final s in const [
          GameSettings(bigMap: true),
          GameSettings(mode: GameMode.seafarers),
          GameSettings(mode: GameMode.seafarers, bigMap: true),
        ]) {
          final b = Board.generate(Random(seed), s, 6);
          expect(b.hexes.where((h) => h.island == 0).length, greaterThanOrEqualTo(30));
        }
      }
    });

    test('more cards in the bank and the deck', () {
      final g = Game.create(playerNames: List.generate(6, (i) => 'P$i'), seed: 2);
      expect(g.bank, ResourceSet.filled(24));
      expect(g.devDeck.length, 34);
      expect(g.devDeck.where((c) => c == DevCard.knight).length, 20);
      final small = Game.create(playerNames: List.generate(4, (i) => 'P$i'), seed: 2);
      expect(small.bank, ResourceSet.filled(19));
      expect(small.devDeck.length, 25);
    });

    test('too many players is refused', () {
      expect(() => Game.create(playerNames: List.generate(7, (i) => 'P$i'), seed: 1), throwsArgumentError);
    });

    test('after each turn everyone else gets a bonus build, in order', () {
      final g = setUp56(players: 5, seed: 4);
      final owner = g.currentPlayer;
      ok(g.apply(owner, const RollDice()));
      while (g.phase != Phase.main) {
        final (p, a) = randomMove(g, Random(9));
        ok(g.apply(p, a));
      }
      final turn = g.turn;
      ok(g.apply(owner, const EndTurn()));
      expect(g.phase, Phase.specialBuild);
      expect(g.events.last, isA<SpecialBuildStarted>());
      // Everyone else in turn order (by the starting roll).
      final order = g.turnOrder;
      final at = order.indexOf(owner);
      for (var i = 1; i < 5; i++) {
        final builder = order[(at + i) % 5];
        expect(g.currentPlayer, builder);
        expect(g.turn, turn, reason: 'the bonus build is part of the same turn');
        // Building is allowed, trading and playing cards are not.
        g.players[builder].hand.add(Costs.road);
        g.bank.subtract(Costs.road);
        final spots = g.legalRoadSpots(builder);
        if (spots.isNotEmpty) ok(g.apply(builder, PlaceRoad(spots.first)));
        expect(g.apply(builder, BankTrade(ResourceSet.of(wood: 4), ResourceSet.of(ore: 1))), isNotNull);
        expect(g.apply(builder, ProposeTrade(ResourceSet.of(wood: 1), ResourceSet.of(ore: 1))), isNotNull);
        expect(g.apply(builder, const RollDice()), isNotNull);
        // Someone else can't build out of turn.
        expect(g.apply(order[(at + i + 1) % 5], const EndTurn()), isNotNull);
        ok(g.apply(builder, const EndTurn()));
      }
      expect(g.phase, Phase.roll);
      expect(g.currentPlayer, order[(at + 1) % 5]);
      expect(g.turn, turn + 1);
      expect(g.hasRolled, isFalse);
    });

    test('a card bought in the bonus build can be played on your next turn', () {
      final g = setUp56(players: 5, seed: 6);
      final owner = g.currentPlayer;
      ok(g.apply(owner, const RollDice()));
      while (g.phase != Phase.main) {
        final (p, a) = randomMove(g, Random(3));
        ok(g.apply(p, a));
      }
      ok(g.apply(owner, const EndTurn()));
      final buyer = g.currentPlayer;
      g.players[buyer].hand.add(Costs.devCard);
      g.bank.subtract(Costs.devCard);
      ok(g.apply(buyer, const BuyDevCard()));
      ok(g.apply(buyer, const EndTurn()));
      expect(g.players[buyer].devCards.length, 1);
      expect(g.players[buyer].newDevCards, isEmpty);
    });

    test('4 players have no bonus build', () {
      final g = setUp56(players: 4, seed: 4);
      final owner = g.currentPlayer;
      ok(g.apply(owner, const RollDice()));
      while (g.phase != Phase.main) {
        final (p, a) = randomMove(g, Random(9));
        ok(g.apply(p, a));
      }
      ok(g.apply(owner, const EndTurn()));
      expect(g.phase, Phase.roll);
    });

    for (final s in const [GameSettings(), GameSettings(mode: GameMode.seafarers, pointsToWin: 12)]) {
      test('random ${s.mode.name} games with 5 and 6 players stay consistent', () {
        var finished = 0;
        const games = 24;
        for (var seed = 0; seed < games; seed++) {
          final n = 5 + seed % 2;
          final g = Game.create(playerNames: List.generate(n, (i) => 'P$i'), seed: seed, settings: s);
          final rng = Random(seed * 13 + 5);
          for (var step = 0; step < 12000 && g.phase != Phase.gameOver; step++) {
            final (p, a) = randomMove(g, rng);
            final err = g.apply(p, a);
            if (err != null && a is! BankTrade && a is! PlayYearOfPlenty) {
              fail('seed $seed step $step: ${a.runtimeType} by $p rejected: $err (phase ${g.phase})');
            }
            answerTradeOffers(g, rng);
            for (final r in Resource.basics) {
              final total = g.bank[r] + g.players.fold(0, (sum, pl) => sum + pl.hand[r]);
              expect(total, 24, reason: 'seed $seed step $step: ${r.name} not conserved');
            }
          }
          if (g.phase == Phase.gameOver) {
            finished++;
            expect(g.victoryPoints(g.winner!), greaterThanOrEqualTo(s.pointsToWin));
          }
        }
        expect(finished, greaterThan(games ~/ 3));
      }, timeout: const Timeout(Duration(minutes: 4)));
    }
  });
}
