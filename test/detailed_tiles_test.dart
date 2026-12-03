import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/store/plus.dart';
import 'package:hexlands/ui/board_view.dart';
import 'package:hexlands/ui/detailed_tiles.dart';
import 'package:hexlands/ui/game_controller.dart';

void main() {
  testWidgets('Plus: the board draws living, detailed tiles without trouble', (tester) async {
    Plus.instance.ownedForTests = true;
    TileStyle.instance.value = true;
    addTearDown(() {
      TileStyle.instance.value = false;
      Plus.instance.ownedForTests = false;
    });
    expect(TileStyle.on, isTrue);
    tester.view.physicalSize = const Size(420 * 3, 800 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final players = [const PlayerSetup('A', Color(0xFFE0443E)), const PlayerSetup('B', Color(0xFF2F6FDE))];
    final c = GameController(players: players, seed: 4, hideHandsBetweenTurns: false);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: BoardView(controller: c))));
    // A few seconds of swaying trees, wandering sheep and smoke.
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.takeException(), isNull);
    // Switched off, the plain tiles come back.
    TileStyle.instance.value = false;
    expect(TileStyle.on, isFalse);
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
    TileStyle.instance.value = true;
    await tester.pumpWidget(const SizedBox());
  });
}
