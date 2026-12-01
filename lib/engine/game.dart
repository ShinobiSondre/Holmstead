import 'dart:math';

import 'actions.dart';
import 'board.dart';
import 'events.dart';
import 'settings.dart';
import 'types.dart';

part 'knights.dart';
part 'scenarios.dart';
part 'rivers.dart';
part 'duo.dart';
part 'caravans.dart';
part 'barbarians.dart';
part 'explorers.dart';

enum Phase {
  setupSettlement,
  setupRoad,
  roll,
  discard,
  moveRobber,
  steal,
  main,
  roadBuilding,

  /// Island Hopping: players owed gold-field cards choose them.
  goldPick,

  /// 5-6 players: after each turn the others may build in turn, one by one.
  specialBuild,

  /// Strongholds: players the barbarians beat pick a city to lose.
  pillage,

  /// A shared win against the barbarians: each picks a progress deck.
  pickProgress,

  /// Too many progress cards: put one back.
  progressDiscard,

  /// A chased-off knight's owner picks where it goes.
  retreat,

  /// Turncoat: a knight changes sides.
  deserter,

  /// Feast or Harbor Deal: players hand over cards.
  giveCards,

  /// Camel Trails: everyone bids wool and grain on the next camel, then the
  /// winner places it.
  camelVote,
  camelPlace,
  gameOver,
}

class PlayerState {
  final int id;
  final String name;
  final ResourceSet hand = ResourceSet();

  /// Development cards that can be played (bought before this turn).
  final List<DevCard> devCards = [];

  /// Development cards bought this turn. They can't be played until next turn.
  final List<DevCard> newDevCards = [];

  int knightsPlayed = 0;
  int roadsLeft = Rules.roadsPerPlayer;
  int shipsLeft = Rules.shipsPerPlayer;
  int settlementsLeft = Rules.settlementsPerPlayer;
  int citiesLeft = Rules.citiesPerPlayer;
  int longestRoad = 0;

  /// Island Hopping: new islands this player has settled, each worth bonus points.
  final Set<int> islandsSettled = {};

  PlayerState(this.id, this.name);

  int get devCardCount => devCards.length + newDevCards.length;

  int get hiddenVictoryPoints =>
      [...devCards, ...newDevCards].where((c) => c == DevCard.victoryPoint).length;

  int get settlementsBuilt => Rules.settlementsPerPlayer - settlementsLeft;
  int get citiesBuilt => Rules.citiesPerPlayer - citiesLeft;
}

class TradeOffer {
  final int from;
  final ResourceSet give, want;

  /// true = accepted, false = declined. Players who haven't answered are absent.
  final Map<int, bool> responses = {};

  /// Counter-offers: what each player would give, and want back, instead.
  final Map<int, (ResourceSet give, ResourceSet want)> counters = {};

  /// Asking for cards without saying what you'd give: others make offers.
  bool get isRequest => give.isEmpty;

  TradeOffer(this.from, this.give, this.want);
}

/// The full, authoritative game state plus the rules that change it.
///
/// All changes go through [apply], which validates the action and returns an
/// error message, or null if the action was applied.
class Game {
  final Random _rng;

  /// Rules and options chosen before the game started.
  final GameSettings settings;

  /// Victory points needed to win.
  int get pointsToWin => settings.pointsToWin;
  bool get isSeafarers => settings.mode == GameMode.seafarers;

  final Board board;
  final List<PlayerState> players;
  final ResourceSet bank;

  /// Cards of each resource in the game: more with 5 or 6 players.
  final int bankSize;
  final List<DevCard> devDeck;

  final List<int?> vertexOwner;
  final List<Building?> vertexBuilding;

  /// Roads, by edge.
  final List<int?> edgeOwner;

  /// Island Hopping: ships, by edge. An edge holds a road or a ship, never both.
  final List<int?> shipOwner;
  int robberHex;

  /// Island Hopping: the pirate's sea hex.
  int? pirateHex;

  Phase phase = Phase.setupSettlement;

  /// Who won the starting dice roll. Setup and turns go around from here.
  int firstPlayer = 0;
  int currentPlayer = 0;
  int turn = 0;
  int setupStep = 0;
  int? lastSetupVertex;
  (int, int)? lastRoll;
  bool hasRolled = false;

  /// The last robber (or pirate) move took a card at once (one player to
  /// rob). That move then can't be taken back: it would mean a new draw.
  bool robberStole = false;
  bool devCardPlayedThisTurn = false;
  final Map<int, int> pendingDiscards = {};

  /// Island Hopping: gold-field cards each player still has to choose.
  final Map<int, int> pendingGold = {};
  int roadBuildingLeft = 0;
  List<int> stealCandidates = [];
  TradeOffer? tradeOffer;
  int? longestRoadHolder;
  int? largestArmyHolder;
  int? winner;
  final List<GameEvent> events = [];

  /// 5-6 players: whose turn the bonus build follows, and how many players
  /// still get to build before the next turn starts.
  int? specialBuildOwner;
  int specialBuildersLeft = 0;

  /// 5 or 6 players: a bonus build between turns.
  bool get hasSpecialBuild => playerCount > 4;

  /// Island Hopping: one ship may be moved per turn, but not one built this turn.
  bool shipMovedThisTurn = false;
  final Set<int> _shipsBuiltThisTurn = {};

  /// The phase to return to after the robber, Road Crew or gold is resolved.
  Phase _resumePhase = Phase.main;

  /// Strongholds state, or null in other games.
  final KnightsState? ck;

  /// Balanced dice: the cards still to draw.
  final List<(int, int)> diceDeck = [];

  /// Harbormaster: who holds the card.
  int? harbormasterHolder;

  /// Fishing Grounds: the bag of fish tokens (0 is the old boot), each player's
  /// tokens, and who has the boot.
  final List<int> fishBag = [];
  final List<List<int>> fish;
  int? bootHolder;

  /// Gold Rivers: everyone's gold coins, the paths with bridges, who is
  /// the wealthiest settler, and how many resources were bought with coins
  /// this turn.
  final List<int> coins;
  final Set<int> bridges = {};

  /// Duel: trade tokens, and whether this turn's token action and
  /// knight trade-in have been used. Neutral pieces belong to owner ids
  /// [playerCount] and [playerCount] + 1.
  final List<int> tradeTokens;
  bool tokenActionUsed = false;
  bool tokensReplenished = false;

  /// Camel Trails: camels by path (the value is the caravan, 0 to 2), each
  /// caravan's front corner (null before it starts) and whether it has ended,
  /// camels still to place after this turn, and the vote in progress.
  final Map<int, int> camels = {};
  final List<int?> caravanFront = List.filled(Rules.caravans, null);
  final List<bool> caravanEnded = List.filled(Rules.caravans, false);
  int camelsLeft = Rules.camels;
  int pendingCamels = 0;
  final List<int> camelVoters = [];
  final Map<int, int> camelBids = {};
  int? camelFinisher;
  int? camelPlacer;

  /// Coastal Raids: barbarians by tile, knights by path (the owner), and
  /// everyone's prisoners.
  final Map<int, int> barbarians = {};
  final Map<int, int> guards = {};
  final List<int> prisoners;

  /// Into the Fog: tiles still in fog, pirate lairs by tile (their
  /// strength), lairs each player has captured, and this turn's attack.
  final Set<int> fog = {};
  final Map<int, int> lairs = {};
  final List<int> lairsTaken;
  bool lairAttackUsed = false;
  int? wealthiestHolder;
  int coinBuysThisTurn = 0;
  bool get isKnights => ck != null;

  Game._(this._rng, this.board, this.players, this.devDeck, this.settings, this.ck)
      : fish = [for (var i = 0; i < players.length; i++) <int>[]],
        coins = List.filled(players.length, 0),
        prisoners = List.filled(players.length, 0),
        lairsTaken = List.filled(players.length, 0),
        tradeTokens = List.filled(players.length, Rules.startingTradeTokens),
        bankSize = players.length > 4 ? Rules.bankPerResourceLarge : Rules.bankPerResource,
        bank = ResourceSet.filled(players.length > 4 ? Rules.bankPerResourceLarge : Rules.bankPerResource),
        vertexOwner = List.filled(board.vertices.length, null),
        vertexBuilding = List.filled(board.vertices.length, null),
        edgeOwner = List.filled(board.edges.length, null),
        shipOwner = List.filled(board.edges.length, null),
        robberHex = board.desertOrNull?.id ?? -1,
        pirateHex = board.pirateStart;

  factory Game.create({
    required List<String> playerNames,
    int? seed,
    GameSettings settings = const GameSettings(),
  }) {
    if (playerNames.length < 2 || playerNames.length > Rules.maxPlayers) {
      throw ArgumentError('The game supports 2 to ${Rules.maxPlayers} players.');
    }
    if (!settings.isValid) {
      throw ArgumentError('Points to win must be ${Rules.minPointsToWin} to ${Rules.maxPointsToWin}.');
    }
    final rng = Random(seed);
    final board = Board.generate(rng, settings, playerNames.length);
    // The 5-6 player extension adds knights and one more of each progress card.
    final large = playerNames.length > 4;
    final deck = settings.knights ? <DevCard>[] : <DevCard>[
      for (var i = 0; i < (large ? 20 : 14); i++) DevCard.knight,
      for (var i = 0; i < 5; i++) DevCard.victoryPoint,
      for (var i = 0; i < (large ? 3 : 2); i++) DevCard.roadBuilding,
      for (var i = 0; i < (large ? 3 : 2); i++) DevCard.yearOfPlenty,
      for (var i = 0; i < (large ? 3 : 2); i++) DevCard.monopoly,
    ]..shuffle(rng);
    final players = [for (var i = 0; i < playerNames.length; i++) PlayerState(i, playerNames[i])];
    final ck = settings.knights ? KnightsState(players.length, KnightsState.shuffledDecks(rng)) : null;
    final game = Game._(rng, board, players, deck, settings, ck);
    if (settings.scenario == Scenario.fishermen) game.fishBag.addAll(ScenarioRules.newFishBag(rng));
    if (game.isDuo) game._placeNeutralStart();
    // Camel Trails: the robber waits beside the board until the first 7.
    if (settings.scenario == Scenario.caravans) game.robberHex = -1;
    if (game.isExplorers) game._setUpFog();
    if (ck != null) {
      for (final c in Resource.commodities) {
        game.bank[c] = Rules.commoditiesPerType;
      }
    }
    return game.._rollForFirstPlayer(seed);
  }

  /// Everyone rolls two dice; the highest total starts, ties roll again.
  /// The rolls come from the shared seed, so every phone gets the same result.
  void _rollForFirstPlayer(int? seed) {
    var rolling = [for (var i = 0; i < playerCount; i++) i];
    final rounds = <Map<int, (int, int)>>[];
    while (true) {
      final round = {for (final p in rolling) p: (_rng.nextInt(6) + 1, _rng.nextInt(6) + 1)};
      rounds.add(round);
      final best = round.values.map((d) => d.$1 + d.$2).reduce(max);
      rolling = [for (final MapEntry(key: p, value: d) in round.entries) if (d.$1 + d.$2 == best) p];
      if (rolling.length == 1) break;
    }
    firstPlayer = rolling.single;
    currentPlayer = firstPlayer;
    turnOrder = settings.rollOrder ? _orderByRoll(rounds, seed) : [for (var i = 0; i < playerCount; i++) (firstPlayer + i) % playerCount];
    events.add(StartingRoll(rounds, firstPlayer, order: turnOrder));
  }

  /// Everyone, highest starting roll first. A tie that the re-rolls for
  /// first place didn't settle is settled by rolling again (from the seed,
  /// but apart from the game's dice, so they stay as they were).
  List<int> _orderByRoll(List<Map<int, (int, int)>> rounds, int? seed) {
    final totals = {
      for (var p = 0; p < playerCount; p++)
        p: [for (final r in rounds) if (r.containsKey(p)) r[p]!.$1 + r[p]!.$2],
    };
    int compare(int a, int b) {
      final x = totals[a]!, y = totals[b]!;
      for (var i = 0; i < max(x.length, y.length); i++) {
        final xa = i < x.length ? x[i] : -1, yb = i < y.length ? y[i] : -1;
        if (xa != yb) return yb.compareTo(xa);
      }
      return 0;
    }

    final tie = Random(seed == null ? null : seed * 31 + 7);
    final order = [for (var p = 0; p < playerCount; p++) p];
    for (var guard = 0; guard < 50; guard++) {
      order.sort(compare);
      var settled = true;
      for (var i = 1; i < order.length; i++) {
        if (compare(order[i - 1], order[i]) == 0) {
          settled = false;
          final t = totals[order[i]]!;
          // Both roll again; each keeps its own new total.
          totals[order[i - 1]]!.add(tie.nextInt(6) + tie.nextInt(6) + 2);
          t.add(tie.nextInt(6) + tie.nextInt(6) + 2);
        }
      }
      if (settled) break;
    }
    return order;
  }

  /// Who plays in what order (by the starting roll, or around the table).
  List<int> turnOrder = const [];

  /// The player [steps] places after the first player in the turn order.
  int _seatFromFirst(int steps) => turnOrder.isEmpty ? (firstPlayer + steps) % playerCount : turnOrder[steps % playerCount];

  /// Who plays after [p].
  int _next(int p) {
    if (turnOrder.isEmpty) return (p + 1) % playerCount;
    final i = turnOrder.indexOf(p);
    return turnOrder[(i + 1) % playerCount];
  }

  int get playerCount => players.length;

  /// The kinds of cards in this game: with commodities in Strongholds.
  List<Resource> get cardTypes => ck != null ? Resource.values : Resource.basics;

  /// True until the first regular turn starts.
  bool get isSetup => turn == 0 && phase != Phase.gameOver;
  int get setupRound => setupStep < playerCount ? 1 : 2;

  // ---------------------------------------------------------------------------
  // Actions

  String? apply(int player, GameAction action) {
    if (phase == Phase.gameOver) return 'The game is over.';
    if (player < 0 || player >= playerCount) return 'Unknown player.';
    final error = switch (action) {
      RollDice() => _roll(player),
      PlaceSettlement(:final vertex) => _placeSettlement(player, vertex),
      PlaceRoad(:final edge) => _placeRoad(player, edge),
      PlaceShip(:final edge) => _placeShip(player, edge),
      MoveShip(:final from, :final to) => _moveShip(player, from, to),
      PickGold(:final cards) => _pickGold(player, cards),
      PlaceCity(:final vertex) => _placeCity(player, vertex),
      BuyDevCard() => _buyDevCard(player),
      PlayKnight() => _playKnight(player),
      PlayRoadBuilding() => _playRoadBuilding(player),
      PlayYearOfPlenty(:final first, :final second) => _playYearOfPlenty(player, first, second),
      PlayMonopoly(:final resource) => _playMonopoly(player, resource),
      DiscardCards(:final cards) => _discard(player, cards),
      MoveRobber(:final hex) => _moveRobber(player, hex),
      StealFrom(:final victim) => _stealFrom(player, victim),
      BankTrade(:final give, :final get) => _bankTrade(player, give, get),
      ProposeTrade(:final give, :final want) => _proposeTrade(player, give, want),
      RespondToTrade(:final accept) => _respondToTrade(player, accept),
      ConfirmTrade(:final partner) => _confirmTrade(player, partner),
      CounterTrade(:final give, :final want) => _counterTrade(player, give, want),
      BuildBridge(:final edge) => _buildBridge(player, edge),
      ForcedTrade(:final give) => _forcedTrade(player, give),
      RobberToDesert() => _robberToDesert(player),
      ReplenishTokens() => _replenishTokens(player),
      CamelBid(:final votes) => _camelBid(player, votes),
      PlaceCamel(:final edge) => _placeCamel(player, edge),
      HireGuard(:final edge) => _hireGuard(player, edge),
      AttackLair(:final hex) => _attackLair(player, hex),
      BuyWithCoins(:final resource) => _buyWithCoins(player, resource),
      TakeCounter(:final partner) => _takeCounter(player, partner),
      CancelTrade() => _cancelTrade(player),
      EndTurn() => _endTurn(player),
      SpendFish(:final use, :final target, :final resource) when ck == null => _spendFish(player, use, target, resource),
      PassBoot(:final to) when ck == null => _passBoot(player, to),
      _ when ck == null => 'That is only in Strongholds.',
      BuildKnight(:final vertex) => _buildKnight(player, vertex),
      ActivateKnight(:final vertex) => _activateKnight(player, vertex),
      PromoteKnight(:final vertex) => _promoteKnight(player, vertex),
      MoveKnight(:final from, :final to) => _moveKnight(player, from, to),
      ChaseRobber(:final knight) => _chaseRobber(player, knight),
      RetreatKnight(:final vertex) => _retreatKnight(player, vertex),
      BuildCityWall(:final vertex) => _buildWall(player, vertex),
      ImproveCity(:final track) => _improve(player, track),
      final PlayProgress a => _playProgress(player, a),
      DiscardProgress(:final card) => _discardProgress(player, card),
      PickProgressDeck(:final track) => _pickProgressDeck(player, track),
      GiveCards(:final cards) => _giveCards(player, cards),
      PillageCity(:final vertex) => _pillageCity(player, vertex),
      PickKnight(:final vertex) => _pickKnight(player, vertex),
      SpendFish(:final use, :final target, :final resource) => _spendFish(player, use, target, resource),
      PassBoot(:final to) => _passBoot(player, to),
    };
    if (error == null) {
      if (settings.harbormaster) _updateHarbormaster();
      _checkWinner();
    }
    return error;
  }

  /// When pieces can be built and development cards bought.
  static const _buildPhases = {Phase.main, Phase.specialBuild};

  String? _requireTurn(int player, Set<Phase> phases) {
    if (player != currentPlayer) return "It's not your turn.";
    if (!phases.contains(phase)) return "You can't do that right now.";
    return null;
  }

  String? _roll(int p) {
    final err = _requireTurn(p, {Phase.roll});
    if (err != null) return err;
    final (d1, d2) = _dice();
    if (ck != null) {
      _knightsRoll(p, d1, d2);
      return null;
    }
    if (isDuo) {
      _duoRoll(p, (d1, d2));
      return null;
    }
    lastRoll = (d1, d2);
    hasRolled = true;
    events.add(DiceRolled(p, d1, d2));
    if (d1 + d2 == 7) {
      pendingDiscards.clear();
      for (final pl in players) {
        if (pl.hand.total > Rules.maxHandBeforeDiscard) pendingDiscards[pl.id] = pl.hand.total ~/ 2;
      }
      if (pendingDiscards.isNotEmpty) {
        phase = Phase.discard;
      } else {
        _startRobber(Phase.main);
      }
    } else {
      _produce(d1 + d2);
      if (isBarbarianAttack) _barbariansLand(d1 + d2);
      phase = Phase.main;
      _startGoldPick(Phase.main);
    }
    return null;
  }

  void _produce(int roll, {bool keepGold = false}) {
    if (isFishermen) _catchFish(roll);
    final owed = <Resource, Map<int, int>>{};
    final gold = <int, int>{};
    for (final hex in board.hexes) {
      final hit = hex.number == roll || (isRivers && roll == 2 && hex.number == 12);
      if (!hit || hex.id == robberHex) continue;
      // Barbarians and fog stop a tile producing.
      if (barbarians.containsKey(hex.id) || fog.contains(hex.id)) continue;
      final res = hex.terrain.resource;
      for (final v in hex.vertices) {
        final owner = vertexOwner[v];
        // Neutral pieces (Duel) never collect.
        if (owner == null || owner >= playerCount) continue;
        final city = vertexBuilding[v] == Building.city;
        final amount = city ? 2 : 1;
        // Strongholds: a city on forest, pasture or mountains makes
        // one resource and one commodity.
        final commodity = ck != null && city ? _commodityOf(hex.terrain) : null;
        if (hex.terrain == Terrain.gold) {
          gold[owner] = (gold[owner] ?? 0) + amount;
        } else if (res != null) {
          final m = owed.putIfAbsent(res, () => {});
          m[owner] = (m[owner] ?? 0) + (commodity != null ? 1 : amount);
          if (commodity != null) {
            final c = owed.putIfAbsent(commodity, () => {});
            c[owner] = (c[owner] ?? 0) + 1;
          }
        }
      }
    }

    final gains = <int, ResourceSet>{};
    final blocked = <Resource>[];
    for (final MapEntry(key: res, value: byPlayer) in owed.entries) {
      final total = byPlayer.values.fold(0, (a, b) => a + b);
      if (total <= bank[res]) {
        byPlayer.forEach((p, n) => gains.putIfAbsent(p, ResourceSet.new)[res] += n);
      } else if (byPlayer.length == 1 && bank[res] > 0) {
        // Only one player is owed this resource: they get whatever is left.
        gains.putIfAbsent(byPlayer.keys.first, ResourceSet.new)[res] += bank[res];
      } else {
        blocked.add(res);
      }
    }
    gains.forEach((p, set) {
      players[p].hand.add(set);
      bank.subtract(set);
    });
    if (gains.isNotEmpty) events.add(Produced(gains));
    for (final r in blocked) {
      events.add(ProductionBlocked(r));
    }
    if (!keepGold) pendingGold.clear();
    gold.forEach((p, n) => pendingGold[p] = (pendingGold[p] ?? 0) + n);
  }

  static Resource? _commodityOf(Terrain t) => switch (t) {
        Terrain.forest => Resource.paper,
        Terrain.pasture => Resource.cloth,
        Terrain.mountains => Resource.coin,
        _ => null,
      };

  /// Moves to choosing gold if anyone is owed some; afterwards play goes on
  /// in [resume]. Does nothing otherwise.
  void _startGoldPick(Phase resume) {
    _dropUnpayableGold();
    if (pendingGold.isEmpty) return;
    _resumePhase = resume;
    phase = Phase.goldPick;
  }

  /// How many gold cards [p] must pick now, limited by what the bank holds.
  int goldOwed(int p) => min(pendingGold[p] ?? 0, bank.basicTotal);

  void _dropUnpayableGold() {
    pendingGold.removeWhere((p, _) => goldOwed(p) == 0);
  }

  String? _pickGold(int p, ResourceSet cards) {
    if (phase != Phase.goldPick) return "There's no gold to pick.";
    final need = goldOwed(p);
    if (need == 0) return "You aren't owed any gold.";
    if (cards.hasNegative) return 'Invalid cards.';
    if (cards.total != need) return 'Pick exactly $need card${need == 1 ? '' : 's'}.';
    if (cards.commodityTotal > 0) return 'Pick resources, not commodities.';
    if (!bank.covers(cards)) return "The bank doesn't have those cards.";
    bank.subtract(cards);
    players[p].hand.add(cards);
    pendingGold.remove(p);
    events.add(GoldTaken(p, cards.copy()));
    _dropUnpayableGold();
    if (pendingGold.isEmpty) phase = _resumePhase;
    return null;
  }

  void _startRobber(Phase resume) {
    _resumePhase = resume;
    phase = Phase.moveRobber;
  }

  String? _discard(int p, ResourceSet cards) {
    if (phase != Phase.discard) return "You can't discard right now.";
    final required = pendingDiscards[p];
    if (required == null) return "You don't need to discard.";
    if (cards.hasNegative) return 'Invalid cards.';
    if (cards.total != required) return 'You must discard exactly $required cards.';
    if (!players[p].hand.covers(cards)) return "You don't have those cards.";
    players[p].hand.subtract(cards);
    bank.add(cards);
    pendingDiscards.remove(p);
    events.add(Discarded(p, cards.copy()));
    if (pendingDiscards.isEmpty) _afterDiscards();
    return null;
  }

  String? _moveRobber(int p, int hex) {
    final err = _requireTurn(p, {Phase.moveRobber});
    if (err != null) return err;
    if (hex < 0 || hex >= board.hexes.length) return 'Invalid tile.';
    final Set<int> victims;
    if (board.hexes[hex].isSea) {
      if (!isSeafarers || pirateHex == null) return 'The robber stays on land.';
      if (hex == pirateHex) return 'The pirate must move to a different spot.';
      pirateHex = hex;
      events.add(RobberMoved(p, hex, pirate: true));
      victims = {
        for (final e in hexEdges(hex))
          if (shipOwner[e] != null && shipOwner[e] != p && players[shipOwner[e]!].hand.total > 0) shipOwner[e]!,
      };
    } else {
      if (hex == robberHex) return 'The robber must move to a different tile.';
      if (_robberSpares(hex, p) && legalRobberHexes().contains(hex) == false) {
        return 'The friendly robber leaves players with ${Rules.friendlyRobberPoints} points or fewer alone.';
      }
      robberHex = hex;
      events.add(RobberMoved(p, hex));
      victims = {
        for (final v in board.hexes[hex].vertices)
          if (vertexOwner[v] != null &&
              vertexOwner[v] != p &&
              vertexOwner[v]! < playerCount &&
              players[vertexOwner[v]!].hand.total > 0)
            vertexOwner[v]!,
      };
    }
    final sorted = victims.toList()..sort();
    robberStole = sorted.length == 1;
    if (sorted.isEmpty) {
      phase = _resumePhase;
    } else if (sorted.length == 1) {
      _steal(p, sorted.single);
      phase = _resumePhase;
    } else {
      stealCandidates = sorted;
      phase = Phase.steal;
    }
    return null;
  }

  String? _stealFrom(int p, int victim) {
    final err = _requireTurn(p, {Phase.steal});
    if (err != null) return err;
    if (!stealCandidates.contains(victim)) return "You can't steal from that player.";
    _steal(p, victim);
    stealCandidates = [];
    phase = _resumePhase;
    return null;
  }

  void _steal(int thief, int victim) {
    final hand = players[victim].hand;
    var pick = _rng.nextInt(hand.total);
    for (final r in Resource.values) {
      if (pick < hand[r]) {
        hand[r] -= 1;
        players[thief].hand[r] += 1;
        events.add(Stolen(thief, victim, r));
        return;
      }
      pick -= hand[r];
    }
  }

  String? _placeSettlement(int p, int v) {
    if (v < 0 || v >= board.vertices.length) return 'Invalid spot.';
    if (phase == Phase.setupSettlement) {
      final err = _requireTurn(p, {Phase.setupSettlement});
      if (err != null) return err;
      if (!canPlaceSettlementAt(p, v, setup: true)) return "You can't build a settlement there.";
      _putSettlement(p, v, null);
      lastSetupVertex = v;
      phase = Phase.setupRoad;
      if (setupRound == 2 && ck != null) {
        // Strongholds: the second starting piece is a city.
        vertexBuilding[v] = Building.city;
        players[p].citiesLeft--;
        players[p].settlementsLeft++;
        events.add(Built(p, PieceKind.city, ResourceSet()));
      }
      if (setupRound == 2) {
        final gains = ResourceSet();
        var gold = 0;
        for (final h in board.vertices[v].hexes) {
          final hex = board.hexes[h];
          if (hex.terrain == Terrain.gold) gold++;
          final res = hex.terrain.resource;
          if (res != null && bank[res] > 0) gains[res] += 1;
        }
        players[p].hand.add(gains);
        bank.subtract(gains);
        if (gains.isNotEmpty) events.add(Produced({p: gains}, startingResources: true));
        if (gold > 0) {
          pendingGold
            ..clear()
            ..[p] = gold;
          _startGoldPick(Phase.setupRoad);
        }
      }
      return null;
    }
    final err = _requireTurn(p, _buildPhases);
    if (err != null) return err;
    if (players[p].settlementsLeft == 0) return 'You have no settlements left.';
    if (!players[p].hand.covers(Costs.settlement)) return "You can't afford a settlement.";
    if (!canPlaceSettlementAt(p, v)) return "You can't build a settlement there.";
    _pay(p, Costs.settlement);
    _putSettlement(p, v, Costs.settlement);
    _updateLongestRoad();
    if (isCaravans && phase == Phase.main) pendingCamels++;
    return null;
  }

  void _putSettlement(int p, int v, ResourceSet? cost) {
    vertexOwner[v] = p;
    vertexBuilding[v] = Building.settlement;
    players[p].settlementsLeft--;
    events.add(Built(p, PieceKind.settlement, cost?.copy() ?? ResourceSet()));
    if (isRivers && board.vertices[v].hexes.any(board.riverHexes.contains)) _earnCoins(p, 1);
    if (isDuo) _settlementTokens(p, v);
    if (isDuo && !isSetup) _neutralBuild(PieceKind.settlement);
    if (isSeafarers && !isSetup) {
      for (final h in board.vertices[v].hexes) {
        final island = board.hexes[h].island;
        if (island != null && island != 0 && players[p].islandsSettled.add(island)) {
          events.add(IslandSettled(p, island));
        }
      }
    }
  }

  String? _placeRoad(int p, int e) {
    if (e < 0 || e >= board.edges.length) return 'Invalid spot.';
    if (phase == Phase.setupRoad) {
      final err = _requireTurn(p, {Phase.setupRoad});
      if (err != null) return err;
      if (!legalRoadSpots(p).contains(e)) return 'The road must touch the settlement you just placed.';
      _putRoad(p, e, null);
      setupStep++;
      _advanceSetup();
      return null;
    }
    if (phase == Phase.roadBuilding) {
      final err = _requireTurn(p, {Phase.roadBuilding});
      if (err != null) return err;
      if (players[p].roadsLeft == 0) return 'You have no roads left.';
      if (!canPlaceRoadAt(p, e)) return "You can't build a road there.";
      _putRoad(p, e, null);
      _afterFreePiece(p);
      return null;
    }
    final err = _requireTurn(p, _buildPhases);
    if (err != null) return err;
    if (players[p].roadsLeft == 0) return 'You have no roads left.';
    if (!players[p].hand.covers(Costs.road)) return "You can't afford a road.";
    if (!canPlaceRoadAt(p, e)) return "You can't build a road there.";
    _pay(p, Costs.road);
    _putRoad(p, e, Costs.road);
    _updateLongestRoad();
    return null;
  }

  void _putRoad(int p, int e, ResourceSet? cost) {
    edgeOwner[e] = p;
    players[p].roadsLeft--;
    events.add(Built(p, PieceKind.road, cost?.copy() ?? ResourceSet()));
    if (isRivers && board.edges[e].hexes.any(board.riverHexes.contains)) _earnCoins(p, 1);
    if (isDuo && !isSetup) _neutralBuild(PieceKind.road);
    _explore(p, e);
  }

  /// After a free road or ship from Road Crew.
  void _afterFreePiece(int p) {
    roadBuildingLeft--;
    _updateLongestRoad();
    if (roadBuildingLeft == 0 || !_hasFreePieceSpot(p)) {
      roadBuildingLeft = 0;
      phase = _resumePhase;
    }
  }

  bool _hasFreePieceSpot(int p) =>
      (players[p].roadsLeft > 0 && legalRoadSpots(p).isNotEmpty) ||
      (isSeafarers && players[p].shipsLeft > 0 && legalShipSpots(p).isNotEmpty);

  String? _placeShip(int p, int e) {
    if (!isSeafarers) return 'Ships are only in Island Hopping.';
    if (e < 0 || e >= board.edges.length) return 'Invalid spot.';
    if (phase == Phase.setupRoad) {
      final err = _requireTurn(p, {Phase.setupRoad});
      if (err != null) return err;
      if (!legalShipSpots(p).contains(e)) return 'The ship must touch the settlement you just placed.';
      _putShip(p, e, null);
      setupStep++;
      _advanceSetup();
      return null;
    }
    if (phase == Phase.roadBuilding) {
      final err = _requireTurn(p, {Phase.roadBuilding});
      if (err != null) return err;
      if (players[p].shipsLeft == 0) return 'You have no ships left.';
      if (!canPlaceShipAt(p, e)) return "You can't put a ship there.";
      _putShip(p, e, null);
      _afterFreePiece(p);
      return null;
    }
    final err = _requireTurn(p, _buildPhases);
    if (err != null) return err;
    if (players[p].shipsLeft == 0) return 'You have no ships left.';
    if (!players[p].hand.covers(Costs.ship)) return "You can't afford a ship.";
    if (!canPlaceShipAt(p, e)) return "You can't put a ship there.";
    _pay(p, Costs.ship);
    _putShip(p, e, Costs.ship);
    _shipsBuiltThisTurn.add(e);
    _updateLongestRoad();
    return null;
  }

  void _putShip(int p, int e, ResourceSet? cost) {
    shipOwner[e] = p;
    players[p].shipsLeft--;
    events.add(Built(p, PieceKind.ship, cost?.copy() ?? ResourceSet()));
    _explore(p, e);
  }

  String? _moveShip(int p, int from, int to) {
    if (!isSeafarers) return 'Ships are only in Island Hopping.';
    final err = _requireTurn(p, {Phase.main});
    if (err != null) return err;
    if (from < 0 || from >= board.edges.length || to < 0 || to >= board.edges.length) return 'Invalid spot.';
    if (shipMovedThisTurn) return 'You can only move one ship per turn.';
    if (!movableShips(p).contains(from)) return "That ship can't move.";
    if (!shipDestinations(p, from).contains(to)) return "The ship can't go there.";
    shipOwner[from] = null;
    shipOwner[to] = p;
    shipMovedThisTurn = true;
    events.add(ShipMoved(p, from, to));
    _explore(p, to);
    _updateLongestRoad();
    return null;
  }

  void _advanceSetup() {
    final n = playerCount;
    lastSetupVertex = null;
    if (setupStep >= 2 * n) {
      currentPlayer = firstPlayer;
      turn = 1;
      phase = Phase.roll;
      events.add(TurnStarted(firstPlayer, 1));
    } else {
      currentPlayer = _seatFromFirst(setupStep < n ? setupStep : 2 * n - 1 - setupStep);
      phase = Phase.setupSettlement;
    }
  }

  String? _placeCity(int p, int v) {
    final err = _requireTurn(p, _buildPhases);
    if (err != null) return err;
    if (v < 0 || v >= board.vertices.length) return 'Invalid spot.';
    if (players[p].citiesLeft == 0) return 'You have no cities left.';
    if (!players[p].hand.covers(Costs.city)) return "You can't afford a city.";
    if (vertexOwner[v] != p || vertexBuilding[v] != Building.settlement) {
      return 'Cities must replace one of your settlements.';
    }
    _pay(p, Costs.city);
    vertexBuilding[v] = Building.city;
    players[p].citiesLeft--;
    players[p].settlementsLeft++;
    events.add(Built(p, PieceKind.city, Costs.city.copy()));
    if (isCaravans && phase == Phase.main) pendingCamels++;
    return null;
  }

  String? _buyDevCard(int p) {
    final err = _requireTurn(p, _buildPhases);
    if (err != null) return err;
    if (ck != null) return 'Strongholds has progress cards instead of development cards.';
    if (devDeck.isEmpty) return 'No development cards left.';
    if (!players[p].hand.covers(Costs.devCard)) return "You can't afford a development card.";
    _pay(p, Costs.devCard);
    players[p].newDevCards.add(devDeck.removeLast());
    events.add(DevCardBought(p));
    return null;
  }

  String? _checkCanPlay(int p, DevCard card) {
    final err = _requireTurn(p, {Phase.roll, Phase.main});
    if (err != null) return err;
    if (devCardPlayedThisTurn) return 'You can only play one development card per turn.';
    if (!players[p].devCards.contains(card)) {
      return players[p].newDevCards.contains(card)
          ? "You can't play a card on the turn you bought it."
          : "You don't have that card.";
    }
    return null;
  }

  void _consumeDevCard(int p, DevCard card) {
    players[p].devCards.remove(card);
    devCardPlayedThisTurn = true;
    events.add(DevCardPlayed(p, card));
  }

  String? _playKnight(int p) {
    final err = _checkCanPlay(p, DevCard.knight);
    if (err != null) return err;
    final resume = phase;
    _consumeDevCard(p, DevCard.knight);
    players[p].knightsPlayed++;
    _updateLargestArmy(p);
    _startRobber(resume);
    return null;
  }

  String? _playRoadBuilding(int p) {
    final err = _checkCanPlay(p, DevCard.roadBuilding);
    if (err != null) return err;
    if (!_hasFreePieceSpot(p)) {
      return isSeafarers ? 'There is nowhere to build a road or ship.' : 'There is nowhere to build a road.';
    }
    _resumePhase = phase;
    _consumeDevCard(p, DevCard.roadBuilding);
    final pieces = players[p].roadsLeft + (isSeafarers ? players[p].shipsLeft : 0);
    roadBuildingLeft = min(2, pieces);
    phase = Phase.roadBuilding;
    return null;
  }

  String? _playYearOfPlenty(int p, Resource a, Resource b) {
    final err = _checkCanPlay(p, DevCard.yearOfPlenty);
    if (err != null) return err;
    if (a.isCommodity || b.isCommodity) return 'Pick resources, not commodities.';
    final cards = ResourceSet.single(a)..[b] += 1;
    if (!bank.covers(cards)) return "The bank doesn't have those cards.";
    _consumeDevCard(p, DevCard.yearOfPlenty);
    bank.subtract(cards);
    players[p].hand.add(cards);
    events.add(YearOfPlentyTaken(p, cards));
    return null;
  }

  String? _playMonopoly(int p, Resource r) {
    final err = _checkCanPlay(p, DevCard.monopoly);
    if (err != null) return err;
    if (r.isCommodity) return 'Pick a resource, not a commodity.';
    _consumeDevCard(p, DevCard.monopoly);
    final taken = <int, int>{};
    for (final other in players) {
      if (other.id == p) continue;
      final n = other.hand[r];
      taken[other.id] = n;
      other.hand[r] = 0;
      players[p].hand[r] += n;
    }
    events.add(MonopolyTaken(p, r, taken));
    return null;
  }

  String? _bankTrade(int p, ResourceSet give, ResourceSet get) {
    final err = _requireTurn(p, {Phase.main});
    if (err != null) return err;
    if (give.hasNegative || get.hasNegative || give.isEmpty || get.isEmpty) return 'Invalid trade.';
    if (Resource.values.any((r) => give[r] > 0 && get[r] > 0)) {
      return "You can't trade a resource for itself.";
    }
    if (!players[p].hand.covers(give)) return "You don't have those cards.";
    if (!bank.covers(get)) return "The bank doesn't have those cards.";
    final ratios = tradeRatios(p);
    var lots = 0;
    for (final r in Resource.values) {
      if (give[r] % ratios[r]! != 0) return 'You must give ${ratios[r]} ${r.name} per card.';
      lots += give[r] ~/ ratios[r]!;
    }
    if (lots != get.total) return 'That trade gets you $lots card(s), not ${get.total}.';
    players[p].hand
      ..subtract(give)
      ..add(get);
    bank
      ..add(give)
      ..subtract(get);
    events.add(BankTraded(p, give.copy(), get.copy()));
    return null;
  }

  String? _proposeTrade(int p, ResourceSet give, ResourceSet want) {
    final err = _requireTurn(p, {Phase.main});
    if (err != null) return err;
    // Giving nothing is asking: "I need wheat". Others then make offers.
    if (give.hasNegative || want.hasNegative || want.isEmpty) {
      return 'Say which cards you want.';
    }
    if (Resource.values.any((r) => give[r] > 0 && want[r] > 0)) {
      return "You can't trade a resource for itself.";
    }
    if (!players[p].hand.covers(give)) return "You don't have those cards.";
    tradeOffer = TradeOffer(p, give.copy(), want.copy());
    events.add(TradeOffered(p, give.copy(), want.copy()));
    return null;
  }

  String? _respondToTrade(int p, bool accept) {
    final offer = tradeOffer;
    if (offer == null) return 'There is no trade offer.';
    if (p == offer.from) return "You can't answer your own offer.";
    if (accept && offer.isRequest) return 'They are asking: make them an offer instead.';
    if (accept && !players[p].hand.covers(offer.want)) return "You don't have the cards they want.";
    offer.responses[p] = accept;
    return null;
  }

  String? _confirmTrade(int p, int partner) {
    final offer = tradeOffer;
    if (offer == null) return 'There is no trade offer.';
    if (p != offer.from) return 'Only the player who made the offer can confirm it.';
    if (offer.responses[partner] != true) return "That player hasn't accepted.";
    if (!players[p].hand.covers(offer.give)) return "You don't have those cards anymore.";
    if (!players[partner].hand.covers(offer.want)) return "They don't have those cards anymore.";
    players[p].hand
      ..subtract(offer.give)
      ..add(offer.want);
    players[partner].hand
      ..subtract(offer.want)
      ..add(offer.give);
    events.add(PlayersTraded(p, partner, offer.give, offer.want));
    tradeOffer = null;
    return null;
  }

  String? _counterTrade(int p, ResourceSet give, ResourceSet want) {
    final offer = tradeOffer;
    if (offer == null) return 'There is no trade offer.';
    if (p == offer.from) return "You can't answer your own offer.";
    if (give.hasNegative || want.hasNegative || give.isEmpty || want.isEmpty) {
      return 'A trade needs cards on both sides.';
    }
    if (Resource.values.any((r) => give[r] > 0 && want[r] > 0)) {
      return "You can't trade a resource for itself.";
    }
    if (!players[p].hand.covers(give)) return "You don't have those cards.";
    offer.counters[p] = (give.copy(), want.copy());
    offer.responses.remove(p);
    events.add(TradeCountered(p, give.copy(), want.copy()));
    return null;
  }

  String? _takeCounter(int p, int partner) {
    final offer = tradeOffer;
    if (offer == null) return 'There is no trade offer.';
    if (p != offer.from) return 'Only the player who made the offer can take a counter-offer.';
    final counter = offer.counters[partner];
    if (counter == null) return "That player hasn't made a counter-offer.";
    final (theyGive, theyWant) = counter;
    if (!players[p].hand.covers(theyWant)) return "You don't have the cards they want.";
    if (!players[partner].hand.covers(theyGive)) return "They don't have those cards anymore.";
    players[p].hand
      ..subtract(theyWant)
      ..add(theyGive);
    players[partner].hand
      ..subtract(theyGive)
      ..add(theyWant);
    events.add(PlayersTraded(p, partner, theyWant, theyGive));
    tradeOffer = null;
    return null;
  }

  String? _cancelTrade(int p) {
    if (tradeOffer == null) return 'There is no trade offer.';
    if (p != tradeOffer!.from) return 'Only the player who made the offer can cancel it.';
    tradeOffer = null;
    return null;
  }

  String? _endTurn(int p) {
    final err = _requireTurn(p, _buildPhases);
    if (err != null) return err;
    if (isCaravans && phase == Phase.main && pendingCamels > 0) {
      if (camelsLeft > 0 && camelSpots().isNotEmpty) {
        _startCamelVote(p);
        return null;
      }
      pendingCamels = 0;
    }
    tradeOffer = null;
    coinBuysThisTurn = 0;
    lairAttackUsed = false;
    tokenActionUsed = false;
    tokensReplenished = false;
    final pl = players[p];
    pl.devCards.addAll(pl.newDevCards);
    pl.newDevCards.clear();
    _shipsBuiltThisTurn.clear();
    if (ck != null && phase == Phase.main) _knightsEndTurn();
    if (phase == Phase.main && hasSpecialBuild) {
      // Everyone else gets a bonus build, going round from the next player.
      specialBuildOwner = p;
      specialBuildersLeft = playerCount - 1;
      currentPlayer = _next(p);
      phase = Phase.specialBuild;
      events.add(SpecialBuildStarted(p));
      return null;
    }
    if (phase == Phase.specialBuild) {
      specialBuildersLeft--;
      if (specialBuildersLeft > 0) {
        currentPlayer = _next(currentPlayer);
        return null;
      }
      // The bonus builds are done: the turn after the owner's starts.
      currentPlayer = specialBuildOwner!;
      specialBuildOwner = null;
    }
    currentPlayer = _next(currentPlayer);
    turn++;
    hasRolled = false;
    devCardPlayedThisTurn = false;
    shipMovedThisTurn = false;
    _shipsBuiltThisTurn.clear();
    phase = Phase.roll;
    events.add(TurnStarted(currentPlayer, turn));
    return null;
  }

  void _pay(int p, ResourceSet cost) {
    players[p].hand.subtract(cost);
    bank.add(cost);
  }

  // ---------------------------------------------------------------------------
  // Awards and victory

  void _updateLongestRoad() {
    for (final pl in players) {
      pl.longestRoad = computeLongestRoad(pl.id);
    }
    // Duel: a neutral player can take Great Road too.
    final lengths = [
      ...players.map((p) => p.longestRoad),
      if (isDuo) for (final n in neutrals) computeLongestRoad(n),
    ];
    final prev = longestRoadHolder;
    int? next;
    if (prev != null &&
        lengths[prev] >= Rules.minLongestRoad &&
        lengths.every((l) => l <= lengths[prev])) {
      next = prev; // Ties keep the card with its current holder.
    } else {
      final best = lengths.reduce(max);
      if (best >= Rules.minLongestRoad) {
        final leaders = [for (var i = 0; i < lengths.length; i++) if (lengths[i] == best) i];
        next = leaders.length == 1 ? leaders.single : null;
      }
    }
    if (next != prev) {
      longestRoadHolder = next;
      events.add(AwardChanged(Award.longestRoad, next));
    }
  }

  /// The longest trade route of [p]: roads and ships, which only join each
  /// other at the player's own settlement or city.
  int computeLongestRoad(int p) {
    var best = 0;
    for (final v in board.vertices) {
      if (v.edges.any((e) => edgeOwner[e] == p || shipOwner[e] == p)) {
        best = max(best, _routeDfs(p, v.id, <int>{}, null));
      }
    }
    return best;
  }

  int _routeDfs(int p, int v, Set<int> used, bool? cameByShip) {
    var best = 0;
    for (final e in board.vertices[v].edges) {
      final road = edgeOwner[e] == p, ship = shipOwner[e] == p;
      if ((!road && !ship) || used.contains(e)) continue;
      if (cameByShip != null && cameByShip != ship && vertexOwner[v] != p) continue;
      final next = board.edges[e].other(v);
      final owner = vertexOwner[next];
      used.add(e);
      final blocked = (owner != null && owner != p) || _enemyKnight(p, next);
      // Camel Trails: a road beside a camel counts twice.
      final length = road && camels.containsKey(e) ? 2 : 1;
      best = max(best, length + (blocked ? 0 : _routeDfs(p, next, used, ship)));
      used.remove(e);
    }
    return best;
  }

  void _updateLargestArmy(int p) {
    final knights = players[p].knightsPlayed;
    if (knights < Rules.minLargestArmy || largestArmyHolder == p) return;
    final holder = largestArmyHolder;
    if (holder == null || knights > players[holder].knightsPlayed) {
      largestArmyHolder = p;
      events.add(AwardChanged(Award.largestArmy, p));
    }
  }

  /// Victory points. Others can only see the public total, without hidden
  /// victory point cards.
  int victoryPoints(int p, {bool includeHidden = true}) {
    final pl = players[p];
    var vp = pl.settlementsBuilt + 2 * pl.citiesBuilt;
    if (longestRoadHolder == p) vp += 2;
    if (largestArmyHolder == p) vp += 2;
    if (harbormasterHolder == p) vp += 2;
    vp += Rules.islandBonus * pl.islandsSettled.length;
    if (ck != null) vp += knightsVictoryPoints(p);
    if (isRivers) vp += riverPoints(p);
    if (isCaravans) vp += camelPoints(p);
    if (isBarbarianAttack) vp += barbarianPoints(p);
    if (isExplorers) vp += explorerPoints(p);
    if (includeHidden) vp += pl.hiddenVictoryPoints;
    return vp;
  }

  void _checkWinner() {
    // Points made in a bonus build only count once that player's turn comes.
    if (isSetup || phase == Phase.gameOver || phase == Phase.specialBuild) return;
    final vp = victoryPoints(currentPlayer);
    if (vp >= pointsNeeded(currentPlayer)) {
      winner = currentPlayer;
      phase = Phase.gameOver;
      tradeOffer = null;
      pendingGold.clear();
      events.add(GameWon(currentPlayer, vp));
    }
  }

  // ---------------------------------------------------------------------------
  // Queries for the UI

  /// The six sides of a hex, as edge ids.
  List<int> hexEdges(int hex) {
    final vs = board.hexes[hex].vertices;
    return [for (var i = 0; i < 6; i++) board.edgeBetween(vs[i], vs[(i + 1) % 6])!];
  }

  bool _edgeFree(int e) => edgeOwner[e] == null && shipOwner[e] == null;

  /// Ships can't be built or moved next to the pirate.
  bool _pirateBlocks(int e) => pirateHex != null && board.edges[e].hexes.contains(pirateHex);

  bool canPlaceSettlementAt(int p, int v, {bool setup = false}) {
    final vertex = board.vertices[v];
    if (!vertex.isLand || vertexOwner[v] != null || (ck?.knights.containsKey(v) ?? false)) return false;
    if (vertex.neighbors.any((n) => vertexOwner[n] != null)) return false;
    if (setup) {
      // Island Hopping games start on the home island.
      return !isSeafarers || vertex.hexes.any((h) => board.hexes[h].island == 0);
    }
    return vertex.edges.any((e) => edgeOwner[e] == p || shipOwner[e] == p);
  }

  /// Strongholds: another player's knight blocks roads like a town.
  bool _enemyKnight(int p, int v) {
    final k = ck?.knights[v];
    return k != null && k.owner != p;
  }

  bool canPlaceRoadAt(int p, int e) {
    final edge = board.edges[e];
    if (!edge.isRoadEdge || !_edgeFree(e) || board.bridgeSites.contains(e)) return false;
    for (final v in [edge.a, edge.b]) {
      final owner = vertexOwner[v];
      if (owner == p) return true;
      if (owner == null && !_enemyKnight(p, v) && board.vertices[v].edges.any((o) => o != e && edgeOwner[o] == p)) {
        return true;
      }
    }
    return false;
  }

  bool canPlaceShipAt(int p, int e) {
    if (!isSeafarers) return false;
    final edge = board.edges[e];
    if (!edge.isShipEdge || !_edgeFree(e) || _pirateBlocks(e)) return false;
    for (final v in [edge.a, edge.b]) {
      final owner = vertexOwner[v];
      if (owner == p) return true;
      if (owner == null && !_enemyKnight(p, v) && board.vertices[v].edges.any((o) => o != e && shipOwner[o] == p)) {
        return true;
      }
    }
    return false;
  }

  List<int> legalSettlementSpots(int p) {
    final setup = phase == Phase.setupSettlement;
    return [
      for (final v in board.vertices)
        if (canPlaceSettlementAt(p, v.id, setup: setup)) v.id,
    ];
  }

  List<int> legalRoadSpots(int p) {
    if (phase == Phase.setupRoad) {
      final v = lastSetupVertex;
      if (v == null) return [];
      return [
        for (final e in board.vertices[v].edges)
          if (_edgeFree(e) && board.edges[e].isRoadEdge && !board.bridgeSites.contains(e)) e,
      ];
    }
    return [for (final e in board.edges) if (canPlaceRoadAt(p, e.id)) e.id];
  }

  List<int> legalShipSpots(int p) {
    if (!isSeafarers) return [];
    if (phase == Phase.setupRoad) {
      final v = lastSetupVertex;
      if (v == null) return [];
      return [
        for (final e in board.vertices[v].edges)
          if (_edgeFree(e) && board.edges[e].isShipEdge && !_pirateBlocks(e)) e,
      ];
    }
    return [for (final e in board.edges) if (canPlaceShipAt(p, e.id)) e.id];
  }

  /// Ships [p] could move this turn: at the open end of a line, not built
  /// this turn and not next to the pirate.
  List<int> movableShips(int p) {
    if (!isSeafarers || phase != Phase.main || p != currentPlayer || shipMovedThisTurn) return [];
    return [
      for (var e = 0; e < shipOwner.length; e++)
        if (shipOwner[e] == p && !_shipsBuiltThisTurn.contains(e) && !_pirateBlocks(e) && _isOpenEnd(p, e)) e,
    ];
  }

  bool _isOpenEnd(int p, int e) {
    final edge = board.edges[e];
    for (final v in [edge.a, edge.b]) {
      if (vertexOwner[v] == p) continue;
      if (board.vertices[v].edges.any((o) => o != e && shipOwner[o] == p)) continue;
      return true;
    }
    return false;
  }

  /// Where the ship on [from] could sail to.
  List<int> shipDestinations(int p, int from) {
    if (shipOwner[from] != p) return [];
    shipOwner[from] = null;
    try {
      return [
        for (final e in board.edges)
          if (e.id != from && canPlaceShipAt(p, e.id)) e.id,
      ];
    } finally {
      shipOwner[from] = p;
    }
  }

  bool canMoveShip(int p) => movableShips(p).any((e) => shipDestinations(p, e).isNotEmpty);

  /// Land tiles the robber can go to, plus sea tiles for the pirate.
  List<int> legalRobberHexes() {
    final all = [
      for (final h in board.hexes)
        if (!fog.contains(h.id) &&
            (h.isLand ? h.id != robberHex && h.terrain != Terrain.oasis : (isSeafarers && pirateHex != null && h.id != pirateHex)))
          h.id,
    ];
    if (!settings.friendlyRobber) return all;
    // The friendly robber spares small players, unless that leaves nowhere.
    final kind = [for (final h in all) if (!board.hexes[h].isLand || !_robberSpares(h, currentPlayer)) h];
    return kind.any((h) => board.hexes[h].isLand) ? kind : all;
  }

  /// The best bank trade ratio for each resource.
  Map<Resource, int> tradeRatios(int p) {
    final ratios = {for (final r in Resource.values) r: 4};
    if (ck != null) _knightsRatios(p, ratios);
    for (var v = 0; v < vertexOwner.length; v++) {
      if (vertexOwner[v] != p) continue;
      final port = board.vertices[v].port;
      if (port == null) continue;
      if (port.resource == null) {
        for (final r in Resource.values) {
          ratios[r] = min(ratios[r]!, 3);
        }
      } else {
        ratios[port.resource!] = 2;
      }
    }
    return ratios;
  }

  bool canBuild(int p, PieceKind kind) {
    if (p != currentPlayer || !_buildPhases.contains(phase)) return false;
    final pl = players[p];
    if (!pl.hand.covers(Costs.of(kind))) return false;
    return switch (kind) {
      PieceKind.road => pl.roadsLeft > 0 && legalRoadSpots(p).isNotEmpty,
      PieceKind.settlement => pl.settlementsLeft > 0 && legalSettlementSpots(p).isNotEmpty,
      PieceKind.city => pl.citiesLeft > 0 && legalCitySpots(p).isNotEmpty,
      PieceKind.ship => isSeafarers && pl.shipsLeft > 0 && legalShipSpots(p).isNotEmpty,
      PieceKind.knight => ck != null && freeKnight(p, 1) && legalKnightSpots(p).isNotEmpty,
      PieceKind.cityWall => ck != null && wallSpots(p).isNotEmpty,
    };
  }

  List<int> legalCitySpots(int p) => [
        for (var v = 0; v < vertexOwner.length; v++)
          if (vertexOwner[v] == p && vertexBuilding[v] == Building.settlement) v,
      ];

  bool canBuyDevCard(int p) =>
      p == currentPlayer && _buildPhases.contains(phase) && devDeck.isNotEmpty && players[p].hand.covers(Costs.devCard);

  /// Why [p] can't play [card] right now, or null if they can.
  String? devCardBlockedReason(int p, DevCard card) {
    if (card == DevCard.victoryPoint) {
      return 'Victory point cards are never played. They count for you automatically and stay secret.';
    }
    if (phase == Phase.specialBuild && p == currentPlayer) {
      return 'During the bonus build you can only build and buy development cards. Play cards on your own turn.';
    }
    final err = _checkCanPlay(p, card);
    if (err != null) return err;
    if (card == DevCard.roadBuilding && !_hasFreePieceSpot(p)) return 'There is nowhere to build a road.';
    if (card == DevCard.yearOfPlenty && bank.total == 0) return 'The bank is out of cards.';
    return null;
  }

  bool canPlayDevCard(int p, DevCard card) {
    if (card == DevCard.victoryPoint || _checkCanPlay(p, card) != null) return false;
    return switch (card) {
      DevCard.roadBuilding => _hasFreePieceSpot(p),
      DevCard.yearOfPlenty => bank.total > 0,
      _ => true,
    };
  }
}
