part of 'game.dart';

/// The Caravans (Traders & Barbarians): three caravans of camels set out
/// from the oasis. After a turn with a new settlement or city, everyone bids
/// wool and grain on where the next camel goes. A road beside a camel counts
/// twice for Longest Road; a settlement or city between two camels scores 1.
extension CaravanRules on Game {
  bool get isCaravans => settings.scenario == Scenario.caravans;

  /// Paths where a camel could go now: each caravan's start, or a path
  /// leading on from its front.
  List<int> camelSpots() => {for (var c = 0; c < Rules.caravans; c++) ..._caravanSpots(c)}.toList()..sort();

  List<int> _caravanSpots(int c) {
    if (caravanEnded[c] || c >= board.oasisArrows.length) return const [];
    final front = caravanFront[c];
    if (front == null) {
      final start = board.oasisArrows[c];
      return camels.containsKey(start) ? const [] : [start];
    }
    return [
      for (final e in board.vertices[front].edges)
        if (!camels.containsKey(e) && board.edges[e].isRoadEdge) e,
    ];
  }

  /// A settlement or city with camels on two or more of its paths scores 1.
  int camelPoints(int p) {
    var n = 0;
    for (var v = 0; v < vertexOwner.length; v++) {
      if (vertexOwner[v] != p) continue;
      if (board.vertices[v].edges.where(camels.containsKey).length >= 2) n++;
    }
    return n;
  }

  void _startCamelVote(int finisher) {
    tradeOffer = null;
    camelFinisher = finisher;
    camelVoters
      ..clear()
      ..addAll([for (var i = 0; i < playerCount; i++) (finisher + i) % playerCount]);
    camelBids.clear();
    camelPlacer = null;
    phase = Phase.camelVote;
    events.add(CamelVoteStarted(finisher));
  }

  String? _camelBid(int p, ResourceSet votes) {
    if (phase != Phase.camelVote) return 'There is no camel vote now.';
    if (camelVoters.isEmpty || camelVoters.first != p) return "It's not your turn to bid.";
    if (votes.hasNegative) return 'Invalid bid.';
    for (final r in Resource.values) {
      if (votes[r] > 0 && r != Resource.sheep && r != Resource.wheat) return 'Bid with wool and grain only.';
    }
    if (!players[p].hand.covers(votes)) return "You don't have those cards.";
    // Bids are spent whatever happens.
    players[p].hand.subtract(votes);
    bank.add(votes);
    camelBids[p] = votes.total;
    camelVoters.removeAt(0);
    events.add(CamelBidMade(p, votes.copy()));
    if (camelVoters.isEmpty) _resolveCamelVote();
    return null;
  }

  /// More votes than everyone else together, or simply the most, wins; a
  /// tie (or no votes at all) leaves it to the player whose turn it was.
  void _resolveCamelVote() {
    final finisher = camelFinisher!;
    final total = camelBids.values.fold(0, (a, b) => a + b);
    int? winner;
    for (final MapEntry(key: p, value: v) in camelBids.entries) {
      if (v > total - v) winner = p;
    }
    if (winner == null) {
      final most = camelBids.values.fold(0, max);
      final leaders = [for (final MapEntry(key: p, value: v) in camelBids.entries) if (v == most && v > 0) p];
      winner = leaders.length == 1 ? leaders.single : finisher;
    }
    camelPlacer = winner;
    phase = Phase.camelPlace;
    events.add(CamelVoteWon(winner));
  }

  String? _placeCamel(int p, int e) {
    if (phase != Phase.camelPlace) return 'There is no camel to place.';
    if (p != camelPlacer) return 'Another player places this camel.';
    int? caravan;
    for (var c = 0; c < Rules.caravans; c++) {
      if (_caravanSpots(c).contains(e)) {
        caravan = c;
        break;
      }
    }
    if (caravan == null) return 'A camel goes at the front of a caravan.';
    final front = caravanFront[caravan];
    final edge = board.edges[e];
    final far = front == null
        ? (board.hexes[board.oasisHex!].vertices.contains(edge.a) ? edge.b : edge.a)
        : edge.other(front);
    camels[e] = caravan;
    caravanFront[caravan] = far;
    camelsLeft--;
    pendingCamels--;
    events.add(CamelPlaced(p, e, caravan));
    // Reaching another caravan joins it there: this one goes no further.
    final meets = board.vertices[far].edges.any((o) => o != e && camels.containsKey(o) && camels[o] != caravan);
    if (meets || _caravanSpots(caravan).isEmpty) caravanEnded[caravan] = true;
    if (camelsLeft == 0) {
      for (var c = 0; c < Rules.caravans; c++) {
        caravanEnded[c] = true;
      }
    }
    _updateLongestRoad();
    final finisher = camelFinisher!;
    if (pendingCamels > 0 && camelsLeft > 0 && camelSpots().isNotEmpty) {
      _startCamelVote(finisher);
      return null;
    }
    // Done: the turn ends as it would have.
    pendingCamels = 0;
    camelFinisher = null;
    camelPlacer = null;
    phase = Phase.main;
    currentPlayer = finisher;
    _checkWinner();
    if (phase == Phase.gameOver) return null;
    return _endTurn(finisher);
  }
}
