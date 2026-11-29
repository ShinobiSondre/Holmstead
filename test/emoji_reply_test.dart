import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/ui/chat.dart';
import 'package:hexlands/ui/game_controller.dart';
import 'package:hexlands/ui/game_screen.dart';

void main() {
  test('finds the emoji in a message', () {
    expect(emojisIn('Good luck! 🍀🍀 and ❤️'), ['🍀', '❤️']);
    expect(emojisIn('Want to trade?'), isEmpty);
  });

  testWidgets('tap a message with an emoji: pick one to send back', (tester) async {
    final players = [const PlayerSetup('A', Color(0xFFE0443E)), const PlayerSetup('B', Color(0xFF2F6FDE))];
    final c = GameController(players: players, seed: 4, hideHandsBetweenTurns: false);
    final sent = <String>[];
    c.requestChat = sent.add;
    c.onChat(1, 'Nice move! 👏');
    c.onChat(0, 'Want to trade?');
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Column(children: [for (final l in c.chat) ChatBubble(c, l)])),
    ));
    expect(find.byIcon(Icons.add_reaction_outlined), findsOneWidget, reason: 'only on messages with emoji');
    await tester.tap(find.textContaining('Nice move'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('emoji-👏')), findsOneWidget, reason: 'their emoji comes first');
    await tester.tap(find.byKey(const ValueKey('emoji-👏')));
    await tester.pumpAndSettle();
    expect(sent, ['👏']);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('tap an emoji someone sent flying: send one back', (tester) async {
    tester.view.physicalSize = const Size(412, 915) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final players = [const PlayerSetup('A', Color(0xFFE0443E)), const PlayerSetup('B', Color(0xFF2F6FDE))];
    final c = GameController(players: players, seed: 4, hideHandsBetweenTurns: false);
    c.dismissStartingRoll();
    await tester.pumpWidget(MaterialApp(home: GameScreen(controller: c)));
    await tester.pump(const Duration(milliseconds: 100));
    final other = c.viewer == 0 ? 1 : 0;
    c.onEmote(other, 11);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 400));
    final target = find.byKey(ValueKey('emote-$other-11'));
    expect(target, findsOneWidget);
    await tester.tap(target, warnIfMissed: false);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byKey(const ValueKey('pick-emoji-11')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pick-emoji-11')));
    await tester.pump(const Duration(milliseconds: 500));
    expect(c.emotes.any((e) => e.player == c.viewer && e.emoji == 11), isTrue, reason: 'sent back');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
  });
}
