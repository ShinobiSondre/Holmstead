import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/engine/actions.dart';
import 'package:hexlands/engine/bot.dart';
import 'package:hexlands/engine/game.dart';
import 'package:hexlands/engine/settings.dart';

/// Plays a whole game with computer players only. Every step some move
/// must be accepted, so the bots never get stuck.
int playBots(GameSettings settings, int players, int seed) {
  final g = Game.create(playerNames: List.generate(players, (i) => 'Bot $i'), seed: seed, settings: settings);
  final rng = Random(seed);
  final waitedSince = <int, int>{};
  for (var step = 0; step < 20000; step++) {
    if (g.phase == Phase.gameOver) return step;
    final offer = g.tradeOffer;
    if (offer != null) {
      var answered = false;
      for (var p = 0; p < players; p++) {
        final a = botTradeAnswer(g, p);
        if (a != null) {
          if (g.apply(p, a) != null) g.apply(p, const RespondToTrade(false));
          answered = true;
        }
      }
      if (answered) continue;
    }
    // Discards and gold can come from anyone owing them.
    final owing = g.phase == Phase.discard
        ? g.pendingDiscards.keys.toList()
        : g.phase == Phase.goldPick
            ? g.pendingGold.keys.toList()
            : <int>[];
    final p = owing.isNotEmpty ? owing.first : actorNow(g)!;
    final age = step - (waitedSince[p] ??= step);
    final moves = botMoves(g, p, rng, offerAge: Duration(seconds: age));
    if (moves.isEmpty) continue;
    waitedSince.remove(p);
    var done = false;
    for (final m in moves) {
      if (g.apply(p, m) == null) {
        done = true;
        break;
      }
    }
    if (!done && (g.phase == Phase.main || g.phase == Phase.specialBuild)) done = g.apply(p, const EndTurn()) == null;
    expect(done, isTrue, reason: 'bot $p stuck in ${g.phase} at step $step: $moves');
  }
  fail('the game did not finish');
}

void main() {
  test('bots finish a base game', () {
    for (var seed = 1; seed <= 4; seed++) {
      playBots(const GameSettings(), 4, seed);
    }
  });
  test('bots finish a 6 player game', () {
    playBots(const GameSettings(), 6, 3);
  });
  test('bots finish seafarers and knights games', () {
    playBots(const GameSettings(mode: GameMode.seafarers), 3, 5);
    playBots(const GameSettings(knights: true, pointsToWin: 13), 4, 6);
  });
  test('bots finish a Catan for two game', () {
    for (var seed = 1; seed <= 3; seed++) {
      playBots(const GameSettings(twoPlayer: true), 2, seed);
    }
  });
  test('bots finish a Rivers of Catan game', () {
    playBots(const GameSettings(scenario: Scenario.rivers), 4, 8);
  });
  test('bots finish a game of The Caravans', () {
    for (var seed = 1; seed <= 3; seed++) {
      playBots(const GameSettings(scenario: Scenario.caravans, pointsToWin: 12), 3 + seed % 2, seed);
    }
  });
  test('bots finish Barbarian Attack and Explorers & Pirates games', () {
    playBots(const GameSettings(scenario: Scenario.barbarians), 4, 2);
    playBots(const GameSettings(scenario: Scenario.explorers, mode: GameMode.seafarers, pointsToWin: 13), 3, 4);
  });
}
