import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/ui/game_controller.dart';
import 'package:hexlands/ui/game_screen.dart';

void main() {
  Future<void> open(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final players = [const PlayerSetup('A', Color(0xFFE0443E)), const PlayerSetup('B', Color(0xFF2F6FDE))];
    final c = GameController(players: players, seed: 4, hideHandsBetweenTurns: false);
    await tester.pumpWidget(MaterialApp(home: GameScreen(controller: c)));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('on a Galaxy Z Flip held upright, every game button can be reached', (tester) async {
    await open(tester, const Size(412, 915));
    expect(tester.takeException(), isNull);
    // Buttons that don't fit go in the "More" menu, inside the screen.
    final more = find.byKey(const ValueKey('more-buttons'));
    expect(more, findsOneWidget);
    expect(tester.getRect(more).right, lessThanOrEqualTo(412));
    // The start-of-game card covers the board in the test, so open the menu directly.
    tester.state<PopupMenuButtonState<VoidCallback>>(more).showButtonMenu();
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('How to play'), findsOneWidget);
    expect(find.byIcon(Icons.translate), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('on a wide screen all game buttons show, with no "More" menu', (tester) async {
    await open(tester, const Size(1280, 800));
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('more-buttons')), findsNothing);
    expect(find.byIcon(Icons.palette), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
