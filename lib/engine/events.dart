import 'types.dart';

/// Things that happened in the game. They drive the game log and the card
/// tracker. Everything here is public except the resource in [Stolen], which
/// only the thief and the victim get to see.
sealed class GameEvent {
  const GameEvent();
}

/// Before setup every player rolls two dice and the highest total goes first.
/// Players who tie for the highest roll again. [rounds] holds each round's
/// rolls by player; the last round has a single winner, [first].
class StartingRoll extends GameEvent {
  final List<Map<int, (int, int)>> rounds;
  final int first;

  /// Everyone in the order they play.
  final List<int> order;
  const StartingRoll(this.rounds, this.first, {this.order = const []});
}

class TurnStarted extends GameEvent {
  final int player;
  final int turn;
  const TurnStarted(this.player, this.turn);
}

/// 5-6 players: [owner]'s turn is over and the others may build in turn.
class SpecialBuildStarted extends GameEvent {
  final int owner;
  const SpecialBuildStarted(this.owner);
}

class DiceRolled extends GameEvent {
  final int player, d1, d2;
  const DiceRolled(this.player, this.d1, this.d2);
  int get total => d1 + d2;
}

/// Resources handed out by the bank, from a roll or a second setup settlement.
class Produced extends GameEvent {
  final Map<int, ResourceSet> gains;
  final bool startingResources;
  const Produced(this.gains, {this.startingResources = false});
}

/// The bank ran out, so nobody got this resource on this roll.
class ProductionBlocked extends GameEvent {
  final Resource resource;
  const ProductionBlocked(this.resource);
}

class Built extends GameEvent {
  final int player;
  final PieceKind kind;

  /// Empty when the piece was free (setup or Road Crew).
  final ResourceSet cost;
  const Built(this.player, this.kind, this.cost);
}

class DevCardBought extends GameEvent {
  final int player;
  const DevCardBought(this.player);
}

class DevCardPlayed extends GameEvent {
  final int player;
  final DevCard card;
  const DevCardPlayed(this.player, this.card);
}

class BankTraded extends GameEvent {
  final int player;
  final ResourceSet gave, got;
  const BankTraded(this.player, this.gave, this.got);
}

class TradeOffered extends GameEvent {
  final int player;
  final ResourceSet give, want;
  const TradeOffered(this.player, this.give, this.want);
}

/// A player answered an offer with a different deal.
class TradeCountered extends GameEvent {
  final int player;
  final ResourceSet give, want;
  const TradeCountered(this.player, this.give, this.want);
}

class PlayersTraded extends GameEvent {
  final int from, to;
  final ResourceSet fromGave, toGave;
  const PlayersTraded(this.from, this.to, this.fromGave, this.toGave);
}

class Discarded extends GameEvent {
  final int player;
  final ResourceSet cards;
  const Discarded(this.player, this.cards);
}

class RobberMoved extends GameEvent {
  final int player, hex;

  /// Island Hopping: the pirate moved on the sea instead of the robber on land.
  final bool pirate;
  const RobberMoved(this.player, this.hex, {this.pirate = false});
}

/// Island Hopping: a player chose the cards a gold field paid them.
class GoldTaken extends GameEvent {
  final int player;
  final ResourceSet cards;
  const GoldTaken(this.player, this.cards);
}

class ShipMoved extends GameEvent {
  final int player, from, to;
  const ShipMoved(this.player, this.from, this.to);
}

/// Island Hopping: a player's first settlement on a new island.
class IslandSettled extends GameEvent {
  final int player, island;
  const IslandSettled(this.player, this.island);
}

class Stolen extends GameEvent {
  final int thief, victim;
  final Resource resource;
  const Stolen(this.thief, this.victim, this.resource);

  bool visibleTo(int viewer) => viewer == thief || viewer == victim;
}

class MonopolyTaken extends GameEvent {
  final int player;
  final Resource resource;
  final Map<int, int> takenFrom;
  const MonopolyTaken(this.player, this.resource, this.takenFrom);
  int get total => takenFrom.values.fold(0, (a, b) => a + b);
}

class YearOfPlentyTaken extends GameEvent {
  final int player;
  final ResourceSet cards;
  const YearOfPlentyTaken(this.player, this.cards);
}

enum Award { longestRoad, largestArmy, harbormaster }

class AwardChanged extends GameEvent {
  final Award award;
  final int? player;
  const AwardChanged(this.award, this.player);
}

class GameWon extends GameEvent {
  final int player, points;
  const GameWon(this.player, this.points);
}

// --- Strongholds -----------------------------------------------------

/// The event die: the barbarian ship (null) or a city gate of one track.
class EventDieRolled extends GameEvent {
  final int player;
  final Track? gate;
  const EventDieRolled(this.player, this.gate);
}

class BarbariansAdvanced extends GameEvent {
  /// Steps sailed so far; they land at [Rules.barbarianDistance].
  final int position;
  const BarbariansAdvanced(this.position);
}

/// The barbarians landed. [strength] is the number of cities, [defense]
/// all active knights together.
class BarbarianAttack extends GameEvent {
  final int strength, defense;
  bool get barbariansWon => defense < strength;

  /// When the barbarians won: the players with the fewest knights, who each
  /// lose a city. Otherwise the strongest defenders.
  final List<int> players;
  const BarbarianAttack(this.strength, this.defense, this.players);
}

class CityPillaged extends GameEvent {
  final int player, vertex;
  const CityPillaged(this.player, this.vertex);
}

/// The strongest defender against the barbarians earns a point.
class DefenderAwarded extends GameEvent {
  final int player;
  const DefenderAwarded(this.player);
}

/// A progress card was drawn. Which one stays secret, except a victory point
/// card, which is shown at once ([point]).
class ProgressDrawn extends GameEvent {
  final int player;
  final Track track;
  final ProgressCard? point;
  const ProgressDrawn(this.player, this.track, {this.point});
}

class ProgressPlayed extends GameEvent {
  final int player;
  final ProgressCard card;
  const ProgressPlayed(this.player, this.card);
}

/// Over the limit: a progress card went back under its deck.
class ProgressReturned extends GameEvent {
  final int player;
  const ProgressReturned(this.player);
}

class KnightActivated extends GameEvent {
  final int player, vertex;
  const KnightActivated(this.player, this.vertex);
}

class KnightPromoted extends GameEvent {
  final int player, vertex, level;
  const KnightPromoted(this.player, this.vertex, this.level);
}

class KnightMoved extends GameEvent {
  final int player, from, to;
  const KnightMoved(this.player, this.from, this.to);
}

/// [player]'s knight was chased off [from]. It went to [to], or back to its
/// owner's supply when there was nowhere to go.
class KnightDisplaced extends GameEvent {
  final int player, from;
  final int? to;
  const KnightDisplaced(this.player, this.from, this.to);
}

class CityImproved extends GameEvent {
  final int player, level;
  final Track track;
  const CityImproved(this.player, this.track, this.level);
}

class MetropolisChanged extends GameEvent {
  final Track track;
  final int player, vertex;
  const MetropolisChanged(this.track, this.player, this.vertex);
}

/// Cards that changed hands because of a progress card. Only the two
/// players involved see which ones.
class CardsGiven extends GameEvent {
  final int from, to;
  final ResourceSet cards;
  const CardsGiven(this.from, this.to, this.cards);
  bool visibleTo(int viewer) => viewer == from || viewer == to;
}

/// Cards a progress card brought in from the bank.
class ProgressGain extends GameEvent {
  final int player;
  final ProgressCard card;
  final ResourceSet cards;
  const ProgressGain(this.player, this.card, this.cards);
}

class MerchantPlaced extends GameEvent {
  final int player, hex;
  const MerchantPlaced(this.player, this.hex);
}

class NumbersSwapped extends GameEvent {
  final int hexA, hexB;
  const NumbersSwapped(this.hexA, this.hexB);
}

class RoadRemoved extends GameEvent {
  final int player, edge;
  const RoadRemoved(this.player, this.edge);
}

/// Spy: one progress card taken from another player. Only they see which.
class ProgressTaken extends GameEvent {
  final int thief, victim;
  final ProgressCard card;
  const ProgressTaken(this.thief, this.victim, this.card);
  bool visibleTo(int viewer) => viewer == thief || viewer == victim;
}

// --- Scenarios --------------------------------------------------------

/// Fishing Grounds: [player] caught [tokens] fish tokens (how many fish is secret).
class FishCaught extends GameEvent {
  final int player, tokens;
  const FishCaught(this.player, this.tokens);
}

/// Fishing Grounds: [player] fished up the old boot.
class BootCaught extends GameEvent {
  final int player;
  const BootCaught(this.player);
}

class BootPassed extends GameEvent {
  final int from, to;
  const BootPassed(this.from, this.to);
}

class FishSpent extends GameEvent {
  final int player;
  final FishUse use;
  const FishSpent(this.player, this.use);
}

// --- Gold Rivers ------------------------------------------------------------

class CoinsEarned extends GameEvent {
  final int player, coins;
  const CoinsEarned(this.player, this.coins);
}

class CoinsSpent extends GameEvent {
  final int player;
  final Resource resource;
  const CoinsSpent(this.player, this.resource);
}

/// Who is the wealthiest settler now (null: nobody).
class WealthChanged extends GameEvent {
  final int? player;
  const WealthChanged(this.player);
}

// --- Duel ----------------------------------------------------------------

/// A neutral player (owner id [neutral]) got a free piece.
class NeutralBuilt extends GameEvent {
  final int neutral;
  final PieceKind kind;
  const NeutralBuilt(this.neutral, this.kind);
}

class TradeTokensChanged extends GameEvent {
  final int player, change;
  const TradeTokensChanged(this.player, this.change);
}

// --- Camel Trails ------------------------------------------------------------------

class CamelVoteStarted extends GameEvent {
  final int finisher;
  const CamelVoteStarted(this.finisher);
}

class CamelBidMade extends GameEvent {
  final int player;
  final ResourceSet votes;
  const CamelBidMade(this.player, this.votes);
}

class CamelVoteWon extends GameEvent {
  final int player;
  const CamelVoteWon(this.player);
}

class CamelPlaced extends GameEvent {
  final int player, edge, caravan;
  const CamelPlaced(this.player, this.edge, this.caravan);
}

// --- Coastal Raids --------------------------------------------------------------

class GuardHired extends GameEvent {
  final int player, edge;
  final ResourceSet cost;
  const GuardHired(this.player, this.edge, this.cost);
}

class BarbariansLanded extends GameEvent {
  final int hex, count;
  const BarbariansLanded(this.hex, this.count);
}

/// Barbarians driven off [hex]; prisoners taken, by player.
class BarbariansDefeated extends GameEvent {
  final int hex;
  final Map<int, int> prisoners;
  const BarbariansDefeated(this.hex, this.prisoners);
}

// --- Into the Fog -----------------------------------------------------------

/// [player] revealed [hex] and took one [resource] from it, if any.
class HexDiscovered extends GameEvent {
  final int player, hex;
  final Resource? resource;
  const HexDiscovered(this.player, this.hex, this.resource);
}

class LairAttacked extends GameEvent {
  final int player, hex, strengthLeft;
  const LairAttacked(this.player, this.hex, this.strengthLeft);
}

class LairCaptured extends GameEvent {
  final int player, hex;
  const LairCaptured(this.player, this.hex);
}
