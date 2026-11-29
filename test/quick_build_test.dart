import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/engine/actions.dart';
import 'package:hexlands/engine/game.dart';
import 'package:hexlands/engine/types.dart';
import 'package:hexlands/ui/game_controller.dart';

import 'random_player.dart';

void main() {
  test('tap a side or a corner on your turn: it offers what fits there, and builds it', () {
    final players = [const PlayerSetup('A', Color(0xFFE0443E)), const PlayerSetup('B', Color(0xFF2F6FDE))];
    final c = GameController(players: players, seed: 4, hideHandsBetweenTurns: false);
    c.dismissStartingRoll();
    final rng = Random(2);
    // Play the setup, then roll, to reach a turn's building part.
    for (var i = 0; i < 400 && c.game.phase != Phase.main; i++) {
      final (p, a) = randomMove(c.game, rng);
      c.game.apply(p, a);
    }
    expect(c.game.phase, Phase.main);
    final p = c.game.currentPlayer;
    expect(c.canQuickBuild, isTrue);
    final spots = c.quickSpots;
    expect(spots.edges, isNotEmpty, reason: 'roads can go next to the setup roads');

    // A side: a road. With the cards, it's built.
    final e = spots.edges.first;
    final road = c.quickBuildsAt(edge: e).firstWhere((b) => b.kind == PieceKind.road);
    final hand = c.game.players[p].hand;
    hand[Resource.wood] += 1;
    hand[Resource.brick] += 1;
    final roads = c.game.players[p].roadsLeft;
    c.quickBuild(c.quickBuildsAt(edge: e).firstWhere((b) => b.kind == PieceKind.road));
    expect(road.action, isA<PlaceRoad>());
    expect(c.game.edgeOwner[e], p);
    expect(c.game.players[p].roadsLeft, roads - 1);

    // A corner with one of your houses: upgrade to a city.
    final house = [for (var v = 0; v < c.game.board.vertices.length; v++) if (c.game.vertexOwner[v] == p) v].first;
    expect(c.quickBuildsAt(vertex: house).map((b) => b.kind), contains(PieceKind.city));

    // Tapping your own road: the roads going on from it, and houses at its ends.
    final mine = [for (var x = 0; x < c.game.board.edges.length; x++) if (c.game.edgeOwner[x] == p) x];
    final from = [for (final x in mine) c.quickFromRoad(x)!];
    expect(from.any((f) => f.edges.isNotEmpty), isTrue, reason: 'a road can always go on from somewhere');
    for (var i = 0; i < mine.length; i++) {
      final ends = {c.game.board.edges[mine[i]].a, c.game.board.edges[mine[i]].b};
      for (final x in from[i].edges) {
        expect(ends.contains(c.game.board.edges[x].a) || ends.contains(c.game.board.edges[x].b), isTrue);
        expect(spots.edges.contains(x) || c.quickSpots.edges.contains(x), isTrue);
      }
    }
    final other = [for (var x = 0; x < c.game.board.edges.length; x++) if (c.game.edgeOwner[x] != p && c.game.shipOwner[x] != p) x].first;
    expect(c.quickFromRoad(other), isNull, reason: 'not your road');

    // Tapping inside a tile next to your road: spots around that tile.
    final tile = c.game.board.edges[mine.first].hexes.first;
    final around = c.quickAroundHex(tile);
    expect(around.vertices.length + around.edges.length, greaterThan(0));

    // With a build button on, tapping places as before (no menu).
    c.setMode(BuildMode.road);
    expect(c.canQuickBuild, isFalse);
  });
}
