import 'types.dart';

/// Everything a player can ask the game to do. In multiplayer, clients send
/// these to the host, which validates and applies them.
sealed class GameAction {
  const GameAction();
}

class RollDice extends GameAction {
  const RollDice();
}

class PlaceSettlement extends GameAction {
  final int vertex;
  const PlaceSettlement(this.vertex);
}

class PlaceRoad extends GameAction {
  final int edge;
  const PlaceRoad(this.edge);
}

class PlaceCity extends GameAction {
  final int vertex;
  const PlaceCity(this.vertex);
}

/// Seafarers: build a ship on a sea edge.
class PlaceShip extends GameAction {
  final int edge;
  const PlaceShip(this.edge);
}

/// Seafarers: move the ship at the open end of a shipping line, once a turn.
class MoveShip extends GameAction {
  final int from, to;
  const MoveShip(this.from, this.to);
}

/// Seafarers: choose the resources a gold field pays out.
class PickGold extends GameAction {
  final ResourceSet cards;
  const PickGold(this.cards);
}

class BuyDevCard extends GameAction {
  const BuyDevCard();
}

class PlayKnight extends GameAction {
  const PlayKnight();
}

class PlayRoadBuilding extends GameAction {
  const PlayRoadBuilding();
}

class PlayYearOfPlenty extends GameAction {
  final Resource first, second;
  const PlayYearOfPlenty(this.first, this.second);
}

class PlayMonopoly extends GameAction {
  final Resource resource;
  const PlayMonopoly(this.resource);
}

class DiscardCards extends GameAction {
  final ResourceSet cards;
  const DiscardCards(this.cards);
}

class MoveRobber extends GameAction {
  final int hex;
  const MoveRobber(this.hex);
}

class StealFrom extends GameAction {
  final int victim;
  const StealFrom(this.victim);
}

/// Trade with the bank. [give] must split into lots at the player's ratio
/// for each resource, and [get] must contain one card per lot.
class BankTrade extends GameAction {
  final ResourceSet give, get;
  const BankTrade(this.give, this.get);
}

class ProposeTrade extends GameAction {
  final ResourceSet give, want;
  const ProposeTrade(this.give, this.want);
}

class RespondToTrade extends GameAction {
  final bool accept;
  const RespondToTrade(this.accept);
}

class ConfirmTrade extends GameAction {
  final int partner;
  const ConfirmTrade(this.partner);
}

/// Answers an offer with a different deal: [give] is what this player gives,
/// [want] what they want from whoever made the offer.
class CounterTrade extends GameAction {
  final ResourceSet give, want;
  const CounterTrade(this.give, this.want);
}

/// The player who made the offer takes [partner]'s counter-offer.
class TakeCounter extends GameAction {
  final int partner;
  const TakeCounter(this.partner);
}

/// Rivers of Catan: a bridge across a river.
class BuildBridge extends GameAction {
  final int edge;
  const BuildBridge(this.edge);
}

/// Rivers of Catan: 2 coins for one resource from the bank.
class BuyWithCoins extends GameAction {
  final Resource resource;
  const BuyWithCoins(this.resource);
}

/// Catan for Two: draw 2 random cards from the other player and give them
/// [give] (2 cards, or 1 if either of you has just one).
class ForcedTrade extends GameAction {
  final ResourceSet give;
  const ForcedTrade(this.give);
}

/// Catan for Two: send the robber back to the desert.
class RobberToDesert extends GameAction {
  const RobberToDesert();
}

/// Catan for Two: turn in a played knight for 2 trade tokens.
class ReplenishTokens extends GameAction {
  const ReplenishTokens();
}

/// The Caravans: votes for the next camel, in wool and grain (may be none).
class CamelBid extends GameAction {
  final ResourceSet votes;
  const CamelBid(this.votes);
}

/// The Caravans: the vote's winner puts the camel on [edge].
class PlaceCamel extends GameAction {
  final int edge;
  const PlaceCamel(this.edge);
}

/// Barbarian Attack: a knight on one of your roads.
class HireGuard extends GameAction {
  final int edge;
  const HireGuard(this.edge);
}

/// Explorers & Pirates: a crew attacks the pirate lair at [hex].
class AttackLair extends GameAction {
  final int hex;
  const AttackLair(this.hex);
}

class CancelTrade extends GameAction {
  const CancelTrade();
}

class EndTurn extends GameAction {
  const EndTurn();
}

// --- Knights & Barbarians -----------------------------------------------------

/// Place a basic knight on an empty corner along your roads.
class BuildKnight extends GameAction {
  final int vertex;
  const BuildKnight(this.vertex);
}

/// Pay a grain to make a knight active.
class ActivateKnight extends GameAction {
  final int vertex;
  const ActivateKnight(this.vertex);
}

/// Basic to strong, or (with the Fortress) strong to mighty.
class PromoteKnight extends GameAction {
  final int vertex;
  const PromoteKnight(this.vertex);
}

/// An active knight moves along your roads to [to]. If an opponent's weaker
/// knight stands there, it is chased off.
class MoveKnight extends GameAction {
  final int from, to;
  const MoveKnight(this.from, this.to);
}

/// An active knight next to the robber drives it to another tile.
class ChaseRobber extends GameAction {
  final int knight;
  const ChaseRobber(this.knight);
}

/// A chased-off knight's owner picks where it retreats to.
class RetreatKnight extends GameAction {
  final int vertex;
  const RetreatKnight(this.vertex);
}

class BuildCityWall extends GameAction {
  final int vertex;
  const BuildCityWall(this.vertex);
}

/// Raise a city improvement one level.
class ImproveCity extends GameAction {
  final Track track;
  const ImproveCity(this.track);
}

/// Plays a progress card. What [targets] and [resources] mean depends on
/// the card: tiles, corners, edges, players or knights, and the resources
/// named.
class PlayProgress extends GameAction {
  final ProgressCard card;
  final List<int> targets;
  final List<Resource> resources;
  const PlayProgress(this.card, {this.targets = const [], this.resources = const []});
}

/// With more progress cards than allowed: put one back.
class DiscardProgress extends GameAction {
  final ProgressCard card;
  const DiscardProgress(this.card);
}

/// Picks which deck to draw a progress card from (a shared win against the
/// barbarians).
class PickProgressDeck extends GameAction {
  final Track track;
  const PickProgressDeck(this.track);
}

/// Hands over cards someone is owed: for a Wedding or a Commercial Harbor.
class GiveCards extends GameAction {
  final ResourceSet cards;
  const GiveCards(this.cards);
}

/// The barbarians won: pick which of your cities they pillage.
class PillageCity extends GameAction {
  final int vertex;
  const PillageCity(this.vertex);
}

/// Deserter: the victim picks which knight leaves, or the player picks where
/// the deserter goes.
class PickKnight extends GameAction {
  final int vertex;
  const PickKnight(this.vertex);
}

// --- Merchants & Raiders --------------------------------------------------------

/// Fishermen: trade in fish for a favour. [target] is the player to steal
/// from, [resource] the resource to take.
class SpendFish extends GameAction {
  final FishUse use;
  final int target;
  final Resource? resource;
  const SpendFish(this.use, {this.target = -1, this.resource});
}

/// Fishermen: hand the old boot to a player with at least as many points.
class PassBoot extends GameAction {
  final int to;
  const PassBoot(this.to);
}
