import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path_provider/path_provider.dart';

import 'package:shared_preferences/shared_preferences.dart';

import '../engine/actions.dart';
import '../engine/game.dart';
import '../engine/settings.dart';
import 'protocol.dart';

/// Where saves are kept. The app uses the phone's preferences; tests use memory.
/// Save versions this app can still continue: newer versions only added
/// options and moves, so older saves replay the same.
const compatibleSaves = {6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, protocolVersion};

abstract class KeyValueStore {
  Future<String?> read(String key);
  Future<void> write(String key, String? value);
}

class MemoryStore implements KeyValueStore {
  final _values = <String, String>{};
  @override
  Future<String?> read(String key) async => _values[key];
  @override
  Future<void> write(String key, String? value) async {
    if (value == null) {
      _values.remove(key);
    } else {
      _values[key] = value;
    }
  }
}

class PrefsStore implements KeyValueStore {
  @override
  Future<String?> read(String key) async => (await SharedPreferences.getInstance()).getString(key);
  @override
  Future<void> write(String key, String? value) async {
    final p = await SharedPreferences.getInstance();
    if (value == null) {
      await p.remove(key);
    } else {
      await p.setString(key, value);
    }
  }
}

/// Each value in a file of its own in the app's private folder. Written to
/// a temporary file first and then swapped in, one write at a time per key,
/// so a save is never half written. Used for games, which change after
/// every move: the phone's settings storage is slow with big values.
class FileStore implements KeyValueStore {
  Directory? _folder;
  final _queue = <String, Future<void>>{};

  Future<Directory> _dir() async {
    final known = _folder;
    if (known != null) return known;
    final d = Directory('${(await getApplicationSupportDirectory()).path}/saves');
    if (!d.existsSync()) d.createSync(recursive: true);
    return _folder = d;
  }

  @override
  Future<String?> read(String key) async {
    await _queue[key];
    final f = File('${(await _dir()).path}/$key.json');
    return f.existsSync() ? f.readAsString() : null;
  }

  @override
  Future<void> write(String key, String? value) {
    final job = (_queue[key] ?? Future<void>.value()).then((_) async {
      final f = File('${(await _dir()).path}/$key.json');
      if (value == null) {
        if (f.existsSync()) f.deleteSync();
        return;
      }
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(value, flush: true);
      tmp.renameSync(f.path);
    }).catchError((_) {});
    _queue[key] = job;
    return job;
  }
}

/// One seat in a saved hosted game.
class SavedSeat {
  final String name, token;
  final int color;
  const SavedSeat(this.name, this.token, this.color);
  List<Object?> toJson() => [name, token, color];
  factory SavedSeat.fromJson(List j) => SavedSeat(j[0] as String, j[1] as String, j[2] as int);
}

/// Everything needed to pick up a game again: the seed and settings rebuild
/// the board, and replaying [log] brings it to where it was.
class SavedGame {
  final int seed;
  final GameSettings settings;
  final List<SavedSeat> seats;
  final List<LoggedAction> log;

  /// Pass and play only: player colors as ARGB values, and the handoff screen.
  final List<int> argbColors;
  final bool hideHands;
  final bool tracker;

  const SavedGame({
    required this.seed,
    required this.settings,
    required this.seats,
    required this.log,
    this.argbColors = const [],
    this.hideHands = true,
    this.tracker = false,
  });

  Map<String, Object?> toJson() => {
        'seed': seed,
        'set': settings.toJson(),
        'seats': [for (final s in seats) s.toJson()],
        'log': [for (final e in log) e.toJson()],
        'argb': argbColors,
        'hide': hideHands,
        'tracker': tracker,
        'v': protocolVersion,
      };

  factory SavedGame.fromJson(Map<String, Object?> j) => SavedGame(
        seed: j['seed'] as int,
        settings: GameSettings.fromJson(j['set'] as Map<String, Object?>),
        seats: [for (final s in j['seats'] as List) SavedSeat.fromJson(s as List)],
        log: [for (final e in j['log'] as List) LoggedAction.fromJson(e as List)],
        argbColors: [for (final c in j['argb'] as List) c as int],
        hideHands: j['hide'] as bool,
        tracker: j['tracker'] as bool,
      );

  /// How far the game got, for the "continue" button.
  int get turnsPlayed => log.where((e) => e.action is EndTurn).length;
}

/// An online game this phone is still part of, so it can get back in after
/// the app was closed. [host] games are resumed from the hosted save with
/// the same room code and key; joined ones by joining the code again.
class OnlineGame {
  final bool host;
  final String code, name, password;
  final String key;
  final bool listed;

  /// The player left on purpose (from the game menu): no pop-up asking to
  /// rejoin, but it stays on the Rooms tab.
  final bool left;
  final int at;

  const OnlineGame({
    required this.host,
    required this.code,
    required this.name,
    this.password = '',
    this.key = '',
    this.listed = false,
    this.left = false,
    required this.at,
  });

  /// The time now, to the hour (so saving after every move rarely writes).
  static int get hourNow => DateTime.now().millisecondsSinceEpoch ~/ 3600000 * 3600000;

  OnlineGame copyWith({bool? left}) =>
      OnlineGame(host: host, code: code, name: name, password: password, key: key, listed: listed, left: left ?? this.left, at: at);

  Map<String, Object?> toJson() => {'host': host, 'code': code, 'name': name, 'pw': password, 'key': key, 'listed': listed, 'left': left, 'at': at};

  factory OnlineGame.fromJson(Map<String, Object?> j) => OnlineGame(
        host: j['host'] == true,
        code: '${j['code']}',
        name: '${j['name'] ?? ''}',
        password: '${j['pw'] ?? ''}',
        key: '${j['key'] ?? ''}',
        listed: j['listed'] == true,
        left: j['left'] == true,
        at: (j['at'] as num?)?.toInt() ?? 0,
      );
}

/// The phone's saved games and its player identity.
///
/// Storage problems never stop play: every read and write gives up after a
/// few seconds, and the phone then just carries on without the save.
class SavedGames {
  static KeyValueStore store = MemoryStore();

  /// Where games are saved (files on a phone); null: in [store] too.
  static KeyValueStore? gameStore;
  static const _gameKeys = {
    _hostedKey,
    _localKey,
    _joinedKey,
    'hosted_online_game',
    'joined_online_game',
    'joined_online_games',
    'debug_notes',
    _flagsKey,
    // Who this phone is in online games: losing it means losing your seat.
    _tokenKey,
  };

  static KeyValueStore _storeFor(String key) => _gameKeys.contains(key) ? gameStore ?? store : store;

  static const _tokenKey = 'player_token';
  static const _hostedKey = 'saved_hosted_game';
  static const _localKey = 'saved_local_game';
  static const _joinedKey = 'last_joined_game';
  static const _timeout = Duration(seconds: 3);

  static String? _token;

  static Future<String?> _read(String key) async {
    final games = _storeFor(key);
    try {
      final v = await games.read(key).timeout(_timeout);
      // Saved before games moved to files: still found the old way.
      if (v == null && !identical(games, store)) return await store.read(key).timeout(_timeout);
      return v;
    } catch (_) {
      return null;
    }
  }

  static Future<void> _write(String key, String? value) async {
    final games = _storeFor(key);
    try {
      await games.write(key, value).timeout(const Duration(seconds: 10));
    } catch (_) {}
    // An old copy left in the settings would come back after this one is gone.
    if (!identical(games, store)) store.write(key, null).catchError((_) {});
  }

  /// A random id for this phone, kept forever, so a host recognises it when
  /// it comes back and gives it its old seat.
  static Future<String> playerToken() async {
    final known = _token;
    if (known != null) return known;
    final saved = await _read(_tokenKey);
    if (saved != null) return _token = saved;
    final token = '${Random.secure().nextInt(1 << 30)}-${DateTime.now().microsecondsSinceEpoch}';
    _token = token;
    await _write(_tokenKey, token);
    return token;
  }

  static Future<SavedGame?> _load(String key) async {
    final text = await _read(key);
    if (text == null) return null;
    try {
      final j = jsonDecode(text) as Map<String, Object?>;
      // Saves from an older version can't be replayed reliably.
      if (!compatibleSaves.contains(j['v'])) {
        loadError = 'saved by version ${j['v']}';
        return null;
      }
      final save = SavedGame.fromJson(j);
      // A game that has already been won is not one to continue, even if
      // the save that cleared it didn't get written in time.
      if (_isFinished(save)) {
        await _write(key, null);
        return null;
      }
      return save;
    } catch (e) {
      loadError = '$e';
      note("couldn't load $key: $e");
      return null;
    }
  }

  static bool _isFinished(SavedGame save) {
    final g = Game.create(
      playerNames: [for (final seat in save.seats) seat.name],
      seed: save.seed,
      settings: save.settings,
    );
    for (final e in save.log) {
      g.apply(e.player, e.action);
      if (g.phase == Phase.gameOver) return true;
    }
    return false;
  }

  static Future<SavedGame?> hosted() => _load(_hostedKey);
  static Future<SavedGame?> local() => _load(_localKey);

  static Future<void> saveHosted(SavedGame? g) => _write(_hostedKey, g == null ? null : jsonEncode(g.toJson()));
  static Future<void> saveLocal(SavedGame? g) => _write(_localKey, g == null ? null : jsonEncode(g.toJson()));

  static const _choicesKey = 'last_choices';

  /// The remembered choices, kept in memory once read (for this [store]).
  static Map<String, Object?>? _choices;
  static KeyValueStore? _choicesStore;

  /// Reads and writes of the choices run one after another. Several screens
  /// remember things at once (sound, language, name, picture); without this
  /// two of them could each read the old choices and the second write would
  /// throw away what the first one saved.
  static Future<void> _queue = Future.value();

  static Future<T> _oneAtATime<T>(Future<T> Function() job) {
    final result = _queue.then((_) => job());
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }

  /// The player's own name and picture are also kept under a key of their
  /// own, so they survive even if the choices are ever lost.
  static const _profileKey = 'my_profile';

  /// Reads the choices, or null if storage didn't answer. Right after an
  /// update the first read can be slow; treating that as "nothing saved"
  /// and then saving would wipe the name and picture, so it never does.
  static Future<Map<String, Object?>?> _tryLoadChoices() async {
    final cached = _choices;
    if (cached != null && identical(_choicesStore, store)) return cached;
    String? text, profile;
    try {
      text = await store.read(_choicesKey).timeout(const Duration(seconds: 10));
      profile = await store.read(_profileKey).timeout(const Duration(seconds: 10));
    } catch (_) {
      return null;
    }
    Map<String, Object?> parsed = {};
    if (text != null) {
      try {
        parsed = Map<String, Object?>.from(jsonDecode(text) as Map);
      } catch (_) {}
    }
    if (profile != null) {
      try {
        final p = Map<String, Object?>.from(jsonDecode(profile) as Map);
        for (final k in const ['me', 'photo']) {
          if (parsed[k] == null && p[k] != null) parsed[k] = p[k];
        }
      } catch (_) {}
    }
    _choicesStore = store;
    return _choices = parsed;
  }

  /// What the player picked last time on the start screen and in the lobby,
  /// so it's all filled in again next time.
  static Future<Map<String, Object?>> choices() =>
      _oneAtATime(() async => Map.of(await _tryLoadChoices() ?? await _tryLoadChoices() ?? const {}));

  /// Merges [values] into the remembered choices and saves them. If the
  /// saved choices can't be read, nothing is written rather than risk
  /// overwriting them.
  static Future<void> remember(Map<String, Object?> values) => _oneAtATime(() async {
        final all = await _tryLoadChoices() ?? await _tryLoadChoices();
        if (all == null) return;
        all.addAll(values);
        await _write(_choicesKey, jsonEncode(all));
        if (values.containsKey('me') || values.containsKey('photo')) {
          await _write(_profileKey, jsonEncode({'me': all['me'], 'photo': all['photo']}));
        }
      });

  static const _flagsKey = 'flags';
  static Map<String, Object?>? _flags;
  static KeyValueStore? _flagsStore;

  /// Small things the app remembers for good (the tour was shown, when a
  /// rating was asked for), kept in a file of their own like games.
  static Future<Map<String, Object?>> flags() async {
    final known = _flags;
    final where = _storeFor(_flagsKey);
    if (known != null && identical(_flagsStore, where)) return known;
    _flagsStore = where;
    final text = await _read(_flagsKey);
    var map = <String, Object?>{};
    if (text != null) {
      try {
        map = Map<String, Object?>.from(jsonDecode(text) as Map);
      } catch (_) {}
    }
    return _flags = map;
  }

  static Future<void> setFlags(Map<String, Object?> values) async {
    final all = await flags();
    all.addAll(values);
    await _write(_flagsKey, jsonEncode(all));
  }

  static const _notesKey = 'debug_notes';
  static List<String>? _notes;

  /// A short diary of what happened to online games on this phone (saved,
  /// cleared, couldn't load), so a problem on a real phone can be seen.
  static Future<void> note(String text) async {
    final notes = _notes ??= [...?(await _read(_notesKey))?.split('\n').where((l) => l.isNotEmpty)];
    final t = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    notes.add('${two(t.day)}.${two(t.month)} ${two(t.hour)}:${two(t.minute)}:${two(t.second)} $text');
    while (notes.length > 30) {
      notes.removeAt(0);
    }
    await _write(_notesKey, notes.join('\n'));
  }

  static Future<List<String>> notes() async => _notes ??= [...?(await _read(_notesKey))?.split('\n').where((l) => l.isNotEmpty)];

  /// Why the last saved game couldn't be loaded, if it couldn't.
  static String? loadError;

  static const _hostedOnlineKey = 'hosted_online_game';
  static const _joinedOnlineKey = 'joined_online_game';

  /// Online games older than this are long over.
  static const _onlineMaxAge = Duration(hours: 24);
  static final _lastOnline = <String, String?>{};
  static KeyValueStore? _onlineStore;

  static Future<OnlineGame?> _onlineGame(String key) async {
    final text = await _read(key);
    if (text == null) return null;
    try {
      final g = OnlineGame.fromJson(Map<String, Object?>.from(jsonDecode(text) as Map));
      if (DateTime.now().millisecondsSinceEpoch - g.at > _onlineMaxAge.inMilliseconds) return null;
      return g;
    } catch (_) {
      return null;
    }
  }

  static Future<void> _setOnline(String key, OnlineGame? g) async {
    final text = g == null ? null : jsonEncode(g.toJson());
    // Saved after every move: only write when something changed.
    if (!identical(_onlineStore, store)) {
      _onlineStore = store;
      _lastOnline.clear();
    }
    if (_lastOnline.containsKey(key) && _lastOnline[key] == text) return;
    try {
      await _storeFor(key).write(key, text).timeout(const Duration(seconds: 10));
      _lastOnline[key] = text;
    } catch (_) {
      _lastOnline.remove(key); // Try again with the next save.
    }
    if (!identical(_storeFor(key), store)) store.write(key, null).catchError((_) {});
  }

  /// The online game this phone hosts (its moves are in [hosted]).
  static Future<OnlineGame?> hostedOnline() => _onlineGame(_hostedOnlineKey);

  static Future<void> setHostedOnline(OnlineGame? g) => _setOnline(_hostedOnlineKey, g);

  /// Online games this phone is in and that haven't finished: several can
  /// go on at once (with the same people or not), newest first.
  static const _joinedListKey = 'joined_online_games';

  /// Games on the server wait for each player's move, so a game that is
  /// played a few moves a day lasts; one untouched for this long is over.
  static const _joinedMaxAge = Duration(days: 14);

  static Future<List<OnlineGame>> joinedOnlineGames() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final text = await _read(_joinedListKey);
    var list = <OnlineGame>[];
    if (text != null) {
      try {
        list = [
          for (final j in jsonDecode(text) as List) OnlineGame.fromJson(Map<String, Object?>.from(j as Map)),
        ];
      } catch (_) {}
    } else {
      // Saved before several games at once: the one game, under its old key.
      final old = await _onlineGame(_joinedOnlineKey);
      if (old != null) list = [old];
    }
    list.removeWhere((g) => now - g.at > _joinedMaxAge.inMilliseconds);
    list.sort((a, b) => b.at.compareTo(a.at));
    return list;
  }

  /// The online game this phone joined most recently and hasn't finished.
  static Future<OnlineGame?> joinedOnline() async => (await joinedOnlineGames()).firstOrNull;

  /// Keeps [g] among the joined games (replacing the one with its code).
  static Future<void> setJoinedOnline(OnlineGame g) => _changeJoined((list) {
        final i = list.indexWhere((x) => x.code == g.code);
        if (i >= 0) {
          list[i] = g;
        } else {
          list.insert(0, g);
        }
      });

  /// Forgets the joined game with [code] (it's over, or the player left it).
  static Future<void> forgetJoinedOnline(String code) => _changeJoined((list) => list.removeWhere((x) => x.code == code));

  static Future<void> _changeJoined(void Function(List<OnlineGame>) change) => _oneAtATime(() async {
        final list = await joinedOnlineGames();
        final before = jsonEncode([for (final g in list) g.toJson()]);
        change(list);
        final after = jsonEncode([for (final g in list) g.toJson()]);
        // Saved after every move: only write when something changed.
        if (after == before && _joinedWritten) return;
        _joinedWritten = true;
        await _write(_joinedListKey, after);
        await _write(_joinedOnlineKey, null);
      });
  static bool _joinedWritten = false;

  /// The name of the hosted game this phone last played in, to offer a rejoin.
  static Future<String?> lastJoined() => _read(_joinedKey);
  static Future<void> setLastJoined(String? name) => _write(_joinedKey, name);
}
