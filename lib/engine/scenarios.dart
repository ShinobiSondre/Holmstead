part of 'game.dart';

/// Rules from Scenarios: the friendly robber, the harbormaster,
/// the balanced dice deck and the Fishing Grounds scenario.
extension ScenarioRules on Game {
  bool get isFishermen => settings.scenario == Scenario.fishermen;

  // --- Balanced dice ------------------------------------------------------------

  /// The next dice result: rolled, or drawn from the dice deck.
  (int, int) _dice() {
    if (!settings.balancedDice) return (_rng.nextInt(6) + 1, _rng.nextInt(6) + 1);
    if (diceDeck.length <= Rules.diceDeckReserve) {
      diceDeck
        ..clear()
        ..addAll([for (var a = 1; a <= 6; a++) for (var b = 1; b <= 6; b++) (a, b)])
        ..shuffle(_rng);
    }
    return diceDeck.removeLast();
  }

  // --- Friendly robber --------------------------------------------------------

  /// Whether the friendly robber may not go on [hex] when [mover] moves it.
  bool _robberSpares(int hex, int mover) {
    if (!settings.friendlyRobber) return false;
    for (final v in board.hexes[hex].vertices) {
      final o = vertexOwner[v];
      if (o != null && o != mover && o < playerCount && victoryPoints(o, includeHidden: false) <= Rules.friendlyRobberPoints) return true;
    }
    return false;
  }

  // --- Harbormaster -----------------------------------------------------------

  /// A settlement on a harbor counts 1, a city 2.
  int harborPoints(int p) {
    var n = 0;
    for (var v = 0; v < vertexOwner.length; v++) {
      if (vertexOwner[v] != p || board.vertices[v].port == null) continue;
      n += vertexBuilding[v] == Building.city ? 2 : 1;
    }
    return n;
  }

  void _updateHarbormaster() {
    final points = [for (var p = 0; p < playerCount; p++) harborPoints(p)];
    final prev = harbormasterHolder;
    int? next;
    if (prev != null && points[prev] >= Rules.minHarborPoints && points.every((x) => x <= points[prev])) {
      next = prev;
    } else {
      final best = points.reduce(max);
      if (best >= Rules.minHarborPoints) {
        final leaders = [for (var p = 0; p < playerCount; p++) if (points[p] == best) p];
        next = leaders.length == 1 ? leaders.single : null;
      }
    }
    if (next != prev) {
      harbormasterHolder = next;
      events.add(AwardChanged(Award.harbormaster, next));
    }
  }

  // --- Fishing Grounds ----------------------------------------------------------------

  static const _bootToken = 0;

  static List<int> newFishBag(Random rng) => [
        for (var i = 0; i < 11; i++) 1,
        for (var i = 0; i < 10; i++) 2,
        for (var i = 0; i < 8; i++) 3,
        _bootToken,
      ]..shuffle(rng);

  /// How many fish [p] holds in all.
  int fishCount(int p) => fish[p].fold(0, (a, b) => a + b);

  /// Hands out fish for a roll: from fishing grounds with that number, and
  /// from the lake on 2, 3, 11 and 12 (unless the robber sits on it).
  void _catchFish(int roll) {
    final catches = <int, int>{};
    void owe(int v) {
      final o = vertexOwner[v];
      if (o == null || o >= playerCount) return;
      catches[o] = (catches[o] ?? 0) + (vertexBuilding[v] == Building.city ? 2 : 1);
    }

    for (final g in board.fishingGrounds) {
      if (g.number != roll) continue;
      final e = board.edges[g.edge];
      owe(e.a);
      owe(e.b);
    }
    if (Rules.lakeNumbers.contains(roll)) {
      for (final h in board.hexes) {
        if (h.terrain != Terrain.lake || h.id == robberHex) continue;
        h.vertices.forEach(owe);
      }
    }
    // In turn order from the roller, so a short bag is shared out fairly.
    for (var i = 0; i < playerCount; i++) {
      final p = (currentPlayer + i) % playerCount;
      final n = catches[p];
      if (n == null) continue;
      var tokens = 0;
      for (var k = 0; k < n && fishBag.isNotEmpty; k++) {
        final t = fishBag.removeLast();
        if (t == _bootToken) {
          bootHolder = p;
          events.add(BootCaught(p));
        } else {
          fish[p].add(t);
          tokens++;
        }
      }
      if (tokens > 0) events.add(FishCaught(p, tokens));
    }
  }

  /// The fewest fish tokens' worth that pays [cost], as indexes into [p]'s
  /// tokens. Null if they can't pay. Extra fish are not given back.
  List<int>? _fishToPay(int p, int cost) {
    final tokens = fish[p];
    if (fishCount(p) < cost) return null;
    // Smallest total of at least [cost]; tokens are few, so try them all.
    List<int>? best;
    var bestSum = 1 << 30;
    final n = tokens.length;
    for (var mask = 1; mask < (1 << n) && n <= 16; mask++) {
      var sum = 0;
      for (var i = 0; i < n; i++) {
        if (mask & (1 << i) != 0) sum += tokens[i];
      }
      if (sum >= cost && sum < bestSum) {
        bestSum = sum;
        best = [for (var i = 0; i < n; i++) if (mask & (1 << i) != 0) i];
        if (sum == cost) break;
      }
    }
    // A big pile: just take tokens from the smallest up.
    if (best == null) {
      final order = [for (var i = 0; i < n; i++) i]..sort((a, b) => tokens[a].compareTo(tokens[b]));
      best = [];
      var sum = 0;
      for (final i in order) {
        if (sum >= cost) break;
        best.add(i);
        sum += tokens[i];
      }
    }
    // In order, so they can be taken out back to front.
    return best..sort();
  }

  /// Why [p] can't trade fish for [use] right now, or null.
  String? fishBlockedReason(int p, FishUse use, {int target = -1, Resource? resource}) {
    if (!isFishermen) return 'There are no fish in this game.';
    if (p != currentPlayer) return "It's not your turn.";
    if (phase != Phase.main) return phase == Phase.roll ? 'Roll the dice first.' : "You can't do that right now.";
    if (fishCount(p) < use.cost) return 'That takes ${use.cost} fish; you have ${fishCount(p)}.';
    switch (use) {
      case FishUse.chaseRobber:
        if (robberHex < 0) return 'The robber is already off the board.';
      case FishUse.steal:
        if (!players.any((o) => o.id != p && o.hand.isNotEmpty)) return 'Nobody has any cards to steal.';
        if (target >= 0 && (target == p || target >= playerCount || players[target].hand.isEmpty)) {
          return 'Pick a player who has cards.';
        }
      case FishUse.takeResource:
        if (bank.basicTotal == 0) return 'The bank is out of cards.';
        if (resource != null && (resource.isCommodity || bank[resource] == 0)) return 'The bank has none of that.';
      case FishUse.freeRoad:
        if (players[p].roadsLeft == 0 || legalRoadSpots(p).isEmpty) return 'There is nowhere to build a road.';
      case FishUse.devCard:
        if (ck != null) return 'This game has no development cards.';
        if (devDeck.isEmpty) return 'No development cards left.';
    }
    return null;
  }

  String? _spendFish(int p, FishUse use, int target, Resource? resource) {
    final err = fishBlockedReason(p, use, target: target, resource: resource);
    if (err != null) return err;
    if (use == FishUse.steal && target < 0) return 'Pick who to steal from.';
    if (use == FishUse.takeResource && resource == null) return 'Pick a resource.';
    final pay = _fishToPay(p, use.cost)!;
    final spent = [for (final i in pay) fish[p][i]];
    for (final i in pay.reversed) {
      fish[p].removeAt(i);
    }
    // Spent fish go back in the bag.
    fishBag
      ..addAll(spent)
      ..shuffle(_rng);
    events.add(FishSpent(p, use));
    switch (use) {
      case FishUse.chaseRobber:
        robberHex = -1;
      case FishUse.steal:
        _steal(p, target);
      case FishUse.takeResource:
        bank[resource!]--;
        players[p].hand[resource]++;
        events.add(YearOfPlentyTaken(p, ResourceSet.single(resource)));
      case FishUse.freeRoad:
        _resumePhase = Phase.main;
        roadBuildingLeft = 1;
        phase = Phase.roadBuilding;
      case FishUse.devCard:
        players[p].newDevCards.add(devDeck.removeLast());
        events.add(DevCardBought(p));
    }
    return null;
  }

  String? _passBoot(int p, int to) {
    if (!isFishermen) return 'There is no old boot in this game.';
    final err = _requireTurn(p, {Phase.main});
    if (err != null) return err;
    if (bootHolder != p) return "You don't have the old boot.";
    if (to == p || to < 0 || to >= playerCount) return 'Pick another player.';
    if (victoryPoints(to, includeHidden: false) < victoryPoints(p, includeHidden: false)) {
      return 'The boot can only go to someone with at least as many points as you.';
    }
    bootHolder = to;
    events.add(BootPassed(p, to));
    return null;
  }

  /// Players [p] may hand the old boot to.
  List<int> bootTargets(int p) => [
        for (final o in players)
          if (o.id != p && victoryPoints(o.id, includeHidden: false) >= victoryPoints(p, includeHidden: false)) o.id,
      ];

  /// Points [p] needs to win: one more with the old boot.
  int pointsNeeded(int p) => pointsToWin + (bootHolder == p ? 1 : 0);
}
