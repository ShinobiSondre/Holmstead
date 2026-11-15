import 'dart:math';

import 'actions.dart';
import 'game.dart';
import 'strategy.dart';
import 'types.dart';

/// Computer players. Everything here only reads the game; the caller applies
/// the moves. A bot looks at the board the way a careful beginner would:
/// good numbers, a mix of resources, cities before settlements, the robber
/// on whoever is ahead.

/// Who has to act right now, if anyone: the player whose turn it is, or
/// someone who has to discard, pick gold or answer a Strongholds
/// question. Trade answers are handled by [botTradeAnswer].
int? actorNow(Game g) {
  final k = g.ck;
  return switch (g.phase) {
    Phase.gameOver => null,
    Phase.discard => g.pendingDiscards.keys.firstOrNull,
    Phase.goldPick => g.pendingGold.keys.firstOrNull,
    Phase.pillage => k?.pendingPillage.firstOrNull,
    Phase.pickProgress => k?.pendingPicks.firstOrNull,
    Phase.progressDiscard => k?.pendingProgressDiscard.firstOrNull,
    Phase.retreat => k?.retreating?.owner,
    Phase.deserter => g.deserterChooser,
    Phase.giveCards => k?.pendingGives.keys.firstOrNull,
    Phase.camelVote => g.camelVoters.firstOrNull,
    Phase.camelPlace => g.camelPlacer,
    _ => g.currentPlayer,
  };
}

/// Everyone the game is waiting for right now: whoever has to act, or
/// everyone who still owes a discard or a gold pick.
Set<int> waitingOn(Game g) {
  if (g.phase == Phase.gameOver) return {};
  if (g.phase == Phase.discard) return g.pendingDiscards.keys.toSet();
  if (g.phase == Phase.goldPick) return g.pendingGold.keys.toSet();
  final p = actorNow(g);
  return {if (p != null) p};
}

int _pips(int? n) => n == null || n == 7 ? 0 : 6 - (7 - n).abs();

/// The resource a hex gives (commodities aside), or null.
Resource? _gives(Game g, int hex) => g.board.hexes[hex].terrain.resource;

/// How much [p] would like a settlement at [v].
double _spotScore(Game g, int p, int v) => placementScore(g, p, v);

int? _best(List<int> spots, double Function(int) score) {
  int? best;
  var top = -1e9;
  for (final s in spots) {
    final v = score(s);
    if (v > top) {
      top = v;
      best = s;
    }
  }
  return best;
}

/// The road that leads towards the best place for the next settlement.
int? _bestRoad(Game g, int p, List<int> roads) {
  if (roads.isEmpty) return null;
  final free = g.legalSettlementSpots(p).toSet();
  double value(int e) {
    final edge = g.board.edges[e];
    var best = 0.0;
    for (final end in [edge.a, edge.b]) {
      if (free.contains(end)) best = max(best, _spotScore(g, p, end) + 2);
      for (final n in g.board.vertices[end].neighbors) {
        if (g.vertexOwner[n] == null && g.board.vertices[n].neighbors.every((m) => g.vertexOwner[m] == null)) {
          best = max(best, _spotScore(g, p, n));
        }
      }
    }
    return best;
  }

  return _best(roads, value);
}

/// What [p] is saving up for next, and what it costs: whichever worthwhile
/// build is closest, cities and settlements first. Roads only when they
/// lead to a new settlement spot; development cards when nothing else is left.
ResourceSet _goal(Game g, int p) {
  final hand = g.players[p].hand;
  final pl = g.players[p];
  final options = <(ResourceSet, double)>[];
  if (g.legalCitySpots(p).isNotEmpty && pl.citiesLeft > 0) options.add((Costs.city, 1.2));
  final canSettle = g.legalSettlementSpots(p).isNotEmpty && pl.settlementsLeft > 0;
  if (canSettle) options.add((Costs.settlement, 1.0));
  if (!canSettle && pl.settlementsLeft > 0 && pl.roadsLeft > 0 && g.legalRoadSpots(p).isNotEmpty) {
    options.add((Costs.road, 0.6));
  }
  if (options.isEmpty) return Costs.devCard;
  (ResourceSet, double)? best;
  var top = -1e9;
  for (final o in options) {
    // Fewer missing cards is better; a bigger build is worth waiting a bit for.
    final v = o.$2 * 3 - _missing(hand, o.$1).total;
    if (v > top) {
      top = v;
      best = o;
    }
  }
  return best!.$1;
}

/// Whether buying a development card now is a good use of the cards: it
/// mustn't eat into what the next build needs, unless the hand is so big
/// that a 7 would cost half of it anyway. At most one a turn.
bool _shouldBuyDev(Game g, int p) {
  if (!g.canBuyDevCard(p)) return false;
  if (g.players[p].newDevCards.isNotEmpty) return false;
  final hand = g.players[p].hand;
  final goal = _goal(g, p);
  return identical(goal, Costs.devCard) ||
      hand.total > Rules.maxHandBeforeDiscard ||
      _missing(hand - Costs.devCard, goal).total == _missing(hand, goal).total;
}

/// What [p] still lacks for [goal].
ResourceSet _missing(ResourceSet hand, ResourceSet goal) {
  final out = ResourceSet();
  for (final r in Resource.values) {
    out[r] = max(0, goal[r] - hand[r]);
  }
  return out;
}

/// The player in the lead (other than [p]), by points anyone can see.
int _leader(Game g, int p) {
  var best = -1, who = (p + 1) % g.playerCount;
  for (var o = 0; o < g.playerCount; o++) {
    if (o == p) continue;
    final v = g.victoryPoints(o, includeHidden: false) * 10 + g.players[o].hand.total;
    if (v > best) {
      best = v;
      who = o;
    }
  }
  return who;
}

bool _robbed(Game g, int p) =>
    g.robberHex >= 0 && g.board.hexes[g.robberHex].vertices.any((v) => g.vertexOwner[v] == p);

/// Moves for [p] to try, best first. The caller applies the first one that
/// the game accepts. [offerAge] is how long [p]'s own trade offer has been
/// waiting for answers.
List<GameAction> botMoves(Game g, int p, Random rng, {Duration offerAge = Duration.zero}) {
  T pick<T>(List<T> xs) => xs[rng.nextInt(xs.length)];
  final hand = g.players[p].hand;
  final k = g.ck;

  switch (g.phase) {
    case Phase.setupSettlement:
      final s = _best(g.legalSettlementSpots(p), (v) => _spotScore(g, p, v) + rng.nextDouble() * 0.3);
      return [if (s != null) PlaceSettlement(s)];
    case Phase.setupRoad:
    case Phase.roadBuilding:
      final roads = g.phase == Phase.roadBuilding && g.players[p].roadsLeft == 0 ? <int>[] : g.legalRoadSpots(p);
      final road = _bestRoad(g, p, roads);
      final ships = g.players[p].shipsLeft == 0 ? <int>[] : g.legalShipSpots(p);
      return [
        if (road != null) PlaceRoad(road),
        if (ships.isNotEmpty) PlaceShip(pick(ships)),
      ];
    case Phase.goldPick:
      final need = _missing(hand, _goal(g, p));
      final bank = g.bank.copy();
      final cards = ResourceSet();
      for (var i = 0; i < g.goldOwed(p); i++) {
        final wanted = [for (final r in Resource.basics) if (bank[r] > 0 && need[r] > cards[r]) r];
        final r = wanted.isNotEmpty ? wanted.first : pick([for (final r in Resource.basics) if (bank[r] > 0) r]);
        bank[r]--;
        cards[r]++;
      }
      return [PickGold(cards)];
    case Phase.discard:
      // Keep what the next build needs; give away the biggest piles first.
      final goal = _goal(g, p);
      final left = hand.copy();
      final out = ResourceSet();
      for (var i = 0; i < g.pendingDiscards[p]!; i++) {
        Resource? worst;
        var most = -1e9;
        for (final r in Resource.values) {
          if (left[r] == 0) continue;
          final spare = left[r] - goal[r] + 0.0;
          if (spare > most) {
            most = spare;
            worst = r;
          }
        }
        left[worst!]--;
        out[worst]++;
      }
      return [DiscardCards(out)];
    case Phase.moveRobber:
      final leader = _leader(g, p);
      double hurt(int h) {
        final hex = g.board.hexes[h];
        var v = 0.0;
        for (final w in hex.vertices) {
          final o = g.vertexOwner[w];
          if (o == null || o >= g.playerCount) continue;
          if (o == p) return -100;
          v += _pips(hex.number) * (g.vertexBuilding[w] == Building.city ? 2 : 1) * (o == leader ? 1.6 : 1) +
              (g.players[o].hand.total > 0 ? 1 : 0);
        }
        return v + rng.nextDouble() * 0.1;
      }
      final h = _best(g.legalRobberHexes(), hurt);
      return [if (h != null) MoveRobber(h)];
    case Phase.steal:
      final victim = _best(g.stealCandidates, (o) => g.players[o].hand.total + (o == _leader(g, p) ? 3.0 : 0));
      return [if (victim != null) StealFrom(victim)];
    case Phase.roll:
      return [
        if (g.canPlayDevCard(p, DevCard.knight) && _robbed(g, p)) const PlayKnight(),
        const RollDice(),
      ];
    case Phase.specialBuild:
      return [..._builds(g, p, rng), const EndTurn()];
    case Phase.main:
      return _main(g, p, rng, offerAge);
    case Phase.pillage:
      return [for (final v in g.pillageable(p)) PillageCity(v)];
    case Phase.pickProgress:
      return [PickProgressDeck(Track.values.reduce((a, b) => k!.level(p, a) >= k!.level(p, b) ? a : b)), for (final t in Track.values) PickProgressDeck(t)];
    case Phase.progressDiscard:
      return [for (final c in k!.hands[p]) DiscardProgress(c)];
    case Phase.retreat:
      return [for (final v in g.retreatSpots()) RetreatKnight(v)];
    case Phase.deserter:
      return [for (final v in g.deserterSpots()) PickKnight(v)];
    case Phase.giveCards:
      final req = k!.pendingGives[p]!;
      final left = hand.copy();
      final cards = ResourceSet();
      for (var i = 0; i < g.giveCount(p); i++) {
        Resource? r;
        var most = 0;
        for (final x in Resource.values) {
          if (left[x] > most && (!req.commoditiesOnly || x.isCommodity)) {
            most = left[x];
            r = x;
          }
        }
        if (r == null) break;
        left[r]--;
        cards[r]++;
      }
      return [GiveCards(cards)];
    case Phase.camelVote:
      // Bid a spare card now and then; mostly keep the wool and grain.
      final goal = _goal(g, p);
      final bid = ResourceSet();
      for (final r in const [Resource.sheep, Resource.wheat]) {
        if (hand[r] - goal[r] >= 2 && rng.nextInt(3) == 0) bid[r]++;
      }
      return [CamelBid(bid), CamelBid(ResourceSet())];
    case Phase.camelPlace:
      // Best beside our own buildings and roads.
      double worth(int e) {
        final edge = g.board.edges[e];
        var v = rng.nextDouble() * 0.1;
        for (final w in [edge.a, edge.b]) {
          if (g.vertexOwner[w] == p) v += 3;
          for (final o in g.board.vertices[w].edges) {
            if (g.edgeOwner[o] == p) v += 1;
          }
        }
        if (g.edgeOwner[e] == p) v += 2;
        return v;
      }
      final e = _best(g.camelSpots(), worth);
      return [if (e != null) PlaceCamel(e)];
    case Phase.gameOver:
      return const [];
  }
}

/// Building moves, best first: cities, settlements, roads towards a good
/// spot, ships, a development card.
List<GameAction> _builds(Game g, int p, Random rng) {
  final out = <GameAction>[];
  if (g.canBuild(p, PieceKind.city)) {
    final v = _best(g.legalCitySpots(p), (v) => _spotScore(g, p, v));
    if (v != null) out.add(PlaceCity(v));
  }
  if (g.canBuild(p, PieceKind.settlement)) {
    final v = _best(g.legalSettlementSpots(p), (v) => _spotScore(g, p, v));
    if (v != null) out.add(PlaceSettlement(v));
  }
  // Roads only when there is nowhere left to settle (or the hand is too big
  // to risk a 7), so cards aren't wasted.
  if (g.canBuild(p, PieceKind.road) &&
      (g.legalSettlementSpots(p).isEmpty || g.players[p].hand.total > Rules.maxHandBeforeDiscard)) {
    final e = _bestRoad(g, p, g.legalRoadSpots(p));
    if (e != null) out.add(PlaceRoad(e));
  }
  if (g.canBuild(p, PieceKind.ship) && g.legalRoadSpots(p).isEmpty && g.legalShipSpots(p).isNotEmpty) {
    out.add(PlaceShip(g.legalShipSpots(p)[rng.nextInt(g.legalShipSpots(p).length)]));
  }
  if (g.canBuildBridge(p)) out.add(BuildBridge(g.legalBridgeSpots(p).first));
  // Coastal Raids: knights where barbarians sit, nearest our towns.
  if (g.canHireGuard(p)) {
    double worth(int e) {
      var v = 0.0;
      for (final h in g.board.edges[e].hexes) {
        final b = g.barbarians[h] ?? 0;
        if (b == 0) continue;
        final mine = g.board.hexes[h].vertices.where((w) => g.vertexOwner[w] == p).length;
        v += 2 + b + mine * 2;
      }
      return v;
    }
    final e = _best(g.legalGuardSpots(p), worth);
    if (e != null && worth(e) > 0) out.add(HireGuard(e));
  }
  // Into the Fog: attack a lair beside our ships.
  if (g.lairBlockedReason(p) == null) out.add(AttackLair(g.attackableLairs(p).first));
  if (!g.canBuild(p, PieceKind.city) && !g.canBuild(p, PieceKind.settlement) && _shouldBuyDev(g, p)) {
    out.add(const BuyDevCard());
  }
  return out;
}

/// Offers made this turn, so a bot asks at most once per turn.
final _asked = <String>{};

List<GameAction> _main(Game g, int p, Random rng, Duration offerAge) {
  final hand = g.players[p].hand;
  final offer = g.tradeOffer;
  if (offer != null && offer.from == p) {
    final goal = _goal(g, p);
    // Take a counter-offer that gets us closer, or a plain yes.
    for (final MapEntry(key: o, value: (give, want)) in offer.counters.entries) {
      final before = _missing(hand, goal).total;
      final after = _missing(hand - want + give, goal).total;
      if (hand.covers(want) && after < before && want.total <= give.total + 1) return [TakeCounter(o), const CancelTrade()];
    }
    final yes = [for (final e in offer.responses.entries) if (e.value) e.key];
    if (yes.isNotEmpty) return [ConfirmTrade(yes.first), const CancelTrade()];
    // Give people time to answer, then move on.
    final answered = offer.responses.length + offer.counters.length >= g.playerCount - 1;
    if (answered || offerAge > const Duration(seconds: 12)) return [const CancelTrade()];
    return const [];
  }
  if (offer != null) return const [];

  final out = <GameAction>[];
  // Knight when the robber sits on us; other cards when they help.
  if (g.canPlayDevCard(p, DevCard.knight) && (_robbed(g, p) || g.players[p].knightsPlayed >= 2)) out.add(const PlayKnight());
  if (g.canPlayDevCard(p, DevCard.roadBuilding) && g.legalRoadSpots(p).isNotEmpty && g.players[p].roadsLeft >= 2) {
    out.add(const PlayRoadBuilding());
  }
  final need = _missing(hand, _goal(g, p));
  if (g.canPlayDevCard(p, DevCard.yearOfPlenty)) {
    final wanted = [for (final r in Resource.basics) for (var i = 0; i < need[r]; i++) r];
    final a = wanted.isNotEmpty ? wanted[0] : Resource.ore;
    final b = wanted.length > 1 ? wanted[1] : Resource.wheat;
    out.add(PlayYearOfPlenty(a, b));
  }
  if (g.canPlayDevCard(p, DevCard.monopoly)) {
    final r = [for (final r in Resource.basics) if (need[r] > 0) r].firstOrNull ?? Resource.wheat;
    out.add(PlayMonopoly(r));
  }
  out.addAll(_builds(g, p, rng));
  if (g.isKnights) out.addAll(_knightsBuilds(g, p));

  // Gold buys a missing card.
  if (need.total > 0 && g.coinBuyBlockedReason(p) == null) {
    final want = [for (final x in Resource.basics) if (need[x] > 0 && g.bank[x] > 0) x].firstOrNull;
    if (want != null) out.add(BuyWithCoins(want));
  }
  // Trade spare cards with the bank for what's missing.
  if (need.total > 0) {
    final goal = _goal(g, p);
    final ratios = g.tradeRatios(p);
    for (final r in g.cardTypes) {
      final spare = hand[r] - goal[r];
      if (spare < ratios[r]!) continue;
      final want = [for (final x in Resource.basics) if (need[x] > 0 && x != r && g.bank[x] > 0) x].firstOrNull;
      if (want != null) out.add(BankTrade(ResourceSet.single(r, ratios[r]!), ResourceSet.single(want)));
    }
    // Ask the others only when one card short of the build, at most once a
    // turn, and give away the card we have most spare of.
    final key = '${g.turn}-$p';
    Resource? spareCard;
    var most = 0;
    for (final r in Resource.basics) {
      final spare = hand[r] - goal[r];
      if (spare > most) {
        most = spare;
        spareCard = r;
      }
    }
    final wantCard = [for (final r in Resource.basics) if (need[r] > 0) r].firstOrNull;
    if (need.total == 1 && spareCard != null && wantCard != null && !_asked.contains(key)) {
      _asked.add(key);
      out.add(ProposeTrade(ResourceSet.single(spareCard), ResourceSet.single(wantCard)));
    }
  }
  // Too many cards to sit on: a 7 would take half. Turn the biggest pile
  // into something useful rather than lose it.
  if (hand.total > Rules.maxHandBeforeDiscard) out.addAll(_spendDown(g, p));
  out.add(const EndTurn());
  return out;
}

/// Bank trades that shrink a hand of more than 7 cards: from the biggest pile
/// into what the next build lacks, or else whatever we have least of.
List<GameAction> _spendDown(Game g, int p) {
  final hand = g.players[p].hand;
  final goal = _goal(g, p);
  final need = _missing(hand, goal);
  final ratios = g.tradeRatios(p);
  final piles = [for (final r in Resource.basics) if (hand[r] >= ratios[r]!) r]
    ..sort((a, b) => (hand[b] - goal[b]).compareTo(hand[a] - goal[a]));
  final out = <GameAction>[];
  for (final r in piles) {
    final wanted = [for (final x in Resource.basics) if (x != r && g.bank[x] > 0) x]
      ..sort((a, b) {
        final byNeed = need[b].compareTo(need[a]);
        return byNeed != 0 ? byNeed : hand[a].compareTo(hand[b]);
      });
    if (wanted.isEmpty) continue;
    out.add(BankTrade(ResourceSet.single(r, ratios[r]!), ResourceSet.single(wanted.first)));
  }
  return out;
}

/// Strongholds: knights when the barbarians are near, city
/// improvements when affordable.
List<GameAction> _knightsBuilds(Game g, int p) {
  final out = <GameAction>[];
  final hand = g.players[p].hand;
  for (final t in Track.values) {
    if (g.canImprove(p, t)) out.add(ImproveCity(t));
  }
  if (g.canBuild(p, PieceKind.knight) && g.legalKnightSpots(p).isNotEmpty) out.add(BuildKnight(g.legalKnightSpots(p).first));
  if (hand.covers(Costs.activateKnight) && g.activatableKnights(p).isNotEmpty) {
    out.add(ActivateKnight(g.activatableKnights(p).first));
  }
  if (g.canBuild(p, PieceKind.cityWall) && g.wallSpots(p).isNotEmpty) out.add(BuildCityWall(g.wallSpots(p).first));
  return out;
}

/// How bot [p] answers someone else's trade offer: accept, decline, or a
/// counter-offer. Null if there's nothing to answer.
GameAction? botTradeAnswer(Game g, int p) {
  final offer = g.tradeOffer;
  if (offer == null || offer.from == p || offer.responses.containsKey(p) || offer.counters.containsKey(p)) return null;
  final hand = g.players[p].hand;
  final goal = _goal(g, p);
  final need = _missing(hand, goal);
  // Don't help someone who is about to win.
  if (g.victoryPoints(offer.from, includeHidden: false) >= g.pointsToWin - 2) return const RespondToTrade(false);
  if (offer.isRequest) {
    // Offer one spare card of what they're asking for, for one we need.
    final give = [for (final r in Resource.basics) if (offer.want[r] > 0 && hand[r] - goal[r] > 0) r].firstOrNull;
    final want = [for (final r in Resource.basics) if (need[r] > 0 && r != give) r].firstOrNull;
    if (give == null || want == null) return const RespondToTrade(false);
    return CounterTrade(ResourceSet.single(give), ResourceSet.single(want));
  }
  if (!hand.covers(offer.want)) return const RespondToTrade(false);
  final before = need.total;
  final after = _missing(hand - offer.want + offer.give, goal).total;
  return RespondToTrade(after < before || (after == before && offer.give.total > offer.want.total));
}

/// Names for computer players.
const botNames = ['Ada', 'Bjørn', 'Cleo', 'Dag', 'Eira', 'Finn', 'Gro', 'Hugo'];
