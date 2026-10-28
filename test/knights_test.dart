import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/engine/actions.dart';
import 'package:hexlands/engine/events.dart';
import 'package:hexlands/engine/game.dart';
import 'package:hexlands/engine/settings.dart';
import 'package:hexlands/engine/types.dart';
import 'package:hexlands/net/protocol.dart';

import 'random_player.dart';

void ok(String? error) => expect(error, isNull);

const knights = GameSettings(knights: true, pointsToWin: 13);

Game setUpKnights({int players = 3, int seed = 1, GameSettings settings = knights}) {
  final g = Game.create(playerNames: List.generate(players, (i) => 'P$i'), seed: seed, settings: settings);
  final rng = Random(seed);
  while (g.isSetup) {
    final (p, a) = randomMove(g, rng);
    ok(g.apply(p, a));
  }
  return g;
}

/// Rolls and settles whatever the roll needs, so the current player is in
/// the main phase.
void rollToMain(Game g, Random rng) {
  final p = g.currentPlayer;
  ok(g.apply(p, const RollDice()));
  while (g.phase != Phase.main && g.phase != Phase.gameOver) {
    final (q, a) = randomMove(g, rng);
    ok(g.apply(q, a));
  }
}

void give(Game g, int p, ResourceSet cards) {
  g.players[p].hand.add(cards);
  g.bank.subtract(cards);
}

void main() {
  group('knights & barbarians', () {
    test('starts with a settlement and a city, commodities in the bank, no development cards', () {
      final g = setUpKnights();
      for (final pl in g.players) {
        expect(pl.settlementsBuilt, 1);
        expect(pl.citiesBuilt, 1);
      }
      for (final c in Resource.commodities) {
        expect(g.bank[c], Rules.commoditiesPerType);
      }
      expect(g.devDeck, isEmpty);
      for (final t in Track.values) {
        expect(g.ck!.decks[t]!.length, 18);
      }
      expect(g.apply(g.currentPlayer, const BuyDevCard()), isNotNull);
    });

    test('a city on forest, pasture or mountains makes a commodity', () {
      // Find a seed and roll where some city sits on such a tile.
      for (var seed = 0; seed < 40; seed++) {
        final g = setUpKnights(seed: seed);
        final before = [for (final pl in g.players) pl.hand.commodityTotal];
        rollToMain(g, Random(seed));
        final total = g.lastRoll!.$1 + g.lastRoll!.$2;
        var expected = 0;
        for (final h in g.board.hexes) {
          if (h.number != total || h.id == g.robberHex) continue;
          if (![Terrain.forest, Terrain.pasture, Terrain.mountains].contains(h.terrain)) continue;
          expected += h.vertices.where((v) => g.vertexBuilding[v] == Building.city).length;
        }
        final after = g.players.fold(0, (s, pl) => s + pl.hand.commodityTotal);
        if (expected > 0) {
          expect(after - before.fold(0, (a, b) => a + b), expected, reason: 'seed $seed');
          return;
        }
      }
      fail('no roll ever hit a city on a commodity tile');
    });

    test('knights are built along roads, activated with grain and move along roads', () {
      final g = setUpKnights(seed: 5);
      final rng = Random(5);
      rollToMain(g, rng);
      final p = g.currentPlayer;
      give(g, p, Costs.knight + Costs.activateKnight);
      final spots = g.legalKnightSpots(p);
      expect(spots, isNotEmpty);
      ok(g.apply(p, BuildKnight(spots.first)));
      expect(g.ck!.knights[spots.first]!.level, 1);
      expect(g.knightStrength(p), 0, reason: 'a new knight is inactive');
      ok(g.apply(p, ActivateKnight(spots.first)));
      expect(g.knightStrength(p), 1);
      // Activated this turn: it can't act until the next one.
      expect(g.actingKnights(p), isEmpty);
      // Nobody can build a settlement on a knight's corner.
      expect(g.canPlaceSettlementAt(p, spots.first), isFalse);
    });

    test('a promotion to mighty needs the fortress', () {
      final g = setUpKnights(seed: 6);
      rollToMain(g, Random(6));
      final p = g.currentPlayer;
      final v = g.legalKnightSpots(p).first;
      g.ck!.knights[v] = KnightPiece(p, level: 2);
      give(g, p, Costs.promoteKnight);
      expect(g.apply(p, PromoteKnight(v)), contains('Fortress'));
      g.ck!.levels[p][Track.politics.index] = 3;
      ok(g.apply(p, PromoteKnight(v)));
      expect(g.ck!.knights[v]!.level, 3);
    });

    test('improvements cost more each level and level 4 earns the metropolis', () {
      final g = setUpKnights(seed: 7);
      rollToMain(g, Random(7));
      final p = g.currentPlayer;
      give(g, p, ResourceSet.of(cloth: 10));
      for (var level = 1; level <= 4; level++) {
        final before = g.players[p].hand[Resource.cloth];
        ok(g.apply(p, const ImproveCity(Track.trade)));
        expect(before - g.players[p].hand[Resource.cloth], level);
      }
      expect(g.ck!.metropolis[Track.trade], isNotNull);
      expect(g.metropolisCount(p), 1);
      // A metropolis is worth 2 more points, and the trading house trades
      // commodities 2:1.
      expect(g.tradeRatios(p)[Resource.paper], 2);
      expect(g.pillageable(p), isNot(contains(g.ck!.metropolis[Track.trade])));
    });

    test('city walls raise the discard limit', () {
      final g = setUpKnights(seed: 8);
      rollToMain(g, Random(8));
      final p = g.currentPlayer;
      give(g, p, Costs.cityWall);
      final city = g.wallSpots(p).single;
      ok(g.apply(p, BuildCityWall(city)));
      expect(g.discardLimit(p), 9);
      expect(g.wallSpots(p), isEmpty);
    });

    test('an opponent knight blocks roads', () {
      final g = setUpKnights(seed: 9);
      rollToMain(g, Random(9));
      final p = g.currentPlayer;
      final roads = g.legalRoadSpots(p);
      // Put another player's knight at the far end of one of those spots.
      final e = g.board.edges[roads.first];
      final far = g.vertexOwner[e.a] == p ? e.b : e.a;
      if (g.vertexOwner[far] == null) {
        g.ck!.knights[far] = KnightPiece((p + 1) % 3);
        final beyond = [for (final x in g.board.vertices[far].edges) if (x != e.id) x];
        g.edgeOwner[e.id] = p;
        for (final x in beyond) {
          // Only a connection at the other end can still allow it.
          final other = g.board.edges[x].other(far);
          final there = g.vertexOwner[other];
          final viaOther = there == p ||
              (there == null &&
                  g.ck!.knights[other] == null &&
                  g.board.vertices[other].edges.any((o) => o != x && g.edgeOwner[o] == p));
          if (g.edgeOwner[x] == null && g.shipOwner[x] == null) expect(g.canPlaceRoadAt(p, x), viaOther);
        }
      }
    });

    test('progress card actions survive the trip over the network', () {
      const actions = <GameAction>[
        BuildKnight(3),
        ActivateKnight(4),
        PromoteKnight(5),
        MoveKnight(1, 2),
        ChaseRobber(7),
        RetreatKnight(8),
        BuildCityWall(9),
        ImproveCity(Track.science),
        PlayProgress(ProgressCard.commercialHarbor, targets: [1, 2], resources: [Resource.wood, Resource.ore]),
        DiscardProgress(ProgressCard.spy),
        PickProgressDeck(Track.politics),
        PillageCity(11),
        PickKnight(12),
      ];
      for (final a in actions) {
        final back = actionFromJson(actionToJson(a));
        expect(actionToJson(back), actionToJson(a));
      }
      final give = actionFromJson(actionToJson(GiveCards(ResourceSet.of(coin: 1))));
      expect((give as GiveCards).cards[Resource.coin], 1);
    });

    for (final s in [
      knights,
      knights.copyWith(mode: GameMode.seafarers, pointsToWin: 14),
    ]) {
      test('random ${s.mode.name} games follow the rules and stay consistent', () {
        var finished = 0;
        var attacks = 0;
        const games = 30;
        for (var seed = 0; seed < games; seed++) {
          final n = 3 + seed % 4;
          final g = Game.create(playerNames: List.generate(n, (i) => 'P$i'), seed: seed, settings: s);
          final rng = Random(seed * 7 + 1);
          final bank = n > 4 ? 24 : 19;
          for (var step = 0; step < 15000 && g.phase != Phase.gameOver; step++) {
            final (p, a) = randomMove(g, rng);
            final err = g.apply(p, a);
            if (err != null && a is! BankTrade && a is! PlayYearOfPlenty) {
              fail('seed $seed step $step: ${a.runtimeType} ${a is PlayProgress ? a.card : ''} by $p '
                  'rejected: $err (phase ${g.phase})');
            }
            answerTradeOffers(g, rng);
            for (final r in Resource.values) {
              final total = g.bank[r] + g.players.fold(0, (sum, pl) => sum + pl.hand[r]);
              expect(total, r.isCommodity ? Rules.commoditiesPerType : bank,
                  reason: 'seed $seed step $step: ${r.name} not conserved');
            }
            if (step % 20 == 0) {
              final ck = g.ck!;
              final points = ck.progressPoints.fold(0, (a, b) => a + b);
              final cards = ck.decks.values.fold(0, (sum, d) => sum + d.length) +
                  ck.hands.fold(0, (sum, h) => sum + h.length);
              expect(cards + points, 54, reason: 'seed $seed: progress cards not conserved');
              for (var p = 0; p < n; p++) {
                for (var l = 1; l <= 3; l++) {
                  expect(g.knightCount(p, l), lessThanOrEqualTo(Rules.knightsPerLevel));
                }
                expect(g.wallCount(p), lessThanOrEqualTo(Rules.maxCityWalls));
              }
              for (final MapEntry(key: t, value: v) in ck.metropolis.entries) {
                expect(g.vertexBuilding[v], Building.city);
                expect(ck.level(g.vertexOwner[v]!, t), greaterThanOrEqualTo(Rules.metropolisLevel));
              }
              for (final v in ck.walls) {
                expect(g.vertexBuilding[v], Building.city, reason: 'walls stand around cities');
              }
              for (final v in ck.knights.keys) {
                expect(g.vertexOwner[v], isNull, reason: 'a knight and a town on one corner');
              }
              if (!ck.barbariansHaveAttacked) expect(g.robberHex, g.board.desert.id);
              expect(gameDigest(g), isNotEmpty);
            }
          }
          attacks += g.events.whereType<BarbarianAttack>().length;
          if (g.phase == Phase.gameOver) {
            finished++;
            expect(g.victoryPoints(g.winner!), greaterThanOrEqualTo(s.pointsToWin));
          }
        }
        expect(attacks, greaterThan(games), reason: 'the barbarians should land now and then');
        expect(finished, greaterThan(2), reason: 'random games should be able to finish');
      }, timeout: const Timeout(Duration(minutes: 6)));
    }
  });
}
