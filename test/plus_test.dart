import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/store/plus.dart';
import 'package:hexlands/ui/map_maker.dart';
import 'package:hexlands/ui/palette.dart';
import 'package:hexlands/ui/plus_screen.dart';
import 'package:hexlands/ui/themes.dart';

void main() {
  testWidgets('the Plus page shows what Plus unlocks, and locked themes ask for Plus', (tester) async {
    Plus.instance.ownedForTests = false;
    tester.view.physicalSize = const Size(420 * 3, 1400 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: PlusScreen()));
    expect(find.text('Board themes'), findsOneWidget);
    expect(find.text('Map maker'), findsOneWidget);
    // The effect previews animate forever, so time is stepped by hand.
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    // The themes are far down the page: scroll until they are built.
    await tester.scrollUntilVisible(find.text('Winter'), 300, scrollable: find.byType(Scrollable).first);
    await settle();
    await tester.tap(find.text('Winter'));
    await settle();
    expect(find.textContaining('part of Holmstead Plus'), findsOneWidget);
    await tester.tap(find.text('Not now'));
    await settle();
    expect(Themes.instance.value, 'classic');
  });

  testWidgets('with Plus, themes change the board colors', (tester) async {
    Plus.instance.ownedForTests = true;
    final before = Palette.sand;
    Themes.instance.value = 'winter';
    expect(Palette.sand, isNot(before));
    Plus.instance.ownedForTests = false;
    expect(Palette.sand, before, reason: 'themes switch off without Plus');
    Themes.instance.value = 'classic';
  });

  testWidgets('the map maker paints tiles and checks the map', (tester) async {
    Plus.instance.ownedForTests = true;
    tester.view.physicalSize = const Size(400 * 3, 800 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: MapEditor()));
    expect(find.textContaining('at least 7 land tiles'), findsOneWidget);
    final canvas = tester.getRect(find.byKey(const ValueKey('map-canvas')));
    Future<void> stroke(double dy) async {
      final g = await tester.startGesture(canvas.center + Offset(-120, dy));
      for (var i = 0; i < 24; i++) {
        await g.moveBy(const Offset(10, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await g.up();
      await tester.pump();
    }

    await stroke(0);
    await stroke(30);
    expect(find.textContaining('at least 7 land tiles'), findsNothing);
    Plus.instance.ownedForTests = false;
  });
}
