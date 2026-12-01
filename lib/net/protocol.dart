import 'dart:convert';

import '../engine/actions.dart';
import '../engine/game.dart';
import '../engine/settings.dart';
import '../engine/types.dart';

/// Bumped whenever the messages change, so old and new app versions refuse
/// to play together instead of drifting out of sync.
const protocolVersion = 16;

/// How the phones keep one game in sync.
///
/// The host runs the real game. Every phone starts from the same seed, so the
/// board, the deck and every dice roll come out identical as long as each
/// phone applies the same actions in the same order. Clients send the actions
/// they want to take; the host checks them, and broadcasts the accepted ones
/// with a digest of the resulting state so a client notices if it ever differs.
sealed class Message {
  const Message();

  Map<String, Object?> toJson();

  String encode() => jsonEncode(toJson());

  static Message decode(String text) {
    final j = jsonDecode(text) as Map<String, Object?>;
    return switch (j['t']) {
      'hello' => Hello(
          j['name'] as String, j['token'] as String, j['v'] as int, j['ph'] as String?, j['fc'] as String?, j['fk'] as String?),
      'photo' => PlayerPhoto(j['name'] as String, j['ph'] as String?),
      'want' => WantAction(actionFromJson(j['a'] as Map<String, Object?>),
          player: j['p'] as int?,
          at: j['n'] as int?,
          digest: j['h'] as String?,
          waiting: (j['w'] as List?)?.cast<int>(),
          over: j['o'] == true),
      'resync' => const ResyncRequest(),
      'color' => PickColor(j['c'] as int),
      'hurry' => HurryUp(waiting: (j['w'] as List?)?.cast<int>()),
      'emote' => Emote(j['e'] as int),
      'chat' => Chat(j['m'] as String),
      'ph' => NewPhoto(j['ph'] as String?),
      'undo' => UndoRequest(at: j['n'] as int?),
      'addbot' => const AddBot(),
      'settings' => ChangeSettings(GameSettings.fromJson(j['set'] as Map<String, Object?>)),
      'rmbot' => RemoveBot(j['i'] as int),
      'go' => const BeginGame(),
      'end' => const EndForAll(),
      'away' => const Presence(away: true),
      'here' => const Presence(away: false),
      'keeper' => Keeper(j['on'] == true),
      'again' => RematchRequest(settings: j['set'] is Map ? GameSettings.fromJson(Map<String, Object?>.from(j['set'] as Map)) : null),
      'lobby' => Lobby(
          [for (final n in j['names'] as List) n as String],
          j['you'] as int,
          colors: [for (final c in j['colors'] as List) c as int],
          settings: GameSettings.fromJson(j['set'] as Map<String, Object?>),
          bots: [for (final b in j['bots'] as List? ?? const []) b as int],
          owner: j['owner'] as int?,
        ),
      'hurried' => Hurried(j['from'] as int, j['to'] as int),
      'emoted' => Emoted(j['from'] as int, j['e'] as int),
      'said' => Said(j['from'] as int, j['m'] as String),
      'start' => StartGame(
          seed: j['seed'] as int,
          settings: GameSettings.fromJson(j['set'] as Map<String, Object?>),
          names: [for (final n in j['names'] as List) n as String],
          colors: [for (final c in j['colors'] as List) c as int],
          you: j['you'] as int,
          tracker: j['tracker'] as bool,
          log: [for (final e in j['log'] as List) LoggedAction.fromJson(e as List)],
          bots: [for (final b in j['bots'] as List? ?? const []) b as int],
          chat: [
            for (final e in j['chat'] as List? ?? const [])
              if (e is List && e.length == 2 && e[0] is int && e[1] is String) (e[0] as int, e[1] as String),
          ],
        ),
      'did' => Applied(j['n'] as int, LoggedAction.fromJson(j['a'] as List), j['h'] as String),
      'err' => ErrorMessage(j['m'] as String),
      'refuse' => Refused(j['m'] as String),
      'bye' => HostLeft(paused: j['p'] as bool? ?? false),
      final t => throw FormatException('Unknown message type $t'),
    };
  }
}

// --- Client to host -----------------------------------------------------------

/// First message after connecting. [token] identifies the phone so it gets its
/// old seat back after a dropped connection.
class Hello extends Message {
  final String name, token;
  final int version;

  /// The player's picture: a tiny JPEG as base64, or null.
  final String? photo;

  /// Online games kept on the server: this player's friend code and its key,
  /// so the server can send them a notification when it's their turn.
  final String? friendCode, friendKey;
  const Hello(this.name, this.token, [this.version = protocolVersion, this.photo, this.friendCode, this.friendKey]);
  @override
  Map<String, Object?> toJson() => {
        't': 'hello',
        'name': name,
        'token': token,
        'v': version,
        if (photo != null) 'ph': photo,
        if (friendCode != null) 'fc': friendCode,
        if (friendKey != null) 'fk': friendKey,
      };
}

/// A player's picture, sent once to each phone. Both ways: the host passes
/// on every player's picture to everyone.
class PlayerPhoto extends Message {
  final String name;
  final String? photo;
  const PlayerPhoto(this.name, this.photo);
  @override
  Map<String, Object?> toJson() => {'t': 'photo', 'name': name, 'ph': photo};
}

class WantAction extends Message {
  final GameAction action;

  /// For a game kept on the server: whose move it is (a computer player's,
  /// or this phone's), the move number it should get, the game's digest
  /// after it, who has to act next, and whether it ended the game.
  final int? player, at;
  final String? digest;
  final List<int>? waiting;
  final bool over;

  /// Everyone's points (that all can see) and the round, after the move:
  /// for the list of your other games.
  final List<int>? points;
  final int? round;
  const WantAction(this.action, {this.player, this.at, this.digest, this.waiting, this.over = false, this.points, this.round});
  @override
  Map<String, Object?> toJson() => {
        't': 'want',
        'a': actionToJson(action),
        if (player != null) 'p': player,
        if (at != null) 'n': at,
        if (digest != null) 'h': digest,
        if (waiting != null) 'w': waiting,
        if (over) 'o': true,
        if (points != null) 'v': points,
        if (round != null) 'r': round,
      };
}

/// Online games kept on the server: the room's creator changes the game
/// settings in the lobby.
class ChangeSettings extends Message {
  final GameSettings settings;
  const ChangeSettings(this.settings);
  @override
  Map<String, Object?> toJson() => {'t': 'settings', 'set': settings.toJson()};
}

/// Online games kept on the server: the room's creator adds a computer player.
class AddBot extends Message {
  const AddBot();
  @override
  Map<String, Object?> toJson() => {'t': 'addbot'};
}

/// The room's creator takes out the computer player in seat [index].
class RemoveBot extends Message {
  final int index;
  const RemoveBot(this.index);
  @override
  Map<String, Object?> toJson() => {'t': 'rmbot', 'i': index};
}

/// The room's creator starts the game.
class BeginGame extends Message {
  const BeginGame();
  @override
  Map<String, Object?> toJson() => {'t': 'go'};
}

/// The room's creator ends the game for everyone.
class EndForAll extends Message {
  const EndForAll();
  @override
  Map<String, Object?> toJson() => {'t': 'end'};
}

/// The app went to the background ([away]) or came back: away players get a
/// notification when it's their turn.
class Presence extends Message {
  final bool away;
  const Presence({required this.away});
  @override
  Map<String, Object?> toJson() => {'t': away ? 'away' : 'here'};
}

/// The server picked this phone ([on]) to play the computer players.
class Keeper extends Message {
  final bool on;
  const Keeper(this.on);
  @override
  Map<String, Object?> toJson() => {'t': 'keeper', 'on': on};
}

/// Picks this phone's color in the lobby. The host ignores colors already taken.
class PickColor extends Message {
  final int color;
  const PickColor(this.color);
  @override
  Map<String, Object?> toJson() => {'t': 'color', 'c': color};
}

/// Asks the host to take back this phone's last move.
class UndoRequest extends Message {
  /// The number of moves this phone has: the server only takes back the
  /// move it means.
  final int? at;
  const UndoRequest({this.at});
  @override
  Map<String, Object?> toJson() => {'t': 'undo', if (at != null) 'n': at};
}

/// Nudges whoever's turn it is to hurry up. [waiting]: who the sender's
/// phone sees the game waiting for (the server knows nothing of the rules).
class HurryUp extends Message {
  final List<int>? waiting;
  const HurryUp({this.waiting});
  @override
  Map<String, Object?> toJson() => {'t': 'hurry', if (waiting != null) 'w': waiting};
}

/// A chat message from this player, for the host (or server) to pass on.
class Chat extends Message {
  final String text;
  const Chat(this.text);
  @override
  Map<String, Object?> toJson() => {'t': 'chat', 'm': text};
}

/// A player's picture changed during the game (a new house style rides
/// along with it): phone -> host or server, passed on as [PlayerPhoto].
class NewPhoto extends Message {
  final String? photo;
  const NewPhoto(this.photo);
  @override
  Map<String, Object?> toJson() => {'t': 'ph', 'ph': photo};
}

/// Player [from] said [text] in the game's chat.
class Said extends Message {
  final int from;
  final String text;
  const Said(this.from, this.text);
  @override
  Map<String, Object?> toJson() => {'t': 'said', 'from': from, 'm': text};
}

/// An emoji from this player, for the host to pass on to everyone.
class Emote extends Message {
  final int emoji;
  const Emote(this.emoji);
  @override
  Map<String, Object?> toJson() => {'t': 'emote', 'e': emoji};
}

/// Asks the host to resend the whole game, after a gap or a digest mismatch.
class ResyncRequest extends Message {
  const ResyncRequest();
  @override
  Map<String, Object?> toJson() => {'t': 'resync'};
}

// --- Host to client -----------------------------------------------------------

/// Who is in the lobby before the game starts, their colors (indexes into
/// the color choices) and the game settings the host picked.
class Lobby extends Message {
  final List<String> names;
  final int you;
  final List<int> colors;
  final GameSettings settings;

  /// Seats played by the computer, and (on the server) the room's creator.
  final List<int> bots;
  final int? owner;
  const Lobby(this.names, this.you,
      {required this.colors, this.settings = const GameSettings(), this.bots = const [], this.owner});
  @override
  Map<String, Object?> toJson() => {
        't': 'lobby',
        'names': names,
        'you': you,
        'colors': colors,
        'set': settings.toJson(),
        if (bots.isNotEmpty) 'bots': bots,
        if (owner != null) 'owner': owner,
      };
}

/// Player [from] told player [to] to hurry up.
class Hurried extends Message {
  final int from, to;
  const Hurried(this.from, this.to);
  @override
  Map<String, Object?> toJson() => {'t': 'hurried', 'from': from, 'to': to};
}

/// Player [from] sent an emoji.
class Emoted extends Message {
  final int from, emoji;
  const Emoted(this.from, this.emoji);
  @override
  Map<String, Object?> toJson() => {'t': 'emoted', 'from': from, 'e': emoji};
}

/// Everything a client needs to rebuild the game: sent when the game starts,
/// on reconnect and on resync.
class StartGame extends Message {
  final int seed;
  final GameSettings settings;
  final List<String> names;
  final List<int> colors;
  final int you;
  final bool tracker;
  final List<LoggedAction> log;

  /// Seats played by the computer (games kept on the server: a phone runs them).
  final List<int> bots;

  /// The game's chat so far (games kept on the server), oldest first.
  final List<(int, String)> chat;
  const StartGame({
    required this.seed,
    this.settings = const GameSettings(),
    required this.names,
    required this.colors,
    required this.you,
    required this.tracker,
    required this.log,
    this.bots = const [],
    this.chat = const [],
  });
  @override
  Map<String, Object?> toJson() => {
        't': 'start',
        'seed': seed,
        'set': settings.toJson(),
        'names': names,
        'colors': colors,
        'you': you,
        'tracker': tracker,
        'log': [for (final e in log) e.toJson()],
        if (bots.isNotEmpty) 'bots': bots,
      };
}

/// Action number [index] in the game was accepted. [digest] is the host's
/// state digest after applying it.
class Applied extends Message {
  final int index;
  final LoggedAction entry;
  final String digest;
  const Applied(this.index, this.entry, this.digest);
  @override
  Map<String, Object?> toJson() => {'t': 'did', 'n': index, 'a': entry.toJson(), 'h': digest};
}

/// The host rejected an action this client asked for.
class ErrorMessage extends Message {
  final String message;
  const ErrorMessage(this.message);
  @override
  Map<String, Object?> toJson() => {'t': 'err', 'm': message};
}

/// The host won't let this phone in (game full, already started, wrong version).
class Refused extends Message {
  final String message;
  const Refused(this.message);
  @override
  Map<String, Object?> toJson() => {'t': 'refuse', 'm': message};
}

/// A player asks the host for another game with the same people.
class RematchRequest extends Message {
  /// The room's creator can change the game for the next round (another
  /// map, islands, more points...); null: the same as before.
  final GameSettings? settings;
  const RematchRequest({this.settings});
  @override
  Map<String, Object?> toJson() => {'t': 'again', if (settings != null) 'set': settings!.toJson()};
}

/// The host stopped. If [paused], the game is saved on the host and phones
/// should wait for it to come back.
class HostLeft extends Message {
  final bool paused;
  const HostLeft({this.paused = false});
  @override
  Map<String, Object?> toJson() => {'t': 'bye', 'p': paused};
}

// --- Actions ------------------------------------------------------------------

class LoggedAction {
  final int player;
  final GameAction action;
  const LoggedAction(this.player, this.action);

  List<Object?> toJson() => [player, actionToJson(action)];

  factory LoggedAction.fromJson(List j) => LoggedAction(j[0] as int, actionFromJson(j[1] as Map<String, Object?>));
}

List<int> _set(ResourceSet s) => s.toList();
ResourceSet _readSet(Object? j) => ResourceSet([for (final v in j as List) v as int]);
Resource _res(Object? j) => Resource.values[j as int];

Map<String, Object?> actionToJson(GameAction a) => switch (a) {
      RollDice() => {'k': 'roll'},
      PlaceSettlement(:final vertex) => {'k': 'settle', 'v': vertex},
      PlaceRoad(:final edge) => {'k': 'road', 'e': edge},
      PlaceCity(:final vertex) => {'k': 'city', 'v': vertex},
      PlaceShip(:final edge) => {'k': 'ship', 'e': edge},
      MoveShip(:final from, :final to) => {'k': 'sail', 'f': from, 'e': to},
      PickGold(:final cards) => {'k': 'gold', 'c': _set(cards)},
      BuyDevCard() => {'k': 'buy'},
      PlayKnight() => {'k': 'knight'},
      PlayRoadBuilding() => {'k': 'roads'},
      PlayYearOfPlenty(:final first, :final second) => {'k': 'plenty', 'r': [first.index, second.index]},
      PlayMonopoly(:final resource) => {'k': 'mono', 'r': resource.index},
      DiscardCards(:final cards) => {'k': 'discard', 'c': _set(cards)},
      MoveRobber(:final hex) => {'k': 'robber', 'h': hex},
      StealFrom(:final victim) => {'k': 'steal', 'p': victim},
      BankTrade(:final give, :final get) => {'k': 'bank', 'g': _set(give), 'w': _set(get)},
      ProposeTrade(:final give, :final want) => {'k': 'offer', 'g': _set(give), 'w': _set(want)},
      RespondToTrade(:final accept) => {'k': 'answer', 'y': accept},
      ConfirmTrade(:final partner) => {'k': 'deal', 'p': partner},
      CounterTrade(:final give, :final want) => {'k': 'counter', 'g': _set(give), 'w': _set(want)},
      TakeCounter(:final partner) => {'k': 'take', 'p': partner},
      BuildBridge(:final edge) => {'k': 'bridge', 'e': edge},
      ForcedTrade(:final give) => {'k': 'forced', 'g': _set(give)},
      RobberToDesert() => {'k': 'desert'},
      ReplenishTokens() => {'k': 'tokens'},
      CamelBid(:final votes) => {'k': 'camelbid', 'c': _set(votes)},
      PlaceCamel(:final edge) => {'k': 'camel', 'e': edge},
      HireGuard(:final edge) => {'k': 'guard', 'e': edge},
      AttackLair(:final hex) => {'k': 'lair', 'h': hex},
      BuyWithCoins(:final resource) => {'k': 'coinbuy', 'r': resource.index},
      CancelTrade() => {'k': 'cancel'},
      EndTurn() => {'k': 'end'},
      BuildKnight(:final vertex) => {'k': 'knight+', 'v': vertex},
      ActivateKnight(:final vertex) => {'k': 'knight!', 'v': vertex},
      PromoteKnight(:final vertex) => {'k': 'knight^', 'v': vertex},
      MoveKnight(:final from, :final to) => {'k': 'knight>', 'f': from, 'v': to},
      ChaseRobber(:final knight) => {'k': 'chase', 'v': knight},
      RetreatKnight(:final vertex) => {'k': 'retreat', 'v': vertex},
      BuildCityWall(:final vertex) => {'k': 'wall', 'v': vertex},
      ImproveCity(:final track) => {'k': 'improve', 't': track.index},
      PlayProgress(:final card, :final targets, :final resources) => {
          'k': 'progress',
          'c': card.index,
          'n': targets,
          'r': [for (final r in resources) r.index],
        },
      DiscardProgress(:final card) => {'k': 'unprogress', 'c': card.index},
      PickProgressDeck(:final track) => {'k': 'deck', 't': track.index},
      GiveCards(:final cards) => {'k': 'give', 'c': _set(cards)},
      PillageCity(:final vertex) => {'k': 'pillage', 'v': vertex},
      PickKnight(:final vertex) => {'k': 'pick', 'v': vertex},
      SpendFish(:final use, :final target, :final resource) => {
          'k': 'fish',
          'u': use.index,
          'p': target,
          'r': resource?.index,
        },
      PassBoot(:final to) => {'k': 'boot', 'p': to},
    };

GameAction actionFromJson(Map<String, Object?> j) => switch (j['k']) {
      'roll' => const RollDice(),
      'settle' => PlaceSettlement(j['v'] as int),
      'road' => PlaceRoad(j['e'] as int),
      'city' => PlaceCity(j['v'] as int),
      'ship' => PlaceShip(j['e'] as int),
      'sail' => MoveShip(j['f'] as int, j['e'] as int),
      'gold' => PickGold(_readSet(j['c'])),
      'buy' => const BuyDevCard(),
      'knight' => const PlayKnight(),
      'roads' => const PlayRoadBuilding(),
      'plenty' => PlayYearOfPlenty(_res((j['r'] as List)[0]), _res((j['r'] as List)[1])),
      'mono' => PlayMonopoly(_res(j['r'])),
      'discard' => DiscardCards(_readSet(j['c'])),
      'robber' => MoveRobber(j['h'] as int),
      'steal' => StealFrom(j['p'] as int),
      'bank' => BankTrade(_readSet(j['g']), _readSet(j['w'])),
      'offer' => ProposeTrade(_readSet(j['g']), _readSet(j['w'])),
      'answer' => RespondToTrade(j['y'] as bool),
      'deal' => ConfirmTrade(j['p'] as int),
      'counter' => CounterTrade(_readSet(j['g']), _readSet(j['w'])),
      'take' => TakeCounter(j['p'] as int),
      'bridge' => BuildBridge(j['e'] as int),
      'forced' => ForcedTrade(_readSet(j['g'])),
      'desert' => const RobberToDesert(),
      'tokens' => const ReplenishTokens(),
      'camelbid' => CamelBid(_readSet(j['c'])),
      'camel' => PlaceCamel(j['e'] as int),
      'guard' => HireGuard(j['e'] as int),
      'lair' => AttackLair(j['h'] as int),
      'coinbuy' => BuyWithCoins(_res(j['r'])),
      'cancel' => const CancelTrade(),
      'end' => const EndTurn(),
      'knight+' => BuildKnight(j['v'] as int),
      'knight!' => ActivateKnight(j['v'] as int),
      'knight^' => PromoteKnight(j['v'] as int),
      'knight>' => MoveKnight(j['f'] as int, j['v'] as int),
      'chase' => ChaseRobber(j['v'] as int),
      'retreat' => RetreatKnight(j['v'] as int),
      'wall' => BuildCityWall(j['v'] as int),
      'improve' => ImproveCity(Track.values[j['t'] as int]),
      'progress' => PlayProgress(
          ProgressCard.values[j['c'] as int],
          targets: [for (final n in j['n'] as List) n as int],
          resources: [for (final r in j['r'] as List) _res(r)],
        ),
      'unprogress' => DiscardProgress(ProgressCard.values[j['c'] as int]),
      'deck' => PickProgressDeck(Track.values[j['t'] as int]),
      'give' => GiveCards(_readSet(j['c'])),
      'pillage' => PillageCity(j['v'] as int),
      'pick' => PickKnight(j['v'] as int),
      'fish' => SpendFish(
          FishUse.values[j['u'] as int],
          target: j['p'] as int,
          resource: j['r'] == null ? null : _res(j['r']),
        ),
      'boot' => PassBoot(j['p'] as int),
      final k => throw FormatException('Unknown action $k'),
    };

/// A short fingerprint of everything that matters in the game state. Two
/// phones with the same digest show the same game.
String gameDigest(Game g) {
  final parts = <Object?>[
    g.phase.index,
    g.settings.pointsToWin,
    g.settings.mode.index,
    g.settings.bigMap,
    g.firstPlayer,
    g.currentPlayer,
    g.pirateHex,
    g.shipMovedThisTurn,
    g.roadBuildingLeft,
    g.specialBuildOwner,
    g.specialBuildersLeft,
    for (final MapEntry(:key, :value) in g.pendingGold.entries) '$key:$value',
    g.turn,
    g.robberHex,
    g.lastRoll?.$1,
    g.lastRoll?.$2,
    g.devDeck.length,
    g.events.length,
    g.longestRoadHolder,
    g.largestArmyHolder,
    ...g.bank.toList(),
    for (final p in g.players) ...[
      ...p.hand.toList(),
      for (final c in p.devCards) c.index,
      -1,
      for (final c in p.newDevCards) c.index,
      p.knightsPlayed,
      p.shipsLeft,
      ...(p.islandsSettled.toList()..sort()),
    ],
    for (final o in g.vertexOwner) o,
    for (final b in g.vertexBuilding) b?.index,
    for (final o in g.edgeOwner) o,
    for (final o in g.shipOwner) o,
    g.settings.knights,
    g.settings.toJson().toString(),
    g.harbormasterHolder,
    g.diceDeck.length,
    g.fishBag.length,
    g.bootHolder,
    for (final f in g.fish) ...[...f, -1],
    ...g.coins,
    ...(g.bridges.toList()..sort()),
    g.wealthiestHolder,
    g.coinBuysThisTurn,
    ...g.tradeTokens,
    g.tokenActionUsed,
    g.tokensReplenished,
    for (final MapEntry(:key, :value) in (g.camels.entries.toList()..sort((a, b) => a.key - b.key))) '$key:$value',
    ...g.caravanFront,
    ...g.caravanEnded,
    g.camelsLeft,
    g.pendingCamels,
    ...g.camelVoters,
    for (final MapEntry(:key, :value) in g.camelBids.entries) '$key:$value',
    g.camelFinisher,
    g.camelPlacer,
    for (final MapEntry(:key, :value) in (g.barbarians.entries.toList()..sort((a, b) => a.key - b.key))) '$key:$value',
    for (final MapEntry(:key, :value) in (g.guards.entries.toList()..sort((a, b) => a.key - b.key))) '$key:$value',
    ...g.prisoners,
    ...(g.fog.toList()..sort()),
    for (final MapEntry(:key, :value) in (g.lairs.entries.toList()..sort((a, b) => a.key - b.key))) '$key:$value',
    ...g.lairsTaken,
    g.lairAttackUsed,
    ...?g.ck?.digestParts(),
    for (final h in g.board.hexes) h.number,
  ];
  // FNV-1a over the string form: stable across platforms, unlike hashCode.
  var h = 0x811c9dc5;
  for (final unit in parts.join(',').codeUnits) {
    h ^= unit;
    h = (h * 0x01000193) & 0xffffffff;
  }
  return h.toRadixString(16);
}
