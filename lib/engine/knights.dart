part of 'game.dart';

/// A knight on the board.
class KnightPiece {
  final int owner;

  /// 1 basic, 2 strong, 3 mighty.
  int level;
  bool active;

  /// The turn it was last activated. A knight can't act on that same turn.
  int activatedTurn;

  /// The turn it was last promoted: once per turn.
  int promotedTurn;

  KnightPiece(this.owner, {this.level = 1, this.active = false, this.activatedTurn = -1, this.promotedTurn = -1});
}

/// Who still has to give cards, to whom, and how many.
class GiveRequest {
  final int to, count;
  final bool commoditiesOnly;
  const GiveRequest(this.to, this.count, {this.commoditiesOnly = false});
}

/// Everything the Knights & Barbarians rules add to a game.
class KnightsState {
  /// City improvement level per player and track, 0 to 5.
  final List<List<int>> levels;

  /// Progress cards in each player's hand (never the point cards).
  final List<List<ProgressCard>> hands;

  /// Printer and Constitution points, and Defender points.
  final List<int> progressPoints, defenderPoints;

  final Map<Track, List<ProgressCard>> decks;
  final Map<int, KnightPiece> knights = {};

  /// Corners with a city wall.
  final Set<int> walls = {};

  /// Where each track's metropolis stands.
  final Map<Track, int> metropolis = {};

  int barbarians = 0;
  bool barbariansHaveAttacked = false;

  int? merchantHex, merchantOwner;

  /// This turn only: Crane discount, Merchant Fleet card type.
  bool crane = false;
  Resource? fleet;

  // Working through a roll, step by step, around the choices it needs.
  int rollStage = 3;
  Track? gate;

  /// Players who must pick a city to be pillaged.
  final List<int> pendingPillage = [];

  /// Players who pick a deck to draw from (shared win against the barbarians).
  final List<int> pendingPicks = [];

  /// Players holding too many progress cards.
  final List<int> pendingProgressDiscard = [];

  /// Wedding and Commercial Harbor.
  final Map<int, GiveRequest> pendingGives = {};

  /// A chased-off knight waiting for its owner to say where it goes.
  int? retreatFrom;
  KnightPiece? retreating;

  /// Deserter: the victim picks a knight, then the player places theirs.
  int? deserterVictim;
  KnightPiece? deserterPiece;

  /// Saboteur discards go back to the turn, not to the robber.
  bool sabotage = false;

  /// Where play goes on after a choice made during the turn.
  Phase returnPhase = Phase.main;

  KnightsState(int players, this.decks)
      : levels = [for (var i = 0; i < players; i++) [0, 0, 0]],
        hands = [for (var i = 0; i < players; i++) []],
        progressPoints = List.filled(players, 0),
        defenderPoints = List.filled(players, 0);

  int level(int p, Track t) => levels[p][t.index];

  static Map<Track, List<ProgressCard>> shuffledDecks(Random rng) => {
        for (final t in Track.values)
          t: [
            for (final c in ProgressCard.values)
              if (c.track == t)
                for (var i = 0; i < c.copies; i++) c,
          ]..shuffle(rng),
      };

  /// For the state digest.
  List<Object?> digestParts() => [
        for (final l in levels) ...l,
        for (final h in hands) ...[for (final c in h) c.index, -1],
        ...progressPoints,
        ...defenderPoints,
        for (final t in Track.values) decks[t]!.length,
        for (final v in (knights.keys.toList()..sort()))
          '$v:${knights[v]!.owner}${knights[v]!.level}${knights[v]!.active ? 1 : 0}',
        ...(walls.toList()..sort()),
        for (final t in Track.values) metropolis[t],
        barbarians,
        barbariansHaveAttacked,
        merchantHex,
        merchantOwner,
        crane,
        fleet?.index,
        rollStage,
        ...pendingPillage,
        -2,
        ...pendingPicks,
        -3,
        ...pendingProgressDiscard,
        for (final MapEntry(:key, :value) in pendingGives.entries) '$key>${value.to}x${value.count}',
        retreatFrom,
        deserterVictim,
      ];
}

extension KnightsRules on Game {
  KnightsState get _k => ck!;

  // ---------------------------------------------------------------------------
  // Queries

  int knightCount(int p, int level) =>
      _k.knights.values.where((k) => k.owner == p && k.level == level).length;

  bool freeKnight(int p, int level) => knightCount(p, level) < Rules.knightsPerLevel;

  /// Total strength of [p]'s active knights.
  int knightStrength(int p) =>
      _k.knights.values.where((k) => k.owner == p && k.active).fold(0, (s, k) => s + k.level);

  bool _hasCity(int p) => [for (var v = 0; v < vertexOwner.length; v++) v]
      .any((v) => vertexOwner[v] == p && vertexBuilding[v] == Building.city);

  bool isMetropolis(int v) => _k.metropolis.containsValue(v);

  int metropolisCount(int p) => _k.metropolis.values.where((v) => vertexOwner[v] == p).length;

  int wallCount(int p) => _k.walls.where((v) => vertexOwner[v] == p).length;

  int discardLimit(int p) => Rules.maxHandBeforeDiscard + (ck == null ? 0 : Rules.wallDiscardBonus * wallCount(p));

  bool _ownsEdge(int p, int e) => edgeOwner[e] == p || shipOwner[e] == p;

  bool _vertexEmpty(int v) => vertexOwner[v] == null && !(ck?.knights.containsKey(v) ?? false);

  /// Empty corners along [p]'s roads where a new basic knight may stand.
  List<int> legalKnightSpots(int p) => [
        for (final v in board.vertices)
          if (v.isLand && _vertexEmpty(v.id) && v.edges.any((e) => _ownsEdge(p, e))) v.id,
      ];

  /// Corners a knight of [p] at [from] can reach along [p]'s roads and ships.
  /// The path may cross [p]'s own pieces but not anyone else's. Corners with
  /// another player's knight are included (to chase it off) but not crossed.
  Set<int> _reach(int p, int from) {
    final seen = <int>{from};
    final out = <int>{};
    final todo = [from];
    while (todo.isNotEmpty) {
      final v = todo.removeLast();
      for (final e in board.vertices[v].edges) {
        if (!_ownsEdge(p, e)) continue;
        final n = board.edges[e].other(v);
        if (!seen.add(n)) continue;
        final owner = vertexOwner[n];
        final knight = _k.knights[n];
        if (owner != null && owner != p) continue;
        if (knight != null && knight.owner != p) {
          out.add(n);
          continue;
        }
        out.add(n);
        todo.add(n);
      }
    }
    return out;
  }

  /// Where the knight at [from] could move: empty corners, or corners held
  /// by a weaker knight of another player.
  List<int> knightDestinations(int p, int from) {
    final k = _k.knights[from];
    if (k == null || k.owner != p) return [];
    return [
      for (final v in _reach(p, from))
        if (_vertexEmpty(v) || (_k.knights[v] != null && _k.knights[v]!.owner != p && _k.knights[v]!.level < k.level))
          v,
    ];
  }

  bool _canAct(KnightPiece k) => k.active && k.activatedTurn < turn;

  /// Knights of [p] that can do something this turn.
  List<int> actingKnights(int p) {
    if (ck == null || phase != Phase.main || currentPlayer != p) return [];
    return [
      for (final MapEntry(key: v, value: k) in _k.knights.entries)
        if (k.owner == p && _canAct(k) && (knightDestinations(p, v).isNotEmpty || canChaseRobber(p, v))) v,
    ];
  }

  bool canChaseRobber(int p, int v) {
    final k = _k.knights[v];
    return k != null &&
        k.owner == p &&
        _canAct(k) &&
        _k.barbariansHaveAttacked &&
        robberHex >= 0 &&
        board.hexes[robberHex].vertices.contains(v);
  }

  List<int> activatableKnights(int p) => [
        for (final MapEntry(key: v, value: k) in _k.knights.entries)
          if (k.owner == p && !k.active) v,
      ];

  bool _canPromote(int p, KnightPiece k) =>
      k.owner == p &&
      k.level < 3 &&
      k.promotedTurn != turn &&
      freeKnight(p, k.level + 1) &&
      (k.level < 2 || _k.level(p, Track.politics) >= 3);

  List<int> promotableKnights(int p) => [
        for (final MapEntry(key: v, value: k) in _k.knights.entries)
          if (_canPromote(p, k)) v,
      ];

  List<int> wallSpots(int p) => wallCount(p) >= Rules.maxCityWalls
      ? []
      : [
          for (var v = 0; v < vertexOwner.length; v++)
            if (vertexOwner[v] == p && vertexBuilding[v] == Building.city && !_k.walls.contains(v)) v,
        ];

  /// Commodities the next level of [t] costs [p].
  int improvementCost(int p, Track t) => max(0, _k.level(p, t) + 1 - (_k.crane ? 1 : 0));

  bool canImprove(int p, Track t) =>
      p == currentPlayer &&
      Game._buildPhases.contains(phase) &&
      _k.level(p, t) < Rules.maxImprovement &&
      _hasCity(p) &&
      players[p].hand[t.commodity] >= improvementCost(p, t);

  /// Why [p] can't improve [t] right now, or null.
  String? improveBlockedReason(int p, Track t) {
    if (p != currentPlayer || !Game._buildPhases.contains(phase)) return "You can't do that right now.";
    if (_k.level(p, t) >= Rules.maxImprovement) return 'This improvement is already at the top.';
    if (!_hasCity(p)) return 'City improvements need at least one city.';
    final cost = improvementCost(p, t);
    if (players[p].hand[t.commodity] < cost) return 'The next level costs $cost ${t.commodity.name}.';
    return null;
  }

  /// Player [p]'s progress cards that could be played now.
  bool canPlayProgress(int p, ProgressCard card) => progressBlockedReason(p, card) == null;

  String? progressBlockedReason(int p, ProgressCard card) {
    if (p != currentPlayer) return "It's not your turn.";
    if (!_k.hands[p].contains(card)) return "You don't have that card.";
    if (card == ProgressCard.alchemist) {
      return phase == Phase.roll ? null : 'The Alchemist is played before you roll.';
    }
    if (phase == Phase.roll) return 'Roll the dice first. Only the Alchemist comes before the roll.';
    if (phase != Phase.main) return "You can't play cards right now.";
    if (tradeOffer != null) return 'Finish the trade offer first.';
    switch (card) {
      case ProgressCard.bishop:
        if (!_k.barbariansHaveAttacked) return 'The robber stays put until the barbarians first attack.';
      case ProgressCard.roadBuilding:
        if (!_hasFreePieceSpot(p)) return 'There is nowhere to build a road.';
      case ProgressCard.engineer:
        if (wallSpots(p).isEmpty) return 'You need a city without a wall (and at most 3 walls).';
      case ProgressCard.medicine:
        if (players[p].citiesLeft == 0 || legalCitySpots(p).isEmpty) return 'You have no settlement to upgrade.';
        if (!players[p].hand.covers(Costs.cheapCity)) return 'Medicine still needs 2 ore and 1 grain.';
      case ProgressCard.smith:
        if (promotableKnights(p).isEmpty) return 'None of your knights can be promoted.';
      case ProgressCard.warlord:
        if (activatableKnights(p).isEmpty) return 'All your knights are already active.';
      case ProgressCard.deserter:
        if (!_k.knights.values.any((k) => k.owner != p)) return 'Nobody else has a knight.';
      case ProgressCard.intrigue:
        if (intrigueTargets(p).isEmpty) return 'No other knight stands on your roads.';
      case ProgressCard.diplomat:
        if (openRoads().isEmpty) return 'There is no open road to remove.';
      case ProgressCard.inventor:
        if (inventorHexes().length < 2) return 'There are no numbers to swap.';
      case ProgressCard.merchant:
        if (merchantHexes(p).isEmpty) return 'The merchant must go next to one of your settlements or cities.';
      case ProgressCard.masterMerchant:
        if (richerPlayers(p).every((o) => players[o].hand.isEmpty)) {
          return 'Nobody with more points than you has cards.';
        }
      case ProgressCard.spy:
        if (!players.any((o) => o.id != p && _k.hands[o.id].isNotEmpty)) return 'Nobody else has progress cards.';
      case ProgressCard.commercialHarbor:
        if (players[p].hand.basicTotal == 0) return 'You need resources to offer.';
      default:
        break;
    }
    return null;
  }

  /// Players with more victory points than [p].
  List<int> richerPlayers(int p) =>
      [for (final o in players) if (o.id != p && victoryPoints(o.id) > victoryPoints(p)) o.id];

  List<int> intrigueTargets(int p) => [
        for (final MapEntry(key: v, value: k) in _k.knights.entries)
          if (k.owner != p && board.vertices[v].edges.any((e) => _ownsEdge(p, e))) v,
      ];

  /// Roads with a loose end: not joined to their owner's other pieces there.
  List<int> openRoads() => [
        for (var e = 0; e < edgeOwner.length; e++)
          if (edgeOwner[e] != null && _isOpenRoad(e)) e,
      ];

  bool _isOpenRoad(int e) {
    final o = edgeOwner[e]!;
    final edge = board.edges[e];
    for (final v in [edge.a, edge.b]) {
      if (vertexOwner[v] == o) continue;
      if (board.vertices[v].edges.any((x) => x != e && _ownsEdge(o, x))) continue;
      return true;
    }
    return false;
  }

  List<int> inventorHexes() => [
        for (final h in board.hexes)
          if (h.number != null && ![2, 12, 6, 8].contains(h.number)) h.id,
      ];

  List<int> merchantHexes(int p) => [
        for (final h in board.hexes)
          if (h.isLand && h.terrain.resource != null && h.vertices.any((v) => vertexOwner[v] == p)) h.id,
      ];

  /// Where a deserting knight of [level] could be placed by [p].
  int? _deserterLevel(int p, int level) {
    for (var l = level; l >= 1; l--) {
      if (freeKnight(p, l)) return l;
    }
    return null;
  }

  /// Where a chased-off knight may retreat to.
  List<int> retreatSpots() {
    final from = _k.retreatFrom, k = _k.retreating;
    if (from == null || k == null) return [];
    final reach = _reach(k.owner, from);
    return [for (final v in reach) if (_vertexEmpty(v)) v];
  }

  /// Cities [p] could lose to the barbarians.
  List<int> pillageable(int p) => [
        for (var v = 0; v < vertexOwner.length; v++)
          if (vertexOwner[v] == p && vertexBuilding[v] == Building.city && !isMetropolis(v)) v,
      ];

  int knightsVictoryPoints(int p) =>
      2 * metropolisCount(p) +
      _k.progressPoints[p] +
      _k.defenderPoints[p] +
      (_k.merchantOwner == p ? 1 : 0);

  // ---------------------------------------------------------------------------
  // The roll

  void _knightsRoll(int p, int red, int yellow) {
    final face = _rng.nextInt(6);
    lastRoll = (red, yellow);
    hasRolled = true;
    final gate = face < 3 ? null : const [Track.trade, Track.science, Track.politics][face - 3];
    _k.gate = gate;
    events.add(DiceRolled(p, red, yellow));
    events.add(EventDieRolled(p, gate));
    _k.rollStage = 0;
    _advanceRoll();
  }

  /// Works through the roll: barbarians, then progress cards, then
  /// production. Stops wherever someone has to choose, and is called again
  /// once they have.
  void _advanceRoll() {
    while (_k.rollStage < 3) {
      switch (_k.rollStage) {
        case 0:
          _k.rollStage = 1;
          if (_k.gate == null) {
            _k.barbarians++;
            events.add(BarbariansAdvanced(_k.barbarians));
            if (_k.barbarians >= Rules.barbarianDistance) {
              _barbarianAttack();
              if (_k.pendingPillage.isNotEmpty) {
                phase = Phase.pillage;
                return;
              }
              if (_k.pendingPicks.isNotEmpty) {
                phase = Phase.pickProgress;
                return;
              }
            }
          }
        case 1:
          _k.rollStage = 2;
          final gate = _k.gate;
          final red = lastRoll!.$1;
          if (gate != null) {
            for (var i = 0; i < playerCount; i++) {
              final q = (currentPlayer + i) % playerCount;
              final lvl = _k.level(q, gate);
              if (lvl >= 1 && red <= lvl + 1) _drawProgress(q, gate);
            }
          }
          if (_checkProgressLimit()) return;
        case 2:
          _k.rollStage = 3;
          final total = lastRoll!.$1 + lastRoll!.$2;
          if (total == 7) {
            pendingDiscards.clear();
            for (final pl in players) {
              if (pl.hand.total > discardLimit(pl.id)) pendingDiscards[pl.id] = pl.hand.total ~/ 2;
            }
            if (pendingDiscards.isNotEmpty) {
              phase = Phase.discard;
            } else {
              _afterDiscards();
            }
          } else {
            final before = [for (final pl in players) pl.hand.total];
            _produce(total);
            // The aqueduct: nothing from the roll, so pick any one resource.
            for (final pl in players) {
              if (_k.level(pl.id, Track.science) >= 3 && pl.hand.total == before[pl.id] && !pendingGold.containsKey(pl.id)) {
                pendingGold[pl.id] = (pendingGold[pl.id] ?? 0) + 1;
              }
            }
            phase = Phase.main;
            _startGoldPick(Phase.main);
          }
      }
    }
  }

  /// Sends players over the progress card limit to put one back. True if
  /// anyone has to.
  bool _checkProgressLimit() {
    _k.pendingProgressDiscard
      ..clear()
      ..addAll([
        for (var i = 0; i < playerCount; i++)
          if (_k.hands[(currentPlayer + i) % playerCount].length > Rules.progressHandLimit) (currentPlayer + i) % playerCount,
      ]);
    if (_k.pendingProgressDiscard.isEmpty) return false;
    phase = Phase.progressDiscard;
    return true;
  }

  void _drawProgress(int p, Track t) {
    final deck = _k.decks[t]!;
    if (deck.isEmpty) return;
    final card = deck.removeLast();
    if (card.isPoint) {
      _k.progressPoints[p]++;
      events.add(ProgressDrawn(p, t, point: card));
    } else {
      _k.hands[p].add(card);
      events.add(ProgressDrawn(p, t));
    }
  }

  void _barbarianAttack() {
    var strength = 0;
    for (var v = 0; v < vertexOwner.length; v++) {
      if (vertexBuilding[v] == Building.city) strength++;
    }
    final defense = [for (var p = 0; p < playerCount; p++) knightStrength(p)];
    final total = defense.fold(0, (a, b) => a + b);
    _k.pendingPillage.clear();
    _k.pendingPicks.clear();
    if (total < strength) {
      final eligible = [for (var p = 0; p < playerCount; p++) if (pillageable(p).isNotEmpty) p];
      final losers = <int>[];
      if (eligible.isNotEmpty) {
        final least = eligible.map((p) => defense[p]).reduce(min);
        losers.addAll(eligible.where((p) => defense[p] == least));
      }
      events.add(BarbarianAttack(strength, total, losers));
      for (final p in losers) {
        final cities = pillageable(p);
        if (cities.length == 1) {
          _pillage(p, cities.single);
        } else {
          _k.pendingPillage.add(p);
        }
      }
    } else {
      final best = defense.reduce(max);
      final top = best == 0 ? <int>[] : [for (var p = 0; p < playerCount; p++) if (defense[p] == best) p];
      events.add(BarbarianAttack(strength, total, top));
      if (top.length == 1) {
        _k.defenderPoints[top.single]++;
        events.add(DefenderAwarded(top.single));
      } else {
        // A shared win: each of them draws a progress card of their choice.
        for (var i = 0; i < playerCount; i++) {
          final q = (currentPlayer + i) % playerCount;
          if (top.contains(q)) _k.pendingPicks.add(q);
        }
      }
    }
    for (final k in _k.knights.values) {
      k.active = false;
    }
    _k.barbarians = 0;
    _k.barbariansHaveAttacked = true;
  }

  void _pillage(int p, int v) {
    vertexBuilding[v] = Building.settlement;
    players[p].citiesLeft++;
    if (players[p].settlementsLeft > 0) {
      players[p].settlementsLeft--;
    } else {
      // No settlement piece left to put in its place: the city is gone.
      vertexOwner[v] = null;
      vertexBuilding[v] = null;
    }
    _k.walls.remove(v);
    events.add(CityPillaged(p, v));
    _updateLongestRoad();
  }

  String? _pillageCity(int p, int v) {
    if (phase != Phase.pillage) return 'No city is being pillaged.';
    if (!_k.pendingPillage.contains(p)) return 'The barbarians are not after your cities.';
    if (!pillageable(p).contains(v)) return 'Pick one of your cities (not a metropolis).';
    _k.pendingPillage.remove(p);
    _pillage(p, v);
    if (_k.pendingPillage.isEmpty) {
      if (_k.pendingPicks.isNotEmpty) {
        phase = Phase.pickProgress;
      } else {
        _advanceRoll();
      }
    }
    return null;
  }

  String? _pickProgressDeck(int p, Track t) {
    if (phase != Phase.pickProgress) return 'There is nothing to pick.';
    if (_k.pendingPicks.firstOrNull != p) return 'Wait for your turn to pick.';
    _k.pendingPicks.removeAt(0);
    _drawProgress(p, t);
    if (_k.pendingPicks.isEmpty) _advanceRoll();
    return null;
  }

  String? _discardProgress(int p, ProgressCard card) {
    if (phase != Phase.progressDiscard) return 'You may keep your cards.';
    if (!_k.pendingProgressDiscard.contains(p)) return "You don't need to put a card back.";
    if (!_k.hands[p].remove(card)) return "You don't have that card.";
    _k.decks[card.track]!.insert(0, card);
    events.add(ProgressReturned(p));
    if (_k.hands[p].length <= Rules.progressHandLimit) _k.pendingProgressDiscard.remove(p);
    if (_k.pendingProgressDiscard.isEmpty) _advanceRoll();
    return null;
  }

  // ---------------------------------------------------------------------------
  // Knights

  String? _buildKnight(int p, int v) {
    final err = _requireTurn(p, Game._buildPhases);
    if (err != null) return err;
    if (!freeKnight(p, 1)) return 'Both your basic knights are on the board.';
    if (!players[p].hand.covers(Costs.knight)) return "You can't afford a knight.";
    if (!legalKnightSpots(p).contains(v)) return 'A knight goes on an empty corner along your roads.';
    _pay(p, Costs.knight);
    _k.knights[v] = KnightPiece(p);
    events.add(Built(p, PieceKind.knight, Costs.knight.copy()));
    _updateLongestRoad();
    return null;
  }

  String? _activateKnight(int p, int v) {
    final err = _requireTurn(p, Game._buildPhases);
    if (err != null) return err;
    final k = _k.knights[v];
    if (k == null || k.owner != p) return 'That is not your knight.';
    if (k.active) return 'That knight is already active.';
    if (!players[p].hand.covers(Costs.activateKnight)) return 'Activating a knight costs 1 grain.';
    _pay(p, Costs.activateKnight);
    k
      ..active = true
      ..activatedTurn = turn;
    events.add(KnightActivated(p, v));
    return null;
  }

  String? _promoteKnight(int p, int v) {
    final err = _requireTurn(p, Game._buildPhases);
    if (err != null) return err;
    final k = _k.knights[v];
    if (k == null || k.owner != p) return 'That is not your knight.';
    if (k.level >= 3) return 'That knight is already mighty.';
    if (k.promotedTurn == turn) return 'A knight can only be promoted once a turn.';
    if (k.level == 2 && _k.level(p, Track.politics) < 3) return 'Mighty knights need the Fortress (politics level 3).';
    if (!freeKnight(p, k.level + 1)) return 'Both your knights of the next level are on the board.';
    if (!players[p].hand.covers(Costs.promoteKnight)) return 'Promoting a knight costs 1 wool and 1 ore.';
    _pay(p, Costs.promoteKnight);
    _promote(p, v, k);
    return null;
  }

  void _promote(int p, int v, KnightPiece k) {
    k
      ..level += 1
      ..promotedTurn = turn;
    events.add(KnightPromoted(p, v, k.level));
  }

  String? _moveKnight(int p, int from, int to) {
    final err = _requireTurn(p, {Phase.main});
    if (err != null) return err;
    final k = _k.knights[from];
    if (k == null || k.owner != p) return 'That is not your knight.';
    if (!k.active) return 'Only an active knight can move.';
    if (!_canAct(k)) return 'A knight activated this turn has to wait until next turn.';
    if (!knightDestinations(p, from).contains(to)) return 'The knight can only go along your roads, to a free corner or a weaker knight.';
    final victim = _k.knights[to];
    _k.knights.remove(from);
    _k.knights[to] = k..active = false;
    events.add(KnightMoved(p, from, to));
    if (victim != null) _startRetreat(victim, to, resume: Phase.main);
    _updateLongestRoad();
    return null;
  }

  /// [k] was chased off [from]: its owner picks a free corner along their
  /// roads, or it goes back to their supply when there is none.
  void _startRetreat(KnightPiece k, int from, {required Phase resume}) {
    _k
      ..retreatFrom = from
      ..retreating = k;
    if (retreatSpots().isEmpty) {
      events.add(KnightDisplaced(k.owner, from, null));
      _k
        ..retreatFrom = null
        ..retreating = null;
      phase = resume;
      return;
    }
    _k.returnPhase = resume;
    phase = Phase.retreat;
  }

  String? _retreatKnight(int p, int v) {
    if (phase != Phase.retreat) return 'No knight is retreating.';
    final k = _k.retreating!;
    if (k.owner != p) return 'It is not your knight.';
    if (!retreatSpots().contains(v)) return 'Pick a free corner along your roads.';
    _k.knights[v] = k;
    events.add(KnightDisplaced(p, _k.retreatFrom!, v));
    _k
      ..retreatFrom = null
      ..retreating = null;
    phase = _k.returnPhase;
    _updateLongestRoad();
    return null;
  }

  String? _chaseRobber(int p, int v) {
    final err = _requireTurn(p, {Phase.main});
    if (err != null) return err;
    if (!_k.barbariansHaveAttacked) return 'The robber stays put until the barbarians first attack.';
    if (!canChaseRobber(p, v)) return 'An active knight next to the robber can chase it away.';
    _k.knights[v]!.active = false;
    events.add(KnightMoved(p, v, v));
    _startRobber(Phase.main);
    return null;
  }

  // ---------------------------------------------------------------------------
  // Walls and improvements

  String? _buildWall(int p, int v) {
    final err = _requireTurn(p, Game._buildPhases);
    if (err != null) return err;
    if (wallCount(p) >= Rules.maxCityWalls) return 'You already have ${Rules.maxCityWalls} city walls.';
    if (!players[p].hand.covers(Costs.cityWall)) return 'A city wall costs 2 brick.';
    if (!wallSpots(p).contains(v)) return 'A wall goes around one of your cities.';
    _pay(p, Costs.cityWall);
    _k.walls.add(v);
    events.add(Built(p, PieceKind.cityWall, Costs.cityWall.copy()));
    return null;
  }

  String? _improve(int p, Track t) {
    final err = improveBlockedReason(p, t);
    if (err != null) return err;
    final cost = ResourceSet.single(t.commodity, improvementCost(p, t));
    _pay(p, cost);
    _k.crane = false;
    final level = ++_k.levels[p][t.index];
    events.add(CityImproved(p, t, level));
    if (level >= Rules.metropolisLevel) {
      final held = _k.metropolis[t];
      final holder = held == null ? null : vertexOwner[held];
      final takes = held == null || (holder != p && level == Rules.maxImprovement && _k.level(holder!, t) < level);
      if (takes && holder != p) {
        final spot = pillageable(p).firstOrNull;
        if (spot != null) {
          _k.metropolis[t] = spot;
          events.add(MetropolisChanged(t, p, spot));
        }
      }
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // Progress cards

  String? _playProgress(int p, PlayProgress a) {
    final card = a.card;
    final err = progressBlockedReason(p, card);
    if (err != null) return err;
    final t = a.targets, res = a.resources;
    String? result;
    switch (card) {
      case ProgressCard.alchemist:
        if (t.length != 2 || t.any((d) => d < 1 || d > 6)) return 'Pick both dice, 1 to 6.';
        _spend(p, card);
        _knightsRoll(p, t[0], t[1]);
        return null;
      case ProgressCard.crane:
        _spend(p, card);
        _k.crane = true;
      case ProgressCard.engineer:
        if (t.length != 1 || !wallSpots(p).contains(t[0])) return 'Pick one of your cities without a wall.';
        _spend(p, card);
        _k.walls.add(t[0]);
        events.add(Built(p, PieceKind.cityWall, ResourceSet()));
      case ProgressCard.inventor:
        final ok = inventorHexes();
        if (t.length != 2 || t[0] == t[1] || !ok.contains(t[0]) || !ok.contains(t[1])) {
          return 'Pick two number tokens (not 2, 12, 6 or 8).';
        }
        _spend(p, card);
        final a0 = board.hexes[t[0]], b0 = board.hexes[t[1]];
        final n = a0.number;
        a0.number = b0.number;
        b0.number = n;
        events.add(NumbersSwapped(t[0], t[1]));
      case ProgressCard.irrigation || ProgressCard.mining:
        _spend(p, card);
        final terrain = card == ProgressCard.irrigation ? Terrain.fields : Terrain.mountains;
        final r = terrain.resource!;
        final tiles = board.hexes.where((h) => h.terrain == terrain && h.vertices.any((v) => vertexOwner[v] == p)).length;
        final got = ResourceSet.single(r, min(2 * tiles, bank[r]));
        _takeFromBank(p, card, got);
      case ProgressCard.medicine:
        if (t.length != 1 || !legalCitySpots(p).contains(t[0])) return 'Pick one of your settlements.';
        _spend(p, card);
        _pay(p, Costs.cheapCity);
        vertexBuilding[t[0]] = Building.city;
        players[p].citiesLeft--;
        players[p].settlementsLeft++;
        events.add(Built(p, PieceKind.city, Costs.cheapCity.copy()));
      case ProgressCard.roadBuilding:
        _spend(p, card);
        _resumePhase = Phase.main;
        roadBuildingLeft = min(2, players[p].roadsLeft + (isSeafarers ? players[p].shipsLeft : 0));
        phase = Phase.roadBuilding;
      case ProgressCard.smith:
        if (t.isEmpty || t.length > 2 || t.toSet().length != t.length) return 'Pick one or two of your knights.';
        // Check both promotions in order before doing either.
        final levels = {for (final v in t) v: _k.knights[v]?.level};
        final counts = [for (var l = 0; l <= 3; l++) l == 0 ? 0 : knightCount(p, l)];
        for (final v in t) {
          final k = _k.knights[v];
          final l = levels[v];
          if (k == null || k.owner != p || l == null || l >= 3 || k.promotedTurn == turn) return 'Pick knights that can be promoted.';
          if (l == 2 && _k.level(p, Track.politics) < 3) return 'Mighty knights need the Fortress.';
          if (counts[l + 1] >= Rules.knightsPerLevel) return 'You have no knight of the next level left.';
          counts[l + 1]++;
          counts[l]--;
        }
        _spend(p, card);
        for (final v in t) {
          _promote(p, v, _k.knights[v]!);
        }
      case ProgressCard.commercialHarbor:
        if (t.length != res.length || t.isEmpty || t.toSet().length != t.length) return 'Offer one resource to each player.';
        final offer = ResourceSet();
        for (var i = 0; i < t.length; i++) {
          final o = t[i];
          if (o == p || o < 0 || o >= playerCount) return 'Unknown player.';
          if (res[i].isCommodity) return 'Offer resources, not commodities.';
          if (players[o].hand.commodityTotal == 0) return '${players[o].name} has no commodities.';
          offer[res[i]]++;
        }
        if (!players[p].hand.covers(offer)) return "You don't have those cards.";
        _spend(p, card);
        for (var i = 0; i < t.length; i++) {
          final gift = ResourceSet.single(res[i]);
          _move(p, t[i], gift);
          _k.pendingGives[t[i]] = GiveRequest(p, 1, commoditiesOnly: true);
        }
        _startGiving();
      case ProgressCard.masterMerchant:
        if (t.length != 1 || !richerPlayers(p).contains(t[0])) return 'Pick a player with more points than you.';
        final victim = players[t[0]].hand;
        final take = ResourceSet();
        for (final r in res) {
          take[r]++;
        }
        if (take.total != min(2, victim.total) || !victim.covers(take)) return 'Take 2 of their cards.';
        _spend(p, card);
        _move(t[0], p, take);
      case ProgressCard.merchant:
        if (t.length != 1 || !merchantHexes(p).contains(t[0])) return 'Put the merchant next to your settlement or city.';
        _spend(p, card);
        _k
          ..merchantHex = t[0]
          ..merchantOwner = p;
        events.add(MerchantPlaced(p, t[0]));
      case ProgressCard.merchantFleet:
        if (res.length != 1) return 'Pick the card to trade 2:1.';
        _spend(p, card);
        _k.fleet = res.single;
      case ProgressCard.resourceMonopoly || ProgressCard.tradeMonopoly:
        final commodity = card == ProgressCard.tradeMonopoly;
        if (res.length != 1 || res.single.isCommodity != commodity) {
          return commodity ? 'Name a commodity.' : 'Name a resource.';
        }
        _spend(p, card);
        final r = res.single;
        for (final o in players) {
          if (o.id == p) continue;
          final n = min(commodity ? 1 : 2, o.hand[r]);
          if (n > 0) _move(o.id, p, ResourceSet.single(r, n));
        }
      case ProgressCard.bishop:
        if (t.length != 1 || t[0] == robberHex || !board.hexes[t[0]].isLand) return 'Move the robber to another land tile.';
        _spend(p, card);
        robberHex = t[0];
        events.add(RobberMoved(p, t[0]));
        final victims = {
          for (final v in board.hexes[t[0]].vertices)
            if (vertexOwner[v] != null && vertexOwner[v] != p && players[vertexOwner[v]!].hand.total > 0) vertexOwner[v]!,
        }.toList()
          ..sort();
        for (final o in victims) {
          _steal(p, o);
        }
      case ProgressCard.deserter:
        if (t.length != 1 || t[0] == p || !_k.knights.values.any((k) => k.owner == t[0])) {
          return 'Pick a player with a knight.';
        }
        _spend(p, card);
        _k.deserterVictim = t[0];
        _k.returnPhase = Phase.main;
        phase = Phase.deserter;
      case ProgressCard.diplomat:
        if (t.length != 1 || !openRoads().contains(t[0])) return 'Pick a road with a loose end.';
        _spend(p, card);
        final owner = edgeOwner[t[0]]!;
        edgeOwner[t[0]] = null;
        players[owner].roadsLeft++;
        events.add(RoadRemoved(owner, t[0]));
        _updateLongestRoad();
        if (owner == p && legalRoadSpots(p).isNotEmpty) {
          // Your own road: put it somewhere else, free.
          _resumePhase = Phase.main;
          roadBuildingLeft = 1;
          phase = Phase.roadBuilding;
        }
      case ProgressCard.intrigue:
        if (t.length != 1 || !intrigueTargets(p).contains(t[0])) return 'Pick a knight on one of your roads.';
        _spend(p, card);
        final victim = _k.knights.remove(t[0])!;
        _startRetreat(victim, t[0], resume: Phase.main);
      case ProgressCard.saboteur:
        _spend(p, card);
        final mine = victoryPoints(p);
        pendingDiscards.clear();
        for (final o in players) {
          if (o.id != p && victoryPoints(o.id) >= mine && o.hand.total >= 2) pendingDiscards[o.id] = o.hand.total ~/ 2;
        }
        if (pendingDiscards.isNotEmpty) {
          _k.sabotage = true;
          phase = Phase.discard;
        }
      case ProgressCard.spy:
        if (t.length != 2 || t[0] == p || t[0] < 0 || t[0] >= playerCount) return 'Pick a player and one of their cards.';
        if (t[1] < 0 || t[1] >= ProgressCard.values.length) return 'Pick one of their cards.';
        final take = ProgressCard.values[t[1]];
        if (!_k.hands[t[0]].contains(take)) return "They don't have that card.";
        _spend(p, card);
        _k.hands[t[0]].remove(take);
        _k.hands[p].add(take);
        events.add(ProgressTaken(p, t[0], take));
      case ProgressCard.warlord:
        _spend(p, card);
        for (final MapEntry(key: v, value: k) in _k.knights.entries) {
          if (k.owner == p && !k.active) {
            k
              ..active = true
              ..activatedTurn = turn;
            events.add(KnightActivated(p, v));
          }
        }
      case ProgressCard.wedding:
        _spend(p, card);
        for (final o in richerPlayers(p)) {
          final n = min(2, players[o].hand.total);
          if (n > 0) _k.pendingGives[o] = GiveRequest(p, n);
        }
        _startGiving();
      case ProgressCard.printer || ProgressCard.constitution:
        return 'Point cards count by themselves.';
    }
    return result;
  }

  /// The card leaves the hand and goes under its deck.
  void _spend(int p, ProgressCard card) {
    _k.hands[p].remove(card);
    _k.decks[card.track]!.insert(0, card);
    events.add(ProgressPlayed(p, card));
  }

  void _move(int from, int to, ResourceSet cards) {
    if (cards.isEmpty) return;
    players[from].hand.subtract(cards);
    players[to].hand.add(cards);
    events.add(CardsGiven(from, to, cards.copy()));
  }

  void _takeFromBank(int p, ProgressCard card, ResourceSet cards) {
    bank.subtract(cards);
    players[p].hand.add(cards);
    events.add(ProgressGain(p, card, cards.copy()));
  }

  void _startGiving() {
    if (_k.pendingGives.isEmpty) return;
    _k.returnPhase = Phase.main;
    phase = Phase.giveCards;
  }

  /// How many cards [p] has to give now, and of what kind.
  GiveRequest? giveRequest(int p) => ck?.pendingGives[p];

  int giveCount(int p) {
    final r = giveRequest(p);
    if (r == null) return 0;
    final hand = players[p].hand;
    return min(r.count, r.commoditiesOnly ? hand.commodityTotal : hand.total);
  }

  String? _giveCards(int p, ResourceSet cards) {
    if (phase != Phase.giveCards) return 'Nobody is owed cards.';
    final req = _k.pendingGives[p];
    if (req == null) return "You don't owe any cards.";
    if (cards.hasNegative) return 'Invalid cards.';
    final need = giveCount(p);
    if (cards.total != need) return 'Give exactly $need card${need == 1 ? '' : 's'}.';
    if (req.commoditiesOnly && cards.basicTotal > 0) return 'Give commodities.';
    if (!players[p].hand.covers(cards)) return "You don't have those cards.";
    _move(p, req.to, cards);
    _k.pendingGives.remove(p);
    if (_k.pendingGives.isEmpty) phase = _k.returnPhase;
    return null;
  }

  /// Deserter: the knight the victim gives up, then where the player puts theirs.
  List<int> deserterSpots() {
    final victim = _k.deserterVictim;
    if (victim != null) {
      return [for (final MapEntry(key: v, value: k) in _k.knights.entries) if (k.owner == victim) v];
    }
    return _k.deserterPiece == null ? [] : legalKnightSpots(currentPlayer);
  }

  int? get deserterChooser => ck == null || phase != Phase.deserter
      ? null
      : (_k.deserterVictim ?? currentPlayer);

  String? _pickKnight(int p, int v) {
    if (phase != Phase.deserter) return 'Nothing to pick.';
    if (p != deserterChooser) return 'Wait for the other player.';
    if (!deserterSpots().contains(v)) return "You can't pick that corner.";
    final victim = _k.deserterVictim;
    if (victim != null) {
      final k = _k.knights.remove(v)!;
      events.add(KnightDisplaced(victim, v, null));
      _k.deserterVictim = null;
      final level = _deserterLevel(currentPlayer, k.level);
      if (level == null || legalKnightSpots(currentPlayer).isEmpty) {
        phase = _k.returnPhase;
      } else {
        _k.deserterPiece = KnightPiece(currentPlayer, level: level, active: k.active, activatedTurn: turn);
      }
      _updateLongestRoad();
      return null;
    }
    _k.knights[v] = _k.deserterPiece!;
    _k.deserterPiece = null;
    events.add(Built(p, PieceKind.knight, ResourceSet()));
    phase = _k.returnPhase;
    _updateLongestRoad();
    return null;
  }

  // ---------------------------------------------------------------------------
  // Hooks into the base rules

  void _afterDiscards() {
    final k = ck;
    if (k != null && k.sabotage) {
      k.sabotage = false;
      phase = Phase.main;
      return;
    }
    if (k != null && !k.barbariansHaveAttacked) {
      // The robber waits on the desert until the first barbarian attack.
      phase = Phase.main;
      return;
    }
    _startRobber(Phase.main);
  }

  void _knightsEndTurn() {
    _k
      ..crane = false
      ..fleet = null;
  }

  /// Extra trade ratios from the trading house, the merchant and a fleet.
  void _knightsRatios(int p, Map<Resource, int> ratios) {
    if (_k.level(p, Track.trade) >= 3) {
      for (final c in Resource.commodities) {
        ratios[c] = min(ratios[c]!, 2);
      }
    }
    final hex = _k.merchantHex;
    if (hex != null && _k.merchantOwner == p) {
      final r = board.hexes[hex].terrain.resource;
      if (r != null) ratios[r] = min(ratios[r]!, 2);
    }
    final fleet = _k.fleet;
    if (fleet != null) ratios[fleet] = min(ratios[fleet]!, 2);
  }
}
