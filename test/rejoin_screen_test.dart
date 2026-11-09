import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/net/saved_games.dart';
import 'package:hexlands/net/session.dart';
import 'package:hexlands/ui/setup_screen.dart';
import 'package:hexlands/ui/tutorial.dart';

import 'host_rejoin_test.dart' show FakeRoom;

Future<void> settle(WidgetTester tester, [int steps = 20]) async {
  for (var i = 0; i < steps; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets('after the app closed mid-game, the home screen offers it back', (tester) async {
    tourOnFirstStart = false;
    SavedGames.store = MemoryStore();
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.runAsync(() async {
      final host = HostSession(FakeRoom(), hostName: 'Me');
      await host.open();
      host.addBot();
      host.start();
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });

    await tester.pumpWidget(const MaterialApp(home: SetupScreen()));
    await settle(tester, 30);
    expect(find.text('Rejoin your game?'), findsOneWidget);
    await tester.tap(find.text('Not now'));
    await settle(tester);
    await tester.tap(find.text('Rooms'));
    await settle(tester);
    expect(find.text('Your active games'), findsOneWidget);
    expect(find.text("Sondre's room"), findsOneWidget);
  });
}
