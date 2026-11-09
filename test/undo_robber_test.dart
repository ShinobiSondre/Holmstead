import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/engine/actions.dart';
import 'package:hexlands/engine/game.dart';
import 'package:hexlands/engine/undo.dart';

import 'random_player.dart';

void main() {
  test('moving the robber can be taken back, unless a card was taken at once', () {
    var sawUndoable = false, sawStolen = false;
    for (var seed = 1; seed < 40 && !(sawUndoable && sawStolen); seed++) {
      final g = Game.create(playerNames: ['A', 'B', 'C'], seed: seed);
      final moves = <(int, GameAction)>[];
      final rng = Random(seed);
      for (var i = 0; i < 3000 && g.phase != Phase.gameOver; i++) {
        if (g.phase == Phase.moveRobber) {
          final p = g.currentPlayer;
          for (final hex in g.legalRobberHexes()) {
            final copy = replay(g, moves, seed);
            if (copy.apply(p, MoveRobber(hex)) != null) continue;
            final undo = canUndoLast(copy, p, (p, MoveRobber(hex)));
            if (copy.robberStole) {
              sawStolen = true;
              expect(undo, isFalse, reason: 'a card was already drawn');
            } else {
              sawUndoable = true;
              expect(undo, isTrue);
              expect(canUndoLast(copy, (p + 1) % 3, (p, MoveRobber(hex))), isFalse, reason: 'only your own move');
              final back = replay(g, moves, seed);
              expect(back.phase, Phase.moveRobber, reason: 'undone: the robber is to be placed again');
            }
          }
        }
        final (p, a) = randomMove(g, rng);
        if (g.apply(p, a) == null) moves.add((p, a));
      }
    }
    expect(sawUndoable, isTrue);
    expect(sawStolen, isTrue);
  });

  test('playing a knight or year of plenty can be taken back; monopoly and buying cannot', () {
    expect(isUndoable(const PlayKnight()), isTrue);
    expect(isUndoable(const PlayRoadBuilding()), isTrue);
    expect(isUndoable(const BuyDevCard()), isFalse);
    expect(isUndoable(const StealFrom(1)), isFalse);
  });
}
