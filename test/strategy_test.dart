import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/engine/actions.dart';
import 'package:hexlands/engine/game.dart';
import 'package:hexlands/engine/strategy.dart';
import 'package:hexlands/engine/types.dart';

void main() {
  test('the second settlement favours resources the first one lacks', () {
    for (var seed = 1; seed <= 8; seed++) {
      final g = Game.create(playerNames: ['A', 'B', 'C'], seed: seed);
      // Play setup with the best-scored spot every time.
      while (g.phase == Phase.setupSettlement || g.phase == Phase.setupRoad) {
        final p = g.currentPlayer;
        if (g.phase == Phase.setupSettlement) {
          final spots = g.legalSettlementSpots(p);
          spots.sort((a, b) => placementScore(g, p, b).compareTo(placementScore(g, p, a)));
          expect(g.apply(p, PlaceSettlement(spots.first)), isNull);
        } else {
          expect(g.apply(p, PlaceRoad(g.legalRoadSpots(p).first)), isNull);
        }
      }
      // Everyone ends up with at least 4 of the 5 resources on most boards.
      var kinds = 0;
      for (var p = 0; p < 3; p++) {
        final made = <Resource>{};
        for (var v = 0; v < g.vertexOwner.length; v++) {
          if (g.vertexOwner[v] != p) continue;
          for (final h in g.board.vertices[v].hexes) {
            final r = g.board.hexes[h].terrain.resource;
            if (r != null) made.add(r);
          }
        }
        kinds += made.length;
      }
      expect(kinds / 3, greaterThanOrEqualTo(3.5), reason: 'seed $seed');
    }
  });
}
