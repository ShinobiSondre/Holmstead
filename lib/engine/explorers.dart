part of 'game.dart';

/// Explorers & Pirates, Hexlands version: beyond the home island the sea
/// lies in fog. Ships and roads reveal the tiles they touch, and whoever
/// discovers land takes one of its resources. Pirate lairs hide in the fog:
/// a ship beside one can attack it with a crew (1 wool, 1 ore), once a turn,
/// and the attack that takes the last of its strength captures it for 2
/// points.
extension ExplorerRules on Game {
  bool get isExplorers => settings.scenario == Scenario.explorers && isSeafarers;

  void _setUpFog() {
    final home = {for (final h in board.hexes) if (h.isLand && h.island == 0) h.id};
    for (final h in board.hexes) {
      final seen = home.contains(h.id) || (h.isSea && h.neighbors.any(home.contains));
      if (!seen) fog.add(h.id);
    }
    // Pirate lairs: hidden sea tiles off the far islands.
    final spots = [
      for (final h in board.hexes)
        if (h.isSea && fog.contains(h.id) && h.neighbors.any((n) => board.hexes[n].isLand && board.hexes[n].island != 0)) h.id,
    ]..shuffle(_rng);
    final count = settings.bigMap ? 3 : 2;
    final chosen = <int>[];
    for (final s in spots) {
      if (chosen.length == count) break;
      // Spread out: not next to another lair.
      if (chosen.any((c) => board.hexes[c].neighbors.contains(s))) continue;
      chosen.add(s);
    }
    for (final c in chosen) {
      lairs[c] = Rules.lairStrength;
    }
  }

  /// Ships and roads reveal every tile around both ends of their path.
  void _explore(int p, int e) {
    if (!isExplorers || fog.isEmpty) return;
    final edge = board.edges[e];
    final found = <int>[];
    for (final v in [edge.a, edge.b]) {
      for (final h in board.vertices[v].hexes) {
        if (fog.remove(h)) found.add(h);
      }
    }
    for (final h in found..sort()) {
      final r = board.hexes[h].terrain.resource;
      final give = r != null && bank[r] > 0 && p < playerCount;
      if (give) {
        bank[r]--;
        players[p].hand[r]++;
      }
      events.add(HexDiscovered(p, h, give ? r : null));
    }
  }

  int explorerPoints(int p) => Rules.pointsPerLair * lairsTaken[p];

  /// Why [p] can't attack the lair at [hex] (or any lair), or null.
  String? lairBlockedReason(int p, [int? hex]) {
    if (!isExplorers) return 'There are no pirate lairs in this game.';
    if (p != currentPlayer) return "It's not your turn.";
    if (phase != Phase.main) return phase == Phase.roll ? 'Roll the dice first.' : "You can't do that right now.";
    if (lairAttackUsed) return 'You can attack a lair once a turn.';
    if (!players[p].hand.covers(Costs.crew)) return 'A crew costs 1 wool and 1 ore.';
    final targets = attackableLairs(p);
    if (targets.isEmpty) return 'Sail a ship next to a pirate lair first.';
    if (hex != null && !targets.contains(hex)) return 'Your ships are not next to that lair.';
    return null;
  }

  List<int> attackableLairs(int p) => [
        for (final h in lairs.keys)
          if (!fog.contains(h) && _hexEdges(h).any((e) => shipOwner[e] == p)) h,
      ]..sort();

  Iterable<int> _hexEdges(int h) => {
        for (final v in board.hexes[h].vertices)
          for (final e in board.vertices[v].edges)
            if (board.edges[e].hexes.contains(h)) e,
      };

  String? _attackLair(int p, int hex) {
    final err = lairBlockedReason(p, hex);
    if (err != null) return err;
    _pay(p, Costs.crew);
    lairAttackUsed = true;
    final left = lairs[hex]! - 1;
    events.add(LairAttacked(p, hex, left));
    if (left > 0) {
      lairs[hex] = left;
    } else {
      lairs.remove(hex);
      lairsTaken[p]++;
      events.add(LairCaptured(p, hex));
    }
    return null;
  }
}
