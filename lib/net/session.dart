import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener, AppLifecycleState;

import '../engine/actions.dart';
import '../engine/bot.dart';
import '../engine/game.dart';
import '../engine/settings.dart';
import '../engine/types.dart';
import '../engine/undo.dart';
import '../ui/game_controller.dart';
import '../ui/i18n.dart';
import '../ui/palette.dart';
import '../ui/photos.dart';
import '../ui/piece_styles.dart';
import '../store/plus.dart';
import 'desktop_notify.dart';
import 'friends.dart';
import 'online_transport.dart';
import 'protocol.dart';
import 'saved_games.dart';
import 'transport.dart';

const maxPlayers = Rules.maxPlayers;

List<PlayerSetup> _setups(List<String> names, List<int> colors) => [
      for (var i = 0; i < names.length; i++) PlayerSetup(names[i], Palette.playerChoices[colors[i]]),
    ];

/// One seat at the host's table. The host is seat 0 and has no [peer].
class Seat {
  final String name;
  String token;

  /// The connection this player is on right now, or null while disconnected.
  String? peer;

  /// Index into [Palette.playerChoices].
  int color;

  /// The player's picture as base64, if they have one.
  String? photo;

  Seat(this.name, this.token, this.peer, this.color, [this.photo]);

  /// Played by the computer on the host's phone.
  bool get isBot => token == 'bot';
}

// --- Host ---------------------------------------------------------------------

/// Runs on the hosting phone: keeps the lobby, owns the real game and relays
/// every accepted action to the other phones.
class HostSession extends ChangeNotifier {
  final HostLink link;
  final String hostName;
  final bool tracker;

  /// Points to win, mode and map size. Only changeable before the game starts.
  GameSettings settings;

  final List<Seat> seats;
  GameController? controller;
  final List<LoggedAction> log = [];
  late int seed;
  String? error;
  StreamSubscription<HostEvent>? _sub;
  bool _closed = false;

  HostSession(this.link,
      {required this.hostName,
      this.tracker = true,
      this.settings = const GameSettings(),
      int? seed,
      String? hostPhoto})
      : seats = [Seat(hostName, 'host', null, 0, hostPhoto)] {
    this.seed = seed ?? Random().nextInt(1 << 31);
    PhotoBook.instance.put(hostName, hostPhoto);
    PieceStyles.instance.addListener(_restyle);
  }

  /// Picks up a game this phone hosted before. The game is rebuilt from its
  /// log, and the other players get their seats back as their phones
  /// reconnect.
  HostSession.resume(this.link, SavedGame save, {String? hostPhoto})
      : hostName = save.seats.first.name,
        tracker = save.tracker,
        settings = save.settings,
        seats = [for (final s in save.seats) Seat(s.name, s.token, null, s.color)] {
    seed = save.seed;
    seats.first.photo = hostPhoto;
    PieceStyles.instance.addListener(_restyle);
    PhotoBook.instance.put(hostName, hostPhoto);
    final c = _makeController();
    for (final e in save.log) {
      c.game.apply(e.player, e.action);
    }
    log.addAll(save.log);
    c.replaceGame(c.game);
    c.requestRematch = rematch;
    c.requestRematchWith = rematch;
    controller = c;
    _updateNotice();
  }

  GameController _makeController() => _withChat(GameController.networked(
        players: _setups([for (final s in seats) s.name], colors),
        seed: seed,
        settings: settings,
        localSeat: 0,
        submit: _apply,
        requestHurry: () => _hurry(0),
        requestEmote: (e) => _emote(0, e),
        canUndoRemote: () => _canUndo(0),
        requestUndo: () => _undo(0),
        trackerEnabled: tracker,
        bots: {for (var i = 0; i < seats.length; i++) if (seats[i].isBot) i},
      ));

  GameController _withChat(GameController c) => c..requestChat = (t) => _chat(0, t);

  final Map<int, DateTime> _lastChat = {};

  /// Passes player [from]'s chat message to everyone (not too fast).
  void _chat(int from, String text) {
    final c = controller;
    final t = text.trim();
    if (c == null || t.isEmpty) return;
    final now = DateTime.now();
    final last = _lastChat[from];
    if (last != null && now.difference(last) < const Duration(milliseconds: 400)) return;
    _lastChat[from] = now;
    final msg = Said(from, t.length > GameController.chatLength ? t.substring(0, GameController.chatLength) : t);
    for (final s in seats) {
      if (s.peer != null) _send(s.peer!, msg);
    }
    c.onChat(from, msg.text);
  }

  (int, GameAction)? get _lastMove => log.isEmpty ? null : (log.last.player, log.last.action);

  bool _canUndo(int seat) {
    final c = controller;
    return c != null && canUndoLast(c.game, seat, _lastMove);
  }

  /// Takes back [seat]'s last move: the game is rebuilt without it and every
  /// phone gets the whole game again.
  String? _undo(int seat) {
    final c = controller;
    if (c == null || !_canUndo(seat)) return "That move can't be taken back.";
    log.removeLast();
    c.replaceGame(replay(c.game, [for (final e in log) (e.player, e.action)], seed));
    for (var i = 1; i < seats.length; i++) {
      final peer = seats[i].peer;
      if (peer != null) _send(peer, _startFor(i));
    }
    _save();
    return null;
  }

  SavedGame _snapshot() => SavedGame(
        seed: seed,
        settings: settings,
        seats: [for (final s in seats) SavedSeat(s.name, s.token, s.color)],
        log: List.of(log),
        tracker: tracker,
      );

  /// Keeps the saved copy up to date, and drops it once the game is over.
  void _save() {
    final c = controller;
    if (c == null) return;
    final over = c.game.phase == Phase.gameOver;
    SavedGames.saveHosted(over ? null : _snapshot()).catchError((_) {});
    _saveOnline(over ? null : false);
  }

  String? _onlineNoted;

  /// Remembers the online room this game is played in, so the host can take
  /// it back after the app was closed. [left]: null forgets it.
  void _saveOnline(bool? left) {
    final l = link;
    final code = l is RoomLink ? l.roomCode.value : null;
    final key = l is RoomLink ? l.key : null;
    if (l is! RoomLink || code == null || key == null || left == null) {
      if (_onlineNoted != 'clear') {
        _onlineNoted = 'clear';
        SavedGames.note('host: not kept (${l is RoomLink ? 'online' : 'bluetooth'}, code ${code ?? 'none'}, key ${key == null ? 'none' : 'ok'}, ${left == null ? 'ended' : 'playing'})');
      }
      SavedGames.setHostedOnline(null).catchError((_) {});
      return;
    }
    final what = 'host: room $code kept${left ? ', left for now' : ''}';
    if (_onlineNoted != what) {
      _onlineNoted = what;
      SavedGames.note(what);
    }
    SavedGames.setHostedOnline(OnlineGame(
      host: true,
      code: code,
      key: key,
      name: (l.room ?? '').trim().isEmpty ? hostName : l.room!.trim(),
      password: l.password,
      listed: l.listed,
      left: left,
      at: OnlineGame.hourNow,
    )).catchError((_) {});
  }

  bool get started => controller != null;
  List<int> get colors => [for (final s in seats) s.color];

  /// Gives [seat] the color [color] unless someone else already has it.
  bool pickColor(int seat, int color) {
    if (started || seat < 0 || seat >= seats.length) return false;
    if (color < 0 || color >= Palette.playerChoices.length) return false;
    if (seats.any((s) => s != seats[seat] && s.color == color)) return false;
    seats[seat].color = color;
    _sendLobby();
    notifyListeners();
    return true;
  }

  void changeSettings(GameSettings s) {
    if (started || !s.isValid || s == settings) return;
    settings = s;
    _sendLobby();
    notifyListeners();
  }

  int _freeColor() {
    for (var c = 0; c < Palette.playerChoices.length; c++) {
      if (!seats.any((s) => s.color == c)) return c;
    }
    return 0;
  }

  final Map<int, DateTime> _lastHurry = {};
  final Map<int, DateTime> _lastEmote = {};

  /// Passes player [from]'s emoji to everyone (at most one a second each).
  void _emote(int from, int emoji) {
    final c = controller;
    if (c == null || emoji < 0 || emoji >= emojis.length) return;
    final now = DateTime.now();
    final last = _lastEmote[from];
    if (last != null && now.difference(last) < const Duration(milliseconds: 900)) return;
    _lastEmote[from] = now;
    final msg = Emoted(from, emoji);
    for (final s in seats) {
      if (s.peer != null) _send(s.peer!, msg);
    }
    c.onEmote(from, emoji);
  }

  /// Tells whoever's turn it is to hurry up, on behalf of [from].
  void _hurry(int from) {
    final c = controller;
    if (c == null) return;
    final to = c.game.currentPlayer;
    if (from == to || c.game.phase == Phase.gameOver) return;
    final now = DateTime.now();
    final last = _lastHurry[from];
    if (last != null && now.difference(last) < GameController.hurryCooldown) return;
    _lastHurry[from] = now;
    final msg = Hurried(from, to);
    for (final s in seats) {
      if (s.peer != null) _send(s.peer!, msg);
    }
    c.onHurried(from, to);
  }
  int get connectedCount => seats.where((s) => s.peer != null).length;

  Future<void> open() async {
    _sub = link.events.listen(_onEvent);
    final l = link;
    if (l is RoomLink) l.roomCode.addListener(_save);
    try {
      await link.start(hostName);
    } catch (e) {
      error = e.toString();
      notifyListeners();
    }
  }

  void _onEvent(HostEvent e) {
    if (_closed) return;
    switch (e) {
      case PeerConnected():
        break; // Nothing to do until the phone says hello.
      case PeerMessage(:final peer, :final text):
        final Message m;
        try {
          m = Message.decode(text);
        } catch (_) {
          return;
        }
        _onMessage(peer, m);
      case PeerDisconnected(:final peer):
        final i = seats.indexWhere((s) => s.peer == peer);
        if (i < 0) return;
        if (started) {
          seats[i].peer = null;
        } else {
          seats.removeAt(i);
          _sendLobby();
        }
        _updateNotice();
        notifyListeners();
    }
  }

  void _onMessage(String peer, Message m) {
    switch (m) {
      case Hello(:final name, :final token, :final version, :final photo):
        if (version != protocolVersion) {
          _send(peer, const Refused('The other phone has a different version of Holmstead. Install the same version on both.'));
          return;
        }
        var known = seats.indexWhere((s) => s.token == token);
        if (known <= 0 && started) known = _lostSeatFor(name);
        if (known > 0) {
          seats[known].token = token;
          seats[known].peer = peer;
          started ? _send(peer, _startFor(known)) : _sendLobby();
          _photoArrived(known, photo);
        } else if (started) {
          _send(peer, const Refused('That game has already started.'));
          return;
        } else if (seats.length >= maxPlayers) {
          _send(peer, const Refused('That game is full.'));
          return;
        } else {
          seats.add(Seat(_uniqueName(name), token, peer, _freeColor()));
          _sendLobby();
          _photoArrived(seats.length - 1, photo);
        }
        _updateNotice();
        notifyListeners();
      case NewPhoto(:final photo):
        final i = seats.indexWhere((s) => s.peer == peer);
        if (i <= 0 || photo == null || photo.length > 400000) return;
        seats[i].photo = photo;
        PhotoBook.instance.put(seats[i].name, photo);
        for (final s in seats) {
          if (s != seats[i] && s.peer != null) _send(s.peer!, PlayerPhoto(seats[i].name, photo));
        }
      case RematchRequest():
        if (seats.indexWhere((s) => s.peer == peer) > 0) rematch();
      case WantAction(:final action):
        final seat = seats.indexWhere((s) => s.peer == peer);
        if (seat <= 0 || !started) return;
        final error = _apply(seat, action);
        if (error != null) _send(peer, ErrorMessage(error));
      case ResyncRequest():
        final seat = seats.indexWhere((s) => s.peer == peer);
        if (seat > 0 && started) _send(peer, _startFor(seat));
      case PickColor(:final color):
        final seat = seats.indexWhere((s) => s.peer == peer);
        if (seat > 0) pickColor(seat, color);
      case HurryUp():
        final seat = seats.indexWhere((s) => s.peer == peer);
        if (seat > 0 && started) _hurry(seat);
      case Emote(:final emoji):
        final seat = seats.indexWhere((s) => s.peer == peer);
        if (seat > 0 && started) _emote(seat, emoji);
      case Chat(:final text):
        final seat = seats.indexWhere((s) => s.peer == peer);
        if (seat > 0 && started) _chat(seat, text);
      case UndoRequest():
        final seat = seats.indexWhere((s) => s.peer == peer);
        if (seat > 0 && started) {
          final error = _undo(seat);
          if (error != null) _send(peer, ErrorMessage(error));
        }
      default:
        break;
    }
  }

  /// A phone that lost its saved identity (a restart after the battery
  /// died, a reinstall) gets its seat back by name, or the only empty seat.
  int _lostSeatFor(String name) {
    final away = [for (var i = 1; i < seats.length; i++) if (seats[i].peer == null && !seats[i].isBot) i];
    final byName = [for (final i in away) if (seats[i].name.trim().toLowerCase() == name.trim().toLowerCase()) i];
    if (byName.length == 1) return byName.single;
    return away.length == 1 ? away.single : -1;
  }

  /// Seat [i] (just connected) brought [photo]: keep it, give that phone
  /// everyone's pictures, and pass the new one on to the others.
  void _photoArrived(int i, String? photo) {
    final seat = seats[i];
    if (photo != null) seat.photo = photo;
    PhotoBook.instance.put(seat.name, seat.photo);
    final peer = seat.peer;
    if (peer == null) return;
    for (final s in seats) {
      if (s.photo != null) _send(peer, PlayerPhoto(s.name, s.photo));
    }
    if (photo == null) return;
    for (final s in seats) {
      if (s != seat && s.peer != null) _send(s.peer!, PlayerPhoto(seat.name, photo));
    }
  }

  String _uniqueName(String name) {
    final base = name.trim().isEmpty ? tr('Player ${seats.length + 1}', 'Spiller ${seats.length + 1}') : name.trim();
    var n = base;
    for (var i = 2; seats.any((s) => s.name == n); i++) {
      n = '$base $i';
    }
    return n;
  }

  void _sendLobby() {
    final names = [for (final s in seats) s.name];
    for (var i = 1; i < seats.length; i++) {
      final peer = seats[i].peer;
      if (peer != null) _send(peer, Lobby(names, i, colors: colors, settings: settings));
    }
  }

  StartGame _startFor(int seat) => StartGame(
        seed: seed,
        settings: settings,
        names: [for (final s in seats) s.name],
        colors: colors,
        you: seat,
        tracker: tracker,
        log: log,
      );

  /// Adds a computer player to the lobby.
  void addBot() {
    if (started || seats.length >= maxPlayers) return;
    final used = {for (final s in seats) s.name};
    final name = botNames.firstWhere((n) => !used.contains(n), orElse: () => 'Bot ${seats.length}');
    seats.add(Seat(name, 'bot', null, _freeColor()));
    _sendLobby();
    notifyListeners();
  }

  /// Takes the computer player in seat [i] out of the lobby.
  void removeBot(int i) {
    if (started || i <= 0 || i >= seats.length || !seats[i].isBot) return;
    seats.removeAt(i);
    _sendLobby();
    notifyListeners();
  }

  /// Starts the game with everyone in the lobby. Returns the host's controller.
  GameController start() {
    seats.removeWhere((s) => s.peer == null && s.token != 'host' && !s.isBot);
    final c = _makeController()
      ..requestRematch = rematch
      ..requestRematchWith = rematch;
    controller = c;
    for (var i = 1; i < seats.length; i++) {
      final peer = seats[i].peer;
      if (peer != null) _send(peer, _startFor(i));
    }
    _save();
    notifyListeners();
    return c;
  }

  /// Another game with the same people, settings and room: a fresh island
  /// and an empty log, sent to every phone like the first start.
  void rematch([GameSettings? next]) {
    final c = controller;
    if (c == null || c.game.phase != Phase.gameOver) return;
    if (next != null && next.isValid) settings = next;
    seed = Random().nextInt(1 << 31);
    log.clear();
    final g = Game.create(playerNames: [for (final s in seats) s.name], seed: seed, settings: settings);
    c.startOver(g);
    for (var i = 1; i < seats.length; i++) {
      final peer = seats[i].peer;
      if (peer != null) _send(peer, _startFor(i));
    }
    _save();
    notifyListeners();
  }

  /// Applies an action for [seat] and tells every phone about it.
  String? _apply(int seat, GameAction action) {
    final c = controller!;
    final error = c.game.apply(seat, action);
    if (error != null) return error;
    final entry = LoggedAction(seat, action);
    log.add(entry);
    final msg = Applied(log.length - 1, entry, gameDigest(c.game));
    for (final s in seats) {
      if (s.peer != null) _send(s.peer!, msg);
    }
    c.changed();
    _save();
    return null;
  }

  void _updateNotice() {
    final c = controller;
    if (c == null) return;
    final away = [for (final s in seats.skip(1)) if (s.peer == null && !s.isBot) s.name];
    c.setNotice(away.isEmpty ? null : tr("Waiting for ${away.join(' and ')} to reconnect...", "Venter på at ${away.join(' og ')} kobler seg til igjen..."));
  }

  void _send(String peer, Message m) => link.send(peer, m.encode()).catchError((_) {});

  /// Stops hosting. With [pause] the game stays saved so it can be resumed
  /// later and the other phones wait for it; otherwise it ends for everyone.
  /// The host picked another house style: everyone sees it.
  void _restyle() {
    final me = seats.first;
    final photo = restyledPhoto(me.photo, PieceStyles.shared, plus: Plus.instance.owned);
    if (photo == me.photo) return;
    me.photo = photo;
    PhotoBook.instance.put(me.name, photo);
    for (final s in seats) {
      if (s.peer != null) _send(s.peer!, PlayerPhoto(me.name, photo));
    }
  }

  Future<void> close({bool pause = false}) async {
    if (_closed) return;
    _closed = true;
    PieceStyles.instance.removeListener(_restyle);
    final keep = pause && started && controller!.game.phase != Phase.gameOver;
    if (started && !keep) await SavedGames.saveHosted(null).catchError((_) {});
    if (started) _saveOnline(keep ? true : null);
    final l = link;
    if (l is RoomLink) l.roomCode.removeListener(_save);
    for (final s in seats) {
      if (s.peer != null) await link.send(s.peer!, HostLeft(paused: keep).encode()).catchError((_) {});
    }
    await _sub?.cancel();
    await link.stop().catchError((_) {});
  }
}

// --- Client -------------------------------------------------------------------

enum ClientStage { scanning, connecting, lobby, playing, reconnecting, ended }

/// Runs on a joining phone: finds a host, waits in its lobby, then mirrors
/// the host's game by applying the same actions in the same order.
class ClientSession extends ChangeNotifier {
  final ClientLink link;
  final String name;
  final String token;

  ClientStage stage = ClientStage.scanning;
  List<FoundGame> found = [];
  FoundGame? joined;
  List<String> lobby = [];

  /// Each lobby player's color, as indexes into [Palette.playerChoices].
  List<int> lobbyColors = [];
  GameSettings settings = const GameSettings();
  int? seat;
  GameController? controller;

  /// Why the session ended or why the last attempt failed, for the player.
  String? message;

  StartGame? _start;
  final List<LoggedAction> _log = [];
  bool _resyncing = false;
  int _badResyncs = 0;
  bool _closed = false;
  final _subs = <StreamSubscription>[];

  /// This player's picture, sent to the host when joining (and again when
  /// the player picks another house style).
  String? photo;

  /// This player's friend code and key: in a game kept on the server, they
  /// let it send a notification when it's this player's turn.
  final String? friendCode, friendKey;

  ClientSession(this.link, {required this.name, String? token, this.photo, this.friendCode, this.friendKey})
      : token = token ?? '${Random().nextInt(1 << 31)}-${DateTime.now().microsecondsSinceEpoch}' {
    PieceStyles.instance.addListener(_restyle);
  }

  /// Picked another house style: the others see it at once.
  void _restyle() {
    if (_closed) return;
    final next = restyledPhoto(photo, PieceStyles.shared, plus: Plus.instance.owned);
    if (next == photo) return;
    photo = next;
    final c = controller, me = c?.localSeat;
    if (c != null && me != null && me >= 0) PhotoBook.instance.put(c.nameOf(me), next);
    link.send(NewPhoto(next).encode()).catchError((_) {});
  }

  /// An online game kept on the server (not a phone hosting over Bluetooth).
  bool get onServer => link is TableLink;

  /// Lobby: the computer players' seats, and the room's creator.
  List<int> lobbyBots = [];
  int? owner;
  bool get isOwner => owner != null && owner == seat;

  /// Whether the server picked this phone to play the computer players.
  bool _keeper = false;

  AppLifecycleListener? _life;

  Hello get _hello => Hello(name, token, protocolVersion, photo, friendCode, friendKey);

  /// Tells the server whether the player is looking (else: notify them).
  void _watchPresence() {
    if (!onServer || _life != null) return;
    try {
      _life = AppLifecycleListener(onStateChange: (state) {
        if (_closed) return;
        if (state == AppLifecycleState.resumed) {
          link.send(const Presence(away: false).encode()).catchError((_) {});
        } else if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
          link.send(const Presence(away: true).encode()).catchError((_) {});
        }
      });
    } catch (_) {
      // No app around it (tests).
    }
  }

  /// The room's creator: computer players, starting, ending.
  void addBot() => link.send(const AddBot().encode()).catchError((_) {});

  /// The room's creator changes the settings; the server sends the lobby back.
  void changeSettings(GameSettings s) {
    if (!isOwner || !s.isValid || s == settings) return;
    settings = s;
    notifyListeners();
    link.send(ChangeSettings(s).encode()).catchError((_) {});
  }
  void removeBot(int seat) => link.send(RemoveBot(seat).encode()).catchError((_) {});
  void begin() => link.send(const BeginGame().encode()).catchError((_) {});
  Future<void> endForAll() async {
    await link.send(const EndForAll().encode()).catchError((_) {});
    _saveOnline(null);
  }

  Future<void> scan() async {
    if (_subs.isEmpty) {
      _subs
        ..add(link.found.listen((games) {
          found = games;
          notifyListeners();
        }, onError: (Object e) {
          // The game is gone: say so, and stop offering to go back to it.
          found = [];
          message = e is LinkException ? e.message : '$e';
          _saveOnline(null);
          notifyListeners();
        }))
        ..add(link.messages.listen(_onText))
        ..add(link.disconnected.listen((_) => _onDisconnected()));
    }
    _watchPresence();
    stage = ClientStage.scanning;
    message = null;
    notifyListeners();
    try {
      await link.startScan();
    } catch (e) {
      message = e.toString();
      notifyListeners();
    }
  }

  Future<void> join(FoundGame game) async {
    joined = game;
    stage = ClientStage.connecting;
    message = null;
    notifyListeners();
    await link.stopScan().catchError((_) {});
    try {
      await link.connect(game);
      await link.send(_hello.encode());
    } catch (e) {
      stage = ClientStage.scanning;
      message = tr("Couldn't connect: $e", "Kunne ikke koble til: $e");
      notifyListeners();
      await scan();
    }
  }

  void _onText(String text) {
    if (_closed) return;
    final Message m;
    try {
      m = Message.decode(text);
    } catch (_) {
      return;
    }
    switch (m) {
      case Lobby(:final names, :final you, :final colors, settings: final lobbySettings, :final bots, owner: final creator):
        lobby = names;
        lobbyColors = colors;
        settings = lobbySettings;
        seat = you;
        lobbyBots = bots;
        owner = creator;
        stage = ClientStage.lobby;
        // A room kept on the server can be gone back to, lobby and all.
        if (onServer) _saveOnline(false);
        _tellFriends();
        notifyListeners();
      case Keeper(:final on):
        _keeper = on;
        controller?.runBots = on;
      case StartGame():
        _rebuild(m);
      case Applied(:final index, :final entry, :final digest):
        _onApplied(index, entry, digest);
      case PlayerPhoto(name: final who, photo: final data):
        PhotoBook.instance.put(who, data);
      case Hurried(:final from, :final to):
        controller?.onHurried(from, to);
        if (to == seat && controller != null) {
          final who = controller!.nameOf(from);
          DesktopNotify.show(tr('$who says hurry up!', '$who ber deg skynde deg!'), tr("It's your turn.", 'Det er din tur.'), id: 'turn');
        }
      case Emoted(:final from, :final emoji):
        controller?.onEmote(from, emoji);
      case Said(:final from, :final text):
        controller?.onChat(from, text);
        if (from != seat && controller != null) {
          DesktopNotify.show(controller!.nameOf(from), text, id: 'chat');
        }
      case ErrorMessage(message: final text):
        controller?.showError(text);
      case Refused(message: final text):
        // Turned away (the game moved on without this phone's seat): no
        // point offering to rejoin it.
        _saveOnline(null);
        _end(tRule(text));
      case HostLeft(:final paused):
        if (paused && stage == ClientStage.playing) {
          _reconnect(tr('The host paused the game. Waiting for them to come back...', 'Verten har satt spillet på pause. Venter på at de kommer tilbake...'));
        } else {
          SavedGames.setLastJoined(null).catchError((_) {});
          _saveOnline(null);
          _end(tr('The host ended the game.', 'Verten avsluttet spillet.'));
        }
      default:
        break;
    }
  }

  void _rebuild(StartGame s) {
    // A start with a new seed is a rematch: a whole new game.
    final rematch = _start != null && _start!.seed != s.seed;
    _start = s;
    seat = s.you;
    settings = s.settings;
    final game = Game.create(playerNames: s.names, seed: s.seed, settings: s.settings);
    for (final e in s.log) {
      game.apply(e.player, e.action);
    }
    _log
      ..clear()
      ..addAll(s.log);
    _resyncing = false;
    final c = controller;
    if (c == null) {
      controller = GameController.networked(
        players: _setups(s.names, s.colors),
        seed: s.seed,
        settings: s.settings,
        localSeat: s.you,
        submit: _submit,
        requestHurry: () {
          final g = controller?.game;
          link.send(HurryUp(waiting: g == null ? null : waitingOn(g).toList()).encode()).catchError((_) {});
        },
        requestEmote: (e) => link.send(Emote(e).encode()).catchError((_) {}),
        canUndoRemote: () {
          final c = controller, me = seat;
          if (c == null || me == null || _log.isEmpty || stage != ClientStage.playing) return false;
          return canUndoLast(c.game, me, (_log.last.player, _log.last.action));
        },
        requestUndo: () => link.send(UndoRequest(at: _log.length).encode()).catchError((_) {}),
        trackerEnabled: s.tracker,
        bots: {...s.bots},
      )
        ..runBots = _keeper
        ..requestChat = ((t) => link.send(Chat(t).encode()).catchError((_) {}))
        ..requestRematch = (() => link.send(const RematchRequest().encode()).catchError((_) {}))
        // The room's creator may pick another kind of game for the next round.
        ..requestRematchWith = isOwner ? ((s) => link.send(RematchRequest(settings: s).encode()).catchError((_) {})) : null
        ..replaceGame(game);
    } else if (rematch) {
      c.startOver(game);
    } else {
      c.replaceGame(game);
      c.setNotice(null);
    }
    // The chat so far (from the server), shown as already read.
    final cc = controller;
    if (cc != null && cc.chat.isEmpty && s.chat.isNotEmpty) {
      cc.chat.addAll([for (final (from, text) in s.chat) ChatLine(from, text, DateTime(2000))]);
    }
    stage = ClientStage.playing;
    _tellFriends();
    final gameName = joined?.name;
    final l = link;
    if (l is OnlineClientLink) {
      _saveOnline(game.phase == Phase.gameOver ? null : false);
    } else if (gameName != null) {
      SavedGames.setLastJoined(game.phase == Phase.gameOver ? null : gameName).catchError((_) {});
    }
    notifyListeners();
  }

  void _onApplied(int index, LoggedAction entry, String digest) {
    final c = controller;
    if (c == null || _resyncing || index < _log.length) return;
    if (index > _log.length) return _resync();
    final me = seat;
    final wasWaiting = me != null && waitingOn(c.game).contains(me);
    final error = c.game.apply(entry.player, entry.action);
    _log.add(entry);
    // On the server a move the rules turn down changes nothing, on every
    // phone alike (phones check moves before sending, so it's rare).
    if (error != null && onServer) {
      c.changed();
      return;
    }
    if (error != null || (digest.isNotEmpty && gameDigest(c.game) != digest)) {
      // Rebuilding from the host's log fixes a missed message. If the copies
      // still disagree after that, something deeper is wrong; say so.
      if (++_badResyncs > 2) {
        c.setNotice(tr('This phone is out of sync with the host. Leave and rejoin the game.', 'Denne telefonen er ikke i takt med verten. Gå ut og bli med i spillet igjen.'));
        return;
      }
      return _resync();
    }
    _badResyncs = 0;
    if (c.game.phase == Phase.gameOver) {
      SavedGames.setLastJoined(null).catchError((_) {});
      _saveOnline(null);
    }
    // On the Mac, a notification if it just became this player's turn.
    if (me != null && !wasWaiting && waitingOn(c.game).contains(me)) {
      final where = joined?.name;
      DesktopNotify.show(tr('Your turn', 'Din tur'), where == null ? tr('Holmstead is waiting for you.', 'Holmstead venter på deg.') : tr('In $where', 'I $where'), id: 'turn');
    }
    c.changed();
  }

  void _resync() {
    _resyncing = true;
    link.send(const ResyncRequest().encode()).catchError((_) {});
  }

  /// Asks the host for color [color]. The new lobby list shows if it worked.
  void pickColor(int color) {
    if (stage != ClientStage.lobby) return;
    if ([for (var i = 0; i < lobbyColors.length; i++) if (i != seat) lobbyColors[i]].contains(color)) return;
    link.send(PickColor(color).encode()).catchError((_) {});
  }

  String? _submit(int player, GameAction action) {
    if (stage != ClientStage.playing) return 'Not connected to the host.';
    if (onServer) {
      // The server doesn't know the rules: check the move here, and send it
      // with the move number it should get and what it leads to.
      final copy = _copyOfGame();
      if (copy == null) return 'Not connected to the game.';
      final error = copy.apply(player, action);
      if (error != null) return error;
      link
          .send(WantAction(action,
                  player: player,
                  at: _log.length,
                  digest: gameDigest(copy),
                  waiting: waitingOn(copy).toList(),
                  over: copy.phase == Phase.gameOver,
                  points: [for (var p = 0; p < copy.playerCount; p++) copy.victoryPoints(p, includeHidden: false)],
                  round: copy.turn ~/ max(1, copy.playerCount) + 1)
              .encode())
          .catchError((_) {});
      return null;
    }
    link.send(WantAction(action).encode()).catchError((_) {});
    return null;
  }

  /// The game as the server has it, to try a move on.
  Game? _copyOfGame() {
    final s = _start;
    if (s == null) return null;
    final g = Game.create(playerNames: s.names, seed: s.seed, settings: s.settings);
    for (final e in _log) {
      g.apply(e.player, e.action);
    }
    return g;
  }

  Future<void> _onDisconnected() async {
    if (_closed || stage == ClientStage.ended) return;
    final game = joined;
    if (game == null) return;
    // A room kept on the server is still there: go straight back into the
    // lobby (going to another app drops the connection).
    if (onServer && stage == ClientStage.lobby) {
      await _reconnect(tr('Reconnecting...', 'Kobler til igjen...'));
      return;
    }
    if (stage != ClientStage.playing && stage != ClientStage.reconnecting) {
      stage = ClientStage.scanning;
      message = tr('Lost the connection to the host.', 'Mistet forbindelsen til verten.');
      notifyListeners();
      await scan();
      return;
    }
    await _reconnect(tr('Connection lost. Reconnecting...', 'Forbindelsen ble brutt. Kobler til igjen...'));
  }

  bool _reconnecting = false;

  /// Keeps trying to get back to the host until it answers or the player
  /// leaves. Every few tries it searches again, because a host that restarted
  /// can show up with a new Bluetooth address under the same name.
  Future<void> _reconnect(String notice) async {
    final game = joined;
    if (game == null || _reconnecting) return;
    _reconnecting = true;
    stage = ClientStage.reconnecting;
    controller?.setNotice(notice);
    notifyListeners();
    try {
      for (var attempt = 0; !_closed && stage == ClientStage.reconnecting; attempt++) {
        final target = _sameGame(joined!) ?? joined!;
        try {
          await link.connect(target);
          joined = target;
          await link.send(_hello.encode());
          return; // The host answers with the whole game, which ends reconnecting.
        } catch (_) {
          if (attempt % 3 == 2) {
            await link.startScan().catchError((_) {});
            await Future<void>.delayed(const Duration(seconds: 4));
            await link.stopScan().catchError((_) {});
          } else {
            await Future<void>.delayed(Duration(seconds: attempt < 6 ? 2 : 5));
          }
        }
      }
    } finally {
      _reconnecting = false;
    }
  }

  /// A game seen in the latest search that is the one this phone played in.
  FoundGame? _sameGame(FoundGame old) {
    for (final g in found) {
      if (g.id == old.id) return g;
    }
    for (final g in found) {
      if (g.name == old.name) return g;
    }
    return null;
  }

  void _end(String why) {
    stage = ClientStage.ended;
    _tellFriends();
    message = why;
    controller?.setNotice(why);
    notifyListeners();
  }

  /// Remembers the online game this phone is playing in, so it can rejoin
  /// after the app was closed. [left]: the player left on purpose; null
  /// forgets the game.
  void _saveOnline(bool? left) {
    final l = link;
    if (l is! OnlineClientLink) return;
    final name = joined?.name;
    (left == null
            ? SavedGames.forgetJoinedOnline(l.code)
            : SavedGames.setJoinedOnline(
                OnlineGame(host: false, code: l.code, name: name ?? l.code, password: l.password ?? '', left: left, at: OnlineGame.hourNow)))
        .catchError((_) {});
  }

  /// Friends see which online room this player is in, and can join it
  /// while it's still in the lobby.
  void _tellFriends() {
    if (!onServer) return;
    final room = joined?.id;
    if (_closed || stage == ClientStage.ended || room == null) {
      Friends.instance.at();
    } else {
      Friends.instance.at(room: room, open: stage == ClientStage.lobby, playing: stage == ClientStage.playing);
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    PieceStyles.instance.removeListener(_restyle);
    _tellFriends();
    _life?.dispose();
    // Leaving a game that's still going: it can still be rejoined from Rooms.
    if (stage == ClientStage.playing || stage == ClientStage.reconnecting) {
      final over = controller?.game.phase == Phase.gameOver;
      _saveOnline(over ? null : true);
    }
    for (final s in _subs) {
      await s.cancel();
    }
    await link.stopScan().catchError((_) {});
    await link.close().catchError((_) {});
  }

  @visibleForTesting
  int get logLength => _log.length;
  @visibleForTesting
  StartGame? get lastStart => _start;
}
