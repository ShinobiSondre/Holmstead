import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart' show Color;
import 'package:hexlands/engine/actions.dart';
import 'package:hexlands/engine/game.dart';
import 'package:hexlands/engine/settings.dart';
import 'package:hexlands/engine/undo.dart';
import 'package:hexlands/engine/types.dart';
import 'package:hexlands/net/protocol.dart';
import 'package:hexlands/net/saved_games.dart';
import 'package:hexlands/net/session.dart';
import 'package:hexlands/net/transport.dart';
import 'package:hexlands/ui/game_controller.dart';
import 'package:hexlands/ui/palette.dart';

import 'random_player.dart';

/// Every kind of action, with non-default values.
final allActions = <GameAction>[
  const RollDice(),
  const PlaceSettlement(17),
  const PlaceRoad(41),
  const PlaceCity(3),
  const PlaceShip(60),
  const MoveShip(60, 61),
  PickGold(ResourceSet.of(ore: 1, wheat: 1)),
  const BuyDevCard(),
  const PlayKnight(),
  const PlayRoadBuilding(),
  const PlayYearOfPlenty(Resource.ore, Resource.sheep),
  const PlayMonopoly(Resource.wheat),
  DiscardCards(ResourceSet.of(wood: 2, ore: 1)),
  const MoveRobber(9),
  const StealFrom(2),
  BankTrade(ResourceSet.of(brick: 4), ResourceSet.of(wheat: 1)),
  ProposeTrade(ResourceSet.of(sheep: 1), ResourceSet.of(ore: 2)),
  const RespondToTrade(true),
  const ConfirmTrade(3),
  CounterTrade(ResourceSet.of(wheat: 1), ResourceSet.of(brick: 1)),
  const TakeCounter(2),
  const BuildBridge(17),
  const BuyWithCoins(Resource.ore),
  ForcedTrade(ResourceSet.of(wood: 1, sheep: 1)),
  const RobberToDesert(),
  const ReplenishTokens(),
  CamelBid(ResourceSet.of(sheep: 1, wheat: 2)),
  const PlaceCamel(17),
  const HireGuard(9),
  const AttackLair(30),
  const CancelTrade(),
  const EndTurn(),
];

/// A random action that is often illegal, to check that rejected actions
/// leave the game untouched.
GameAction junkAction(Random rng) {
  final r = Resource.values[rng.nextInt(5)];
  ResourceSet set() => ResourceSet([for (var i = 0; i < 5; i++) rng.nextInt(3)]);
  return switch (rng.nextInt(12)) {
    0 => const RollDice(),
    1 => PlaceSettlement(rng.nextInt(54)),
    2 => PlaceRoad(rng.nextInt(72)),
    3 => PlaceCity(rng.nextInt(54)),
    4 => const BuyDevCard(),
    5 => const PlayKnight(),
    6 => PlayMonopoly(r),
    7 => DiscardCards(set()),
    8 => MoveRobber(rng.nextInt(19)),
    9 => StealFrom(rng.nextInt(4)),
    10 => BankTrade(set(), set()),
    _ => const EndTurn(),
  };
}

/// One host phone and some joining phones, wired through a [LoopbackHub].
class Table {
  final hub = LoopbackHub(chunkSize: 20);
  late final HostSession host;
  final clients = <ClientSession>[];

  Table(int players, {int seed = 7, GameSettings settings = const GameSettings()}) {
    host = HostSession(hub.host, hostName: 'Host', seed: seed, settings: settings);
    for (var i = 1; i < players; i++) {
      clients.add(ClientSession(hub.newClient(), name: 'Phone $i'));
    }
  }

  Future<void> seatEveryone() async {
    await host.open();
    for (final c in clients) {
      await c.scan();
      await pumpEventQueue();
      expect(c.found.single.name, 'Host');
      await c.join(c.found.single);
      await pumpEventQueue();
    }
  }

  Future<void> start() async {
    await seatEveryone();
    host.start();
    await pumpEventQueue();
  }

  Game get game => host.controller!.game;

  /// The controller of the phone that plays [seat].
  GameController phone(int seat) => seat == 0 ? host.controller! : clients[seat - 1].controller!;

  List<String> get digests => [gameDigest(game), for (final c in clients) gameDigest(c.controller!.game)];

  /// Plays one random move on the phone it belongs to, then lets messages flow.
  Future<void> step(Random rng) async {
    final offer = game.tradeOffer;
    if (offer != null) {
      final waiting = [for (final p in game.players) if (p.id != offer.from && !offer.responses.containsKey(p.id)) p.id];
      if (waiting.isNotEmpty) {
        final p = waiting.first;
        final accept = game.players[p].hand.covers(offer.want) && rng.nextBool();
        expect(phone(p).act(p, RespondToTrade(accept)), isNull);
        await pumpEventQueue();
        return;
      }
    }
    final (p, a) = randomMove(game, rng);
    phone(p).act(p, a);
    await pumpEventQueue();
  }
}

void main() {
  group('protocol', () {
    test('every action survives encoding', () {
      for (final a in allActions) {
        final again = actionFromJson(actionToJson(a));
        expect(actionToJson(again), actionToJson(a));
        expect(again.runtimeType, a.runtimeType);
      }
    });

    test('every message survives encoding', () {
      final messages = <Message>[
        const Hello('Søndre 🎲', 'tok'),
        WantAction(BankTrade(ResourceSet.of(ore: 4), ResourceSet.of(wood: 1))),
        const ResyncRequest(),
        const Lobby(['A', 'B'], 1, colors: [4, 1], settings: GameSettings(pointsToWin: 12, bigMap: true)),
        const PickColor(3),
        const HurryUp(),
        const Hurried(1, 0),
        StartGame(
            seed: 99,
            settings: const GameSettings(pointsToWin: 8),
            names: ['A', 'B'],
            colors: [0, 1],
            you: 1,
            tracker: true,
            log: [
          const LoggedAction(0, PlaceSettlement(4)),
          const LoggedAction(1, EndTurn()),
        ]),
        const Applied(5, LoggedAction(1, PlayMonopoly(Resource.brick)), 'abc'),
        const ErrorMessage('No'),
        const Refused('Full'),
        const HostLeft(),
        const HostLeft(paused: true),
      ];
      for (final m in messages) {
        expect(Message.decode(m.encode()).encode(), m.encode());
      }
    });

    test('framing splits and rejoins messages, including multi-byte text', () {
      final d = Deframer();
      final out = <String>[];
      for (final m in ['{"a":"Søndre 🎲"}', '{}', 'x' * 500]) {
        for (final chunk in frame(m, 7)) {
          expect(chunk.length, lessThanOrEqualTo(7));
          out.addAll(d.add(chunk));
        }
      }
      expect(out, ['{"a":"Søndre 🎲"}', '{}', 'x' * 500]);
    });

    test('rejected actions never change the game, so phones replaying only accepted ones agree', () {
      for (var seed = 0; seed < 30; seed++) {
        final rng = Random(seed);
        final real = Game.create(playerNames: ['A', 'B', 'C'], seed: seed);
        final copy = Game.create(playerNames: ['A', 'B', 'C'], seed: seed);
        String? both(int p, GameAction a) {
          final error = real.apply(p, a);
          if (error == null) expect(copy.apply(p, a), isNull);
          return error;
        }

        for (var i = 0; i < 3000 && real.phase != Phase.gameOver; i++) {
          final offer = real.tradeOffer;
          final waiting = offer == null
              ? const <int>[]
              : [for (final p in real.players) if (p.id != offer.from && !offer.responses.containsKey(p.id)) p.id];
          if (waiting.isNotEmpty) {
            both(waiting.first, RespondToTrade(rng.nextBool()));
          } else {
            final (p, a) = rng.nextInt(3) == 0 ? (rng.nextInt(3), junkAction(rng)) : randomMove(real, rng);
            final before = gameDigest(real);
            if (both(p, a) != null) {
              expect(gameDigest(real), before, reason: 'rejected ${a.runtimeType} changed the game (seed $seed)');
            }
          }
          // Catches hidden changes too, like a rejected action using up a dice roll.
          expect(gameDigest(copy), gameDigest(real), reason: 'copies differ at step $i (seed $seed)');
        }
      }
    });
  });

  group('sessions', () {
    test('phones join the lobby and see each other', () async {
      final t = Table(3);
      await t.seatEveryone();
      expect([for (final s in t.host.seats) s.name], ['Host', 'Phone 1', 'Phone 2']);
      for (final c in t.clients) {
        expect(c.stage, ClientStage.lobby);
        expect(c.lobby, ['Host', 'Phone 1', 'Phone 2']);
      }
      expect(t.clients[1].seat, 2);
    });

    test('duplicate names get a number', () async {
      final hub = LoopbackHub();
      final host = HostSession(hub.host, hostName: 'Sam');
      await host.open();
      final c = ClientSession(hub.newClient(), name: 'Sam');
      await c.scan();
      await pumpEventQueue();
      await c.join(c.found.single);
      await pumpEventQueue();
      expect(c.lobby, ['Sam', 'Sam 2']);
    });

    for (final players in [2, 3, 4]) {
      test('a full $players-player game stays identical on every phone', () async {
        for (var seed = 0; seed < 4; seed++) {
          final t = Table(players, seed: seed);
          await t.start();
          for (final c in t.clients) {
            expect(c.stage, ClientStage.playing);
          }
          final rng = Random(seed);
          var steps = 0;
          while (t.game.phase != Phase.gameOver && steps++ < 4000) {
            await t.step(rng);
            final d = t.digests;
            expect(d.toSet().length, 1, reason: 'phones disagree after step $steps (seed $seed)');
          }
          expect(t.game.phase, Phase.gameOver, reason: 'seed $seed');
          for (final c in t.clients) {
            expect(c.controller!.game.winner, t.game.winner);
            expect(c.controller!.notice, isNull);
          }
        }
      }, timeout: const Timeout(Duration(minutes: 3)));
    }

    test('play again: a finished game starts over with the same people, on every phone', () async {
      final t = Table(2, seed: 3);
      await t.start();
      final rng = Random(3);
      var steps = 0;
      while (t.game.phase != Phase.gameOver && steps++ < 4000) {
        await t.step(rng);
      }
      expect(t.game.phase, Phase.gameOver);
      final firstSeed = t.host.seed;
      // The joining phone asks; the host starts the new game for everyone.
      t.clients.first.controller!.requestRematch!();
      await pumpEventQueue();
      expect(t.host.seed, isNot(firstSeed));
      expect(t.game.phase, isNot(Phase.gameOver));
      expect(t.host.controller!.recorded, isFalse);
      final c = t.clients.first.controller!;
      expect(c.game.phase, isNot(Phase.gameOver));
      expect(c.game.playerCount, 2);
      expect(t.digests.toSet().length, 1);
      // And it plays on, still in step.
      for (var i = 0; i < 200 && t.game.phase != Phase.gameOver; i++) {
        await t.step(rng);
      }
      expect(t.digests.toSet().length, 1);
    });

    for (final big in [false, true]) {
      test('a ${big ? 'big ' : ''}seafarers game stays identical on every phone', () async {
        for (var seed = 0; seed < 3; seed++) {
          final t = Table(3, seed: seed, settings: GameSettings(mode: GameMode.seafarers, bigMap: big, pointsToWin: 12));
          await t.start();
          expect(t.clients.first.controller!.game.isSeafarers, isTrue);
          final rng = Random(seed + 50);
          var steps = 0;
          while (t.game.phase != Phase.gameOver && steps++ < 6000) {
            await t.step(rng);
            expect(t.digests.toSet().length, 1, reason: 'phones disagree after step $steps (seed $seed)');
          }
        }
      }, timeout: const Timeout(Duration(minutes: 4)));
    }

    test('a phone can only act for its own seat', () async {
      final t = Table(2);
      await t.start();
      final turn = t.game.currentPlayer, other = 1 - turn;
      // The waiting phone tries to place for the player whose turn it is.
      final spot = t.game.legalSettlementSpots(turn).first;
      expect(t.phone(other).act(turn, PlaceSettlement(spot)), isNotNull);
      // And acting out of turn as itself is rejected by the host.
      final errors = t.phone(other).errorSerial;
      t.phone(other).act(other, PlaceSettlement(spot));
      await pumpEventQueue();
      expect(t.phone(other).errorSerial, greaterThan(errors));
      expect(t.game.vertexOwner[spot], isNull);
    });

    test('players pick their own colors, and taken colors are refused', () async {
      final t = Table(3);
      await t.seatEveryone();
      expect(t.host.colors, [0, 1, 2]);
      t.clients[0].pickColor(4);
      await pumpEventQueue();
      expect(t.host.colors, [0, 4, 2]);
      // Someone else's color can't be taken.
      expect(t.host.pickColor(0, 2), isFalse);
      expect(t.host.pickColor(0, 5), isTrue);
      await pumpEventQueue();
      for (final c in t.clients) {
        expect(c.lobbyColors, [5, 4, 2]);
      }
      t.host.start();
      await pumpEventQueue();
      final expected = [for (final i in [5, 4, 2]) Palette.playerChoices[i]];
      expect(t.host.controller!.colors, expected);
      for (final c in t.clients) {
        expect(c.controller!.colors, expected);
      }
    });

    test("the host's settings reach every phone", () async {
      final t = Table(2);
      await t.seatEveryone();
      t.host.changeSettings(const GameSettings(pointsToWin: 7));
      await pumpEventQueue();
      expect(t.clients.single.settings.pointsToWin, 7);
      t.host.start();
      await pumpEventQueue();
      expect(t.game.pointsToWin, 7);
      expect(t.clients.single.controller!.game.pointsToWin, 7);
      expect(t.digests.toSet().length, 1);
    });

    test('hurry up reaches the player whose turn it is', () async {
      final t = Table(3);
      await t.start();
      final turn = t.game.currentPlayer;
      final waiting = [0, 1, 2].firstWhere((p) => p != turn);
      expect(t.phone(turn).canHurry, isFalse);
      expect(t.phone(waiting).canHurry, isTrue);
      t.phone(waiting).hurry();
      await pumpEventQueue();
      final s = t.phone(turn).splash;
      expect(s, isA<HurrySplash>());
      expect((s as HurrySplash).from, waiting);
      // A second nudge right away is held back.
      t.phone(turn).dismissSplash();
      t.phone(waiting).hurry();
      await pumpEventQueue();
      expect(t.phone(turn).splash, isNull);
    });

    test('a dropped phone reconnects and catches up', () async {
      final t = Table(2, seed: 3);
      await t.start();
      final rng = Random(3);
      for (var i = 0; i < 60; i++) {
        await t.step(rng);
      }
      final client = t.clients.single;
      t.hub.drop(_linkOf(t, 0));
      // The reconnect loop connects right away on the loopback link.
      await pumpEventQueue();
      await pumpEventQueue();
      expect(client.stage, ClientStage.playing);
      expect(t.digests.toSet().length, 1);
      expect(client.controller!.notice, isNull);
      expect(t.host.controller!.notice, isNull);
      // Play on to the end.
      var steps = 0;
      while (t.game.phase != Phase.gameOver && steps++ < 4000) {
        await t.step(rng);
      }
      expect(t.digests.toSet().length, 1);
    });

    test('the host shows a notice while a phone is away', () async {
      final hub = LoopbackHub();
      final host = HostSession(hub.host, hostName: 'H');
      await host.open();
      final link = hub.newClient();
      final c = ClientSession(link, name: 'C');
      await c.scan();
      await pumpEventQueue();
      await c.join(c.found.single);
      await pumpEventQueue();
      host.start();
      await pumpEventQueue();
      await c.close(); // leaves for good
      await pumpEventQueue();
      expect(host.controller!.notice, contains('C'));
    });

    test('a game that already started refuses new phones', () async {
      final t = Table(2);
      await t.start();
      final late = ClientSession(t.hub.newClient(), name: 'Late');
      await late.scan();
      await pumpEventQueue();
      await late.join(late.found.single);
      await pumpEventQueue();
      expect(late.stage, ClientStage.ended);
      expect(late.message, contains('already started'));
    });

    test('the joining phone hears when the host leaves', () async {
      final t = Table(2);
      await t.start();
      await t.host.close();
      await pumpEventQueue();
      expect(t.clients.single.stage, ClientStage.ended);
      expect(t.clients.single.controller!.notice, contains('host ended'));
    });

    test('a phone that left gets its seat back when it rejoins', () async {
      final t = Table(3, seed: 2);
      await t.start();
      final rng = Random(2);
      for (var i = 0; i < 40; i++) {
        await t.step(rng);
      }
      final old = t.clients[1];
      await old.close();
      await pumpEventQueue();
      expect(t.host.controller!.notice, contains('Phone 2'));
      // Same phone, same saved identity, new connection.
      final again = ClientSession(t.hub.newClient(), name: 'Phone 2', token: old.token);
      await again.scan();
      await pumpEventQueue();
      await again.join(again.found.single);
      await pumpEventQueue();
      expect(again.stage, ClientStage.playing);
      expect(again.seat, 2);
      expect(gameDigest(again.controller!.game), gameDigest(t.game));
      expect(t.host.controller!.notice, isNull);
    });

    test('a phone that lost its saved identity still gets its seat back', () async {
      final t = Table(3, seed: 3);
      await t.start();
      final old = t.clients[0];
      await old.close();
      await pumpEventQueue();
      // A restarted phone with a new identity, same player name.
      final again = ClientSession(t.hub.newClient(), name: 'Phone 1', token: 'brand-new');
      await again.scan();
      await pumpEventQueue();
      await again.join(again.found.single);
      await pumpEventQueue();
      expect(again.stage, ClientStage.playing);
      expect(again.seat, 1);
      expect(gameDigest(again.controller!.game), gameDigest(t.game));
    });

    test('a paused host resumes the saved game and the phones reconnect', () async {
      await SavedGames.saveHosted(null);
      final t = Table(2, seed: 6);
      await t.start();
      final rng = Random(6);
      for (var i = 0; i < 50; i++) {
        await t.step(rng);
      }
      final before = gameDigest(t.game);
      await t.host.close(pause: true);
      await pumpEventQueue();
      final client = t.clients.single;
      expect(client.stage, ClientStage.reconnecting);
      expect(client.controller!.notice, contains('paused'));

      final save = await SavedGames.hosted();
      expect(save, isNotNull);
      final resumed = HostSession.resume(t.hub.host, save!);
      expect(gameDigest(resumed.controller!.game), before);
      expect(resumed.controller!.notice, contains('Phone 1'));
      await resumed.open();
      // The phone retries every couple of seconds.
      for (var i = 0; i < 80 && client.stage != ClientStage.playing; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(client.stage, ClientStage.playing);
      expect(gameDigest(client.controller!.game), before);
      expect(resumed.controller!.notice, isNull);
      expect(client.controller!.notice, isNull);
      await resumed.close();
      await client.close();
      expect(await SavedGames.hosted(), isNull, reason: 'ending the game drops the save');
    }, timeout: const Timeout(Duration(seconds: 30)));
  });

  group('undo', () {
    test('only your own builds and bank trades this turn can be taken back', () {
      final players = [const PlayerSetup('A', Color(0xFFE0443E)), const PlayerSetup('B', Color(0xFF2F6FDE))];
      final c = GameController(players: players, seed: 12, hideHandsBetweenTurns: false);
      final first = c.game.currentPlayer;
      expect(c.canUndo, isFalse);
      final before = gameDigest(c.game);
      c.act(first, PlaceSettlement(c.game.legalSettlementSpots(first).first));
      expect(c.canUndo, isTrue);
      c.undo();
      expect(gameDigest(c.game), before, reason: 'undo gives back the exact game');
      expect(c.history, isEmpty);
      // The starting house and road can both be taken back, even though the
      // road already handed the turn on...
      c.act(first, PlaceSettlement(c.game.legalSettlementSpots(first).first));
      c.act(first, PlaceRoad(c.game.legalRoadSpots(first).first));
      final next = c.game.currentPlayer;
      expect(next, isNot(first));
      expect(c.canUndo, isTrue);
      c.undo();
      expect(c.game.currentPlayer, first);
      expect(c.canUndo, isTrue, reason: 'the house is next');
      c.act(first, PlaceRoad(c.game.legalRoadSpots(first).first));
      // ...but not once the next player has moved.
      c.act(next, PlaceSettlement(c.game.legalSettlementSpots(next).first));
      expect(canUndoLast(c.game, first, c.history.last), isFalse, reason: 'the last move is no longer theirs');
      expect(canUndoLast(c.game, next, c.history.last), isTrue);
      expect(isUndoable(const RollDice()), isFalse);
      expect(isUndoable(const BuyDevCard()), isFalse);
      expect(isUndoable(const StealFrom(1)), isFalse);
    });

    test('a joining phone takes back a move and every phone agrees', () async {
      final t = Table(2, seed: 4);
      await t.start();
      final rng = Random(4);
      // Play on until a joining-phone move that can be undone comes up.
      var undone = false;
      for (var i = 0; i < 3000 && !undone && t.game.phase != Phase.gameOver; i++) {
        await t.step(rng);
        final last = t.host.log.isEmpty ? null : t.host.log.last;
        if (last != null && last.player == 1 && t.phone(1).canUndo) {
          final digests = <String>[];
          final replayed = replay(t.game, [for (final e in t.host.log.take(t.host.log.length - 1)) (e.player, e.action)],
              t.host.seed);
          digests.add(gameDigest(replayed));
          t.phone(1).undo();
          await pumpEventQueue();
          expect(t.digests.toSet().length, 1, reason: 'phones disagree after undo');
          expect(gameDigest(t.game), digests.single);
          undone = true;
        }
      }
      expect(undone, isTrue, reason: 'the random game should give a chance to undo');
      // And the game carries on normally afterwards.
      for (var i = 0; i < 200 && t.game.phase != Phase.gameOver; i++) {
        await t.step(rng);
        expect(t.digests.toSet().length, 1);
      }
    });
  });

  group('saved games', () {
    test('a saved game survives encoding', () {
      final g = SavedGame(
        seed: 42,
        settings: const GameSettings(mode: GameMode.seafarers, bigMap: true, pointsToWin: 14),
        seats: const [SavedSeat('A', 'host', 2), SavedSeat('B', 'tok', 5)],
        log: [const LoggedAction(0, PlaceSettlement(3)), LoggedAction(1, PickGold(ResourceSet.of(ore: 2)))],
        argbColors: const [0xFFE0443E, 0xFF2F6FDE],
        hideHands: false,
        tracker: true,
      );
      final again = SavedGame.fromJson(g.toJson());
      expect(again.toJson(), g.toJson());
    });

    test('pass and play continues exactly where it was left', () {
      final players = [const PlayerSetup('A', Color(0xFFE0443E)), const PlayerSetup('B', Color(0xFF2F6FDE))];
      final c = GameController(players: players, seed: 31, hideHandsBetweenTurns: false);
      final rng = Random(31);
      for (var i = 0; i < 300 && c.game.phase != Phase.gameOver; i++) {
        final offer = c.game.tradeOffer;
        if (offer != null) {
          c.act(offer.from, const CancelTrade());
          continue;
        }
        final (p, a) = randomMove(c.game, rng);
        c.act(p, a);
      }
      final again = GameController(players: players, seed: 31, hideHandsBetweenTurns: false)..restore(c.history);
      expect(gameDigest(again.game), gameDigest(c.game));
      expect(again.history.length, c.history.length);
      expect(again.splash, isNull, reason: 'old events are not announced again');
    });
  });
}

LoopbackClient _linkOf(Table t, int client) => t.clients[client].link as LoopbackClient;
