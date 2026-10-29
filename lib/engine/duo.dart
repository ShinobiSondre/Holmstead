part of 'game.dart';

/// Catan for Two: two neutral players that grow alongside you, two dice
/// rolls a turn, and trade tokens for a forced trade or sending the robber
/// home.
extension DuoRules on Game {
  bool get isDuo => settings.twoPlayer && playerCount == 2 && ck == null;

  /// The owner ids of the two neutral players.
  List<int> get neutrals => [playerCount, playerCount + 1];

  bool isNeutral(int owner) => isDuo && owner >= playerCount;

  /// Each neutral starts with one settlement and no road, well apart.
  void _placeNeutralStart() {
    for (final n in neutrals) {
      final spots = [
        for (final v in board.vertices)
          if (v.isLand && v.hexes.where((h) => board.hexes[h].number != null).length >= 2 && _neutralCanSettle(n, v.id, setup: true)) v.id,
      ];
      if (spots.isEmpty) continue;
      final v = spots[_rng.nextInt(spots.length)];
      vertexOwner[v] = n;
      vertexBuilding[v] = Building.settlement;
    }
  }

  bool _neutralCanSettle(int n, int v, {bool setup = false}) {
    if (vertexOwner[v] != null || !board.vertices[v].isLand) return false;
    if (board.vertices[v].neighbors.any((w) => vertexOwner[w] != null)) return false;
    if (setup) return true;
    return board.vertices[v].edges.any((e) => edgeOwner[e] == n);
  }

  bool _neutralCanRoad(int n, int e) {
    final edge = board.edges[e];
    if (!edge.isRoadEdge || edgeOwner[e] != null || shipOwner[e] != null || board.bridgeSites.contains(e)) return false;
    for (final v in [edge.a, edge.b]) {
      if (vertexOwner[v] == n) return true;
      if (vertexOwner[v] == null && board.vertices[v].edges.any((o) => o != e && edgeOwner[o] == n)) return true;
    }
    return false;
  }

  /// After you build a road or settlement, a neutral player gets the same
  /// for free (a road if it has nowhere to settle). The neutral with fewer
  /// pieces goes first; the spot is picked at random among the legal ones.
  void _neutralBuild(PieceKind kind) {
    int pieces(int n) => vertexOwner.where((o) => o == n).length + edgeOwner.where((o) => o == n).length;
    final order = [...neutrals]..sort((a, b) => pieces(a).compareTo(pieces(b)));
    for (final n in order) {
      if (kind == PieceKind.settlement) {
        final spots = [for (final v in board.vertices) if (_neutralCanSettle(n, v.id)) v.id];
        if (spots.isNotEmpty) {
          final v = spots[_rng.nextInt(spots.length)];
          vertexOwner[v] = n;
          vertexBuilding[v] = Building.settlement;
          events.add(NeutralBuilt(n, PieceKind.settlement));
          return;
        }
      }
    }
    // A road, also when no neutral can settle.
    for (final n in order) {
      final roads = [for (final e in board.edges) if (_neutralCanRoad(n, e.id)) e.id];
      if (roads.isEmpty) continue;
      final e = roads[_rng.nextInt(roads.length)];
      edgeOwner[e] = n;
      events.add(NeutralBuilt(n, PieceKind.road));
      return;
    }
  }

  /// Two rolls with different totals, each resolved. Production first, so a
  /// 7 (robber) comes last.
  void _duoRoll(int p, (int, int) first) {
    var second = _dice();
    while (second.$1 + second.$2 == first.$1 + first.$2) {
      second = _dice();
    }
    final rolls = [first, second]..sort((a, b) => (a.$1 + a.$2 == 7 ? 1 : 0).compareTo(b.$1 + b.$2 == 7 ? 1 : 0));
    hasRolled = true;
    pendingGold.clear();
    var seven = false;
    for (final (d1, d2) in rolls) {
      lastRoll = (d1, d2);
      events.add(DiceRolled(p, d1, d2));
      if (d1 + d2 == 7) {
        seven = true;
      } else {
        _produce(d1 + d2, keepGold: true);
        if (isBarbarianAttack) _barbariansLand(d1 + d2);
      }
    }
    if (seven) {
      pendingDiscards.clear();
      for (final pl in players) {
        if (pl.hand.total > Rules.maxHandBeforeDiscard) pendingDiscards[pl.id] = pl.hand.total ~/ 2;
      }
      if (pendingDiscards.isNotEmpty) {
        phase = Phase.discard;
      } else {
        _startRobber(Phase.main);
      }
      return;
    }
    phase = Phase.main;
    _startGoldPick(Phase.main);
  }

  /// A new settlement next to the desert gives 2 tokens, on the coast 1,
  /// both 3.
  void _settlementTokens(int p, int v) {
    if (p >= playerCount) return;
    final hexes = board.vertices[v].hexes;
    final desert = hexes.any((h) => board.hexes[h].terrain == Terrain.desert);
    final coast = hexes.length < 3 || hexes.any((h) => board.hexes[h].isSea);
    final n = (desert ? 2 : 0) + (coast ? 1 : 0);
    if (n == 0) return;
    tradeTokens[p] += n;
    events.add(TradeTokensChanged(p, n));
  }

  int opponentOf(int p) => 1 - p;

  /// A token action costs 1 while you aren't ahead, 2 when you are.
  int tokenCost(int p) =>
      victoryPoints(p, includeHidden: false) <= victoryPoints(opponentOf(p), includeHidden: false) ? 1 : 2;

  /// How many cards a forced trade swaps: 2, or 1 if either has just one.
  int forcedTradeSize(int p) => min(2, min(players[p].hand.total, players[opponentOf(p)].hand.total));

  String? tokenBlockedReason(int p) {
    if (!isDuo) return 'Trade tokens are only in Catan for Two.';
    if (p != currentPlayer) return "It's not your turn.";
    if (phase != Phase.main) return phase == Phase.roll ? 'Roll the dice first.' : "You can't do that right now.";
    if (tokenActionUsed) return 'One token action a turn.';
    if (tradeTokens[p] < tokenCost(p)) return 'That takes ${tokenCost(p)} tokens; you have ${tradeTokens[p]}.';
    return null;
  }

  void _spendTokens(int p) {
    final cost = tokenCost(p);
    tradeTokens[p] -= cost;
    tokenActionUsed = true;
    events.add(TradeTokensChanged(p, -cost));
  }

  String? _forcedTrade(int p, ResourceSet give) {
    final err = tokenBlockedReason(p);
    if (err != null) return err;
    final n = forcedTradeSize(p);
    if (n == 0) return 'You both need cards for a forced trade.';
    if (give.hasNegative || give.total != n) return 'Pick $n card${n == 1 ? '' : 's'} to give.';
    if (!players[p].hand.covers(give)) return "You don't have those cards.";
    final o = opponentOf(p);
    _spendTokens(p);
    // Your chosen cards are set aside first, so you never give back what
    // you just drew.
    players[p].hand.subtract(give);
    for (var i = 0; i < n; i++) {
      _steal(p, o);
    }
    players[o].hand.add(give);
    events.add(CardsGiven(p, o, give.copy()));
    return null;
  }

  String? _robberToDesert(int p) {
    final err = tokenBlockedReason(p);
    if (err != null) return err;
    final desert = board.hexes.where((h) => h.terrain == Terrain.desert).firstOrNull;
    if (desert == null) return 'There is no desert.';
    if (robberHex == desert.id) return 'The robber is already in the desert.';
    _spendTokens(p);
    robberHex = desert.id;
    events.add(RobberMoved(p, desert.id));
    return null;
  }

  String? _replenishTokens(int p) {
    if (!isDuo) return 'Trade tokens are only in Catan for Two.';
    final err = _requireTurn(p, {Phase.main});
    if (err != null) return err;
    if (tokensReplenished) return 'Once a turn.';
    if (players[p].knightsPlayed == 0) return 'You have no played knight to turn in.';
    players[p].knightsPlayed--;
    tokensReplenished = true;
    tradeTokens[p] += 2;
    events.add(TradeTokensChanged(p, 2));
    // Largest Army follows the knights still in front of you.
    if (largestArmyHolder == p) {
      final mine = players[p].knightsPlayed, theirs = players[opponentOf(p)].knightsPlayed;
      final next = mine >= Rules.minLargestArmy && mine >= theirs
          ? p
          : (theirs >= Rules.minLargestArmy && theirs > mine ? opponentOf(p) : null);
      if (next != largestArmyHolder) {
        largestArmyHolder = next;
        events.add(AwardChanged(Award.largestArmy, next));
      }
    }
    return null;
  }
}
