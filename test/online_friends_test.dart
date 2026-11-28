import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/net/friends.dart';
import 'package:hexlands/ui/friends_screen.dart';

void main() {
  testWidgets('friends online: join one waiting in a room; in a lobby, invite the others', (tester) async {
    final f = Friends.instance;
    f.friends = [const Friend('AAAAAAAA', 'Anna'), const Friend('BBBBBBBB', 'Bo'), const Friend('CCCCCCCC', 'Cy')];
    f.online = {
      'AAAAAAAA': const FriendOnline(room: 'QWERT', open: true),
      'BBBBBBBB': const FriendOnline(room: 'ZXCVB', playing: true),
    };
    String? joined;
    Friends.onJoin = (room) => joined = room;
    addTearDown(() {
      f.friends = [];
      f.online = {};
      Friends.onJoin = null;
    });

    // Home: Anna is waiting in a room (Join), Bo is playing, Cy is offline.
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: OnlineFriends()))));
    expect(find.text('Anna'), findsOneWidget);
    expect(find.text('Bo'), findsOneWidget);
    expect(find.text('Cy'), findsNothing);
    expect(find.text('Join'), findsOneWidget);
    await tester.tap(find.text('Join'));
    expect(joined, 'QWERT');

    // In Anna's lobby: Anna is already here; Bo can be invited.
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: OnlineFriends(room: 'QWERT')))));
    expect(find.text('Anna'), findsNothing);
    expect(find.text('Bo'), findsOneWidget);
    expect(find.text('Invite'), findsOneWidget);

    // Nobody online: nothing on the home screen.
    f.online = {};
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: OnlineFriends()))));
    expect(find.byType(ListTile), findsNothing);
  });
}
