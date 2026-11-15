import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/engine/actions.dart';
import 'package:hexlands/engine/game.dart';
import 'package:hexlands/engine/settings.dart';
import 'package:hexlands/engine/bot.dart';
import 'package:hexlands/net/protocol.dart';
import 'package:hexlands/net/session.dart';
import 'package:hexlands/net/transport.dart';

import 'random_player.dart';

/// The server's part of a game kept on the server (map-service/table.js),
/// in miniature: it orders moves by number and knows nothing of the rules.
class FakeTable {
  final seats = <Map<String, Object?>>[]; // name, token, bot
  final links = <FakeLink>[];
  final log = <List<Object?>>[];
  String owner = 'A';
  bool started = false, over = false;
  int seed = 7;
  final pushed = <int>[];
  List<int> wait = [];

  int seatOf(FakeLink l) => seats.indexWhere((s) => s['token'] == l.token && s['bot'] != true);
  List<int> get bots => [for (var i = 0; i < seats.length; i++) if (seats[i]['bot'] == true) i];

  Map<String, Object?> startFor(int i) => {
        't': 'start',
        'seed': seed,
        'set': const GameSettings().toJson(),
        'names': [for (final s in seats) s['name']],
        'colors': [for (var k = 0; k < seats.length; k++) k],
        'you': i,
        'tracker': false,
        'log': log,
        'bots': bots,
      };

  void to(FakeLink l, Map<String, Object?> m) => scheduleMicrotask(() => l.deliver(jsonEncode(m)));
  void all(Map<String, Object?> m) {
    for (final l in links) {
      if (l.token != null) to(l, m);
    }
  }

  void keeper() {
    final first = links.where((l) => l.token != null && !l.away).firstOrNull;
    for (final l in links) {
      if (l.token != null) to(l, {'t': 'keeper', 'on': l == first});
    }
  }

  void receive(FakeLink l, String text) {
    final m = jsonDecode(text) as Map<String, Object?>;
    if (m['t'] == 'hello') {
      l.token = m['token'] as String;
      if (seatOf(l) < 0) seats.add({'name': m['name'], 'token': l.token, 'bot': false});
      if (started) {
        to(l, startFor(seatOf(l)));
      } else {
        for (final o in links.where((o) => o.token != null)) {
          to(o, {
            't': 'lobby',
            'names': [for (final s in seats) s['name']],
            'you': seatOf(o),
            'colors': [for (var k = 0; k < seats.length; k++) k],
            'set': const GameSettings().toJson(),
            'bots': bots,
            'owner': seats.indexWhere((s) => s['token'] == owner),
          });
        }
      }
      keeper();
      return;
    }
    final i = seatOf(l);
    switch (m['t']) {
      case 'addbot':
        if (l.token == owner) seats.add({'name': 'Ada', 'token': 'bot', 'bot': true});
      case 'go':
        if (l.token != owner) return;
        started = true;
        for (final o in links) {
          if (o.token != null) to(o, startFor(seatOf(o)));
        }
        keeper();
      case 'want':
        final p = (m['p'] as int?) ?? i;
        if (p != i && seats[p]['bot'] != true) return;
        if (m['n'] != log.length) {
          if (p == i) to(l, startFor(i));
          return;
        }
        final entry = [p, m['a']];
        all({'t': 'did', 'n': log.length, 'a': entry, 'h': m['h'] ?? ''});
        log.add(entry);
        over = m['o'] == true;
        final w = (m['w'] as List).cast<int>();
        for (final s in w) {
          if (!wait.contains(s) && seats[s]['bot'] != true && links.any((o) => o.token == seats[s]['token'] && o.away)) pushed.add(s);
        }
        wait = w;
      case 'undo':
        if (m['n'] == log.length && log.isNotEmpty && log.last[0] == i) {
          log.removeLast();
          for (final o in links) {
            if (o.token != null) to(o, startFor(seatOf(o)));
          }
        }
      case 'resync':
        to(l, startFor(i));
      case 'away':
        l.away = true;
        keeper();
      case 'here':
        l.away = false;
        keeper();
    }
  }
}

class FakeLink implements TableLink {
  final FakeTable table;
  String? token;
  bool away = false;
  FakeLink(this.table);
  final _found = StreamController<List<FoundGame>>.broadcast();
  final _messages = StreamController<String>.broadcast();
  final _disconnected = StreamController<void>.broadcast();
  void deliver(String text) => _messages.add(text);
  @override
  Stream<List<FoundGame>> get found => _found.stream;
  @override
  Stream<String> get messages => _messages.stream;
  @override
  Stream<void> get disconnected => _disconnected.stream;
  @override
  Future<void> startScan() async => scheduleMicrotask(() => _found.add([const FoundGame('ABCDE', 'Test room', 'ABCDE')]));
  @override
  Future<void> stopScan() async {}
  @override
  Future<void> connect(FoundGame game) async => table.links.add(this);
  @override
  Future<void> send(String text) async => table.receive(this, text);
  @override
  Future<void> close() async => table.links.remove(this);
}

Future<ClientSession> joinAs(FakeTable t, String name, String token) async {
  final s = ClientSession(FakeLink(t), name: name, token: token);
  await s.scan();
  await pumpEventQueue();
  await s.join(s.found.single);
  await pumpEventQueue();
  return s;
}

void main() {
  test('a game kept on the server: two phones and a bot play it through, in step', () async {
    final t = FakeTable();
    final anna = await joinAs(t, 'Anna', 'A');
    final bo = await joinAs(t, 'Bo', 'B');
    expect(anna.isOwner, isTrue);
    expect(bo.isOwner, isFalse);
    anna.addBot();
    await pumpEventQueue();
    anna.begin();
    await pumpEventQueue();
    anna.controller!.dismissStartingRoll();
    bo.controller!.dismissStartingRoll();
    expect(anna.stage, ClientStage.playing);
    expect(bo.stage, ClientStage.playing);
    expect(anna.controller!.bots, {2});
    expect(anna.controller!.runBots, isTrue, reason: 'Anna is first: she plays the bot');
    expect(bo.controller!.runBots, isFalse);

    final rng = Random(5);
    final phones = [anna, bo];
    for (var step = 0; step < 1500; step++) {
      final g = anna.controller!.game;
      if (g.phase == Phase.gameOver) break;
      final who = waitingOn(g);
      if (who.contains(2) && who.length == 1) {
        // The bot's turn: Anna's phone moves for it, on a timer.
        await Future<void>.delayed(const Duration(milliseconds: 900));
        await pumpEventQueue();
        continue;
      }
      final p = who.firstWhere((x) => x != 2, orElse: () => -1);
      if (p < 0) {
        await pumpEventQueue();
        continue;
      }
      final (mover, a) = randomMove(g, rng);
      if (mover != p) {
        await pumpEventQueue();
        continue;
      }
      phones[p].controller!.submit!(p, a);
      await pumpEventQueue();
      if (t.log.length > 60 && t.log.any((e) => e[0] == 2)) break;
    }
    expect(t.log.length, greaterThan(30), reason: 'the game moved on, bots included');
    expect(t.log.any((e) => e[0] == 2), isTrue, reason: 'the bot played');
    expect(gameDigest(bo.controller!.game), gameDigest(anna.controller!.game));
    await anna.close();
    await bo.close();
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('a move sent for a number that is taken is turned away and the phone catches up', () async {
    final t = FakeTable();
    final anna = await joinAs(t, 'Anna', 'A');
    final bo = await joinAs(t, 'Bo', 'B');
    anna.begin();
    await pumpEventQueue();
    final g = anna.controller!.game;
    final p = waitingOn(g).first;
    final (_, a) = randomMove(g, Random(1));
    // Both phones send move number 0 for the same player: only one counts.
    final phone = p == 0 ? anna : bo;
    phone.controller!.submit!(p, a);
    t.receive(phone.link as FakeLink, jsonEncode(WantAction(a, player: p, at: 0, digest: '', waiting: const []).toJson()));
    await pumpEventQueue();
    expect(t.log.length, 1);
    expect(gameDigest(bo.controller!.game), gameDigest(anna.controller!.game));
    await anna.close();
    await bo.close();
  });

  test('your own last move can be taken back', () async {
    final t = FakeTable();
    final anna = await joinAs(t, 'Anna', 'A');
    final bo = await joinAs(t, 'Bo', 'B');
    anna.begin();
    await pumpEventQueue();
    final g = anna.controller!.game;
    final p = waitingOn(g).first;
    final phone = p == 0 ? anna : bo;
    final before = gameDigest(g);
    final (_, a) = randomMove(g, Random(2));
    phone.controller!.submit!(p, a);
    await pumpEventQueue();
    expect(t.log.length, 1);
    if (phone.controller!.canUndo) {
      phone.controller!.undo();
      await pumpEventQueue();
      expect(t.log.length, 0);
      expect(gameDigest(anna.controller!.game), before);
    }
    await anna.close();
    await bo.close();
  });

  test('a player who is away gets told when it is their turn', () async {
    final t = FakeTable();
    final anna = await joinAs(t, 'Anna', 'A');
    final bo = await joinAs(t, 'Bo', 'B');
    anna.begin();
    await pumpEventQueue();
    (bo.link as FakeLink).away = true;
    (anna.link as FakeLink).away = true;
    final rng = Random(9);
    for (var i = 0; i < 300 && t.pushed.isEmpty; i++) {
      final g = anna.controller!.game;
      final p = waitingOn(g).first;
      final (mover, a) = randomMove(g, rng);
      if (mover == p) (p == 0 ? anna : bo).controller!.submit!(p, a);
      await pumpEventQueue();
    }
    expect(t.pushed, isNotEmpty);
    await anna.close();
    await bo.close();
  });
}
