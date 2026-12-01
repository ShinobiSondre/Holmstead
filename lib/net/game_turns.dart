import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'online_transport.dart';
import 'saved_games.dart';

/// Keeps an eye on the player's other online games while they play one:
/// which of them are waiting for this player's move.
class GameTurns extends ChangeNotifier {
  GameTurns._();
  static final instance = GameTurns._();

  /// The player's games and, for each, whether it is waiting for them.
  List<OnlineGame> games = const [];
  final Map<String, bool> _mine = {};

  /// What the server last said about each game: players, points, turn.
  final Map<String, RoomInfo> info = {};

  /// The game being played now (not counted).
  String? _here;
  Timer? _timer;

  /// Other games where it is this player's turn.
  List<OnlineGame> get yourTurn => [for (final g in games) if (g.code != _here && _mine[g.code] == true) g];

  bool isYourTurn(String code) => code != _here && _mine[code] == true;

  /// The other games (not the one being played).
  List<OnlineGame> get others => [for (final g in games) if (g.code != _here) g];

  /// A game screen opened for [code]: look every half minute.
  void watch(String? code) {
    _here = code;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => check());
    check();
  }

  void stop(String? code) {
    if (_here != code) return;
    _timer?.cancel();
    _timer = null;
  }

  bool _checking = false;

  /// Asks the server about each game this phone is in.
  Future<void> check() async {
    if (_checking || !Online.available) return;
    _checking = true;
    try {
      final list = await SavedGames.joinedOnlineGames();
      final token = await SavedGames.playerToken();
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
      try {
        await Future.wait([
          for (final g in list)
            if (g.code != _here)
              () async {
                try {
                  final req = await client.postUrl(Uri.parse(Online.api).replace(path: '/room/${g.code}'));
                  req.headers.contentType = ContentType.json;
                  req.write(jsonEncode({'token': token}));
                  final res = await req.close().timeout(const Duration(seconds: 8));
                  final body = await res.transform(utf8.decoder).join();
                  if (res.statusCode == 404) {
                    // The game is gone from the server.
                    await SavedGames.forgetJoinedOnline(g.code);
                    _mine.remove(g.code);
                    return;
                  }
                  final j = jsonDecode(body) as Map;
                  if (j['over'] == true || j['seated'] == false) {
                    await SavedGames.forgetJoinedOnline(g.code);
                    _mine.remove(g.code);
                    return;
                  }
                  _mine[g.code] = j['mine'] == true;
                  if (j['names'] is List) info[g.code] = RoomInfo.fromJson(Map<String, Object?>.from(j));
                } catch (_) {
                  // No answer this time: keep what we knew.
                }
              }(),
        ]);
      } finally {
        client.close(force: true);
      }
      games = await SavedGames.joinedOnlineGames();
      notifyListeners();
    } catch (_) {
    } finally {
      _checking = false;
    }
  }

  /// For tests.
  @visibleForTesting
  void debugSet(List<OnlineGame> list, Map<String, bool> mine, {String? here}) {
    games = list;
    _mine
      ..clear()
      ..addAll(mine);
    _here = here;
    notifyListeners();
  }
}


/// One of your games, as the server last described it.
class RoomInfo {
  final List<String> names;
  final List<int> colors, points, waiting;
  final int you, round;
  final int? seed;
  final Map<String, Object?>? settings;
  const RoomInfo(
      {required this.names,
      required this.colors,
      required this.points,
      required this.waiting,
      required this.you,
      required this.round,
      this.seed,
      this.settings});

  factory RoomInfo.fromJson(Map<String, Object?> j) {
    List<int> ints(Object? v) => [for (final x in (v as List?) ?? const []) (x as num?)?.toInt() ?? 0];
    return RoomInfo(
      names: [for (final n in (j['names'] as List?) ?? const []) '$n'],
      colors: ints(j['colors']),
      points: ints(j['pts']),
      waiting: ints(j['wait']),
      you: (j['you'] as num?)?.toInt() ?? -1,
      round: (j['round'] as num?)?.toInt() ?? 0,
      seed: (j['seed'] as num?)?.toInt(),
      settings: j['set'] is Map ? Map<String, Object?>.from(j['set'] as Map) : null,
    );
  }

  int pointsOf(int p) => p < points.length ? points[p] : 0;

  /// Who has the most points (null before anyone has any).
  int? get leader {
    int? best;
    for (var p = 0; p < names.length; p++) {
      if (pointsOf(p) > 0 && (best == null || pointsOf(p) > pointsOf(best))) best = p;
    }
    return best;
  }
}
