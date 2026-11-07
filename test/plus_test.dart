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
    await tester.pumpWidget(const MaterialApp(home: PlusScreen()));
    expect(find.text('Board themes'), findsOneWidget);
    expect(find.text('Map maker'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Winter'), 200);
    await tester.tap(find.text('Winter'));
    await tester.pumpAndSettle();
    expect(find.textContaining('part of Hexlands Plus'), findsOneWidget);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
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
    await tester.dragFrom(canvas.center - const Offset(120, 0), const Offset(240, 0));
    await tester.pump();
    await tester.dragFrom(canvas.center - const Offset(120, 40), const Offset(240, 0));
    await tester.pump();
    expect(find.textContaining('at least 7 land tiles'), findsNothing);
    Plus.instance.ownedForTests = false;
  });
}
