import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../engine/actions.dart';
import '../engine/bot.dart';
import '../engine/card_tracker.dart';
import '../engine/events.dart';
import '../engine/game.dart';
import '../engine/settings.dart';
import '../engine/types.dart';
import '../engine/undo.dart';
import 'i18n.dart';
import 'palette.dart';
import 'social.dart';
import 'sounds.dart';

enum BuildMode {
  none, road, settlement, city, ship, moveShip,

  /// Strongholds.
  knight, activateKnight, promoteKnight, knightAction, wall,

  /// Picking spots on the board for a progress card.
  progress,

  /// Gold Rivers.
  bridge,

  /// Coastal Raids: a knight on a road. Into the Fog: a lair.
  guard, lair,
}

class PlayerSetup {
  final String name;
  final Color color;
  const PlayerSetup(this.name, this.color);
}

/// Duel: the neutral players' pieces, in grey and stone.
const _neutralColors = [Color(0xFF9E9E9E), Color(0xFF8D7B68)];

/// What the board should highlight and accept taps on.
class BoardTargets {
  final Set<int> vertices, edges, hexes;
  const BoardTargets({this.vertices = const {}, this.edges = const {}, this.hexes = const {}});
  static const none = BoardTargets();
}

/// A big announcement shown over the board for a moment.
sealed class Splash {
  const Splash();
}

/// Someone took Great Road or Mightiest Army.
class AwardSplash extends Splash {
  final Award award;
  final int player;
  const AwardSplash(this.award, this.player);
}

/// The robber stole a card. [resource] is set when this phone may see which
/// card it was (the thief and the victim, on their own phones).
class StealSplash extends Splash {
  final int thief, victim;
  final Resource? resource;
  const StealSplash(this.thief, this.victim, this.resource);
}

/// Island Hopping: someone's first settlement on a new island.
class IslandSplash extends Splash {
  final int player;
  const IslandSplash(this.player);
}

/// Something the player tried can't be done, and why.
class BlockedSplash extends Splash {
  final String title, reason;

  /// Cards still missing, when not affording it is the reason.
  final ResourceSet? missing;
  const BlockedSplash(this.title, this.reason, {this.missing});
}

/// Strongholds: the barbarians landed.
class BarbarianSplash extends Splash {
  final BarbarianAttack attack;

  /// Who got the Defender point, if anyone.
  final int? defender;
  const BarbarianSplash(this.attack, this.defender);
}

/// Strongholds: a metropolis was raised.
class MetropolisSplash extends Splash {
  final Track track;
  final int player;
  const MetropolisSplash(this.track, this.player);
}

/// Another player wants this phone's player to hurry up.
class HurrySplash extends Splash {
  final int from;
  const HurrySplash(this.from);
}

/// Called instead of applying an action directly when the game is played over
/// a connection. Returns an error, or null once the action is applied or sent.
typedef SubmitAction = String? Function(int player, GameAction action);

/// Holds the game and tracks UI-only state: build mode, whose hand is shown,
/// and the per-player card trackers.
///
/// On one device (pass and play) every seat is controlled here. On several
/// phones [localSeat] is this phone's player, and actions go through [submit].
enum EffectKind { build, robber, steal, points, hit, roadGlow }

/// One animation on the board.
class BoardEffect {
  final EffectKind kind;

  /// Whose piece or points, or -1.
  final int player;

  /// Who was robbed, for [EffectKind.steal].
  final int victim;

  /// Where: a corner, a side or a hex. Points without a place rise from
  /// the middle of the board.
  final int? vertex, edge, hex;

  /// Points won (or lost, below 0).
  final int amount;

  /// What was built: it drops onto the board (houses, cities, roads, ships).
  final PieceKind? piece;

  /// Where the robber (or pirate) hopped from.
  final int? fromHex;
  final DateTime start;
  final Duration length;

  /// The part of a build or robber effect spent falling or hopping in.
  static const landing = 0.35;

  BoardEffect(this.kind,
      {this.player = -1,
      this.victim = -1,
      this.vertex,
      this.edge,
      this.hex,
      this.piece,
      this.fromHex,
      this.amount = 0,
      Duration delay = Duration.zero,
      this.length = const Duration(milliseconds: 1000)})
      : start = DateTime.now().add(delay);

  /// How far along it is: below 0 before it starts, 1 or more once over.
  double progress(DateTime now) => now.difference(start).inMicroseconds / length.inMicroseconds;
  bool done(DateTime now) => progress(now) >= 1;
}

/// The emojis players can send, by index (only the index crosses Bluetooth).
const emojis = ['😀', '😂', '😎', '🥳', '😍', '🤔', '😱', '😢', '😡', '😴', '👍', '👏', '🙏', '🔥', '💩', '🤞'];

/// Dice tumbling over the board after a roll.
class DiceShow {
  final int player, d1, d2;
  final bool knights;
  final DateTime start = DateTime.now();
  DiceShow(this.player, this.d1, this.d2, {this.knights = false});

  /// When the dice come to rest.
  static const landsAfter = Duration(milliseconds: 1150);

  /// When what the roll did shows: numbers light up, the log line appears.
  static const resultsAfter = Duration(milliseconds: 1650);

  /// When cards start flying to the players who got them.
  static const cardsAfter = Duration(milliseconds: 2050);
  static const length = Duration(milliseconds: 2400);

  double elapsedMs(DateTime now) => now.difference(start).inMicroseconds / 1000;
  bool done(DateTime now) => now.difference(start) >= length;
}

/// One card flying to [player]: from a hex, from another player, or from
/// the bank in the middle. [resource] is null for a card only its owner sees.
class CardFlight {
  final int player;
  final Resource? resource;
  final int? hex, fromPlayer;

  /// Its place in a group of cards arriving together.
  final int index, of;
  final DateTime start;

  /// Cards going into the bank ([player] gives them) or coming out of it.
  final bool toBank, fromBank;

  CardFlight(this.player, this.resource,
      {this.hex,
      this.fromPlayer,
      this.toBank = false,
      this.fromBank = false,
      required this.index,
      required this.of,
      Duration delay = Duration.zero})
      : start = DateTime.now().add(delay + Duration(milliseconds: 80 * index));

  static const length = Duration(milliseconds: 1100);
  double progress(DateTime now) => now.difference(start).inMicroseconds / length.inMicroseconds;

  /// Stays a little after landing for the "+N" pop.
  bool done(DateTime now) => progress(now) >= 2.2;
}

/// A development (or progress) card: bought, it flies face down from the
/// bank to the buyer; played, it rises from the player, flips over in the
/// middle of the screen to show what it is, and fades.
class CardShow {
  final int player;

  /// Null while buying: the card stays a secret.
  final IconData? icon;
  final String? title;
  final Color color;
  final DateTime start;
  CardShow.bought(this.player, {this.color = Palette.devCard})
      : icon = null,
        title = null,
        start = DateTime.now();
  CardShow.played(this.player, IconData this.icon, String this.title, {this.color = Palette.devCard})
      : start = DateTime.now();

  bool get played => icon != null;
  Duration get length => played ? const Duration(milliseconds: 2600) : const Duration(milliseconds: 1300);
  double progress(DateTime now) => now.difference(start).inMicroseconds / length.inMicroseconds;
  bool done(DateTime now) => progress(now) >= 1;
}

/// A banner sweeping across the screen: "Kari's turn".
class TurnShow {
  final int player;
  final DateTime start = DateTime.now();
  TurnShow(this.player);
  static const length = Duration(milliseconds: 1700);
  double progress(DateTime now) => now.difference(start).inMicroseconds / length.inMicroseconds;
  bool done(DateTime now) => progress(now) >= 1;
}

/// An emoji floating up from a player's name.
/// Something that can be built where the player tapped.
class QuickBuild {
  final PieceKind kind;
  final GameAction action;
  final bool affordable;
  const QuickBuild(this.kind, this.action, this.affordable);
}

/// One chat message.
class ChatLine {
  final int from;
  final String text;
  final DateTime at;
  const ChatLine(this.from, this.text, this.at);
}

class EmoteShow {
  final int player, emoji;
  final DateTime start = DateTime.now();
  EmoteShow(this.player, this.emoji);

  static const length = Duration(milliseconds: 2600);
  double progress(DateTime now) => now.difference(start).inMicroseconds / length.inMicroseconds;
  bool done(DateTime now) => progress(now) >= 1;
}

/// What is on the board, to compare before and after a move.
class _Snapshot {
  final List<int?> owner, roads, ships;
  final List<Building?> building;

  /// Knights as owner * 10 + level, by corner.
  final Map<int, int> knights;
  final Set<int> walls;
  final List<int> points;
  final int robberHex;
  final int? pirateHex;

  _Snapshot(Game g)
      : owner = List.of(g.vertexOwner),
        building = List.of(g.vertexBuilding),
        roads = List.of(g.edgeOwner),
        ships = List.of(g.shipOwner),
        knights = {for (final e in g.ck?.knights.entries ?? const <MapEntry<int, KnightPiece>>[]) e.key: e.value.owner * 10 + e.value.level},
        walls = Set.of(g.ck?.walls ?? const <int>{}),
        points = [for (var p = 0; p < g.playerCount; p++) g.victoryPoints(p, includeHidden: false)],
        robberHex = g.robberHex,
        pirateHex = g.pirateHex;

  bool sameBoard(_Snapshot o) =>
      owner.length == o.owner.length && roads.length == o.roads.length && ships.length == o.ships.length;
}

class GameController extends ChangeNotifier {
  Game game;
  final List<Color> colors;
  final bool trackerEnabled;
  final bool hideHandsBetweenTurns;

  final int? localSeat;
  final SubmitAction? submit;

  /// The seed the game was built from. With [history] it rebuilds the game.
  final int seed;

  /// Every action applied on this device, in order. Pass and play only:
  /// it's what gets saved so the game can be continued later.
  final List<(int, GameAction)> history = [];

  /// Sends a "hurry up" to whoever's turn it is. Only on several phones.
  final VoidCallback? requestHurry;

  /// On several phones: sends this phone's emoji (an index into [emojis]).
  final void Function(int emoji)? requestEmote;

  /// On several phones: whether this phone's last move can be taken back,
  /// and asking the host to do it.
  final bool Function()? canUndoRemote;
  final VoidCallback? requestUndo;

  /// Connection trouble to show over the board, e.g. "Reconnecting...".
  String? notice;

  BuildMode mode = BuildMode.none;
  final Map<int, CardTracker> _trackers = {};
  int? _revealedFor;

  /// Bumped on every error so the UI can show a snackbar once per error.
  int errorSerial = 0;
  String? lastError;

  GameController({
    required List<PlayerSetup> players,
    required this.seed,
    this.trackerEnabled = true,
    this.hideHandsBetweenTurns = true,
    GameSettings settings = const GameSettings(),
    Set<int> bots = const {},
  })  : bots = {...bots},
        game = Game.create(playerNames: [for (final p in players) p.name], seed: seed, settings: settings),
        colors = [for (final p in players) p.color],
        localSeat = null,
        submit = null,
        requestHurry = null,
        requestEmote = null,
        canUndoRemote = null,
        requestUndo = null {
    _seenEvents = game.events.length;
    _snap = _Snapshot(game);
  }

  GameController.networked({
    required List<PlayerSetup> players,
    required this.seed,
    required int this.localSeat,
    required SubmitAction this.submit,
    this.requestHurry,
    this.requestEmote,
    this.canUndoRemote,
    this.requestUndo,
    GameSettings settings = const GameSettings(),
    this.trackerEnabled = true,
    Set<int> bots = const {},
  })  : bots = {...bots},
        game = Game.create(playerNames: [for (final p in players) p.name], seed: seed, settings: settings),
        colors = [for (final p in players) p.color],
        hideHandsBetweenTurns = false {
    _seenEvents = game.events.length;
    _snap = _Snapshot(game);
  }

  // --- Announcements --------------------------------------------------------

  /// Game events already turned into sounds and splashes.
  int _seenEvents = 0;
  final List<Splash> _splashes = [];

  /// The announcement on screen right now, if any.
  Splash? get splash => _splashes.firstOrNull;

  void dismissSplash() {
    if (_splashes.isEmpty) return;
    _splashes.removeAt(0);
    notifyListeners();
  }

  /// Turns new game events into sounds and big announcements.
  void _announce() {
    final events = game.events;
    final firstNew = _seenEvents;
    final before = _snap;
    _snap = _Snapshot(game);
    if (firstNew < events.length) {
      _animate(before, _snap, events.sublist(firstNew), firstNew);
      _scheduleArrivals();
    }
    for (; _seenEvents < events.length; _seenEvents++) {
      switch (events[_seenEvents]) {
        case DiceRolled():
          Sounds.instance.play(Sfx.dice);
        case Built():
          Sounds.instance.play(Sfx.build);
        case AwardChanged(:final award, :final player?):
          _splashes.add(AwardSplash(award, player));
          Sounds.instance.play(Sfx.fanfare);
        case final Stolen e:
          // On one shared device everyone is looking, so the card stays secret.
          final mine = isNetworked && e.visibleTo(localSeat!);
          _splashes.add(StealSplash(e.thief, e.victim, mine ? e.resource : null));
          Sounds.instance.play(Sfx.steal);
        case TurnStarted(:final player):
          if (isNetworked && player == localSeat) {
            Sounds.instance.play(Sfx.yourTurn);
            _buzz(Duration.zero, HapticFeedback.mediumImpact);
          }
        case IslandSettled(:final player):
          _splashes.add(IslandSplash(player));
          Sounds.instance.play(Sfx.fanfare);
        case final BarbarianAttack a:
          final next = _seenEvents + 1 < events.length ? events[_seenEvents + 1] : null;
          _splashes.add(BarbarianSplash(a, next is DefenderAwarded ? next.player : null));
          Sounds.instance.play(a.barbariansWon ? Sfx.steal : Sfx.fanfare);
        case MetropolisChanged(:final track, :final player):
          _splashes.add(MetropolisSplash(track, player));
          Sounds.instance.play(Sfx.fanfare);
        case ProgressDrawn(:final player, :final point?):
          showInfo(tr('${nameOf(player)} drew ${progressName(point)}: +1 victory point!', '${nameOf(player)} trakk ${progressName(point)}: +1 seierspoeng!'));
        case ProgressPlayed(:final player, :final card):
          if (!isNetworked || player != localSeat) showInfo(tr('${nameOf(player)} played ${progressName(card)}', '${nameOf(player)} spilte ${progressName(card)}'));
        case BarbariansAdvanced(:final position):
          if (position == Rules.barbarianDistance - 1) showInfo(tr('The barbarians are one step from landing!', 'Barbarene er ett steg fra å gå i land!'));
        case GameWon():
          Sounds.instance.play(Sfx.fanfare);
        default:
          break;
      }
    }
  }

  // --- Board animations ------------------------------------------------------

  /// The board as it was after the last announced move, to spot what's new.
  late _Snapshot _snap;

  /// Animations playing on the board: pieces being built, the robber
  /// landing, cards being stolen and points being won.
  final List<BoardEffect> effects = [];

  void _effect(BoardEffect e) {
    effects.add(e);
    if (effects.length > 24) effects.removeAt(0);
  }

  /// Drops animations that have finished.
  void pruneEffects() {
    final now = DateTime.now();
    effects.removeWhere((e) => e.done(now));
  }

  void _animate(_Snapshot was, _Snapshot now, List<GameEvent> fresh, int firstNewEvent) {
    if (!was.sameBoard(now)) return;
    // Where each player last built this move, so their points rise from it.
    final builtAt = <int, int>{};
    for (var v = 0; v < now.owner.length; v++) {
      final o = now.owner[v];
      if (o != null && (was.owner[v] != o || was.building[v] != now.building[v])) {
        _effect(BoardEffect(EffectKind.build,
            player: o,
            vertex: v,
            piece: now.building[v] == Building.city ? PieceKind.city : PieceKind.settlement,
            length: const Duration(milliseconds: 1400)));
        builtAt[o] = v;
      }
    }
    for (var e = 0; e < now.roads.length; e++) {
      final o = now.roads[e];
      if (o != null && was.roads[e] != o) {
        _effect(BoardEffect(EffectKind.build, player: o, edge: e, piece: PieceKind.road, length: const Duration(milliseconds: 1300)));
      }
    }
    for (var e = 0; e < now.ships.length; e++) {
      final o = now.ships[e];
      if (o != null && was.ships[e] != o) {
        _effect(BoardEffect(EffectKind.build, player: o, edge: e, piece: PieceKind.ship, length: const Duration(milliseconds: 1300)));
      }
    }
    for (final MapEntry(key: v, value: k) in now.knights.entries) {
      if (was.knights[v] != k) {
        _effect(BoardEffect(EffectKind.build, player: k ~/ 10, vertex: v));
        builtAt[k ~/ 10] = v;
      }
    }
    for (final v in now.walls.difference(was.walls)) {
      final o = now.owner[v] ?? -1;
      _effect(BoardEffect(EffectKind.build, player: o, vertex: v));
      if (o >= 0) builtAt[o] = v;
    }

    int? robberHex;
    // Cards wait for the dice to land before they fly.
    var cardsAt = Duration.zero;
    for (final e in fresh) {
      switch (e) {
        case DiceRolled(:final player, :final d1, :final d2):
          diceShow = DiceShow(player, d1, d2, knights: game.isKnights);
          _buzz(DiceShow.landsAfter, HapticFeedback.mediumImpact);
          cardsAt = DiceShow.cardsAfter;
          _holdLogFrom(firstNewEvent + fresh.indexOf(e));
          // The number tokens the dice hit light up once they land; one
          // under the robber shakes and stays dark.
          for (final h in game.board.hexes) {
            if (h.number != d1 + d2) continue;
            _effect(BoardEffect(EffectKind.hit,
                hex: h.id,
                amount: h.id == game.robberHex ? 1 : 0,
                delay: DiceShow.resultsAfter,
                length: const Duration(milliseconds: 1400)));
          }
        case Produced(:final gains, :final startingResources):
          final roll = game.lastRoll;
          final total = roll == null || startingResources ? null : roll.$1 + roll.$2;
          for (final MapEntry(key: p, value: set) in gains.entries) {
            _flyCards(p, set, cardsAt, sourceHex: (r) => _sourceHex(p, r, total));
          }
        case GoldTaken(:final player, :final cards):
          _flyCards(player, cards, cardsAt, fromBank: true);
        case YearOfPlentyTaken(:final player, :final cards):
          _flyCards(player, cards, cardsAt, fromBank: true);
        case DevCardBought(:final player):
          cardShows.add(CardShow.bought(player));
        case DevCardPlayed(:final player, :final card):
          cardShows.add(CardShow.played(player, GameIcons.devCard(card), devCardName(card)));
        case ProgressPlayed(:final player, :final card):
          cardShows.add(CardShow.played(player, GameIcons.progress(card), progressName(card),
              color: Palette.track(card.track)));
        case ProgressDrawn(:final player, :final track):
          cardShows.add(CardShow.bought(player, color: Palette.track(track)));
        case BankTraded(:final player, :final gave, :final got):
          // The cards go into the bank, then what was picked comes back.
          _flyCards(player, gave, cardsAt, toBank: true);
          _flyCards(player, got, cardsAt + const Duration(milliseconds: 700), fromBank: true);
        case MonopolyTaken(:final player, :final resource, :final takenFrom):
          for (final MapEntry(key: from, value: n) in takenFrom.entries) {
            if (n > 0) _flyCards(player, ResourceSet.single(resource, n), cardsAt, fromPlayer: from);
          }
        case PlayersTraded(:final from, :final to, :final fromGave, :final toGave):
          _flyCards(to, fromGave, cardsAt, fromPlayer: from);
          _flyCards(from, toGave, cardsAt, fromPlayer: to);
        case RobberMoved(:final hex, :final player, :final pirate):
          robberHex = hex;
          final from = pirate ? was.pirateHex : was.robberHex;
          _effect(BoardEffect(EffectKind.robber,
              player: player,
              hex: hex,
              fromHex: from != null && from >= 0 && from != hex ? from : null,
              amount: pirate ? 1 : 0,
              length: const Duration(milliseconds: 1800)));
        case AwardChanged(award: Award.longestRoad, :final player?):
          _effect(BoardEffect(EffectKind.roadGlow, player: player, length: const Duration(milliseconds: 2800)));
        case TurnStarted(:final player):
          // (No "Your turn!" banner across the screen: the glowing Roll
          // button and the player's ring say whose turn it is.)
          if (!game.isSetup) pointsHistory.add(List.of(now.points));
        case GameWon(:final player):
          victoryAt = DateTime.now();
          victor = player;
          // Someone on this phone won (not a bot): a happy moment to ask for a rating later.
          if (!isBot(player) && (!isNetworked || player == localSeat)) Social.noteWin();
          pointsHistory.add([for (var p = 0; p < game.playerCount; p++) game.victoryPoints(p)]);
        case final Stolen st:
          final thief = st.thief, victim = st.victim;
          if (isNetworked && victim == localSeat) _buzz(Duration.zero, HapticFeedback.heavyImpact);
          // The card goes from the victim to the thief; only they see which it is.
          final seen = isNetworked && st.visibleTo(localSeat!);
          flights.add(CardFlight(thief, seen ? st.resource : null,
              fromPlayer: victim, index: 0, of: 1, delay: cardsAt + const Duration(milliseconds: 700)));
          final hex = robberHex ?? (game.robberHex >= 0 ? game.robberHex : null);
          if (hex != null) {
            _effect(BoardEffect(EffectKind.steal,
                player: thief,
                victim: victim,
                hex: hex,
                delay: Duration(milliseconds: robberHex != null ? 500 : 0),
                length: const Duration(milliseconds: 1400)));
          }
        default:
          break;
      }
    }

    for (var p = 0; p < now.points.length && p < was.points.length; p++) {
      final gained = now.points[p] - was.points[p];
      if (gained == 0) continue;
      _effect(BoardEffect(EffectKind.points,
          player: p,
          vertex: builtAt[p],
          amount: gained,
          delay: const Duration(milliseconds: 600),
          length: const Duration(milliseconds: 1900)));
    }
  }

  // --- Dice, flying cards and emojis -----------------------------------------

  /// The dice tumbling over the board after the latest roll.
  DiceShow? diceShow;

  /// Cards flying to the players who got them.
  final List<CardFlight> flights = [];

  /// Emojis players sent, floating up from their names.
  final List<EmoteShow> emotes = [];

  /// Development and progress cards being bought or played.
  final List<CardShow> cardShows = [];

  /// The banner sweeping across when a new turn starts.
  TurnShow? turnShow;

  /// Badges this phone's player earned in this game (ids), shown at the end.
  List<String> earnedBadges = const [];

  /// Set once the finished game has been added to the player's record.
  bool recorded = false;

  /// Everyone's points at the start of each turn, for the chart at the end.
  final List<List<int>> pointsHistory = [];

  /// When the game was won, and by whom: fireworks.
  DateTime? victoryAt;
  int? victor;

  /// The log hides a roll's results until the dice have landed: events from
  /// this index on stay hidden until [_logHeldUntil].
  int? _logHeldFrom;
  DateTime? _logHeldUntil;
  Timer? _logTimer;

  void _holdLogFrom(int index) {
    _logHeldFrom = index;
    _logHeldUntil = DateTime.now().add(DiceShow.resultsAfter);
    _logTimer?.cancel();
    _logTimer = Timer(DiceShow.resultsAfter, () {
      _logHeldFrom = null;
      if (!_disposed) notifyListeners();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _botTimer?.cancel();
    _logTimer?.cancel();
    super.dispose();
  }

  /// [p]'s hand as it should look right now: cards still flying to them
  /// aren't in it yet, so the hand grows as each card lands.
  ResourceSet shownHand(int p) {
    final hand = game.players[p].hand;
    final now = DateTime.now();
    final pending = ResourceSet();
    for (final f in flights) {
      final r = f.resource;
      if (f.player == p && !f.toBank && r != null && f.progress(now) < 1) pending[r]++;
    }
    if (pending.total == 0) return hand;
    final out = ResourceSet();
    for (final r in Resource.values) {
      out[r] = max(0, hand[r] - pending[r]);
    }
    return out;
  }

  /// Whether any cards are still on their way somewhere.
  bool get cardsFlying {
    final now = DateTime.now();
    return flights.any((f) => f.progress(now) < 1);
  }

  /// How many cards [p] has, not counting ones still flying to them.
  int shownCardCount(int p) {
    final now = DateTime.now();
    final pending = flights.where((f) => f.player == p && !f.toBank && f.progress(now) < 1).length;
    return max(0, game.players[p].hand.total - pending);
  }

  /// Redraws hands and counts as cards land.
  final Set<int> _arrivalTicks = {};
  void _scheduleArrivals() {
    final now = DateTime.now();
    for (final f in flights) {
      final at = f.start.add(CardFlight.length);
      final wait = at.difference(now);
      if (wait.isNegative) continue;
      final key = at.millisecondsSinceEpoch ~/ 60;
      if (!_arrivalTicks.add(key)) continue;
      final mine = f.player == viewer && !f.toBank;
      Timer(wait + const Duration(milliseconds: 20), () {
        _arrivalTicks.remove(key);
        if (_disposed) return;
        if (mine) HapticFeedback.lightImpact().catchError((_) {});
        notifyListeners();
      });
    }
  }

  bool _disposed = false;

  /// A little buzz of the phone, after [wait].
  void _buzz(Duration wait, Future<void> Function() buzz) {
    if (wait == Duration.zero) {
      buzz().catchError((_) {});
      return;
    }
    Timer(wait, () {
      if (!_disposed) buzz().catchError((_) {});
    });
  }

  /// How many of the game's events the log shows right now.
  int get shownEvents {
    final from = _logHeldFrom, until = _logHeldUntil;
    final all = game.events.length;
    if (from == null || until == null || DateTime.now().isAfter(until) || from > all) return all;
    return from;
  }

  /// Where hex [id] is on screen, set by the board.
  Offset? Function(int hex)? hexOnScreen;

  void pruneFlights() {
    final now = DateTime.now();
    flights.removeWhere((f) => f.done(now));
    emotes.removeWhere((e) => e.done(now));
    cardShows.removeWhere((e) => e.done(now));
  }

  void _flyCards(int player, ResourceSet cards, Duration after,
      {int? Function(Resource r)? sourceHex, int? fromPlayer, bool toBank = false, bool fromBank = false}) {
    final list = [for (final r in Resource.values) for (var i = 0; i < cards[r]; i++) r];
    for (var i = 0; i < list.length; i++) {
      flights.add(CardFlight(player, list[i],
          hex: sourceHex?.call(list[i]),
          fromPlayer: fromPlayer,
          toBank: toBank,
          fromBank: fromBank,
          index: i,
          of: list.length,
          delay: after));
    }
    if (flights.length > 60) flights.removeRange(0, flights.length - 60);
  }

  /// A hex next to [p]'s buildings that gives [r] (on [roll], if given).
  int? _sourceHex(int p, Resource r, int? roll) {
    int? fallback;
    for (final h in game.board.hexes) {
      final gives = h.terrain.resource == r ||
          switch (h.terrain) {
            Terrain.forest => r == Resource.paper,
            Terrain.pasture => r == Resource.cloth,
            Terrain.mountains => r == Resource.coin,
            _ => false,
          };
      if (!gives || !h.vertices.any((v) => game.vertexOwner[v] == p)) continue;
      if (roll == null || (h.number == roll && h.id != game.robberHex)) return h.id;
      fallback ??= h.id;
    }
    return fallback;
  }

  /// Sends an emoji from the player using this phone.
  void emote(int emoji) {
    if (emoji < 0 || emoji >= emojis.length) return;
    if (requestEmote != null) {
      requestEmote!(emoji);
    } else {
      onEmote(viewer, emoji);
    }
  }

  /// Player [from] sent an emoji.
  void onEmote(int from, int emoji) {
    if (from < 0 || from >= game.playerCount || emoji < 0 || emoji >= emojis.length) return;
    emotes.add(EmoteShow(from, emoji));
    if (emotes.length > 12) emotes.removeAt(0);
    notifyListeners();
  }

  // --- Chat ----------------------------------------------------------------

  /// On several phones: sends a chat message (set by the session).
  void Function(String text)? requestChat;

  /// Whether this game has chat (games played on several phones).
  bool get hasChat => requestChat != null;

  /// The game's chat, oldest first.
  final List<ChatLine> chat = [];

  /// Messages from others not yet seen (the chat is closed).
  int unreadChat = 0;

  /// Whether the chat is open on this phone (new messages count as read).
  bool chatOpen = false;

  /// The newest message from someone else, for a moment over the board.
  ChatLine? get chatPopup {
    final last = chat.lastOrNull;
    if (last == null || chatOpen || last.from == localSeat) return null;
    return DateTime.now().difference(last.at) < const Duration(seconds: 5) ? last : null;
  }

  static const chatLength = 200;

  void sendChat(String text) {
    final t = text.trim();
    if (t.isEmpty || requestChat == null) return;
    requestChat!(t.length > chatLength ? t.substring(0, chatLength) : t);
  }

  /// Player [from] said [text].
  void onChat(int from, String text) {
    if (from < 0 || from >= game.playerCount) return;
    final t = text.trim();
    if (t.isEmpty) return;
    chat.add(ChatLine(from, t.length > chatLength ? t.substring(0, chatLength) : t, DateTime.now()));
    if (chat.length > 200) chat.removeAt(0);
    if (from != localSeat) {
      if (!chatOpen) unreadChat++;
      Sounds.instance.play(Sfx.build);
      // Clears the pop-up over the board once it has been shown.
      Timer(const Duration(seconds: 5, milliseconds: 100), notifyListeners);
    }
    notifyListeners();
  }

  void openChat(bool open) {
    chatOpen = open;
    if (open) unreadChat = 0;
    notifyListeners();
  }

  // --- Hurry up -------------------------------------------------------------

  DateTime? _lastHurry;
  static const hurryCooldown = Duration(seconds: 15);

  /// Whether this phone can tell the current player to hurry up.
  bool get canHurry =>
      requestHurry != null && game.phase != Phase.gameOver && !controls(game.currentPlayer);

  void hurry() {
    if (!canHurry) return;
    final last = _lastHurry;
    if (last != null && DateTime.now().difference(last) < hurryCooldown) {
      showInfo(tr('Give ${nameOf(game.currentPlayer)} a moment before hurrying again.', 'Gi ${nameOf(game.currentPlayer)} litt tid før du maser igjen.'));
      return;
    }
    _lastHurry = DateTime.now();
    requestHurry!();
    showInfo(tr('You told ${nameOf(game.currentPlayer)} to hurry up!', 'Du ba ${nameOf(game.currentPlayer)} skynde seg!'));
  }

  /// Player [from] told player [to] to hurry up.
  void onHurried(int from, int to) {
    if (to == localSeat) {
      _splashes.add(HurrySplash(from));
      Sounds.instance.play(Sfx.hurry);
      notifyListeners();
    } else if (from != localSeat) {
      showInfo(tr('${nameOf(from)} told ${nameOf(to)} to hurry up!', '${nameOf(from)} ba ${nameOf(to)} skynde seg!'));
    }
  }

  bool get isNetworked => localSeat != null;

  /// Whether this device may act for [player].
  bool controls(int player) => !bots.contains(player) && (localSeat == null || localSeat == player);

  // --- Computer players --------------------------------------------------------

  /// Seats played by the computer on this device (pass and play, or the host).
  final Set<int> bots;

  /// How well the computer players play on this phone (chosen on the home
  /// screen; the phone that runs the bots decides).
  static BotLevel botLevel = BotLevel.medium;
  bool isBot(int p) => bots.contains(p);

  /// Whether this phone moves for the computer players. In a game kept on
  /// the server every phone knows the bots, but only one plays them.
  bool _runBots = true;
  bool get runBots => _runBots;
  set runBots(bool on) {
    if (_runBots == on) return;
    _runBots = on;
    if (on) _scheduleBot();
  }

  final _botRng = Random();
  Timer? _botTimer;
  TradeOffer? _seenOffer;
  DateTime _offerSince = DateTime.now();
  int _botFailures = 0;

  @override
  void notifyListeners() {
    super.notifyListeners();
    _scheduleBot();
  }

  /// Who the computer has to move for next, and the moves to try.
  (int, List<GameAction>)? _botJob() {
    if (!_runBots || bots.isEmpty || startingRoll != null || game.phase == Phase.gameOver) return null;
    final offer = game.tradeOffer;
    if (!identical(offer, _seenOffer)) {
      _seenOffer = offer;
      _offerSince = DateTime.now();
    }
    if (offer != null) {
      for (final b in bots) {
        final answer = botTradeAnswer(game, b, level: botLevel);
        if (answer != null) return (b, [answer, const RespondToTrade(false)]);
      }
    }
    // Everyone owing cards can answer at once; bots don't wait for people.
    if (game.phase == Phase.discard || game.phase == Phase.goldPick) {
      final owing = game.phase == Phase.discard ? game.pendingDiscards.keys : game.pendingGold.keys;
      for (final b in owing) {
        if (bots.contains(b)) return (b, botMoves(game, b, _botRng, level: botLevel));
      }
      return null;
    }
    final p = actorNow(game);
    if (p == null || !bots.contains(p)) return null;
    return (p, botMoves(game, p, _botRng, offerAge: DateTime.now().difference(_offerSince), level: botLevel));
  }

  void _scheduleBot() {
    if (_disposed || bots.isEmpty || (_botTimer?.isActive ?? false)) return;
    final job = _botJob();
    if (job == null) return;
    // Bots take a moment to think, like a person would, and let the dice
    // finish rolling before they go on.
    var wait = job.$2.isEmpty ? const Duration(milliseconds: 850) : _thinkTime(job.$2.first);
    final d = diceShow;
    if (d != null && !d.done(DateTime.now())) {
      final left = DiceShow.length - DateTime.now().difference(d.start);
      if (left > wait) wait = left;
    }
    _botTimer = Timer(wait, _botStep);
  }

  final _thinkRng = Random();

  /// How long a bot "thinks" before [a]: a bit longer for choices that
  /// take a person longer (where to build, where to put the robber), and
  /// never exactly the same twice.
  Duration _thinkTime(GameAction a) {
    final (lo, hi) = switch (a) {
      RollDice() => (1400, 2800),
      PlaceSettlement() || PlaceCity() when game.phase != Phase.main => (2000, 3400),
      PlaceSettlement() || PlaceCity() || PlaceRoad() || PlaceShip() || MoveShip() => (1300, 2400),
      MoveRobber() || DiscardCards() => (1800, 3200),
      StealFrom() => (1000, 1800),
      BankTrade() || ProposeTrade() || CounterTrade() => (1500, 2600),
      RespondToTrade() || ConfirmTrade() || TakeCounter() => (1200, 2800),
      BuyDevCard() || PlayKnight() || PlayRoadBuilding() || PlayYearOfPlenty() || PlayMonopoly() => (1200, 2200),
      EndTurn() => (900, 1700),
      _ => (1000, 1800),
    };
    return Duration(milliseconds: lo + _thinkRng.nextInt(hi - lo));
  }

  void _botStep() {
    if (_disposed) return;
    final job = _botJob();
    if (job == null) return;
    final (p, moves) = job;
    if (moves.isEmpty) {
      // Waiting on others (answers to its trade offer): look again soon.
      _botTimer = Timer(const Duration(seconds: 1), _botStep);
      return;
    }
    for (final a in moves) {
      final error = submit != null ? submit!(p, a) : game.apply(p, a);
      if (error == null) {
        if (submit == null) history.add((p, a));
        _botFailures = 0;
        _announce();
        notifyListeners();
        return;
      }
    }
    // Nothing it tried was allowed: end the turn rather than stall.
    if (++_botFailures < 4 && actorNow(game) == p && (game.phase == Phase.main || game.phase == Phase.specialBuild)) {
      final error = submit != null ? submit!(p, const EndTurn()) : game.apply(p, const EndTurn());
      if (error == null && submit == null) history.add((p, const EndTurn()));
      _announce();
    }
    if (_botFailures < 4) notifyListeners();
  }

  /// Whether the player whose turn it is can use this device right now.
  bool get myTurn => !needsHandoff && controls(game.currentPlayer);

  /// The player whose hand is on screen right now.
  int get viewer {
    if (localSeat != null) return localSeat!;
    int raw;
    if (game.phase == Phase.discard && game.pendingDiscards.isNotEmpty) {
      raw = game.pendingDiscards.keys.firstWhere((p) => !bots.contains(p), orElse: () => game.pendingDiscards.keys.first);
    } else if (game.phase == Phase.goldPick && game.pendingGold.isNotEmpty) {
      raw = game.pendingGold.keys.firstWhere((p) => !bots.contains(p), orElse: () => game.pendingGold.keys.first);
    } else {
      raw = chooser ?? game.currentPlayer;
    }
    // While the computer plays, the screen stays with the last person.
    if (bots.contains(raw)) {
      return _lastHuman ?? [for (var p = 0; p < game.playerCount; p++) p].firstWhere((p) => !bots.contains(p), orElse: () => 0);
    }
    return _lastHuman = raw;
  }

  int? _lastHuman;

  /// Strongholds: who has to choose something right now, when that
  /// isn't simply the player whose turn it is.
  int? get chooser {
    if (game.phase == Phase.camelVote) return game.camelVoters.firstOrNull;
    if (game.phase == Phase.camelPlace) return game.camelPlacer;
    final k = game.ck;
    if (k == null) return null;
    return switch (game.phase) {
      Phase.pillage => k.pendingPillage.firstOrNull,
      Phase.pickProgress => k.pendingPicks.firstOrNull,
      Phase.progressDiscard => k.pendingProgressDiscard.firstOrNull,
      Phase.retreat => k.retreating?.owner,
      Phase.deserter => game.deserterChooser,
      Phase.giveCards => k.pendingGives.keys.firstOrNull,
      _ => null,
    };
  }

  bool get needsHandoff =>
      localSeat == null &&
      hideHandsBetweenTurns && game.phase != Phase.gameOver && _revealedFor != viewer;

  bool _startRollSeen = false;

  /// The dice roll that picked the first player, shown once before setup.
  StartingRoll? get startingRoll {
    if (_startRollSeen || game.setupStep > 0 || game.phase != Phase.setupSettlement) return null;
    return game.events.whereType<StartingRoll>().firstOrNull;
  }

  void dismissStartingRoll() {
    _startRollSeen = true;
    notifyListeners();
  }

  void reveal() {
    _revealedFor = viewer;
    notifyListeners();
  }

  Color colorOf(int p) => pieceColors[p];

  /// Everyone's colors, then the neutral players' (Duel).
  List<Color> get pieceColors => [...colors, ..._neutralColors];
  String nameOf(int p) => p < game.playerCount ? game.players[p].name : tr('Neutral', 'Nøytral');

  CardTracker tracker(int forViewer) =>
      _trackers.putIfAbsent(forViewer, () => CardTracker(game.playerCount, forViewer))..sync(game.events);

  String? act(int player, GameAction action) {
    final error = !controls(player)
        ? tr('Wait for your turn.', 'Vent på din tur.')
        : submit != null
            ? submit!(player, action)
            : game.apply(player, action);
    if (error == null && submit == null) history.add((player, action));
    if (error != null) {
      showError(error);
    } else {
      mode = BuildMode.none;
      _announce();
    }
    notifyListeners();
    return error;
  }

  // --- Undo -----------------------------------------------------------------

  /// Whether the player on this device can take back their last move.
  bool get canUndo {
    if (isNetworked) return canUndoRemote?.call() ?? false;
    final last = history.lastOrNull;
    return last != null && canUndoLast(game, last.$1, last);
  }

  void undo() {
    if (!canUndo) return;
    if (isNetworked) {
      requestUndo?.call();
      return;
    }
    history.removeLast();
    replaceGame(replay(game, history, seed));
  }

  /// Replays saved [actions] onto a fresh game, to continue it.
  void restore(List<(int, GameAction)> actions) {
    for (final (p, a) in actions) {
      if (game.apply(p, a) == null) history.add((p, a));
    }
    _seenEvents = game.events.length;
    _snap = _Snapshot(game);
    _startRollSeen = game.setupStep > 0 || game.turn > 0;
    notifyListeners();
  }

  /// Explains a refused move with a pop-up.
  void showError(String message) => explain(tr("Can't do that", "Det går ikke"), message);

  /// Shows why something can't be done. A newer explanation replaces one
  /// still on screen instead of queueing up behind it.
  void explain(String title, String reason, {ResourceSet? missing}) {
    // Reasons from the rules come in English.
    reason = tRule(reason);
    lastError = reason;
    errorSerial++;
    final current = splash;
    if (current is BlockedSplash) _splashes.removeAt(0);
    _splashes.insert(0, BlockedSplash(title, reason, missing: missing != null && missing.isNotEmpty ? missing : null));
    notifyListeners();
  }

  /// A short note at the bottom of the screen, for things that went fine.
  int infoSerial = 0;
  String? lastInfo;
  void showInfo(String message) {
    lastInfo = message;
    infoSerial++;
    notifyListeners();
  }

  // --- Why a button is greyed out ------------------------------------------

  /// What the current phase is waiting for, as a reason for a blocked move.
  String? _phaseBlock() {
    final p = game.currentPlayer;
    if (game.phase == Phase.gameOver) return tr('The game is over.', 'Spillet er over.');
    if (!controls(p) || needsHandoff) return tr("It's ${nameOf(p)}'s turn. Wait for yours.", "Det er ${nameOf(p)} sin tur. Vent på din.");
    return switch (game.phase) {
      Phase.setupSettlement || Phase.setupRoad => tr('Place your starting pieces first.', 'Sett ut startbrikkene dine først.'),
      Phase.roll => tr('Roll the dice first.', 'Kast terningene først.'),
      Phase.discard => tr('Wait until everyone has discarded.', 'Vent til alle har kastet kort.'),
      Phase.moveRobber => game.isSeafarers ? tr('Move the robber or the pirate first.', 'Flytt røveren eller piraten først.') : tr('Move the robber first.', 'Flytt røveren først.'),
      Phase.steal => tr('Choose who to steal from first.', 'Velg hvem du stjeler fra først.'),
      Phase.roadBuilding => tr('Place your free roads first.', 'Sett ut gratisveiene dine først.'),
      Phase.goldPick => tr('Wait until the gold has been picked.', 'Vent til gullet er valgt.'),
      Phase.pillage => tr('Wait until the barbarians have pillaged.', 'Vent til barbarene har plyndret.'),
      Phase.pickProgress => tr('Wait until the defenders have picked their cards.', 'Vent til forsvarerne har valgt kortene sine.'),
      Phase.progressDiscard => tr('Wait until extra progress cards are put back.', 'Vent til ekstra fremskrittskort er lagt tilbake.'),
      Phase.retreat => tr('Wait until the chased-off knight has moved.', 'Vent til den bortjagede ridderen har flyttet seg.'),
      Phase.deserter => tr('Finish the Turncoat first.', 'Gjør ferdig Overløperen først.'),
      Phase.giveCards => tr('Wait until the cards have been handed over.', 'Vent til kortene er gitt.'),
      Phase.camelVote || Phase.camelPlace => tr('Wait until the camel has been placed.', 'Vent til kamelen er satt ut.'),
      _ => null,
    };
  }

  ResourceSet _missing(ResourceSet cost) {
    final hand = game.players[game.currentPlayer].hand;
    return ResourceSet([for (final r in Resource.values) cost[r] > hand[r] ? cost[r] - hand[r] : 0]);
  }

  static Map<PieceKind, String> get _pieceNames => {
    PieceKind.road: tr('road', 'vei'),
    PieceKind.settlement: tr('settlement', 'hus'),
    PieceKind.city: tr('city', 'by'),
    PieceKind.ship: tr('ship', 'skip'),
    PieceKind.knight: tr('knight', 'ridder'),
    PieceKind.cityWall: tr('city wall', 'bymur'),
  };

  void explainBuild(PieceKind k) {
    final name = _pieceNames[k]!;
    final title = tr("Can't build a $name", "Kan ikke bygge $name");
    final phase = _phaseBlock();
    if (phase != null) return explain(title, phase);
    final p = game.currentPlayer, pl = game.players[p];
    final left = switch (k) {
      PieceKind.road => pl.roadsLeft,
      PieceKind.settlement => pl.settlementsLeft,
      PieceKind.city => pl.citiesLeft,
      PieceKind.ship => pl.shipsLeft,
      PieceKind.knight => game.freeKnight(p, 1) ? 1 : 0,
      PieceKind.cityWall => Rules.maxCityWalls - game.wallCount(p),
    };
    if (left == 0 && k == PieceKind.knight) return explain(title, tr('Both your basic knights are already on the board.', 'Begge de vanlige ridderne dine er allerede på brettet.'));
    if (left == 0 && k == PieceKind.cityWall) return explain(title, tr('You already have ${Rules.maxCityWalls} city walls.', 'Du har allerede ${Rules.maxCityWalls} bymurer.'));
    if (left == 0) {
      return explain(title, k == PieceKind.city ? tr('All 4 of your cities are on the board.', 'Alle de 4 byene dine er på brettet.') : tr('You have used all your ${name}s.', 'Du har brukt opp alle brikkene dine av den typen.'));
    }
    final missing = _missing(Costs.of(k));
    if (missing.isNotEmpty) return explain(title, tr('You need more cards.', 'Du trenger flere kort.'), missing: missing);
    explain(title, switch (k) {
      PieceKind.road => tr('There is nowhere to put one. A road must join one of your roads, settlements or cities.', 'Det er ingen plass til en. En vei må henge sammen med en av veiene, husene eller byene dine.'),
      PieceKind.settlement => tr('There is no free spot. A settlement needs one of your roads (or ships) leading to it, and the corners next to it must be empty.', 'Det er ingen ledig plass. Et hus trenger en av veiene (eller skipene) dine fram til seg, og hjørnene ved siden av må være tomme.'),
      PieceKind.city => tr('A city replaces one of your settlements, and you have none on the board.', 'En by erstatter et av husene dine, og du har ingen på brettet.'),
      PieceKind.ship => tr('There is nowhere to put one. A ship goes on a sea edge next to your coastal settlement or at the end of your ship line, and not next to the pirate.', 'Det er ingen plass til et. Et skip står på en kant mot havet ved huset ditt på kysten eller ved enden av skipsrekken din, og ikke ved piraten.'),
      PieceKind.knight => tr('A knight needs an empty corner along one of your roads.', 'En ridder trenger et tomt hjørne langs en av veiene dine.'),
      PieceKind.cityWall => tr('A city wall goes around one of your cities, and each city takes one.', 'En bymur står rundt en av byene dine, og hver by kan ha én.'),
    });
  }

  /// Strongholds buttons that work on knights already standing.
  void explainKnight(BuildMode m) {
    final title = switch (m) {
      BuildMode.activateKnight => tr("Can't activate a knight", "Kan ikke aktivere en ridder"),
      BuildMode.promoteKnight => tr("Can't promote a knight", "Kan ikke forfremme en ridder"),
      _ => tr("No knight can act", "Ingen ridder kan gjøre noe"),
    };
    final phase = _phaseBlock();
    if (phase != null) return explain(title, phase);
    final p = game.currentPlayer;
    final mine = game.ck!.knights.values.where((k) => k.owner == p).toList();
    if (mine.isEmpty) return explain(title, tr('You have no knights yet. Build one first (1 wool and 1 ore).', 'Du har ingen riddere ennå. Bygg en først (1 sau og 1 malm).'));
    switch (m) {
      case BuildMode.activateKnight:
        if (game.activatableKnights(p).isEmpty) return explain(title, tr('All your knights are already active.', 'Alle ridderne dine er allerede aktive.'));
        return explain(title, tr('Activating costs 1 grain.', 'Å aktivere koster 1 strå.'), missing: _missing(Costs.activateKnight));
      case BuildMode.promoteKnight:
        if (game.promotableKnights(p).isEmpty) {
          return explain(title, tr('Each knight can go up one level a turn, if you have a piece of the next level left. Mighty knights need the Fortress (politics level 3).', 'Hver ridder kan gå opp ett nivå per tur, hvis du har en brikke på neste nivå igjen. Mektige riddere trenger Festningen (politikk nivå 3).'));
        }
        return explain(title, tr('Promoting costs 1 wool and 1 ore.', 'Å forfremme koster 1 sau og 1 malm.'), missing: _missing(Costs.promoteKnight));
      default:
        if (game.phase == Phase.specialBuild) return explain(title, tr('Knights only act on your own turn.', 'Riddere gjør bare ting på din egen tur.'));
        return explain(title, tr('Only an active knight can act, and not on the turn it was activated. It can move along your roads, chase off a weaker knight, or chase the robber (once the barbarians have attacked).', 'Bare en aktiv ridder kan gjøre noe, og ikke samme tur som den ble aktivert. Den kan gå langs veiene dine, jage bort en svakere ridder eller jage røveren (når barbarene har angrepet).'));
    }
  }

  void explainImprove(Track t) {
    final title = tr("Can't build ${improvementName(t, min(Rules.maxImprovement, game.ck!.level(game.currentPlayer, t) + 1))}", "Kan ikke bygge ${improvementName(t, min(Rules.maxImprovement, game.ck!.level(game.currentPlayer, t) + 1))}");
    final phase = _phaseBlock();
    if (phase != null) return explain(title, phase);
    final p = game.currentPlayer;
    final reason = game.improveBlockedReason(p, t);
    if (reason == null) return;
    final cost = game.improvementCost(p, t);
    final have = game.players[p].hand[t.commodity];
    explain(title, reason,
        missing: have < cost ? ResourceSet.single(t.commodity, cost - have) : null);
  }

  void explainProgress(ProgressCard card) {
    final p = game.currentPlayer;
    final reason = controls(p) && !needsHandoff
        ? game.progressBlockedReason(p, card)
        : tr("It's ${nameOf(p)}'s turn. Wait for yours.", "Det er ${nameOf(p)} sin tur. Vent på din.");
    explain(tr("Can't play ${progressName(card)}", "Kan ikke spille ${progressName(card)}"), reason ?? tr('Not right now.', 'Ikke akkurat nå.'));
  }

  void explainDevCardBuy() {
    final title = tr("Can't buy a development card", "Kan ikke kjøpe et utviklingskort");
    final phase = _phaseBlock();
    if (phase != null) return explain(title, phase);
    if (game.devDeck.isEmpty) return explain(title, tr('All development cards have been bought.', 'Alle utviklingskortene er kjøpt.'));
    explain(title, tr('You need more cards.', 'Du trenger flere kort.'), missing: _missing(Costs.devCard));
  }

  void explainTrade() {
    final title = tr("Can't trade now", "Kan ikke bytte nå");
    final phase = _phaseBlock();
    if (phase != null) return explain(title, phase);
    if (game.phase == Phase.specialBuild) {
      return explain(title, tr('This is a bonus build between turns: you can build and buy development cards, but trading waits for your own turn.', 'Dette er en ekstra byggerunde mellom turene: du kan bygge og kjøpe utviklingskort, men bytting venter til din egen tur.'));
    }
    if (game.tradeOffer != null) return explain(title, tr('Finish or cancel the trade offer first.', 'Gjør ferdig eller avbryt byttetilbudet først.'));
    explain(title, tr('You have no cards to trade.', 'Du har ingen kort å bytte.'));
  }

  void explainMoveShip() {
    final title = tr("Can't move a ship", "Kan ikke flytte et skip");
    final phase = _phaseBlock();
    if (phase != null) return explain(title, phase);
    if (game.phase == Phase.specialBuild) return explain(title, tr('Ships can only sail on your own turn.', 'Skip kan bare seile på din egen tur.'));
    if (game.shipMovedThisTurn) return explain(title, tr('You already moved a ship this turn. One move per turn.', 'Du har allerede flyttet et skip denne turen. Ett flytt per tur.'));
    explain(title, tr('Only a ship at the open end of a line can sail: not one built this turn, not one next to the pirate, and it needs somewhere to go.', 'Bare et skip ytterst på en rekke kan seile: ikke et som ble bygd denne turen, ikke et ved piraten, og det må ha et sted å seile.'));
  }

  void explainUndo() {
    explain(tr('Nothing to undo', 'Ingenting å angre'), tr('You can take back what you did this turn: builds, ship moves, bank trades, a knight, Road Building or Year of Plenty card, and where you put the robber. Dice rolls, buying cards, Monopoly, a card you stole and trades with players stay done.', 'Du kan angre det du har gjort denne turen: bygg, skipsflytt, bytter med banken, et ridder-, veibyggings- eller overflodskort, og hvor du satte røveren. Terningkast, kjøp av kort, monopol, et kort du stjal og bytter med spillere kan ikke angres.'));
  }

  void explainRoll() {
    final title = tr("Can't roll", "Kan ikke kaste");
    final p = game.currentPlayer;
    if (!controls(p) || needsHandoff) return explain(title, tr("It's ${nameOf(p)}'s turn. Wait for yours.", "Det er ${nameOf(p)} sin tur. Vent på din."));
    if (game.hasRolled) return explain(title, tr('You already rolled this turn.', 'Du har allerede kastet denne turen.'));
    explain(title, _phaseBlock() ?? tr('Not right now.', 'Ikke akkurat nå.'));
  }

  void explainEndTurn() => explain(tr("Can't end your turn yet", "Kan ikke avslutte turen ennå"), _phaseBlock() ?? tr('Not right now.', 'Ikke akkurat nå.'));

  void explainDevCard(DevCard card) {
    final p = game.currentPlayer;
    final reason = controls(p) && !needsHandoff
        ? game.devCardBlockedReason(p, card)
        : tr("It's ${nameOf(p)}'s turn. Wait for yours.", "Det er ${nameOf(p)} sin tur. Vent på din.");
    explain(tr("Can't play this card", "Kan ikke spille dette kortet"), reason ?? tr('Not right now.', 'Ikke akkurat nå.'));
  }

  /// Call after the game changed outside [act], e.g. a move from another phone.
  void changed() {
    _announce();
    notifyListeners();
  }

  /// Swaps in a rebuilt copy of the game, e.g. after resyncing with the host.
  /// Online and Bluetooth games: asks for another game with the same people
  /// (set by the session). Null for games on one phone.
  VoidCallback? requestRematch;

  /// The same, with other settings for the next game (set only for whoever
  /// may choose them: the host, or the room's creator).
  void Function(GameSettings settings)? requestRematchWith;

  /// A brand new game with the same players (a rematch): everything that
  /// belonged to the last game is cleared.
  void startOver(Game g) {
    recorded = false;
    earnedBadges = const [];
    pointsHistory.clear();
    victoryAt = null;
    _startRollSeen = false;
    mode = BuildMode.none;
    notice = null;
    replaceGame(g);
  }

  void replaceGame(Game g) {
    game = g;
    _snap = _Snapshot(g);
    // A rebuilt game replays every event; don't announce the old ones again.
    _seenEvents = g.events.length;
    _trackers.clear();
    if (mode != BuildMode.none && !myTurn) mode = BuildMode.none;
    notifyListeners();
  }

  void setNotice(String? text) {
    if (notice == text) return;
    notice = text;
    notifyListeners();
  }

  void setMode(BuildMode m) {
    mode = mode == m ? BuildMode.none : m;
    _movingShip = null;
    _actingKnight = null;
    _pick = null;
    notifyListeners();
  }

  /// Island Hopping: the ship picked up in [BuildMode.moveShip], waiting for where to go.
  int? _movingShip;
  int? get movingShip => _movingShip;

  /// Strongholds: the knight picked in [BuildMode.knightAction].
  int? _actingKnight;
  int? get actingKnight => _actingKnight;

  /// A progress card waiting for spots on the board.
  _ProgressPick? _pick;
  ProgressCard? get pickingFor => _pick?.card;

  /// Starts picking board spots for [card]; plays it once enough are picked.
  void pickForProgress(ProgressCard card) {
    final kind = switch (card) {
      ProgressCard.inventor || ProgressCard.merchant || ProgressCard.bishop => _PickKind.hex,
      ProgressCard.diplomat => _PickKind.edge,
      _ => _PickKind.vertex,
    };
    final need = switch (card) {
      ProgressCard.inventor => 2,
      ProgressCard.smith => min(2, game.promotableKnights(game.currentPlayer).length),
      _ => 1,
    };
    mode = BuildMode.progress;
    _pick = _ProgressPick(card, kind, need);
    notifyListeners();
  }

  Set<int> _progressSpots(int p) {
    final pick = _pick;
    if (pick == null) return {};
    final all = switch (pick.card) {
      ProgressCard.engineer => game.wallSpots(p),
      ProgressCard.medicine => game.legalCitySpots(p),
      ProgressCard.smith => game.promotableKnights(p),
      ProgressCard.intrigue => game.intrigueTargets(p),
      ProgressCard.inventor => game.inventorHexes(),
      ProgressCard.merchant => game.merchantHexes(p),
      ProgressCard.bishop => [for (final h in game.board.hexes) if (h.isLand && h.id != game.robberHex) h.id],
      ProgressCard.diplomat => game.openRoads(),
      _ => <int>[],
    };
    return {for (final x in all) if (!pick.picked.contains(x)) x};
  }

  void _tapForProgress(int id) {
    final pick = _pick!;
    pick.picked.add(id);
    if (pick.picked.length < pick.need) {
      notifyListeners();
      return;
    }
    _pick = null;
    act(game.currentPlayer, PlayProgress(pick.card, targets: List.of(pick.picked)));
  }

  /// Edges where only a ship fits (not a road), for setup and Road Crew.
  Set<int> _shipOnlySpots(int p) {
    if (game.players[p].shipsLeft == 0) return {};
    final roads = game.legalRoadSpots(p).toSet();
    return {for (final e in game.legalShipSpots(p)) if (!roads.contains(e)) e};
  }

  /// Placing a road (setup, Road Building) on edge [e] where a ship could
  /// go too, with no ship button on: the player chooses.
  bool roadOrShipAt(int e) {
    final phase = game.phase;
    if (phase != Phase.setupRoad && phase != Phase.roadBuilding) return false;
    final p = game.currentPlayer;
    if (game.players[p].shipsLeft == 0) return false;
    return _freeRoadSpots(p).contains(e) && game.legalShipSpots(p).contains(e);
  }

  /// Places a road or a ship on [e] (from the road-or-ship choice).
  void placeRoadOrShip(int e, {required bool ship}) {
    final p = game.currentPlayer;
    act(p, ship ? PlaceShip(e) : PlaceRoad(e));
  }

  Set<int> _freeRoadSpots(int p) =>
      game.phase == Phase.roadBuilding && game.players[p].roadsLeft == 0 ? {} : game.legalRoadSpots(p).toSet();

  /// Whether the player who has to choose right now can use this device.
  bool get _chooserHere {
    final who = chooser;
    return who != null && controls(who) && !needsHandoff;
  }

  BoardTargets get targets {
    final p = game.currentPlayer;
    // Strongholds choices made by whoever is asked, on the board.
    switch (game.phase) {
      case Phase.pillage:
        return _chooserHere ? BoardTargets(vertices: game.pillageable(chooser!).toSet()) : BoardTargets.none;
      case Phase.retreat:
        return _chooserHere ? BoardTargets(vertices: game.retreatSpots().toSet()) : BoardTargets.none;
      case Phase.deserter:
        return _chooserHere ? BoardTargets(vertices: game.deserterSpots().toSet()) : BoardTargets.none;
      case Phase.camelPlace:
        return _chooserHere ? BoardTargets(edges: game.camelSpots().toSet()) : BoardTargets.none;
      case Phase.camelVote:
        return BoardTargets.none;
      default:
        break;
    }
    if (!myTurn) return BoardTargets.none;
    switch (game.phase) {
      case Phase.setupSettlement:
        return BoardTargets(vertices: game.legalSettlementSpots(p).toSet());
      case Phase.setupRoad:
      case Phase.roadBuilding:
        if (mode == BuildMode.ship) return BoardTargets(edges: game.legalShipSpots(p).toSet());
        return BoardTargets(edges: {..._freeRoadSpots(p), ..._shipOnlySpots(p)});
      case Phase.moveRobber:
        return BoardTargets(hexes: game.legalRobberHexes().toSet());
      case Phase.main:
      case Phase.specialBuild:
        return switch (mode) {
          BuildMode.road => BoardTargets(edges: game.legalRoadSpots(p).toSet()),
          BuildMode.settlement => BoardTargets(vertices: game.legalSettlementSpots(p).toSet()),
          BuildMode.city => BoardTargets(vertices: game.legalCitySpots(p).toSet()),
          BuildMode.ship => BoardTargets(edges: game.legalShipSpots(p).toSet()),
          BuildMode.bridge => BoardTargets(edges: game.legalBridgeSpots(p).toSet()),
          BuildMode.guard => BoardTargets(edges: game.legalGuardSpots(p).toSet()),
          BuildMode.lair => BoardTargets(hexes: game.attackableLairs(p).toSet()),
          BuildMode.moveShip => _movingShip == null
              ? BoardTargets(edges: {
                  for (final e in game.movableShips(p))
                    if (game.shipDestinations(p, e).isNotEmpty) e,
                })
              : BoardTargets(edges: game.shipDestinations(p, _movingShip!).toSet()),
          BuildMode.knight => BoardTargets(vertices: game.legalKnightSpots(p).toSet()),
          BuildMode.activateKnight => BoardTargets(vertices: game.activatableKnights(p).toSet()),
          BuildMode.promoteKnight => BoardTargets(vertices: game.promotableKnights(p).toSet()),
          BuildMode.wall => BoardTargets(vertices: game.wallSpots(p).toSet()),
          BuildMode.knightAction => _actingKnight == null
              ? BoardTargets(vertices: game.actingKnights(p).toSet())
              : BoardTargets(
                  vertices: game.knightDestinations(p, _actingKnight!).toSet(),
                  hexes: game.canChaseRobber(p, _actingKnight!) ? {game.robberHex} : const {},
                ),
          BuildMode.progress => switch (_pick?.kind) {
              _PickKind.hex => BoardTargets(hexes: _progressSpots(p)),
              _PickKind.edge => BoardTargets(edges: _progressSpots(p)),
              _PickKind.vertex => BoardTargets(vertices: _progressSpots(p)),
              null => BoardTargets.none,
            },
          BuildMode.none => BoardTargets.none,
        };
      default:
        return BoardTargets.none;
    }
  }

  void tapVertex(int v) {
    final p = game.currentPlayer;
    switch (game.phase) {
      case Phase.pillage:
        act(chooser!, PillageCity(v));
        return;
      case Phase.retreat:
        act(chooser!, RetreatKnight(v));
        return;
      case Phase.deserter:
        act(chooser!, PickKnight(v));
        return;
      case Phase.main || Phase.specialBuild:
        switch (mode) {
          case BuildMode.city:
            act(p, PlaceCity(v));
          case BuildMode.knight:
            act(p, BuildKnight(v));
          case BuildMode.activateKnight:
            act(p, ActivateKnight(v));
          case BuildMode.promoteKnight:
            act(p, PromoteKnight(v));
          case BuildMode.wall:
            act(p, BuildCityWall(v));
          case BuildMode.knightAction:
            final from = _actingKnight;
            if (from == null) {
              _actingKnight = v;
              notifyListeners();
            } else {
              _actingKnight = null;
              act(p, MoveKnight(from, v));
            }
          case BuildMode.progress:
            _tapForProgress(v);
          default:
            act(p, PlaceSettlement(v));
        }
      default:
        act(p, PlaceSettlement(v));
    }
  }

  void tapEdge(int e) {
    final p = game.currentPlayer;
    final phase = game.phase;
    if (phase == Phase.camelPlace) {
      if (_chooserHere) act(chooser!, PlaceCamel(e));
      return;
    }
    if (phase == Phase.setupRoad || phase == Phase.roadBuilding) {
      // Coastlines take a road unless the ship button is on.
      final asShip = mode == BuildMode.ship || !_freeRoadSpots(p).contains(e);
      act(p, asShip ? PlaceShip(e) : PlaceRoad(e));
      return;
    }
    switch (mode) {
      case BuildMode.ship:
        act(p, PlaceShip(e));
      case BuildMode.bridge:
        act(p, BuildBridge(e));
      case BuildMode.guard:
        act(p, HireGuard(e));
      case BuildMode.progress:
        _tapForProgress(e);
      case BuildMode.moveShip:
        final from = _movingShip;
        if (from == null) {
          _movingShip = e;
          notifyListeners();
        } else {
          _movingShip = null;
          act(p, MoveShip(from, e));
        }
      default:
        act(p, PlaceRoad(e));
    }
  }

  void tapHex(int h) {
    final p = game.currentPlayer;
    if (game.phase == Phase.main && mode == BuildMode.lair) {
      act(p, AttackLair(h));
      return;
    }
    if (game.phase != Phase.moveRobber && mode == BuildMode.progress) return _tapForProgress(h);
    if (game.phase != Phase.moveRobber && mode == BuildMode.knightAction && _actingKnight != null) {
      final k = _actingKnight!;
      _actingKnight = null;
      act(p, ChaseRobber(k));
      return;
    }
    act(p, MoveRobber(h));
  }

  /// The instruction shown at the top of the board.
  String get prompt {
    final p = game.currentPlayer;
    // On your own phone the prompt talks to you; otherwise it names the player.
    String to(int player, String text) =>
        isNetworked && player == localSeat ? '${text[0].toUpperCase()}${text.substring(1)}' : '${nameOf(player)}: $text';
    String waiting(String text) => tr('Waiting for ${nameOf(p)} to $text', 'Venter på at ${nameOf(p)} skal $text');
    final mine = controls(p);
    switch (game.phase) {
      case Phase.setupSettlement:
        final which = game.setupRound == 1 ? tr('first', 'første') : tr('second', 'andre');
        return mine ? to(p, tr('place your $which settlement', 'sett ut ditt $which hus')) : waiting(tr('place a settlement', 'sette ut et hus'));
      case Phase.setupRoad:
        if (!mine) return waiting(game.isSeafarers ? tr('place a road or ship', 'sette ut en vei eller et skip') : tr('place a road', 'sette ut en vei'));
        if (mode == BuildMode.ship) return to(p, tr('place a ship next to it', 'sett et skip ved siden av'));
        return to(p, game.isSeafarers ? tr('place a road (by the water you can pick a ship)', 'sett ut en vei (ved vannet kan du velge skip)') : tr('place a road next to it', 'sett en vei ved siden av'));
      case Phase.roll:
        return mine ? to(p, tr('roll the dice', 'kast terningene')) : waiting(tr('roll', 'kaste'));
      case Phase.discard:
        final n = game.pendingDiscards[viewer];
        if (n != null) return to(viewer, tr('discard $n cards', 'kast $n kort'));
        final who = game.pendingDiscards.keys.map(nameOf).join(tr(' and ', ' og '));
        return tr('Waiting for $who to discard', 'Venter på at $who skal kaste kort');
      case Phase.moveRobber:
        final what = game.isSeafarers ? tr('the robber or the pirate', 'røveren eller piraten') : tr('the robber', 'røveren');
        return mine ? to(p, tr('move $what', 'flytt $what')) : waiting(tr('move $what', 'flytt $what'));
      case Phase.steal:
        return mine ? to(p, tr('choose who to steal from', 'velg hvem du stjeler fra')) : waiting(tr('steal a card', 'stjele et kort'));
      case Phase.roadBuilding:
        final left = game.roadBuildingLeft;
        final piece = game.isSeafarers ? tr('road or ship', 'vei eller skip') : tr('road', 'vei');
        return mine
            ? to(p, tr("place $left free $piece${left == 1 ? '' : 's'}", "sett ut $left gratis ${left == 1 ? piece : (game.isSeafarers ? 'veier eller skip' : 'veier')}"))
            : waiting(tr('place free ${piece}s', "sette ut gratis ${game.isSeafarers ? 'veier eller skip' : 'veier'}"));
      case Phase.goldPick:
        final n = game.goldOwed(viewer);
        if (n > 0 && controls(viewer)) return to(viewer, tr("pick $n card${n == 1 ? '' : 's'} from the gold field", 'velg $n kort fra gullfeltet'));
        final who = game.pendingGold.keys.map(nameOf).join(tr(' and ', ' og '));
        return tr('Waiting for $who to pick gold', 'Venter på at $who skal velge gull');
      case Phase.main:
        if (!mine) return tr('${nameOf(p)} is playing', '${nameOf(p)} spiller');
        return switch (mode) {
          BuildMode.road => tr('Tap where to build a road', 'Trykk der du vil bygge en vei'),
          BuildMode.settlement => tr('Tap where to build a settlement', 'Trykk der du vil bygge et hus'),
          BuildMode.city => tr('Tap a settlement to upgrade', 'Trykk på et hus for å oppgradere'),
          BuildMode.ship => tr('Tap where to build a ship', 'Trykk der du vil bygge et skip'),
          BuildMode.moveShip => _movingShip == null ? tr('Tap the ship to move', 'Trykk på skipet du vil flytte') : tr('Tap where the ship should sail', 'Trykk der skipet skal seile'),
          BuildMode.knight => tr('Tap a free corner on your road for the knight', 'Trykk på et ledig hjørne ved veien din for ridderen'),
          BuildMode.activateKnight => tr('Tap a knight to activate (1 grain)', 'Trykk på en ridder for å aktivere (1 strå)'),
          BuildMode.promoteKnight => tr('Tap a knight to promote', 'Trykk på en ridder for å forfremme'),
          BuildMode.wall => tr('Tap a city to wall it in', 'Trykk på en by for å bygge mur'),
          BuildMode.knightAction => _actingKnight == null
              ? tr('Tap an active knight', 'Trykk på en aktiv ridder')
              : (game.canChaseRobber(p, _actingKnight!)
                  ? tr('Tap where it goes, or the robber to chase it away', 'Trykk der den skal, eller på røveren for å jage den')
                  : tr('Tap where the knight goes', 'Trykk der ridderen skal')),
          BuildMode.progress => _pickPrompt(),
          BuildMode.bridge => tr('Tap a river crossing for the bridge', 'Trykk på et elvekryss for broen'),
          BuildMode.guard => tr('Tap one of your roads for the knight', 'Trykk på en av veiene dine for ridderen'),
          BuildMode.lair => tr('Tap the pirate lair to attack', 'Trykk på piratredet du vil angripe'),
          BuildMode.none => to(p, tr('build, trade or end your turn', 'bygg, bytt eller avslutt turen')),
        };
      case Phase.pillage:
        final who = chooser!;
        return _chooserHere ? to(who, tr('the barbarians pillage one of your cities. Tap which', 'barbarene plyndrer en av byene dine. Trykk på hvilken')) : tr('Waiting for ${nameOf(who)} to pick a city to lose', 'Venter på at ${nameOf(who)} skal velge en by å miste');
      case Phase.pickProgress:
        final who = chooser!;
        return _chooserHere ? to(who, tr('pick a progress deck to draw from', 'velg en fremskrittsbunke å trekke fra')) : tr('Waiting for ${nameOf(who)} to pick a deck', 'Venter på at ${nameOf(who)} skal velge en bunke');
      case Phase.progressDiscard:
        final who = chooser!;
        return _chooserHere ? to(who, tr('too many progress cards: put one back', 'for mange fremskrittskort: legg ett tilbake')) : tr('Waiting for ${nameOf(who)} to put a card back', 'Venter på at ${nameOf(who)} skal legge tilbake et kort');
      case Phase.retreat:
        final who = chooser!;
        return _chooserHere ? to(who, tr('your knight was chased off. Tap where it retreats', 'ridderen din ble jaget bort. Trykk der den skal trekke seg tilbake')) : tr('Waiting for ${nameOf(who)} to move their knight', 'Venter på at ${nameOf(who)} skal flytte ridderen sin');
      case Phase.deserter:
        final who = chooser!;
        if (!_chooserHere) return tr('Waiting for ${nameOf(who)} (Turncoat)', 'Venter på ${nameOf(who)} (Overløper)');
        return game.ck!.deserterVictim != null
            ? to(who, tr('a knight deserts you. Tap which one leaves', 'en ridder deserterer. Trykk på hvilken som drar'))
            : to(who, tr('tap where your new knight stands', 'trykk der den nye ridderen din skal stå'));
      case Phase.giveCards:
        final who = chooser!;
        return _chooserHere ? to(who, tr('hand over the cards you owe', 'gi bort kortene du skylder')) : tr('Waiting for ${nameOf(who)} to give cards', 'Venter på at ${nameOf(who)} skal gi kort');
      case Phase.camelVote:
        final who = chooser!;
        return _chooserHere
            ? to(who, tr('bid wool and grain on the next camel', 'by ull og korn på neste kamel'))
            : tr('Camel vote: waiting for ${nameOf(who)}', 'Kamelavstemning: venter på ${nameOf(who)}');
      case Phase.camelPlace:
        final who = chooser!;
        return _chooserHere
            ? to(who, tr('you won the vote. Tap where the camel goes', 'du vant avstemningen. Trykk der kamelen skal'))
            : tr('Waiting for ${nameOf(who)} to place the camel', 'Venter på at ${nameOf(who)} skal sette ut kamelen');
      case Phase.specialBuild:
        if (!mine) return tr('Bonus build: waiting for ${nameOf(p)}', 'Ekstra byggerunde: venter på ${nameOf(p)}');
        return switch (mode) {
          BuildMode.road => tr('Tap where to build a road', 'Trykk der du vil bygge en vei'),
          BuildMode.settlement => tr('Tap where to build a settlement', 'Trykk der du vil bygge et hus'),
          BuildMode.city => tr('Tap a settlement to upgrade', 'Trykk på et hus for å oppgradere'),
          BuildMode.ship => tr('Tap where to build a ship', 'Trykk der du vil bygge et skip'),
          _ => to(p, tr('bonus build! Build something or tap Done', 'ekstra byggerunde! Bygg noe eller trykk Ferdig')),
        };
      case Phase.gameOver:
        return tr('${nameOf(game.winner!)} wins!', '${nameOf(game.winner!)} vinner!');
    }
  }

  bool canBuild(PieceKind k) => game.canBuild(game.currentPlayer, k);

  // --- Tap a spot to build there ---------------------------------------------

  /// On your turn, with no build button on, tapping a corner, a side or one
  /// of your houses offers what can be built there.
  bool get canQuickBuild =>
      myTurn && mode == BuildMode.none && game.tradeOffer == null && (game.phase == Phase.main || game.phase == Phase.specialBuild);

  /// Where something could be built right now (cards or not).
  ({Set<int> vertices, Set<int> edges}) get quickSpots {
    if (!canQuickBuild) return (vertices: const {}, edges: const {});
    final p = game.currentPlayer;
    return (
      vertices: {...game.legalSettlementSpots(p), ...game.legalCitySpots(p)},
      edges: {...game.legalRoadSpots(p), ...game.legalShipSpots(p)},
    );
  }

  /// What can be built at corner [vertex] or side [edge], and whether the
  /// player has the cards (and pieces) for it.
  List<QuickBuild> quickBuildsAt({int? vertex, int? edge}) {
    if (!canQuickBuild) return const [];
    final p = game.currentPlayer;
    return [
      if (vertex != null && game.legalCitySpots(p).contains(vertex))
        QuickBuild(PieceKind.city, PlaceCity(vertex), canBuild(PieceKind.city)),
      if (vertex != null && game.legalSettlementSpots(p).contains(vertex))
        QuickBuild(PieceKind.settlement, PlaceSettlement(vertex), canBuild(PieceKind.settlement)),
      if (edge != null && game.legalRoadSpots(p).contains(edge)) QuickBuild(PieceKind.road, PlaceRoad(edge), canBuild(PieceKind.road)),
      if (edge != null && game.legalShipSpots(p).contains(edge)) QuickBuild(PieceKind.ship, PlaceShip(edge), canBuild(PieceKind.ship)),
    ];
  }

  /// Tapping one of your own roads (or ships): the places to build on
  /// from it, the roads and ships going on from either end, and houses at
  /// its ends. Null if [edge] isn't yours.
  ({Set<int> vertices, Set<int> edges})? quickFromRoad(int edge) {
    if (!canQuickBuild) return null;
    final p = game.currentPlayer;
    if (game.edgeOwner[edge] != p && game.shipOwner[edge] != p) return null;
    final spots = quickSpots;
    final b = game.board;
    final ends = {b.edges[edge].a, b.edges[edge].b};
    return (
      vertices: {for (final v in ends) if (spots.vertices.contains(v)) v},
      edges: {
        for (final v in ends)
          for (final e in b.vertices[v].edges)
            if (e != edge && spots.edges.contains(e)) e
      },
    );
  }

  /// Tapping inside a tile: the places to build on around it.
  ({Set<int> vertices, Set<int> edges}) quickAroundHex(int hex) {
    final spots = quickSpots;
    if (spots.vertices.isEmpty && spots.edges.isEmpty) return (vertices: const {}, edges: const {});
    final b = game.board;
    return (
      vertices: {for (final v in b.hexes[hex].vertices) if (spots.vertices.contains(v)) v},
      edges: {for (final e in spots.edges) if (b.edges[e].hexes.contains(hex)) e},
    );
  }

  void quickBuild(QuickBuild b) {
    if (!b.affordable) {
      explainBuild(b.kind);
      return;
    }
    act(game.currentPlayer, b.action);
  }

  String _pickPrompt() {
    final pick = _pick;
    if (pick == null) return '';
    final left = pick.need - pick.picked.length;
    return switch (pick.card) {
      ProgressCard.engineer => tr('Tap a city for the free wall', 'Trykk på en by for gratismuren'),
      ProgressCard.medicine => tr('Tap a settlement to upgrade', 'Trykk på et hus for å oppgradere'),
      ProgressCard.smith => tr("Tap ${left == 1 ? 'a knight' : '$left knights'} to promote", "Trykk på ${left == 1 ? 'en ridder' : '$left riddere'} for å forfremme"),
      ProgressCard.intrigue => tr('Tap the knight to chase off', 'Trykk på ridderen du vil jage bort'),
      ProgressCard.inventor => tr("Tap ${left == 1 ? 'one more number' : 'two numbers'} to swap", "Trykk på ${left == 1 ? 'ett tall til' : 'to tall'} for å bytte"),
      ProgressCard.merchant => tr('Tap a tile next to your town for the merchant', 'Trykk på en rute ved byen din for kjøpmannen'),
      ProgressCard.bishop => tr('Tap where the robber goes', 'Trykk der røveren skal'),
      ProgressCard.diplomat => tr('Tap a road with a loose end', 'Trykk på en vei med en løs ende'),
      _ => '',
    };
  }
}

enum _PickKind { vertex, edge, hex }

class _ProgressPick {
  final ProgressCard card;
  final _PickKind kind;
  final int need;
  final List<int> picked = [];
  _ProgressPick(this.card, this.kind, this.need);
}
