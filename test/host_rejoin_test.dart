import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/net/saved_games.dart';
import 'package:hexlands/net/session.dart';
import 'package:hexlands/net/transport.dart';
import 'package:hexlands/engine/game.dart';
import 'package:hexlands/engine/types.dart';
import 'dart:math';

import 'random_player.dart';

/// An online room without the internet: it has a code and key at once.
class FakeRoom implements RoomLink {
  final _events = StreamController<HostEvent>.broadcast();
  final code = ValueNotifier<String?>(null);
  @override
  Stream<HostEvent> get events => _events.stream;
  @override
  Future<void> start(String name) async => code.value = 'K7P2Q';
  @override
  Future<void> send(String peer, String text) async {}
  @override
  Future<void> stop() async {}
  @override
  ValueListenable<String?> get roomCode => code;
  @override
  String? get key => 'secret';
  @override
  String? get room => "Sondre's room";
  @override
  String get password => '';
  @override
  bool get listed => true;
}

Future<void> saved() => Future<void>.delayed(const Duration(milliseconds: 50));

void main() {
  setUp(() => SavedGames.store = MemoryStore());

  test('a game hosted online with a bot can be taken back after the app closes', () async {
    final host = HostSession(FakeRoom(), hostName: 'Me');
    await host.open();
    host.addBot();
    host.start();
    await saved();
    // The app is killed here: nothing more runs. Next start finds the game.
    final g = await SavedGames.hostedOnline();
    expect(g, isNotNull);
    expect(g!.host, isTrue);
    expect(g.code, 'K7P2Q');
    expect(g.key, 'secret');
    expect(g.left, isFalse, reason: 'closed, not left: the app asks to rejoin');
    expect(await SavedGames.hosted(), isNotNull);
  });

  test('leaving for now keeps it on the Rooms tab; ending it for everyone forgets it', () async {
    final host = HostSession(FakeRoom(), hostName: 'Me');
    await host.open();
    host.addBot();
    host.start();
    await saved();
    await host.close(pause: true);
    await saved();
    expect((await SavedGames.hostedOnline())?.left, isTrue);

    final again = HostSession(FakeRoom(), hostName: 'Me');
    await again.open();
    again.addBot();
    again.start();
    await saved();
    await again.close();
    await saved();
    expect(await SavedGames.hostedOnline(), isNull);
  });

  test('after many moves with a bot, the game still comes back', () async {
    final host = HostSession(FakeRoom(), hostName: 'Me');
    await host.open();
    host.addBot();
    final c = host.start();
    final rng = Random(3);
    var moves = 0;
    // Many moves, but stopping well short of someone winning (a won game
    // isn't one to come back to, so its save is cleared).
    for (var i = 0; i < 400 && moves < 80 && c.game.phase != Phase.gameOver; i++) {
      final (p, a) = randomMove(c.game, rng);
      if (c.submit!(p, a) == null) moves++;
    }
    expect(moves, greaterThan(50));
    await saved();
    expect(await SavedGames.hosted(), isNotNull, reason: 'the moves can be replayed');
    final g = await SavedGames.hostedOnline();
    expect(g, isNotNull);
    expect(g!.left, isFalse);
  });
}
