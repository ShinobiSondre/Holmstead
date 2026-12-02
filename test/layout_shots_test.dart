// Screenshots of the main screens at phone sizes, for checking layouts by
// eye. Only runs when SHOTS is set (the "Layout screenshots" workflow):
//   SHOTS=1 flutter test --update-goldens test/layout_shots_test.dart
// Each picture goes in test/shots/, with any layout errors in a .txt beside it.
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/engine/game.dart';
import 'package:hexlands/engine/settings.dart';
import 'package:hexlands/store/plus.dart';
import 'package:hexlands/ui/game_controller.dart';
import 'package:hexlands/ui/game_layout.dart';
import 'package:hexlands/ui/detailed_tiles.dart';
import 'package:hexlands/ui/game_screen.dart';
import 'package:hexlands/ui/painted_skin.dart';
import 'package:hexlands/ui/plus_screen.dart';
import 'package:hexlands/ui/setup_screen.dart';

import 'random_player.dart';

final _on = Platform.environment.containsKey('SHOTS');

/// The phones: logical size (points).
const sizes = {
  'flip-cover': Size(360, 400), // Galaxy Z Flip outer screen
  'flip-inner': Size(412, 915), // Galaxy Z Flip opened
  'fold-open': Size(840, 760), // Galaxy Z Fold opened, held sideways, with its taskbar
  'fold-upright': Size(760, 840), // Galaxy Z Fold opened, held upright, with its taskbar
};

/// A taskbar (or navigation bar) along the bottom, in points.
double bottomBar(String phone) => phone.startsWith('fold') ? 48 : 0;

Future<void> shoot(WidgetTester tester, String name, Size size, Widget Function() build, {Future<void> Function()? then, double bar = 0}) async {
  Directory('test/shots').createSync(recursive: true);
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  tester.view.padding = FakeViewPadding(bottom: bar * 3);
  tester.view.viewPadding = FakeViewPadding(bottom: bar * 3);
  final problems = <String>[];
  final before = FlutterError.onError;
  FlutterError.onError = (d) => problems.add(d.exceptionAsString().split('\n').take(3).join(' '));
  try {
    await tester.pumpWidget(build());
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    if (then != null) await then();
    await expectLater(find.byType(MaterialApp).first, matchesGoldenFile('shots/$name.png'));
  } catch (e) {
    problems.add('$e');
  } finally {
    FlutterError.onError = before;
  }
  File('test/shots/$name.txt').writeAsStringSync(problems.isEmpty ? 'ok\n' : '${problems.toSet().join('\n')}\n');
  await tester.pumpWidget(const SizedBox());
  tester.view.reset();
}

GameController game(int players, {int moves = 0, GameMode mode = GameMode.original}) {
  const names = ['Anna', 'Bo', 'Cy', 'Di', 'Ed', 'Fi'];
  const colors = [Color(0xFFE0443E), Color(0xFF2F6FDE), Color(0xFF2E9E4F), Color(0xFFF2A33A), Color(0xFF8E5BD0), Color(0xFF6D4C41)];
  final c = GameController(
    players: [for (var i = 0; i < players; i++) PlayerSetup(names[i], colors[i])],
    seed: 4,
    settings: GameSettings(mode: mode),
    hideHandsBetweenTurns: false,
  );
  c.dismissStartingRoll();
  final rng = Random(3);
  for (var i = 0; i < moves && c.game.phase != Phase.gameOver; i++) {
    final (p, a) = randomMove(c.game, rng);
    try {
      c.game.apply(p, a);
    } catch (_) {}
  }
  while (c.splash != null) {
    c.dismissSplash();
  }
  return c;
}

void main() {
  for (final MapEntry(key: phone, value: size) in sizes.entries) {
    testWidgets('$phone: home', (tester) async {
      await shoot(tester, '$phone-home', size, () => const MaterialApp(debugShowCheckedModeBanner: false, home: SetupScreen()));
    }, skip: !_on);

    testWidgets('$phone: home, scrolled down', (tester) async {
      await shoot(tester, '$phone-home-down', size, () => const MaterialApp(debugShowCheckedModeBanner: false, home: SetupScreen()), then: () async {
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -600));
        await tester.pump(const Duration(milliseconds: 500));
      });
    }, skip: !_on);

    for (final (n, moves) in const [(2, 0), (4, 120), (6, 200)]) {
      testWidgets('$phone: game, $n players', (tester) async {
        await shoot(tester, '$phone-game-$n', size, () => MaterialApp(debugShowCheckedModeBanner: false, home: GameScreen(controller: game(n, moves: moves))),
            bar: bottomBar(phone));
      }, skip: !_on);
    }

    // The layout templates, with a game well under way.
    for (final (name, toolbar, history) in const [
      ('right-thumb', ToolbarPlace.right, HistoryPlace.line),
      ('history-top', ToolbarPlace.bottom, HistoryPlace.above),
      ('side-history', ToolbarPlace.left, HistoryPlace.below),
    ]) {
      testWidgets('$phone: layout $name', (tester) async {
        GameLayout.instance.set(toolbar: toolbar, history: history);
        await shoot(tester, '$phone-layout-$name', size,
            () => MaterialApp(debugShowCheckedModeBanner: false, home: GameScreen(controller: game(4, moves: 120))),
            bar: bottomBar(phone));
        GameLayout.instance.set(toolbar: ToolbarPlace.bottom, history: HistoryPlace.line);
      }, skip: !_on);
    }

    // Own layouts: panels dragged to the edges, some tucked away, and editing.
    for (final (name, docks, small, editing) in const [
      ('dock-thumb', {Panel.menu: Dock.left, Panel.info: Dock.top, Panel.tools: Dock.right, Panel.hand: Dock.bottom}, <Panel>{}, false),
      ('dock-default', GameLayout.defaultDocks, GameLayout.defaultSmall, false),
      ('dock-split', {Panel.menu: Dock.left, Panel.info: Dock.right, Panel.tools: Dock.bottom, Panel.hand: Dock.bottom}, <Panel>{}, false),
      ('dock-no-history', {Panel.menu: Dock.left, Panel.info: Dock.right, Panel.tools: Dock.bottom, Panel.hand: Dock.bottom}, {Panel.history}, false),
      ('dock-all-tucked', {Panel.menu: Dock.left, Panel.info: Dock.right, Panel.tools: Dock.bottom, Panel.hand: Dock.bottom}, {Panel.info, Panel.history}, false),
      ('dock-tucked', {Panel.menu: Dock.bottom, Panel.info: Dock.right, Panel.tools: Dock.left, Panel.hand: Dock.bottom}, {Panel.menu, Panel.info}, false),
      ('dock-editing', <Panel, Dock>{}, <Panel>{}, true),
    ]) {
      testWidgets('$phone: $name', (tester) async {
        GameLayout.instance.setDocks(docks, small: small);
        if (editing) GameLayout.instance.startEditing();
        await shoot(tester, '$phone-$name', size,
            () => MaterialApp(debugShowCheckedModeBanner: false, home: GameScreen(controller: game(4, moves: 120))),
            bar: bottomBar(phone));
        GameLayout.instance.stopEditing();
        GameLayout.instance.set(toolbar: ToolbarPlace.bottom, history: HistoryPlace.line);
      }, skip: !_on);
    }

    // The detailed skin (beta): painted tiles and tinted pieces.
    testWidgets('$phone: detailed skin', (tester) async {
      Plus.instance.ownedForTests = true;
      TileStyle.instance.value = true;
      await tester.runAsync(PaintedSkin.load);
      await shoot(tester, '$phone-skin-beta', size,
          () => MaterialApp(debugShowCheckedModeBanner: false, home: GameScreen(controller: game(4, moves: 200))),
          bar: bottomBar(phone));
      Plus.instance.ownedForTests = false;
    }, skip: !_on);

    testWidgets('$phone: Plus page', (tester) async {
      Plus.instance.ownedForTests = true;
      await shoot(tester, '$phone-plus', size, () => const MaterialApp(debugShowCheckedModeBanner: false, home: PlusScreen()));
      Plus.instance.ownedForTests = false;
    }, skip: !_on);
  }
}
