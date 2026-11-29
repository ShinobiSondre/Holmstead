import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/ui/chat.dart';
import 'package:hexlands/ui/game_controller.dart';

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
}
