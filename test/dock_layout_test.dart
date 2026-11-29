import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/ui/board_view.dart';
import 'package:hexlands/ui/game_controller.dart';
import 'package:hexlands/ui/game_layout.dart';
import 'package:hexlands/ui/game_screen.dart';
import 'package:hexlands/ui/panels.dart';

void main() {
  Future<void> open(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final players = [const PlayerSetup('A', Color(0xFFE0443E)), const PlayerSetup('B', Color(0xFF2F6FDE)), const PlayerSetup('C', Color(0xFF2E9E4F))];
    final c = GameController(players: players, seed: 4, hideHandsBetweenTurns: false);
    c.dismissStartingRoll();
    await tester.pumpWidget(MaterialApp(home: GameScreen(controller: c)));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  tearDown(() {
    GameLayout.instance.stopEditing();
    GameLayout.instance.set(toolbar: ToolbarPlace.bottom, history: HistoryPlace.line);
  });

  testWidgets('own layouts: panels at every edge, tucked away, on a phone and a fold', (tester) async {
    final l = GameLayout.instance;
    expect(l.allows(Panel.hand, Dock.left), isFalse, reason: 'cards need a wide row');
    for (final size in const [Size(412, 915), Size(840, 760)]) {
      for (final docks in const [
        {Panel.menu: Dock.left, Panel.info: Dock.top, Panel.tools: Dock.right, Panel.hand: Dock.bottom},
        {Panel.menu: Dock.bottom, Panel.info: Dock.left, Panel.tools: Dock.top, Panel.hand: Dock.top},
        {Panel.menu: Dock.right, Panel.info: Dock.bottom, Panel.tools: Dock.left, Panel.hand: Dock.bottom},
      ]) {
        l.setDocks(docks);
        await open(tester, size);
        expect(tester.takeException(), isNull, reason: '$docks at $size');
        if (docks[Panel.info] == Dock.top || docks[Panel.info] == Dock.bottom) {
          // Players as pictures: tap one for everything about them.
          final avatar = find.byWidgetPredicate((w) => w is PlayerPanel && w.avatarOnly);
          expect(avatar, findsNWidgets(3));
          await tester.tap(avatar.first);
          await tester.pump(const Duration(milliseconds: 300));
          expect(find.byWidgetPredicate((w) => w is PlayerPanel && !w.avatarOnly), findsOneWidget);
          await tester.tapAt(const Offset(5, 5));
          await tester.pump(const Duration(milliseconds: 300));
        }
        // The board lies under the panels and fills the screen.
        expect(tester.getSize(find.byType(BoardView)).width, size.width, reason: 'board fills the width');
        // Tucked away with the panel's own button: a tab, which brings it back.
        await tester.tap(find.byKey(const ValueKey('tuck-info')));
        await tester.pump();
        expect(l.isSmall(Panel.info), isTrue);
        expect(tester.takeException(), isNull);
        expect(find.byIcon(Icons.groups), findsOneWidget);
        await tester.tap(find.byIcon(Icons.groups));
        await tester.pump();
        expect(l.isSmall(Panel.info), isFalse);
        // The history tucks away on its own; the players stay.
        await tester.tap(find.byKey(const ValueKey('tuck-history')));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(l.isSmall(Panel.history), isTrue);
        expect(l.isSmall(Panel.info), isFalse);
        expect(find.byIcon(Icons.history), findsWidgets);
        // Both tucked away at once: two tabs, and the map still has its room.
        l.toggleSmall(Panel.info);
        await tester.pump();
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(tester.getSize(find.byType(BoardView)).width, size.width);
        l.toggleSmall(Panel.info);
        l.toggleSmall(Panel.history);
        await tester.pump();
        await tester.pumpWidget(const SizedBox());
      }
    }
  });

  testWidgets('editing the layout: grips, tuck buttons and Done', (tester) async {
    GameLayout.instance.startEditing();
    await open(tester, const Size(412, 915));
    expect(tester.takeException(), isNull);
    expect(find.text('Done'), findsOneWidget);
    expect(find.byType(Draggable<Panel>), findsNWidgets(Panel.values.length));
    GameLayout.instance.dock(Panel.tools, Dock.left);
    await tester.pump();
    expect(GameLayout.instance.dockOf(Panel.tools), Dock.left);
    await tester.tap(find.text('Done'));
    await tester.pump();
    expect(GameLayout.instance.editing, isFalse);
    expect(GameLayout.instance.custom, isTrue, reason: 'the layout stays as it was made');
    await tester.pumpWidget(const SizedBox());
  });
}
