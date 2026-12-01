import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/engine/actions.dart';
import 'package:hexlands/engine/board.dart';
import 'package:hexlands/engine/card_tracker.dart';
import 'package:hexlands/engine/events.dart';
import 'package:hexlands/engine/game.dart';
import 'package:hexlands/engine/settings.dart';
import 'package:hexlands/engine/types.dart';

import 'random_player.dart';

void ok(String? error) => expect(error, isNull);

/// Plays through setup with fixed choices so tests can start in the main game.
Game setUpGame({int players = 3, int seed = 1}) {
  final g = Game.create(playerNames: List.generate(players, (i) => 'P$i'), seed: seed);
  final rng = Random(seed);
  while (g.isSetup) {
    final (p, a) = randomMove(g, rng);
    ok(g.apply(p, a));
  }
  return g;
}

void main() {
  group('board', () {
    test('has base game geometry', () {
      final b = Board.generate(Random(1));
      expect(b.hexes.length, 19);
      expect(b.vertices.length, 54);
      expect(b.edges.length, 72);
      expect(b.ports.length, 9);
      expect(b.edges.where((e) => e.hexes.length == 1).length, 30);
      expect(b.vertices.where((v) => v.port != null).length, 18);
    });

    test('has base game tiles and tokens', () {
      for (var seed = 0; seed < 50; seed++) {
        final b = Board.generate(Random(seed));
        int count(Terrain t) => b.hexes.where((h) => h.terrain == t).length;
        expect([for (final t in Terrain.values.take(6)) count(t)], [4, 3, 4, 4, 3, 1]);
        expect(count(Terrain.sea) + count(Terrain.gold), 0);
        expect(b.desert.number, isNull);
        final numbers = [for (final h in b.hexes) if (h.number != null) h.number!]..sort();
        expect(numbers, [2, 3, 3, 4, 4, 5, 5, 6, 6, 8, 8, 9, 9, 10, 10, 11, 11, 12]);
        for (final h in b.hexes.where((h) => h.number == 6 || h.number == 8)) {
          for (final n in h.neighbors) {
            expect([6, 8], isNot(contains(b.hexes[n].number)), reason: 'red numbers touch (seed $seed)');
          }
        }
        expect(b.ports.where((p) => p.resource == null).length, 4);
      }
    });

    test('ports never share a vertex', () {
      final b = Board.generate(Random(3));
      final used = <int>{};
      for (final p in b.ports) {
        final e = b.edges[p.edge];
        expect(used.add(e.a), isTrue);
        expect(used.add(e.b), isTrue);
      }
    });
  });

  group('setup', () {
    test('snake order and starting resources', () {
      final g = Game.create(playerNames: ['A', 'B', 'C'], seed: 7);
      final order = <int>[];
      while (g.isSetup) {
        order.add(g.currentPlayer);
        final p = g.currentPlayer;
        final v = g.legalSettlementSpots(p).first;
        ok(g.apply(p, PlaceSettlement(v)));
        ok(g.apply(p, PlaceRoad(g.legalRoadSpots(p).first)));
      }
      final f = g.firstPlayer;
      // Highest roll first, then the next highest; back the other way.
      final o = g.turnOrder;
      expect(o.first, f);
      expect(o.toSet(), {0, 1, 2});
      expect(order, [o[0], o[1], o[2], o[2], o[1], o[0]]);
      final roll = g.events.whereType<StartingRoll>().single;
      final firstTotals = {for (final MapEntry(key: p, value: d) in roll.rounds.first.entries) p: d.$1 + d.$2};
      for (var i = 1; i < 3; i++) {
        expect(firstTotals[o[i - 1]]!, greaterThanOrEqualTo(firstTotals[o[i]]!), reason: 'higher rolls go first');
      }
      expect(g.phase, Phase.roll);
      expect(g.currentPlayer, f);
      final starting = g.events.whereType<Produced>().where((e) => e.startingResources).length;
      expect(starting, greaterThan(0));
    });

    test('distance rule', () {
      final g = Game.create(playerNames: ['A', 'B'], seed: 2);
      final a = g.currentPlayer, b = 1 - a;
      final v = g.legalSettlementSpots(a).first;
      ok(g.apply(a, PlaceSettlement(v)));
      expect(g.phase, Phase.setupRoad);
      ok(g.apply(a, PlaceRoad(g.legalRoadSpots(a).first)));
      for (final n in g.board.vertices[v].neighbors) {
        expect(g.apply(b, PlaceSettlement(n)), isNotNull);
      }
    });

    test('setup road must touch the new settlement', () {
      final g = Game.create(playerNames: ['A', 'B'], seed: 2);
      final a = g.currentPlayer;
      final v = g.legalSettlementSpots(a).first;
      ok(g.apply(a, PlaceSettlement(v)));
      final far = g.board.edges.firstWhere((e) => e.a != v && e.b != v);
      expect(g.apply(a, PlaceRoad(far.id)), isNotNull);
    });

    test('a dice roll picks who starts, re-rolling ties', () {
      final starters = <int>{};
      for (var seed = 0; seed < 200; seed++) {
        final g = Game.create(playerNames: ['A', 'B', 'C', 'D'], seed: seed);
        final roll = g.events.whereType<StartingRoll>().single;
        expect(roll.first, g.firstPlayer);
        expect(g.currentPlayer, g.firstPlayer);
        expect(roll.rounds.first.keys.toSet(), {0, 1, 2, 3});
        for (final round in roll.rounds) {
          final best = round.values.map((d) => d.$1 + d.$2).reduce(max);
          final leaders = [for (final e in round.entries) if (e.value.$1 + e.value.$2 == best) e.key];
          if (round == roll.rounds.last) {
            expect(leaders, [roll.first]);
          } else {
            expect(leaders.length, greaterThan(1));
            expect(roll.rounds[roll.rounds.indexOf(round) + 1].keys.toSet(), leaders.toSet());
          }
        }
        starters.add(g.firstPlayer);
      }
      expect(starters, {0, 1, 2, 3}, reason: 'every seat should get to start sometimes');
    });
  });

  group('main game', () {
    test('wrong player cannot act', () {
      final g = setUpGame();
      final p = g.currentPlayer;
      expect(g.apply((p + 1) % 3, const RollDice()), isNotNull);
      ok(g.apply(p, const RollDice()));
    });

    test('building costs resources', () {
      final g = setUpGame();
      while (g.phase != Phase.main) {
        final (p, a) = randomMove(g, Random(0));
        ok(g.apply(p, a));
      }
      final p = g.currentPlayer;
      final pl = g.players[p];
      pl.hand.add(Costs.road);
      g.bank.subtract(Costs.road);
      final before = pl.hand.copy();
      ok(g.apply(p, PlaceRoad(g.legalRoadSpots(p).first)));
      expect(pl.hand, before - Costs.road);
      expect(pl.roadsLeft, Rules.roadsPerPlayer - 3);
    });

    test('bank trade uses port ratios', () {
      final g = setUpGame();
      while (g.phase != Phase.main) {
        final (p, a) = randomMove(g, Random(0));
        ok(g.apply(p, a));
      }
      final p = g.currentPlayer;
      g.players[p].hand.add(ResourceSet.of(wood: 8));
      g.bank.subtract(ResourceSet.of(wood: 8));
      final ratio = g.tradeRatios(p)[Resource.wood]!;
      expect(g.apply(p, BankTrade(ResourceSet.of(wood: ratio - 1), ResourceSet.of(ore: 1))), isNotNull);
      ok(g.apply(p, BankTrade(ResourceSet.of(wood: ratio * 2), ResourceSet.of(ore: 1, brick: 1))));
    });

    test('player trade flow', () {
      final g = setUpGame();
      while (g.phase != Phase.main) {
        final (p, a) = randomMove(g, Random(0));
        ok(g.apply(p, a));
      }
      final p = g.currentPlayer, o = (p + 1) % 3;
      g.players[p].hand.add(ResourceSet.of(wood: 1));
      g.players[o].hand.add(ResourceSet.of(ore: 1));
      g.bank.subtract(ResourceSet.of(wood: 1, ore: 1));
      final pBefore = g.players[p].hand.copy(), oBefore = g.players[o].hand.copy();
      ok(g.apply(p, ProposeTrade(ResourceSet.of(wood: 1), ResourceSet.of(ore: 1))));
      expect(g.apply(p, ConfirmTrade(o)), isNotNull, reason: 'not accepted yet');
      ok(g.apply(o, const RespondToTrade(true)));
      ok(g.apply(p, ConfirmTrade(o)));
      expect(g.players[p].hand, pBefore - ResourceSet.of(wood: 1) + ResourceSet.of(ore: 1));
      expect(g.players[o].hand, oBefore + ResourceSet.of(wood: 1) - ResourceSet.of(ore: 1));
      expect(g.tradeOffer, isNull);
    });

    test('asking for cards and taking a counter-offer', () {
      final g = setUpGame();
      while (g.phase != Phase.main) {
        final (p, a) = randomMove(g, Random(0));
        ok(g.apply(p, a));
      }
      final p = g.currentPlayer, o = (p + 1) % 3;
      g.players[p].hand.add(ResourceSet.of(wood: 2));
      g.players[o].hand.add(ResourceSet.of(wheat: 1));
      g.bank.subtract(ResourceSet.of(wood: 2, wheat: 1));
      final pBefore = g.players[p].hand.copy(), oBefore = g.players[o].hand.copy();
      // "I need wheat": nobody can simply accept, they make an offer.
      ok(g.apply(p, ProposeTrade(ResourceSet(), ResourceSet.of(wheat: 1))));
      expect(g.apply(o, const RespondToTrade(true)), isNotNull);
      final tooMany = ResourceSet.single(Resource.wheat, g.players[o].hand[Resource.wheat] + 1);
      expect(g.apply(o, CounterTrade(tooMany, ResourceSet.of(wood: 2))), isNotNull, reason: 'not that much wheat');
      ok(g.apply(o, CounterTrade(ResourceSet.of(wheat: 1), ResourceSet.of(wood: 2))));
      expect(g.apply(o, const TakeCounter(1)), isNotNull, reason: 'only the asker takes');
      ok(g.apply(p, TakeCounter(o)));
      expect(g.players[p].hand, pBefore - ResourceSet.of(wood: 2) + ResourceSet.of(wheat: 1));
      expect(g.players[o].hand, oBefore + ResourceSet.of(wood: 2) - ResourceSet.of(wheat: 1));
      expect(g.tradeOffer, isNull);
    });

    test('dev card cannot be played the turn it is bought', () {
      final g = setUpGame();
      while (g.phase != Phase.main) {
        final (p, a) = randomMove(g, Random(0));
        ok(g.apply(p, a));
      }
      final p = g.currentPlayer;
      // Put a knight on top of the deck.
      g.devDeck.add(DevCard.knight);
      g.players[p].hand.add(Costs.devCard);
      g.bank.subtract(Costs.devCard);
      ok(g.apply(p, const BuyDevCard()));
      expect(g.apply(p, const PlayKnight()), isNotNull);
      expect(g.canPlayDevCard(p, DevCard.knight), isFalse);
    });

    test('longest road needs 5 and is blocked by opponent settlements', () {
      final g = Game.create(playerNames: ['A', 'B'], seed: 5);
      // Build a path of coastal edges for player 0.
      final b = g.board;
      final path = <int>[];
      var v = b.vertices.firstWhere((v) => v.hexes.length == 1).id;
      final visited = [v];
      while (path.length < 6) {
        final e = b.vertices[v].edges.firstWhere(
            (e) => b.edges[e].hexes.length == 1 && !visited.contains(b.edges[e].other(v)));
        path.add(e);
        v = b.edges[e].other(v);
        visited.add(v);
      }
      for (final e in path.take(5)) {
        g.edgeOwner[e] = 0;
      }
      expect(g.computeLongestRoad(0), 5);
      g.edgeOwner[path[5]] = 0;
      expect(g.computeLongestRoad(0), 6);
      // An opponent settlement in the middle splits it into 3 + 3.
      final middle = visited[3];
      g.vertexOwner[middle] = 1;
      g.vertexBuilding[middle] = Building.settlement;
      expect(g.computeLongestRoad(0), 3);
    });
  });

  test('the game ends at the chosen number of points', () {
    // 14 can be out of reach for random players (all pieces built, the awards
    // held by others), so stop at 12.
    for (final target in [5, 8, 12]) {
      final g = Game.create(playerNames: ['A', 'B', 'C'], seed: target, settings: GameSettings(pointsToWin: target));
      final rng = Random(target);
      for (var i = 0; i < 60000 && g.phase != Phase.gameOver; i++) {
        final offer = g.tradeOffer;
        if (offer != null) {
          ok(g.apply(offer.from, const CancelTrade()));
          continue;
        }
        final (p, a) = randomMove(g, rng);
        g.apply(p, a);
      }
      expect(g.phase, Phase.gameOver, reason: 'target $target');
      final vp = g.victoryPoints(g.winner!);
      expect(vp, greaterThanOrEqualTo(target));
      // Nobody reached the target earlier without the game ending.
      expect(vp, lessThan(target + 3));
    }
    expect(() => Game.create(playerNames: ['A', 'B'], settings: const GameSettings(pointsToWin: 2)), throwsArgumentError);
  });

  group('card tracker', () {
    test('exact when no unseen steals', () {
      final t = CardTracker(2, 0);
      t.sync([
        Produced({0: ResourceSet.of(wood: 2), 1: ResourceSet.of(ore: 1)}),
        BankTraded(1, ResourceSet.of(ore: 1), ResourceSet.of(sheep: 1)),
      ]);
      expect(t.range(1, Resource.sheep).toString(), '1');
      expect(t.range(1, Resource.ore).toString(), '0');
      expect(t.isExact(1), isTrue);
    });

    test('unseen steal creates a range that spending resolves', () {
      final t = CardTracker(3, 2);
      final events = <GameEvent>[
        Produced({1: ResourceSet.of(wood: 1, brick: 1)}),
        const Stolen(0, 1, Resource.wood),
      ];
      t.sync(events);
      expect(t.range(0, Resource.wood).toString(), '0-1');
      expect(t.range(0, Resource.brick).toString(), '0-1');
      // Player 1 still had a brick to discard, so player 0 must have taken the wood.
      events.add(Discarded(1, ResourceSet.of(brick: 1)));
      t.sync(events);
      expect(t.range(0, Resource.wood).toString(), '1');
      expect(t.range(0, Resource.brick).toString(), '0');
    });

    test('thief and victim see the stolen card', () {
      final events = <GameEvent>[
        Produced({1: ResourceSet.of(wood: 1, brick: 1)}),
        const Stolen(0, 1, Resource.wood),
      ];
      final thief = CardTracker(3, 0)..sync(events);
      expect(thief.isExact(0) && thief.isExact(1), isTrue);
      expect(thief.range(0, Resource.wood).toString(), '1');
    });
  });

  test('random games keep cards conserved and the tracker truthful', () {
    var finished = 0;
    for (var seed = 0; seed < 150; seed++) {
      final playerCount = 2 + seed % 3;
      final g = Game.create(playerNames: List.generate(playerCount, (i) => 'P$i'), seed: seed);
      final rng = Random(seed * 31 + 7);
      final trackers = List.generate(playerCount, (i) => CardTracker(playerCount, i));

      for (var step = 0; step < 6000 && g.phase != Phase.gameOver; step++) {
        final (p, a) = randomMove(g, rng);
        final err = g.apply(p, a);
        // Random trades and dev cards may be rejected (e.g. bank empty); the
        // rest of the moves are chosen from legal spots and must succeed.
        if (err != null && a is! BankTrade && a is! PlayYearOfPlenty) {
          fail('seed $seed step $step: ${a.runtimeType} by $p rejected: $err (phase ${g.phase})');
        }
        answerTradeOffers(g, rng);

        for (final r in Resource.basics) {
          final total = g.bank[r] + g.players.fold(0, (s, pl) => s + pl.hand[r]);
          expect(total, Rules.bankPerResource, reason: 'seed $seed step $step: ${r.name} not conserved');
        }
        final devCards = g.devDeck.length +
            g.players.fold(0, (s, pl) => s + pl.devCardCount) +
            g.events.whereType<DevCardPlayed>().length;
        expect(devCards, 25, reason: 'seed $seed: dev cards not conserved');

        if (step % 7 == 0 || g.phase == Phase.gameOver) {
          for (final t in trackers) {
            t.sync(g.events);
            expect(t.approximate, isFalse, reason: 'seed $seed: tracker overflowed');
            for (final pl in g.players) {
              for (final r in Resource.values) {
                final range = t.range(pl.id, r);
                expect(pl.hand[r], inInclusiveRange(range.min, range.max),
                    reason: 'seed $seed step $step: viewer ${t.viewer} wrong about P${pl.id} ${r.name}');
              }
            }
            expect(t.isExact(t.viewer), isTrue, reason: 'viewer must know their own hand');
          }
        }
      }
      if (g.phase == Phase.gameOver) {
        finished++;
        expect(g.victoryPoints(g.winner!), greaterThanOrEqualTo(Rules.victoryPointsToWin));
      }
    }
    expect(finished, greaterThan(100), reason: 'most random games should reach 10 VP');
  });

  group('big map', () {
    test('original big map is one larger island', () {
      for (var seed = 0; seed < 20; seed++) {
        final b = Board.generate(Random(seed), const GameSettings(bigMap: true));
        expect(b.hexes.length, 37);
        expect(b.hexes.where((h) => h.isLand).length, 37);
        expect(b.ports.length, 11);
        final used = <int>{};
        for (final p in b.ports) {
          final e = b.edges[p.edge];
          expect(e.hexes.length, 1, reason: 'ports sit on the coast');
          expect(used.add(e.a) && used.add(e.b), isTrue);
        }
        expect(b.hexes.where((h) => h.isLand && h.terrain != Terrain.desert).every((h) => h.number != null), isTrue);
      }
    });
  });

  group('seafarers', () {
    const sea = GameSettings(mode: GameMode.seafarers, pointsToWin: 13);

    for (final big in [false, true]) {
      test('${big ? 'big' : 'normal'} boards have a home island, small islands and open sea', () {
        for (var seed = 0; seed < 60; seed++) {
          final b = Board.generate(Random(seed), sea.copyWith(bigMap: big));
          expect(b.hasSea, isTrue);
          final home = b.hexes.where((h) => h.island == 0).toList();
          expect(home.length, big ? 24 : 19, reason: 'seed $seed');
          expect(home.where((h) => h.terrain == Terrain.desert).length, 1);
          expect(b.islandCount - 1, greaterThanOrEqualTo(big ? 5 : 3), reason: 'seed $seed small islands');
          expect(b.hexes.where((h) => h.terrain == Terrain.gold).length, big ? 3 : 2);
          for (final h in b.hexes) {
            expect(h.isSea, h.island == null);
            if (h.isSea || h.terrain == Terrain.desert) {
              expect(h.number, isNull);
            } else {
              expect(h.number, isNotNull, reason: 'seed $seed hex ${h.id}');
            }
            // Different islands never touch.
            if (h.island != null) {
              for (final n in h.neighbors) {
                expect(b.hexes[n].island == null || b.hexes[n].island == h.island, isTrue, reason: 'seed $seed');
              }
            }
          }
          expect(b.hexes[b.pirateStart!].isSea, isTrue);
          final used = <int>{};
          for (final p in b.ports) {
            final e = b.edges[p.edge];
            expect(e.isRoadEdge && e.isShipEdge, isTrue, reason: 'ports sit on the coast');
            expect(used.add(e.a) && used.add(e.b), isTrue);
          }
          for (final e in b.edges) {
            expect(e.isRoadEdge || e.isShipEdge, isTrue);
          }
        }
      });
    }

    /// A seafarers game with setup done by hand: player 0 settles a coastal
    /// corner of the home island and is in the main phase.
    (Game, int, int) coastalStart() {
      final g = Game.create(playerNames: ['A', 'B'], seed: 4, settings: sea);
      final b = g.board;
      // A corner with one home-island hex and two sea hexes.
      final v = b.vertices.firstWhere((v) =>
          v.hexes.length == 3 &&
          v.hexes.where((h) => b.hexes[h].island == 0).length == 1 &&
          v.hexes.where((h) => b.hexes[h].isSea).length == 2);
      g.vertexOwner[v.id] = 0;
      g.vertexBuilding[v.id] = Building.settlement;
      g.phase = Phase.main;
      g.currentPlayer = 0;
      g.turn = 3;
      g.pirateHex = null;
      return (g, v.id, b.vertices[v.id].edges.firstWhere((e) => b.edges[e].isShipEdge && !b.edges[e].isRoadEdge));
    }

    test('ships start at your settlement and chain out to sea', () {
      final (g, v, firstSea) = coastalStart();
      final p = g.players[0];
      p.hand.add(Costs.ship + Costs.ship + Costs.road);
      g.bank.subtract(Costs.ship + Costs.ship + Costs.road);
      expect(g.legalShipSpots(0), contains(firstSea));
      // A road can't go on open water.
      expect(g.apply(0, PlaceRoad(firstSea)), isNotNull);
      ok(g.apply(0, PlaceShip(firstSea)));
      expect(g.shipOwner[firstSea], 0);
      expect(p.shipsLeft, Rules.shipsPerPlayer - 1);
      // The next ship continues from the far end of the first one.
      final far = g.board.edges[firstSea].other(v);
      final next = g.board.vertices[far].edges.firstWhere((e) => e != firstSea && g.board.edges[e].isShipEdge);
      expect(g.canPlaceShipAt(0, next), isTrue);
      ok(g.apply(0, PlaceShip(next)));
      // Roads don't continue from a ship without a settlement in between.
      for (final e in g.board.vertices[g.board.edges[next].other(far)].edges) {
        if (g.edgeOwner[e] == null && g.shipOwner[e] == null) expect(g.canPlaceRoadAt(0, e), isFalse);
      }
    });

    test('the open-end ship moves once per turn, but not on the turn it was built', () {
      final (g, _, firstSea) = coastalStart();
      g.players[0].hand.add(Costs.ship);
      g.bank.subtract(Costs.ship);
      ok(g.apply(0, PlaceShip(firstSea)));
      expect(g.movableShips(0), isEmpty, reason: 'built this turn');
      ok(g.apply(0, const EndTurn()));
      g.currentPlayer = 0;
      g.phase = Phase.main;
      expect(g.movableShips(0), [firstSea]);
      final to = g.shipDestinations(0, firstSea).first;
      ok(g.apply(0, MoveShip(firstSea, to)));
      expect(g.shipOwner[firstSea], isNull);
      expect(g.shipOwner[to], 0);
      expect(g.movableShips(0), isEmpty, reason: 'one move per turn');
      expect(g.apply(0, MoveShip(to, firstSea)), isNotNull);
    });

    test('the pirate blocks ships and robs their owners', () {
      final (g, _, firstSea) = coastalStart();
      final seaHex = g.board.edges[firstSea].hexes.firstWhere((h) => g.board.hexes[h].isSea);
      g.pirateHex = seaHex;
      g.players[0].hand.add(Costs.ship);
      g.bank.subtract(Costs.ship);
      expect(g.canPlaceShipAt(0, firstSea), isFalse);
      g.pirateHex = null;
      ok(g.apply(0, PlaceShip(firstSea)));
      // Player 1 moves the pirate next to that ship and robs player 0.
      g.players[0].hand.add(ResourceSet.of(ore: 1));
      g.bank.subtract(ResourceSet.of(ore: 1));
      g.currentPlayer = 1;
      g.phase = Phase.moveRobber;
      g.pirateHex = g.board.hexes.firstWhere((h) => h.isSea && h.id != seaHex).id;
      expect(g.legalRobberHexes(), contains(seaHex));
      ok(g.apply(1, MoveRobber(seaHex)));
      expect(g.pirateHex, seaHex);
      expect(g.players[1].hand[Resource.ore], 1);
      expect(g.events.whereType<RobberMoved>().last.pirate, isTrue);
    });

    test('a gold field pays the cards you choose', () {
      final g = Game.create(playerNames: ['A', 'B'], seed: 9, settings: sea);
      final gold = g.board.hexes.firstWhere((h) => h.terrain == Terrain.gold);
      final v = gold.vertices.firstWhere((v) => g.board.vertices[v].isLand);
      g.vertexOwner[v] = 1;
      g.vertexBuilding[v] = Building.city;
      g.phase = Phase.roll;
      g.currentPlayer = 0;
      g.turn = 2;
      // Roll until the gold field's number comes up.
      for (var i = 0; i < 500 && g.phase != Phase.goldPick; i++) {
        g.phase = Phase.roll;
        g.pendingDiscards.clear();
        g.robberHex = g.board.desert.id;
        g.apply(0, const RollDice());
      }
      expect(g.phase, Phase.goldPick);
      final rolled = g.lastRoll!.$1 + g.lastRoll!.$2;
      final owed = 2 *
          g.board.vertices[v].hexes
              .where((h) => g.board.hexes[h].terrain == Terrain.gold && g.board.hexes[h].number == rolled)
              .length;
      expect(g.goldOwed(1), owed);
      expect(g.apply(1, PickGold(ResourceSet.of(ore: owed - 1))), isNotNull);
      final before = g.players[1].hand[Resource.ore];
      ok(g.apply(1, PickGold(ResourceSet.of(ore: owed))));
      expect(g.players[1].hand[Resource.ore], before + owed);
      expect(g.phase, Phase.main);
    });

    test('the first settlement on a new island is worth 2 points', () {
      final g = Game.create(playerNames: ['A', 'B'], seed: 11, settings: sea);
      final islandHex = g.board.hexes.firstWhere((h) => (h.island ?? 0) > 0);
      final v = islandHex.vertices
          .firstWhere((v) => g.board.vertices[v].edges.any((e) => g.board.edges[e].isShipEdge));
      // A ship touching that corner lets player 0 settle there.
      final e = g.board.vertices[v].edges.firstWhere((e) => g.board.edges[e].isShipEdge);
      g.shipOwner[e] = 0;
      g.phase = Phase.main;
      g.currentPlayer = 0;
      g.turn = 4;
      g.players[0].hand.add(Costs.settlement);
      g.bank.subtract(Costs.settlement);
      final vp = g.victoryPoints(0);
      ok(g.apply(0, PlaceSettlement(v)));
      expect(g.victoryPoints(0), vp + 1 + Rules.islandBonus);
      expect(g.events.whereType<IslandSettled>().single.island, islandHex.island);
    });

    test('the longest trade route joins roads and ships at your settlement', () {
      final (g, v, firstSea) = coastalStart();
      final b = g.board;
      final road = b.vertices[v].edges.firstWhere((e) => b.edges[e].isRoadEdge && !b.edges[e].isShipEdge,
          orElse: () => b.vertices[v].edges.firstWhere((e) => e != firstSea && b.edges[e].isRoadEdge));
      g.edgeOwner[road] = 0;
      g.shipOwner[firstSea] = 0;
      expect(g.computeLongestRoad(0), 2);
      // Without the settlement the road and ship don't connect.
      g.vertexOwner[v] = null;
      g.vertexBuilding[v] = null;
      expect(g.computeLongestRoad(0), 1);
    });

    for (final big in [false, true]) {
      test('random ${big ? 'big ' : ''}seafarers games follow the rules and stay consistent', () {
        var finished = 0;
        const games = 40;
        for (var seed = 0; seed < games; seed++) {
          final playerCount = 2 + seed % 3;
          final g = Game.create(
              playerNames: List.generate(playerCount, (i) => 'P$i'),
              seed: seed,
              settings: sea.copyWith(bigMap: big, pointsToWin: 12));
          final rng = Random(seed * 17 + 3);
          final trackers = List.generate(playerCount, (i) => CardTracker(playerCount, i));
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
            if (step % 25 == 0 || g.phase == Phase.gameOver) {
              for (var e = 0; e < g.board.edges.length; e++) {
                expect(g.edgeOwner[e] == null || g.shipOwner[e] == null, isTrue, reason: 'road and ship on one edge');
                if (g.shipOwner[e] != null) expect(g.board.edges[e].isShipEdge, isTrue);
                if (g.edgeOwner[e] != null) expect(g.board.edges[e].isRoadEdge, isTrue);
              }
              for (var v = 0; v < g.board.vertices.length; v++) {
                if (g.vertexOwner[v] != null) expect(g.board.vertices[v].isLand, isTrue);
              }
              expect(g.board.hexes[g.robberHex].isLand, isTrue);
              expect(g.board.hexes[g.pirateHex!].isSea, isTrue);
              for (final pl in g.players) {
                final ships = g.shipOwner.where((o) => o == pl.id).length;
                expect(ships + pl.shipsLeft, Rules.shipsPerPlayer);
                expect(g.events.whereType<IslandSettled>().where((e) => e.player == pl.id).length,
                    pl.islandsSettled.length);
              }
              for (final t in trackers) {
                t.sync(g.events);
                if (t.approximate) continue;
                for (final pl in g.players) {
                  for (final r in Resource.values) {
                    final range = t.range(pl.id, r);
                    expect(pl.hand[r], inInclusiveRange(range.min, range.max), reason: 'seed $seed tracker');
                  }
                }
              }
            }
          }
          if (g.phase == Phase.gameOver) {
            finished++;
            expect(g.victoryPoints(g.winner!), greaterThanOrEqualTo(12));
          }
        }
        expect(finished, greaterThan(games ~/ 3), reason: 'random games should be able to finish');
      }, timeout: const Timeout(Duration(minutes: 4)));
    }
  });
}
