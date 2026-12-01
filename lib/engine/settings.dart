import 'custom_map.dart';
import 'types.dart';

/// Which rules the game is played with.
enum GameMode {
  /// The base game on one island.
  original,

  /// Ships, open sea, small islands, gold fields and the pirate.
  seafarers,
}

/// Scenarios from Scenarios. They change the board and add a
/// piece or two of their own.
enum Scenario {
  none,

  /// A lake instead of the desert and fishing grounds off the coast. Fish
  /// buy small favours; the old boot slows its holder down.
  fishermen,

  /// Two rivers cross the island. Building beside them earns gold coins,
  /// bridges earn more; the richest player gains a point, the poorest lose two.
  rivers,

  /// Camel caravans leave the oasis in the middle; players vote with wool
  /// and grain on where each camel goes. Towns between camels score a point.
  caravans,

  /// Barbarians land on the coast and stop it producing; knights on your
  /// roads drive them off. Every 2 prisoners score a point.
  barbarians,

  /// Island Hopping only: the sea lies in fog until ships explore it, and pirate
  /// lairs wait to be captured.
  explorers,
}

/// Everything chosen before a game starts. Every phone builds the same game
/// from the same settings and seed.
class GameSettings {
  final int pointsToWin;
  final GameMode mode;

  /// A larger board, also for two players.
  final bool bigMap;

  /// Strongholds: city improvements, commodities, knights,
  /// barbarians and progress cards instead of development cards.
  final bool knights;

  /// The robber leaves players with 2 points or fewer alone.
  final bool friendlyRobber;

  /// 2 points for whoever has the most harbor points (settlement on a
  /// harbor 1, city 2), from 3 up.
  final bool harbormaster;

  /// A deck of all 36 dice results instead of rolling, so every number
  /// comes up as often as it should. Reshuffled when 5 cards are left.
  final bool balancedDice;

  final Scenario scenario;

  /// Duel: two neutral players, two rolls a turn and trade tokens.
  /// Only used with exactly 2 players.
  final bool twoPlayer;

  /// A map from the map maker instead of a generated board.
  final CustomMap? map;

  /// Turn order by the starting roll: highest first, then the next highest
  /// and so on (back the other way for the second houses). Off (games
  /// from before): the highest roller starts and play goes around the
  /// table in seat order.
  final bool rollOrder;

  const GameSettings({
    this.pointsToWin = Rules.victoryPointsToWin,
    this.mode = GameMode.original,
    this.bigMap = false,
    this.knights = false,
    this.friendlyRobber = false,
    this.harbormaster = false,
    this.balancedDice = false,
    this.scenario = Scenario.none,
    this.twoPlayer = false,
    this.map,
    this.rollOrder = true,
  });

  GameSettings copyWith({
    int? pointsToWin,
    GameMode? mode,
    bool? bigMap,
    bool? knights,
    bool? friendlyRobber,
    bool? harbormaster,
    bool? balancedDice,
    Scenario? scenario,
    bool? twoPlayer,
    CustomMap? map,
    bool clearMap = false,
    bool? rollOrder,
  }) =>
      GameSettings(
        pointsToWin: pointsToWin ?? this.pointsToWin,
        mode: mode ?? this.mode,
        bigMap: bigMap ?? this.bigMap,
        knights: knights ?? this.knights,
        friendlyRobber: friendlyRobber ?? this.friendlyRobber,
        harbormaster: harbormaster ?? this.harbormaster,
        balancedDice: balancedDice ?? this.balancedDice,
        scenario: scenario ?? this.scenario,
        twoPlayer: twoPlayer ?? this.twoPlayer,
        map: clearMap ? null : (map ?? this.map),
        rollOrder: rollOrder ?? this.rollOrder,
      );

  bool get isValid => pointsToWin >= Rules.minPointsToWin && pointsToWin <= Rules.maxPointsToWin;

  Map<String, Object?> toJson() => {
        'vp': pointsToWin,
        'mode': mode.index,
        'big': bigMap,
        'ck': knights,
        'friendly': friendlyRobber,
        'harbor': harbormaster,
        'deck': balancedDice,
        'scn': scenario.index,
        if (twoPlayer) 'duo': true,
        if (map != null) 'map': map!.toJson(),
        if (rollOrder) 'ro': true,
      };

  factory GameSettings.fromJson(Map<String, Object?> j) => GameSettings(
        pointsToWin: j['vp'] as int,
        mode: GameMode.values[j['mode'] as int],
        bigMap: j['big'] as bool,
        knights: j['ck'] as bool? ?? false,
        friendlyRobber: j['friendly'] as bool? ?? false,
        harbormaster: j['harbor'] as bool? ?? false,
        balancedDice: j['deck'] as bool? ?? false,
        scenario: Scenario.values[(j['scn'] as int? ?? 0).clamp(0, Scenario.values.length - 1)],
        twoPlayer: j['duo'] as bool? ?? false,
        map: j['map'] is Map ? CustomMap.fromJson(Map<String, Object?>.from(j['map'] as Map)) : null,
        // Saved before turn order by roll: kept as it was.
        rollOrder: j['ro'] as bool? ?? false,
      );

  @override
  bool operator ==(Object other) =>
      other is GameSettings &&
      other.pointsToWin == pointsToWin &&
      other.mode == mode &&
      other.bigMap == bigMap &&
      other.knights == knights &&
      other.friendlyRobber == friendlyRobber &&
      other.harbormaster == harbormaster &&
      other.balancedDice == balancedDice &&
      other.scenario == scenario &&
      other.twoPlayer == twoPlayer &&
      other.map == map &&
      other.rollOrder == rollOrder;

  @override
  int get hashCode =>
      Object.hash(pointsToWin, mode, bigMap, knights, friendlyRobber, harbormaster, balancedDice, scenario, twoPlayer, map, rollOrder);
}
