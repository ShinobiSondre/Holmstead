import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/engine/actions.dart';
import 'package:hexlands/engine/custom_map.dart';
import 'package:hexlands/engine/game.dart';
import 'package:hexlands/engine/settings.dart';
import 'package:hexlands/engine/types.dart';

import 'random_player.dart';

/// Two islands: a home hexagon of 19 and a small island to the east.
CustomMap twoIslands() {
  const kinds = [Terrain.forest, Terrain.hills, Terrain.pasture, Terrain.fields, Terrain.mountains];
  final tiles = <MapTile>[];
  var i = 0;
  for (var r = -2; r <= 2; r++) {
    for (var q = -2; q <= 2; q++) {
      if ((-q - r).abs() > 2) continue;
      tiles.add(MapTile(q + 3, r + 3, q == 0 && r == 0 ? Terrain.desert : kinds[i++ % kinds.length], q == 1 && r == 0 ? 6 : null));
    }
  }
  tiles.addAll(const [MapTile(9, 2, Terrain.gold), MapTile(9, 3, Terrain.hills), MapTile(10, 2, Terrain.mountains)]);
  return CustomMap(id: 'test1', name: 'Two islands', author: 'Tester', tiles: tiles);
}

void main() {
  test('a map survives being saved and read back, inside the settings too', () {
    final m = twoIslands();
    expect(m.problem, isNull);
    final s = GameSettings(map: m, mode: GameMode.seafarers);
    final back = GameSettings.fromJson(s.toJson());
    expect(back, s);
    expect(back.map!.tiles.length, m.tiles.length);
    expect(back.map!.author, 'Tester');
    expect(s.copyWith(clearMap: true).map, isNull);
  });

  test('the map maker checks maps', () {
    expect(const CustomMap(id: 'x', name: 'x', tiles: [MapTile(0, 0, Terrain.forest)]).problem, isNotNull);
    final noOre = CustomMap(id: 'x', name: 'x', tiles: [
      for (var q = 0; q < 8; q++) MapTile(q, 0, q.isEven ? Terrain.forest : Terrain.hills),
    ]);
    expect(noOre.problem, contains('missing'));
  });

  test('the board is built from the map: islands, numbers, harbors', () {
    final m = twoIslands();
    final g = Game.create(playerNames: ['A', 'B', 'C'], seed: 3, settings: GameSettings(map: m, mode: GameMode.seafarers));
    final land = g.board.hexes.where((h) => h.isLand).toList();
    expect(land.length, m.land.length);
    expect(land.where((h) => h.island == 0).length, 19);
    expect(land.where((h) => h.island == 1).length, 3);
    final six = g.board.hexes.firstWhere((h) => h.q == 4 && h.r == 3);
    expect(six.number, 6);
    for (final h in land) {
      if (h.terrain != Terrain.desert) expect(h.number, isNotNull);
    }
    expect(g.board.ports, isNotEmpty);
    expect(g.board.hexes[g.robberHex].terrain, Terrain.desert);
    expect(g.board.pirateStart, isNotNull);
  });

  test('random games on a home-made map play to the end', () {
    var finished = 0;
    for (var seed = 0; seed < 10; seed++) {
      final players = 3 + seed % 2;
      final g = Game.create(
          playerNames: List.generate(players, (i) => 'P$i'),
          seed: seed,
          settings: GameSettings(map: twoIslands(), mode: seed.isEven ? GameMode.seafarers : GameMode.original, pointsToWin: 10));
      final rng = Random(seed);
      for (var step = 0; step < 9000 && g.phase != Phase.gameOver; step++) {
        final (p, a) = randomMove(g, rng);
        final err = g.apply(p, a);
        if (err != null && a is! BankTrade && a is! PlayYearOfPlenty) {
          fail('seed $seed step $step: ${a.runtimeType} by $p rejected: $err (phase ${g.phase})');
        }
        answerTradeOffers(g, rng);
      }
      if (g.phase == Phase.gameOver) finished++;
    }
    expect(finished, greaterThan(4));
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('a map without a desert starts with the robber off the board', () {
    final m = twoIslands();
    final noDesert = CustomMap(id: 'y', name: 'y', tiles: [
      for (final t in m.tiles) t.terrain == Terrain.desert ? MapTile(t.q, t.r, Terrain.fields) : t,
    ]);
    final g = Game.create(playerNames: ['A', 'B'], seed: 1, settings: GameSettings(map: noDesert));
    expect(g.robberHex, -1);
  });
}
