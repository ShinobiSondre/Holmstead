import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/net/game_turns.dart';
import 'package:hexlands/net/saved_games.dart';
import 'package:hexlands/ui/game_controller.dart';
import 'package:hexlands/ui/game_screen.dart';

void main() {
  testWidgets('switch games: the button lights up when another game waits for you', (tester) async {
    SavedGames.store = MemoryStore();
    tester.view.physicalSize = const Size(412, 915) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final now = OnlineGame.hourNow;
    final here = OnlineGame(host: false, code: 'AAAAA', name: 'Friday', at: now);
    final other = OnlineGame(host: false, code: 'BBBBB', name: 'Friday again', at: now);
    final quiet = OnlineGame(host: false, code: 'CCCCC', name: 'Work', at: now);
    await tester.runAsync(() async {
      for (final g in [here, other, quiet]) {
        await SavedGames.setJoinedOnline(g);
      }
    });
    final players = [const PlayerSetup('A', Color(0xFFE0443E)), const PlayerSetup('B', Color(0xFF2F6FDE))];
    final c = GameController(players: players, seed: 4, hideHandsBetweenTurns: false);
    c.dismissStartingRoll();
    await tester.pumpWidget(MaterialApp(home: GameScreen(controller: c, inviteRoom: 'AAAAA')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('switch-games')), findsOneWidget);

    GameTurns.instance.debugSet([here, other, quiet], {'AAAAA': true, 'BBBBB': true, 'CCCCC': false}, here: 'AAAAA');
    await tester.pump(const Duration(milliseconds: 300));
    expect(GameTurns.instance.yourTurn.map((g) => g.code), ['BBBBB'], reason: 'not the game being played');
    expect(find.text('1'), findsWidgets, reason: 'a badge with how many games wait');

    GameTurns.instance.debugSet([here, other, quiet], {'BBBBB': false}, here: 'AAAAA');
    await tester.pump(const Duration(milliseconds: 300));
    expect(GameTurns.instance.yourTurn, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });
}
