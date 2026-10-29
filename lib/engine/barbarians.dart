part of 'game.dart';

/// Barbarian Attack (Traders & Barbarians), Hexlands version: barbarians
/// land on the coast and stop it producing; knights on your roads drive them
/// off and take them prisoner. Every 2 prisoners score a point. Normal
/// development cards are used.
extension BarbarianRules on Game {
  bool get isBarbarianAttack => settings.scenario == Scenario.barbarians;

  /// Coastal land with a number: where barbarians come ashore.
  bool isBarbarianCoast(int hex) {
    final h = board.hexes[hex];
    if (!h.isLand || h.number == null) return false;
    return h.neighbors.length < 6 || h.neighbors.any((n) => board.hexes[n].isSea);
  }

  int knightsLeft(int p) => Rules.barbarianKnights - guards.values.where((o) => o == p).length;

  /// A knight stands on one of your roads that has none yet.
  bool canPlaceGuardAt(int p, int e) =>
      isBarbarianAttack && e >= 0 && e < board.edges.length && edgeOwner[e] == p && !guards.containsKey(e);

  List<int> legalGuardSpots(int p) => [for (var e = 0; e < board.edges.length; e++) if (canPlaceGuardAt(p, e)) e];

  bool canHireGuard(int p) =>
      isBarbarianAttack && knightsLeft(p) > 0 && players[p].hand.covers(Costs.guard) && legalGuardSpots(p).isNotEmpty;

  /// Every 2 prisoners are a point.
  int barbarianPoints(int p) => prisoners[p] ~/ 2;

  String? _hireGuard(int p, int e) {
    if (!isBarbarianAttack) return 'There are no barbarians in this game.';
    final err = _requireTurn(p, Game._buildPhases);
    if (err != null) return err;
    if (knightsLeft(p) == 0) return 'All your knights are on the board.';
    if (!players[p].hand.covers(Costs.guard)) return 'A knight costs 1 wool, 1 grain and 1 ore.';
    if (!canPlaceGuardAt(p, e)) return 'A knight goes on one of your roads without a knight.';
    _pay(p, Costs.guard);
    guards[e] = p;
    events.add(GuardHired(p, e, Costs.guard.copy()));
    _barbarianFights(p);
    return null;
  }

  /// After a roll: one barbarian lands on each coastal tile with that number.
  void _barbariansLand(int roll) {
    for (final h in board.hexes) {
      if (h.number != roll || !isBarbarianCoast(h.id)) continue;
      final now = barbarians[h.id] ?? 0;
      if (now >= Rules.barbariansToConquer) continue;
      barbarians[h.id] = now + 1;
      events.add(BarbariansLanded(h.id, now + 1));
    }
    _barbarianFights(currentPlayer);
  }

  /// Knights on a tile's paths outnumbering its barbarians defeat them. The
  /// player with the most knights there takes the prisoners; a tie shares
  /// them, the odd one going to whoever comes first from [first].
  void _barbarianFights(int first) {
    for (final hex in [...barbarians.keys]..sort()) {
      final b = barbarians[hex]!;
      final count = <int, int>{};
      for (final MapEntry(key: e, value: o) in guards.entries) {
        if (board.edges[e].hexes.contains(hex)) count[o] = (count[o] ?? 0) + 1;
      }
      final total = count.values.fold(0, (a, c) => a + c);
      if (total <= b) continue;
      final most = count.values.reduce(max);
      final winners = [
        for (var i = 0; i < playerCount; i++)
          if (count[(first + i) % playerCount] == most) (first + i) % playerCount,
      ];
      final taken = <int, int>{};
      for (var i = 0; i < b; i++) {
        final w = winners[i % winners.length];
        taken[w] = (taken[w] ?? 0) + 1;
      }
      taken.forEach((w, n) => prisoners[w] += n);
      barbarians.remove(hex);
      events.add(BarbariansDefeated(hex, taken));
    }
  }
}
