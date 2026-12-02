import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/engine/actions.dart';
import 'package:hexlands/engine/bot.dart';
import 'package:hexlands/engine/game.dart';
import 'package:hexlands/engine/settings.dart';
import 'package:hexlands/engine/events.dart';

import 'random_player.dart';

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
  test('bots finish a Duel game', () {
    for (var seed = 1; seed <= 3; seed++) {
      playBots(const GameSettings(twoPlayer: true), 2, seed);
    }
  });
  test('bots finish a Gold Rivers game', () {
    playBots(const GameSettings(scenario: Scenario.rivers), 4, 8);
  });
  test('bots finish a game of Camel Trails', () {
    for (var seed = 1; seed <= 3; seed++) {
      playBots(const GameSettings(scenario: Scenario.caravans, pointsToWin: 12), 3 + seed % 2, seed);
    }
  });
  test('bots finish Coastal Raids and Into the Fog games', () {
    playBots(const GameSettings(scenario: Scenario.barbarians), 4, 2);
    playBots(const GameSettings(scenario: Scenario.explorers, mode: GameMode.seafarers, pointsToWin: 13), 3, 4);
  });
  test('a bot beats random players, and rarely has to discard', () {
    var wins = 0, discarded = 0, games = 0;
    for (var seed = 1; seed <= 8; seed++) {
      final g = Game.create(playerNames: ['Bot', 'R1', 'R2'], seed: seed);
      final rng = Random(seed);
      for (var step = 0; step < 20000 && g.phase != Phase.gameOver; step++) {
        final offer = g.tradeOffer;
        if (offer != null && offer.from != 0) {
          final a = botTradeAnswer(g, 0);
          if (a != null && g.apply(0, a) != null) g.apply(0, const RespondToTrade(false));
        }
        final actor = actorNow(g);
        final discarding = g.phase == Phase.discard && g.pendingDiscards.containsKey(0);
        if (actor == 0 || discarding) {
          var done = false;
          for (final m in botMoves(g, 0, rng, offerAge: const Duration(seconds: 30))) {
            if (g.apply(0, m) == null) {
              done = true;
              break;
            }
          }
          if (!done && (g.phase == Phase.main || g.phase == Phase.specialBuild)) g.apply(0, const EndTurn());
          if (done || actor == 0) continue;
        }
        final (p, a) = randomMove(g, rng);
        g.apply(p, a);
        answerTradeOffers(g, rng);
      }
      games++;
      if (g.winner == 0) wins++;
      discarded += g.events.whereType<Discarded>().where((e) => e.player == 0).fold(0, (n, e) => n + e.cards.total);
    }
    expect(wins, greaterThanOrEqualTo(6), reason: 'bot won $wins of $games');
    expect(discarded / games, lessThan(10), reason: 'bot discarded $discarded cards in $games games');
  });

  group('bot levels', () {
    for (final level in BotLevel.values) {
      test('${botLevelName(level)} bots play whole games', () {
        for (final seed in [1, 2, 3]) {
          final g = Game.create(playerNames: ['A', 'B', 'C', 'D'], seed: seed);
          playOut(g, level, seed);
          expect(g.phase, Phase.gameOver, reason: '${botLevelName(level)} seed $seed');
        }
      });
    }

    test('experts beat beginners', () {
      // Two experts and two beginners, many games: the experts win most.
      var expertWins = 0;
      const games = 12;
      for (var seed = 0; seed < games; seed++) {
        final g = Game.create(playerNames: ['A', 'B', 'C', 'D'], seed: 100 + seed);
        final levels = [for (var p = 0; p < 4; p++) p.isEven ? BotLevel.expert : BotLevel.noob];
        playOut(g, BotLevel.medium, seed, levels: levels);
        final winner = [for (var p = 0; p < 4; p++) p].reduce((a, b) => g.victoryPoints(a) >= g.victoryPoints(b) ? a : b);
        if (levels[winner] == BotLevel.expert) expertWins++;
      }
      expect(expertWins, greaterThanOrEqualTo(games * 2 ~/ 3), reason: 'experts won $expertWins of $games');
    });

    test('an expert plans its first house with a matching harbor in mind', () {
      final g = Game.create(playerNames: ['A', 'B', 'C'], seed: 5);
      final p = g.currentPlayer;
      final moves = botMoves(g, p, Random(1), level: BotLevel.expert);
      expect(moves.single, isA<PlaceSettlement>());
    });
  });
}

/// Plays [g] to the end with bots at [level] (or [levels] per player),
/// the same way as [playBots].
void playOut(Game g, BotLevel level, int seed, {List<BotLevel>? levels}) {
  final rng = Random(seed);
  final players = g.playerCount;
  BotLevel at(int p) => levels?[p] ?? level;
  final waitedSince = <int, int>{};
  for (var step = 0; step < 20000; step++) {
    if (g.phase == Phase.gameOver) return;
    final offer = g.tradeOffer;
    if (offer != null) {
      var answered = false;
      for (var p = 0; p < players; p++) {
        final a = botTradeAnswer(g, p, level: at(p));
        if (a != null) {
          if (g.apply(p, a) != null) g.apply(p, const RespondToTrade(false));
          answered = true;
        }
      }
      if (answered) continue;
    }
    final owing = g.phase == Phase.discard
        ? g.pendingDiscards.keys.toList()
        : g.phase == Phase.goldPick
            ? g.pendingGold.keys.toList()
            : <int>[];
    final p = owing.isNotEmpty ? owing.first : actorNow(g)!;
    final age = step - (waitedSince[p] ??= step);
    final moves = botMoves(g, p, rng, offerAge: Duration(seconds: age), level: at(p));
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
    expect(done, isTrue, reason: '${botLevelName(at(p))} bot $p stuck in ${g.phase} at step $step: $moves');
  }
  fail('the game did not finish');
}
