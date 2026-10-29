part of 'game.dart';

/// Rivers of Catan (Traders & Barbarians): gold coins for building beside
/// the rivers, bridges across them, and points for the richest and poorest.
extension RiverRules on Game {
  bool get isRivers => settings.scenario == Scenario.rivers;

  void _earnCoins(int p, int n) {
    coins[p] += n;
    events.add(CoinsEarned(p, n));
    _updateWealth();
  }

  /// The wealthiest settler: the only player with the most coins. Once
  /// someone draws level, the holder loses the tile.
  void _updateWealth() {
    final most = coins.reduce(max);
    final leaders = [for (var p = 0; p < playerCount; p++) if (coins[p] == most) p];
    final next = most > 0 && leaders.length == 1 ? leaders.single : null;
    if (next != wealthiestHolder) {
      wealthiestHolder = next;
      events.add(WealthChanged(next));
    }
  }

  /// Poor settlers: everyone tied for the fewest coins, even at none.
  bool isPoor(int p) => isRivers && coins[p] == coins.reduce(min);

  /// +1 for the wealthiest settler, -2 for a poor settler.
  int riverPoints(int p) =>
      (wealthiestHolder == p ? 1 : 0) - (isPoor(p) ? Rules.poorSettlerPenalty : 0);

  int bridgesLeft(int p) => Rules.bridgesPerPlayer - [for (final e in bridges) if (edgeOwner[e] == p) e].length;

  /// Where [p] could build a bridge: a free crossing touching their roads,
  /// settlements or cities.
  bool canPlaceBridgeAt(int p, int e) {
    if (!isRivers || !board.bridgeSites.contains(e) || edgeOwner[e] != null || shipOwner[e] != null) return false;
    final edge = board.edges[e];
    for (final v in [edge.a, edge.b]) {
      final owner = vertexOwner[v];
      if (owner == p) return true;
      if (owner == null && board.vertices[v].edges.any((o) => o != e && edgeOwner[o] == p)) return true;
    }
    return false;
  }

  List<int> legalBridgeSpots(int p) => [for (final e in board.bridgeSites) if (canPlaceBridgeAt(p, e)) e];

  bool canBuildBridge(int p) =>
      isRivers &&
      bridgesLeft(p) > 0 &&
      players[p].hand.covers(Costs.bridge) &&
      legalBridgeSpots(p).isNotEmpty;

  String? _buildBridge(int p, int e) {
    if (!isRivers) return 'There are no rivers in this game.';
    final err = _requireTurn(p, Game._buildPhases);
    if (err != null) return err;
    if (e < 0 || e >= board.edges.length) return 'Invalid spot.';
    if (bridgesLeft(p) == 0) return 'You have built all your bridges.';
    if (!players[p].hand.covers(Costs.bridge)) return 'A bridge costs 2 brick and 1 wood.';
    if (!canPlaceBridgeAt(p, e)) return "You can't build a bridge there.";
    _pay(p, Costs.bridge);
    edgeOwner[e] = p;
    bridges.add(e);
    events.add(Built(p, PieceKind.road, Costs.bridge.copy()));
    _earnCoins(p, Rules.coinsPerBridge);
    _updateLongestRoad();
    return null;
  }

  /// Why [p] can't buy a resource with coins now, or null.
  String? coinBuyBlockedReason(int p, [Resource? r]) {
    if (!isRivers) return 'There are no coins in this game.';
    if (p != currentPlayer) return "It's not your turn.";
    if (phase != Phase.main) return phase == Phase.roll ? 'Roll the dice first.' : "You can't do that right now.";
    if (coinBuysThisTurn >= Rules.coinBuysPerTurn) return 'You can buy twice a turn with coins.';
    if (coins[p] < Rules.coinsPerResource) return 'That takes ${Rules.coinsPerResource} coins; you have ${coins[p]}.';
    if (r != null && (r.isCommodity || bank[r] == 0)) return 'The bank has none of that.';
    return null;
  }

  String? _buyWithCoins(int p, Resource r) {
    final err = coinBuyBlockedReason(p, r);
    if (err != null) return err;
    coins[p] -= Rules.coinsPerResource;
    coinBuysThisTurn++;
    bank[r]--;
    players[p].hand[r]++;
    events.add(CoinsSpent(p, r));
    _updateWealth();
    return null;
  }
}
