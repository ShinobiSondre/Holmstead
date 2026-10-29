import 'dart:math';

import 'package:hexlands/engine/actions.dart';
import 'package:hexlands/engine/game.dart';
import 'package:hexlands/engine/types.dart';

/// Picks a random legal-ish action for whoever has to act next.
/// Returns the acting player and the action.
(int, GameAction) randomMove(Game g, Random rng) {
  T pick<T>(List<T> xs) => xs[rng.nextInt(xs.length)];
  final p = g.currentPlayer;

  switch (g.phase) {
    case Phase.setupSettlement:
      return (p, PlaceSettlement(pick(g.legalSettlementSpots(p))));
    case Phase.setupRoad:
    case Phase.roadBuilding:
      final roads = g.phase == Phase.roadBuilding && g.players[p].roadsLeft == 0 ? <int>[] : g.legalRoadSpots(p);
      final ships = g.players[p].shipsLeft == 0 ? <int>[] : g.legalShipSpots(p);
      if (ships.isNotEmpty && (roads.isEmpty || rng.nextInt(3) == 0)) return (p, PlaceShip(pick(ships)));
      return (p, PlaceRoad(pick(roads)));
    case Phase.goldPick:
      final who = g.pendingGold.keys.first;
      final bank = g.bank.copy();
      final cards = ResourceSet();
      for (var i = 0; i < g.goldOwed(who); i++) {
        final r = pick([for (final r in Resource.basics) if (bank[r] > 0) r]);
        bank[r]--;
        cards[r]++;
      }
      return (who, PickGold(cards));
    case Phase.discard:
      final who = g.pendingDiscards.keys.first;
      final hand = g.players[who].hand.copy();
      final cards = ResourceSet();
      for (var i = 0; i < g.pendingDiscards[who]!; i++) {
        final r = pick([for (final r in Resource.values) if (hand[r] > 0) r]);
        hand[r]--;
        cards[r]++;
      }
      return (who, DiscardCards(cards));
    case Phase.moveRobber:
      return (p, MoveRobber(pick(g.legalRobberHexes())));
    case Phase.steal:
      return (p, StealFrom(pick(g.stealCandidates)));
    case Phase.roll:
      if (g.isKnights && g.canPlayProgress(p, ProgressCard.alchemist) && rng.nextBool()) {
        return (p, PlayProgress(ProgressCard.alchemist, targets: [1 + rng.nextInt(6), 1 + rng.nextInt(6)]));
      }
      if (g.canPlayDevCard(p, DevCard.knight) && rng.nextBool()) return (p, const PlayKnight());
      return (p, const RollDice());
    case Phase.main:
      return (p, _mainMove(g, rng, p));
    case Phase.specialBuild:
      final options = <GameAction>[
        if (g.canBuild(p, PieceKind.city)) PlaceCity(pick(g.legalCitySpots(p))),
        if (g.canBuild(p, PieceKind.settlement)) PlaceSettlement(pick(g.legalSettlementSpots(p))),
        if (g.canBuild(p, PieceKind.road)) PlaceRoad(pick(g.legalRoadSpots(p))),
        if (g.canBuild(p, PieceKind.ship)) PlaceShip(pick(g.legalShipSpots(p))),
        if (g.canBuyDevCard(p)) const BuyDevCard(),
      ];
      if (options.isEmpty || rng.nextInt(3) == 0) return (p, const EndTurn());
      return (p, pick(options));
    case Phase.pillage:
      final who = g.ck!.pendingPillage.first;
      return (who, PillageCity(pick(g.pillageable(who))));
    case Phase.pickProgress:
      return (g.ck!.pendingPicks.first, PickProgressDeck(pick(Track.values)));
    case Phase.progressDiscard:
      final who = g.ck!.pendingProgressDiscard.first;
      return (who, DiscardProgress(pick(g.ck!.hands[who])));
    case Phase.retreat:
      return (g.ck!.retreating!.owner, RetreatKnight(pick(g.retreatSpots())));
    case Phase.deserter:
      return (g.deserterChooser!, PickKnight(pick(g.deserterSpots())));
    case Phase.giveCards:
      final who = g.ck!.pendingGives.keys.first;
      final req = g.ck!.pendingGives[who]!;
      final hand = g.players[who].hand.copy();
      final cards = ResourceSet();
      for (var i = 0; i < g.giveCount(who); i++) {
        final r = pick([
          for (final r in Resource.values)
            if (hand[r] > 0 && (!req.commoditiesOnly || r.isCommodity)) r,
        ]);
        hand[r]--;
        cards[r]++;
      }
      return (who, GiveCards(cards));
    case Phase.camelVote:
      final who = g.camelVoters.first;
      final hand = g.players[who].hand;
      final bid = ResourceSet();
      for (final r in const [Resource.sheep, Resource.wheat]) {
        if (hand[r] > 0 && rng.nextBool()) bid[r]++;
      }
      return (who, CamelBid(bid));
    case Phase.camelPlace:
      return (g.camelPlacer!, PlaceCamel(pick(g.camelSpots())));
    case Phase.gameOver:
      throw StateError('Game is over');
  }
}

GameAction _mainMove(Game g, Random rng, int p) {
  T pick<T>(List<T> xs) => xs[rng.nextInt(xs.length)];
  final offer = g.tradeOffer;
  if (offer != null) {
    // Let the other players answer, then confirm with someone or cancel.
    final accepted = [for (final e in offer.responses.entries) if (e.value) e.key];
    if (accepted.isNotEmpty) return ConfirmTrade(pick(accepted));
    return const CancelTrade();
  }

  final options = <GameAction>[];
  if (g.canBuild(p, PieceKind.city)) options.add(PlaceCity(pick(g.legalCitySpots(p))));
  if (g.canBuild(p, PieceKind.settlement)) options.add(PlaceSettlement(pick(g.legalSettlementSpots(p))));
  if (g.canBuild(p, PieceKind.road)) options.add(PlaceRoad(pick(g.legalRoadSpots(p))));
  if (g.canBuild(p, PieceKind.ship)) {
    // Twice, so games at sea actually spread out.
    options.add(PlaceShip(pick(g.legalShipSpots(p))));
    options.add(PlaceShip(pick(g.legalShipSpots(p))));
  }
  final movable = [for (final e in g.movableShips(p)) if (g.shipDestinations(p, e).isNotEmpty) e];
  if (movable.isNotEmpty && rng.nextInt(3) == 0) {
    final from = pick(movable);
    options.add(MoveShip(from, pick(g.shipDestinations(p, from))));
  }
  if (g.canBuyDevCard(p)) options.add(const BuyDevCard());
  if (g.canHireGuard(p)) options.add(HireGuard(pick(g.legalGuardSpots(p))));
  if (g.lairBlockedReason(p) == null) options.add(AttackLair(pick(g.attackableLairs(p))));
  if (g.isKnights) options.addAll(_knightsMoves(g, rng, p));
  if (g.isFishermen) {
    for (final use in FishUse.values) {
      if (g.fishBlockedReason(p, use) != null) continue;
      options.add(switch (use) {
        FishUse.steal =>
          SpendFish(use, target: pick([for (final o in g.players) if (o.id != p && o.hand.isNotEmpty) o.id])),
        FishUse.takeResource =>
          SpendFish(use, resource: pick([for (final r in Resource.basics) if (g.bank[r] > 0) r])),
        _ => SpendFish(use),
      });
    }
    if (g.bootHolder == p && g.bootTargets(p).isNotEmpty) options.add(PassBoot(pick(g.bootTargets(p))));
  }
  for (final c in DevCard.values) {
    if (!g.canPlayDevCard(p, c)) continue;
    options.add(switch (c) {
      DevCard.knight => const PlayKnight(),
      DevCard.roadBuilding => const PlayRoadBuilding(),
      DevCard.yearOfPlenty => PlayYearOfPlenty(pick(Resource.basics), pick(Resource.basics)),
      DevCard.monopoly => PlayMonopoly(pick(Resource.basics)),
      DevCard.victoryPoint => throw StateError('unreachable'),
    });
  }
  final hand = g.players[p].hand;
  final ratios = g.tradeRatios(p);
  for (final r in g.cardTypes) {
    if (hand[r] >= ratios[r]!) {
      final want = pick([for (final o in g.cardTypes) if (o != r) o]);
      options.add(BankTrade(ResourceSet.single(r, ratios[r]!), ResourceSet.single(want)));
    }
  }
  final have = [for (final r in Resource.values) if (hand[r] > 0) r];
  if (have.isNotEmpty && rng.nextInt(4) == 0) {
    final give = pick(have);
    final want = pick([for (final o in g.cardTypes) if (o != give) o]);
    options.add(ProposeTrade(ResourceSet.single(give), ResourceSet.single(want)));
  }
  if (options.isEmpty || rng.nextInt(5) == 0) return const EndTurn();
  return pick(options);
}

/// Knights & Barbarians moves that are legal right now, with random choices.
List<GameAction> _knightsMoves(Game g, Random rng, int p) {
  T pick<T>(List<T> xs) => xs[rng.nextInt(xs.length)];
  final out = <GameAction>[];
  final hand = g.players[p].hand;
  if (g.canBuild(p, PieceKind.knight)) {
    out
      ..add(BuildKnight(pick(g.legalKnightSpots(p))))
      ..add(BuildKnight(pick(g.legalKnightSpots(p))));
  }
  if (g.canBuild(p, PieceKind.cityWall)) out.add(BuildCityWall(pick(g.wallSpots(p))));
  if (hand.covers(Costs.activateKnight) && g.activatableKnights(p).isNotEmpty) {
    out
      ..add(ActivateKnight(pick(g.activatableKnights(p))))
      ..add(ActivateKnight(pick(g.activatableKnights(p))));
  }
  if (hand.covers(Costs.promoteKnight) && g.promotableKnights(p).isNotEmpty) {
    out.add(PromoteKnight(pick(g.promotableKnights(p))));
  }
  for (final t in Track.values) {
    if (g.canImprove(p, t)) {
      out
        ..add(ImproveCity(t))
        ..add(ImproveCity(t));
    }
  }
  final acting = g.actingKnights(p);
  if (acting.isNotEmpty) {
    final k = pick(acting);
    if (g.canChaseRobber(p, k) && rng.nextBool()) {
      out.add(ChaseRobber(k));
    } else if (g.knightDestinations(p, k).isNotEmpty) {
      out.add(MoveKnight(k, pick(g.knightDestinations(p, k))));
    }
  }
  final others = [for (final o in g.players) if (o.id != p) o.id];
  for (final card in g.ck!.hands[p].toSet()) {
    if (!g.canPlayProgress(p, card)) continue;
    final GameAction? a = switch (card) {
      ProgressCard.alchemist || ProgressCard.printer || ProgressCard.constitution => null,
      ProgressCard.engineer => PlayProgress(card, targets: [pick(g.wallSpots(p))]),
      ProgressCard.inventor => () {
          final hs = g.inventorHexes()..shuffle(rng);
          return PlayProgress(card, targets: [hs[0], hs[1]]);
        }(),
      ProgressCard.medicine => PlayProgress(card, targets: [pick(g.legalCitySpots(p))]),
      ProgressCard.smith => PlayProgress(card, targets: [pick(g.promotableKnights(p))]),
      ProgressCard.commercialHarbor => () {
          final targets = [for (final o in others) if (g.players[o].hand.commodityTotal > 0) o];
          final have = [for (final r in Resource.basics) for (var i = 0; i < hand[r]; i++) r]..shuffle(rng);
          final n = min(targets.length, have.length);
          if (n == 0) return null;
          return PlayProgress(card, targets: targets.sublist(0, n), resources: have.sublist(0, n));
        }(),
      ProgressCard.masterMerchant => () {
          final rich = [for (final o in g.richerPlayers(p)) if (g.players[o].hand.isNotEmpty) o];
          final o = pick(rich);
          final cards = [for (final r in Resource.values) for (var i = 0; i < g.players[o].hand[r]; i++) r]
            ..shuffle(rng);
          return PlayProgress(card, targets: [o], resources: cards.take(2).toList());
        }(),
      ProgressCard.merchant => PlayProgress(card, targets: [pick(g.merchantHexes(p))]),
      ProgressCard.merchantFleet => PlayProgress(card, resources: [pick(Resource.values)]),
      ProgressCard.resourceMonopoly => PlayProgress(card, resources: [pick(Resource.basics)]),
      ProgressCard.tradeMonopoly => PlayProgress(card, resources: [pick(Resource.commodities)]),
      ProgressCard.bishop =>
        PlayProgress(card, targets: [pick([for (final h in g.board.hexes) if (h.isLand && h.id != g.robberHex) h.id])]),
      ProgressCard.deserter => PlayProgress(card, targets: [
          pick({for (final k in g.ck!.knights.values) if (k.owner != p) k.owner}.toList()),
        ]),
      ProgressCard.diplomat => PlayProgress(card, targets: [pick(g.openRoads())]),
      ProgressCard.intrigue => PlayProgress(card, targets: [pick(g.intrigueTargets(p))]),
      ProgressCard.spy => () {
          final o = pick([for (final o in others) if (g.ck!.hands[o].isNotEmpty) o]);
          return PlayProgress(card, targets: [o, pick(g.ck!.hands[o]).index]);
        }(),
      _ => PlayProgress(card),
    };
    if (a != null) out.add(a);
  }
  return out;
}

/// After a trade offer, every other player answers at random.
void answerTradeOffers(Game g, Random rng) {
  final offer = g.tradeOffer;
  if (offer == null) return;
  for (final pl in g.players) {
    if (pl.id == offer.from || offer.responses.containsKey(pl.id)) continue;
    final accept = pl.hand.covers(offer.want) && rng.nextBool();
    g.apply(pl.id, RespondToTrade(accept));
  }
}
