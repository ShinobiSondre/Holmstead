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
