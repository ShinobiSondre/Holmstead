import 'actions.dart';
import 'game.dart';

/// Moves that can be taken back. None of them uses a dice roll or a shuffle
/// or shows anything new, so undoing one can't be used to reroll, redraw or
/// peek. Rolling, buying or playing development cards, the robber, discards,
/// gold picks and trades with other players stay done.
bool isUndoable(GameAction a) => switch (a) {
      PlaceRoad() || PlaceSettlement() || PlaceCity() || PlaceShip() || MoveShip() || BankTrade() => true,
      // Knights & Barbarians: building and improving, but no knight moves.
      BuildKnight() || ActivateKnight() || PromoteKnight() || BuildCityWall() || ImproveCity() => true,
      _ => false,
    };

/// Whether [seat] may take back the last move of the game, given the moves
/// so far as (player, action) pairs. Only your own latest move: during your
/// turn, or, for your starting house and road (or ship), right after placing
/// them until the next player has moved.
bool canUndoLast(Game g, int seat, (int, GameAction)? last) {
  if (last == null) return false;
  final (player, action) = last;
  if (player != seat || !isUndoable(action) || g.phase == Phase.gameOver) return false;
  if (g.currentPlayer == seat &&
      (g.phase == Phase.main ||
          g.phase == Phase.specialBuild ||
          g.phase == Phase.setupRoad ||
          g.phase == Phase.roadBuilding)) {
    return true;
  }
  // The starting road or ship hands the turn on at once. Until the next
  // player does anything it can still be taken back, and then the house.
  final handedOver =
      g.isSetup ? g.phase == Phase.setupSettlement : g.turn == 1 && g.phase == Phase.roll && !g.hasRolled;
  return handedOver && (action is PlaceRoad || action is PlaceShip);
}

/// Builds the game again from its seed with [moves] replayed, which is how a
/// move is taken back: the result is exactly the game before that move.
Game replay(Game original, List<(int, GameAction)> moves, int seed) {
  final g = Game.create(
    playerNames: [for (final p in original.players) p.name],
    seed: seed,
    settings: original.settings,
  );
  for (final (p, a) in moves) {
    g.apply(p, a);
  }
  return g;
}
