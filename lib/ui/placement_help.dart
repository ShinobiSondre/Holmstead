import 'package:flutter/foundation.dart';

import '../engine/game.dart';
import '../engine/types.dart';
import '../net/saved_games.dart';

/// Placement help: while placing a house or city, every free corner shows
/// how good it is (the dots on the numbers around it) and the best ones are
/// marked with a star. Great for new players; anyone can switch it off.
/// Each phone keeps its own choice.
class PlacementHelp extends ValueNotifier<bool> {
  PlacementHelp() : super(true);
  static final instance = PlacementHelp();

  Future<void> load() async {
    final saved = (await SavedGames.choices())['hints'];
    if (saved is bool) value = saved;
  }

  void set(bool on) {
    if (value == on) return;
    value = on;
    SavedGames.remember({'hints': on});
  }

  void toggle() => set(!value);
}

/// How many of the 36 dice rolls hit [n] (the dots under a number).
int pips(int? n) => n == null || n == 7 ? 0 : 6 - (7 - n).abs();

/// How good corner [v] is: the dots of every number around it.
int spotValue(Game g, int v) {
  var total = 0;
  for (final h in g.board.vertices[v].hexes) {
    final hex = g.board.hexes[h];
    if (hex.isSea) continue;
    total += pips(hex.number);
  }
  return total;
}

/// What corner [v] gives, one entry per producing hex around it.
List<Terrain> spotTerrains(Game g, int v) => [
      for (final h in g.board.vertices[v].hexes)
        if (g.board.hexes[h].number != null && !g.board.hexes[h].isSea) g.board.hexes[h].terrain,
    ];
