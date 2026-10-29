enum Resource {
  wood, brick, sheep, wheat, ore,

  /// Knights & Barbarians: commodities, made by cities on forest, pasture
  /// and mountains.
  paper, cloth, coin;

  bool get isCommodity => index >= 5;

  /// The five resources of the base game.
  static const basics = [wood, brick, sheep, wheat, ore];
  static const commodities = [paper, cloth, coin];
}

enum Terrain {
  forest, hills, pasture, fields, mountains, desert,

  /// Seafarers: open water for ships, and gold fields that pay any resource.
  sea, gold,

  /// Fishermen: the lake that replaces the desert. It yields fish on 2, 3, 11 and 12.
  lake,

  /// Rivers of Catan: swampland, which yields nothing.
  swamp,

  /// The Caravans: the oasis in the middle, where the caravans set out.
  oasis,
}

extension TerrainResource on Terrain {
  Resource? get resource => switch (this) {
        Terrain.forest => Resource.wood,
        Terrain.hills => Resource.brick,
        Terrain.pasture => Resource.sheep,
        Terrain.fields => Resource.wheat,
        Terrain.mountains => Resource.ore,
        Terrain.desert || Terrain.sea || Terrain.gold || Terrain.lake || Terrain.swamp || Terrain.oasis => null,
      };
}

/// Fishermen: what fish can be traded in for, and how many it takes.
enum FishUse {
  /// Take the robber off the board until the next 7.
  chaseRobber(2),

  /// Steal a resource from another player.
  steal(3),

  /// Take any resource from the bank.
  takeResource(4),

  /// Build a road for free.
  freeRoad(5),

  /// Draw a development card for free.
  devCard(7);

  final int cost;
  const FishUse(this.cost);
}

enum DevCard { knight, victoryPoint, roadBuilding, yearOfPlenty, monopoly }

enum Building { settlement, city }

/// The three city improvement tracks, each paid with its own commodity.
enum Track { trade, politics, science }

/// Progress cards, drawn from the deck of their track.
enum ProgressCard {
  // Science (paper)
  alchemist, crane, engineer, inventor, irrigation, medicine, mining, printer, roadBuilding, smith,
  // Trade (cloth)
  commercialHarbor, masterMerchant, merchant, merchantFleet, resourceMonopoly, tradeMonopoly,
  // Politics (coin)
  bishop, constitution, deserter, diplomat, intrigue, saboteur, spy, warlord, wedding,
}

extension ProgressCardInfo on ProgressCard {
  Track get track => switch (this) {
        ProgressCard.alchemist ||
        ProgressCard.crane ||
        ProgressCard.engineer ||
        ProgressCard.inventor ||
        ProgressCard.irrigation ||
        ProgressCard.medicine ||
        ProgressCard.mining ||
        ProgressCard.printer ||
        ProgressCard.roadBuilding ||
        ProgressCard.smith =>
          Track.science,
        ProgressCard.commercialHarbor ||
        ProgressCard.masterMerchant ||
        ProgressCard.merchant ||
        ProgressCard.merchantFleet ||
        ProgressCard.resourceMonopoly ||
        ProgressCard.tradeMonopoly =>
          Track.trade,
        _ => Track.politics,
      };

  /// Printer and Constitution: a victory point, shown as soon as drawn.
  bool get isPoint => this == ProgressCard.printer || this == ProgressCard.constitution;

  /// How many of this card are in its deck.
  int get copies => switch (this) {
        ProgressCard.merchant => 6,
        ProgressCard.resourceMonopoly => 4,
        ProgressCard.spy => 3,
        ProgressCard.engineer || ProgressCard.printer || ProgressCard.constitution => 1,
        _ => 2,
      };
}

extension TrackInfo on Track {
  /// The commodity that pays for this track.
  Resource get commodity => switch (this) {
        Track.trade => Resource.cloth,
        Track.politics => Resource.coin,
        Track.science => Resource.paper,
      };
}

enum PieceKind {
  road, settlement, city, ship,

  /// Knights & Barbarians.
  knight, cityWall,
}

/// A count of each resource. Used for hands, costs, the bank and trades.
class ResourceSet {
  final List<int> _c;

  static final _n = Resource.values.length;

  /// Shorter lists (e.g. only the five resources) get zeros for the rest.
  ResourceSet([List<int>? counts])
      : _c = [for (var i = 0; i < _n; i++) counts != null && i < counts.length ? counts[i] : 0];

  factory ResourceSet.of(
          {int wood = 0,
          int brick = 0,
          int sheep = 0,
          int wheat = 0,
          int ore = 0,
          int paper = 0,
          int cloth = 0,
          int coin = 0}) =>
      ResourceSet([wood, brick, sheep, wheat, ore, paper, cloth, coin]);

  factory ResourceSet.single(Resource r, [int n = 1]) => ResourceSet()..[r] = n;

  /// [n] of each of the five resources, and no commodities.
  factory ResourceSet.filled(int n) => ResourceSet(List.filled(5, n));

  /// Only the five resources in this set.
  int get basicTotal => _c[0] + _c[1] + _c[2] + _c[3] + _c[4];

  /// Only the commodities in this set.
  int get commodityTotal => _c[5] + _c[6] + _c[7];

  int operator [](Resource r) => _c[r.index];
  void operator []=(Resource r, int v) => _c[r.index] = v;

  int get total => _c.fold(0, (a, b) => a + b);
  bool get isEmpty => total == 0;
  bool get isNotEmpty => !isEmpty;

  bool covers(ResourceSet other) {
    for (var i = 0; i < _n; i++) {
      if (_c[i] < other._c[i]) return false;
    }
    return true;
  }

  bool get hasNegative => _c.any((v) => v < 0);

  void add(ResourceSet o) {
    for (var i = 0; i < _n; i++) {
      _c[i] += o._c[i];
    }
  }

  void subtract(ResourceSet o) {
    for (var i = 0; i < _n; i++) {
      _c[i] -= o._c[i];
    }
  }

  ResourceSet operator +(ResourceSet o) => copy()..add(o);
  ResourceSet operator -(ResourceSet o) => copy()..subtract(o);

  ResourceSet copy() => ResourceSet(_c);

  List<int> toList() => List.of(_c);

  /// Resources with a non-zero count, in enum order.
  Iterable<MapEntry<Resource, int>> get entries sync* {
    for (final r in Resource.values) {
      if (this[r] != 0) yield MapEntry(r, this[r]);
    }
  }

  @override
  bool operator ==(Object other) =>
      other is ResourceSet && List.generate(_n, (i) => _c[i] == other._c[i]).every((e) => e);

  @override
  int get hashCode => Object.hashAll(_c);

  @override
  String toString() => entries.map((e) => '${e.value} ${e.key.name}').join(', ');
}

class Costs {
  static final road = ResourceSet.of(wood: 1, brick: 1);
  static final settlement = ResourceSet.of(wood: 1, brick: 1, sheep: 1, wheat: 1);
  static final city = ResourceSet.of(wheat: 2, ore: 3);
  static final devCard = ResourceSet.of(sheep: 1, wheat: 1, ore: 1);
  static final ship = ResourceSet.of(wood: 1, sheep: 1);

  /// Knights & Barbarians.
  static final knight = ResourceSet.of(sheep: 1, ore: 1);
  static final activateKnight = ResourceSet.of(wheat: 1);
  static final promoteKnight = ResourceSet.of(sheep: 1, ore: 1);
  static final cityWall = ResourceSet.of(brick: 2);

  /// Medicine: a city for less.
  static final cheapCity = ResourceSet.of(wheat: 1, ore: 2);
  static final bridge = ResourceSet.of(wood: 1, brick: 2);

  /// Barbarian Attack: a knight. Explorers & Pirates: a crew for a lair.
  static final guard = ResourceSet.of(sheep: 1, wheat: 1, ore: 1);
  static final crew = ResourceSet.of(sheep: 1, ore: 1);

  static ResourceSet of(PieceKind k) => switch (k) {
        PieceKind.road => road,
        PieceKind.settlement => settlement,
        PieceKind.city => city,
        PieceKind.ship => ship,
        PieceKind.knight => knight,
        PieceKind.cityWall => cityWall,
      };
}

class Rules {
  static const victoryPointsToWin = 10;

  /// Catan for Two.
  static const startingTradeTokens = 5;

  /// The Caravans.
  static const camels = 22;
  static const caravans = 3;

  /// Barbarian Attack.
  static const barbarianKnights = 6;
  static const barbariansToConquer = 3;

  /// Explorers & Pirates.
  static const lairStrength = 3;
  static const pointsPerLair = 2;

  /// Rivers of Catan.
  static const bridgesPerPlayer = 3;
  static const coinsPerBridge = 3;
  static const coinsPerResource = 2;
  static const coinBuysPerTurn = 2;
  static const poorSettlerPenalty = 2;
  static const minPointsToWin = 5;
  static const maxPointsToWin = 20;
  static const bankPerResource = 19;

  /// With 5 or 6 players.
  static const bankPerResourceLarge = 24;
  static const maxPlayers = 6;
  static const roadsPerPlayer = 15;
  static const shipsPerPlayer = 15;
  static const settlementsPerPlayer = 5;
  static const citiesPerPlayer = 4;
  static const minLongestRoad = 5;
  static const minLargestArmy = 3;
  static const maxHandBeforeDiscard = 7;

  /// Seafarers: points for the first settlement on each new island.
  static const islandBonus = 2;

  /// Knights & Barbarians.
  static const knightsPointsToWin = 13;
  static const commoditiesPerType = 12;
  static const knightsPerLevel = 2;
  static const maxCityWalls = 3;
  static const wallDiscardBonus = 2;

  /// Steps the barbarian ship sails before it lands.
  static const barbarianDistance = 7;
  static const progressHandLimit = 4;
  static const maxImprovement = 5;

  /// The improvement level that earns a metropolis.
  static const metropolisLevel = 4;

  /// Balanced dice: the deck is reshuffled when this many cards are left.
  static const diceDeckReserve = 5;

  /// Friendly robber: players with this many points or fewer are left alone.
  static const friendlyRobberPoints = 2;

  /// Harbormaster: harbor points needed for the card.
  static const minHarborPoints = 3;

  /// Fishermen: the numbers the lake yields fish on.
  static const lakeNumbers = [2, 3, 11, 12];
  static const fishingGroundNumbers = [4, 5, 6, 8, 9, 10];
}
