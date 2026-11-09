import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/ui/tutorial.dart';
import 'package:hexlands/net/transport.dart';
import 'package:hexlands/ui/game_screen.dart';
import 'package:hexlands/ui/network_screens.dart';
import 'package:hexlands/ui/setup_screen.dart';

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  tourOnFirstStart = false;

  testWidgets('host and joining phone go from lobby into the same game', (tester) async {
    tester.view.physicalSize = const Size(2 * 390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final hub = LoopbackHub();
    final hostKey = GlobalKey<NavigatorState>();
    final joinKey = GlobalKey<NavigatorState>();

    // Two "phones" side by side in one test, each with its own navigator.
    await tester.pumpWidget(MaterialApp(
      home: Row(children: [
        Expanded(
          child: Navigator(
            key: hostKey,
            onGenerateRoute: (_) => MaterialPageRoute(
              builder: (_) => HostLobbyScreen(name: 'Sondre', tracker: true, createLink: () => hub.host),
            ),
          ),
        ),
        Expanded(
          child: Navigator(
            key: joinKey,
            onGenerateRoute: (_) => MaterialPageRoute(
              builder: (_) => JoinScreen(name: 'Kari', createLink: hub.newClient),
            ),
          ),
        ),
      ]),
    ));
    await settle(tester);

    expect(find.text('Waiting for another phone...'), findsOneWidget);
    final start = find.widgetWithText(FilledButton, 'Start game');
    expect(tester.widget<FilledButton>(start).onPressed, isNull);

    // The joining phone sees the hosted game and taps it.
    expect(find.text('Sondre'), findsWidgets);
    await tester.tap(find.text('Tap to join'));
    await settle(tester);

    expect(find.text('Kari'), findsWidgets);
    expect(find.text('Waiting for the host to start the game...'), findsOneWidget);
    expect(tester.widget<FilledButton>(start).onPressed, isNotNull);

    await tester.ensureVisible(start);
    await settle(tester);
    await tester.tap(start);
    await settle(tester);

    // Both phones are now on the game screen.
    expect(find.byType(GameScreen), findsNWidgets(2));
    // Both phones show the same dice roll for who goes first.
    expect(find.text('Who goes first?'), findsNWidgets(2));
    await tester.tap(find.text("Let's go").first);
    await tester.tap(find.text("Let's go").last);
    await settle(tester);
    expect(find.text('Who goes first?'), findsNothing);
    // One phone is told to place, the other waits for whoever won the roll.
    expect(find.text('Place your first settlement'), findsOneWidget);
    expect(find.textContaining('to place a settlement'), findsOneWidget);

    // Leave cleanly so no timers are left running.
    // The joining phone leaves first, so the host has nobody to tell.
    joinKey.currentState!.pop();
    await settle(tester);
    hostKey.currentState!.pop();
    await settle(tester);
  });

  testWidgets('pass and play on one phone still works', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(home: SetupScreen()));
    // Pass and play starts folded away.
    expect(find.text('Start pass & play'), findsNothing);
    final fold = find.text('Or pass one phone around');
    await tester.ensureVisible(fold);
    await tester.tap(fold);
    await settle(tester);
    final start = find.text('Start pass & play');
    await tester.ensureVisible(start);
    await settle(tester);
    await tester.tap(start);
    await settle(tester);

    // The starting roll comes first, then "pass the device" to whoever won it.
    expect(find.text('Who goes first?'), findsOneWidget);
    // With tied rolls the list grows; the button may need scrolling to.
    await tester.ensureVisible(find.text("Let's go"));
    await settle(tester);
    await tester.tap(find.text("Let's go"));
    await settle(tester);
    expect(find.textContaining('Pass the device to Player '), findsOneWidget);
    await tester.tap(find.textContaining("show my cards"));
    await settle(tester);
    expect(find.textContaining(': place your first settlement'), findsOneWidget);
  });
}
