import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/net/saved_games.dart';
import 'package:hexlands/ui/setup_screen.dart';
import 'package:hexlands/ui/tutorial.dart';

Future<void> settle(WidgetTester tester, [int steps = 20]) async {
  for (var i = 0; i < steps; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets('the first time, a tour shows the home screen and can be skipped', (tester) async {
    SavedGames.store = MemoryStore();
    tourOnFirstStart = true;
    addTearDown(() => tourOnFirstStart = false);
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(home: SetupScreen()));
    await settle(tester, 40);
    expect(find.text('Welcome to Holmstead!'), findsOneWidget);
    await tester.tap(find.text('Next'));
    await settle(tester);
    expect(find.text('You'), findsOneWidget);
    await tester.tap(find.text('Next'));
    await settle(tester);
    await tester.tap(find.text('Next'));
    await settle(tester);
    expect(find.text('No internet? Use Bluetooth'), findsOneWidget);
    expect(find.textContaining('On a plane'), findsOneWidget);
    await tester.tap(find.text('Skip'));
    await settle(tester);
    expect(find.text('No internet? Use Bluetooth'), findsNothing);
    expect((await SavedGames.choices())['tourDone'], isTrue, reason: 'it only shows once');

    // It can be watched again from the tour button.
    // The tour scrolled the page; the button is at the top.
    await tester.ensureVisible(find.byTooltip('Show me around'));
    await settle(tester);
    await tester.tap(find.byTooltip('Show me around'));
    await settle(tester);
    expect(find.text('Welcome to Holmstead!'), findsOneWidget);
    await tester.tap(find.text('Skip'));
    await settle(tester);
  });
}
