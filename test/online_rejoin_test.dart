import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/net/saved_games.dart';

void main() {
  setUp(() => SavedGames.store = MemoryStore());

  test('a joined online game is remembered until it is forgotten', () async {
    final g = OnlineGame(host: false, code: 'K7P2Q', name: "Sondre's room", password: 'pw', at: OnlineGame.hourNow);
    await SavedGames.setJoinedOnline(g);
    final back = await SavedGames.joinedOnline();
    expect(back?.code, 'K7P2Q');
    expect(back?.password, 'pw');
    expect(back?.left, isFalse);
    await SavedGames.setJoinedOnline(back!.copyWith(left: true));
    expect((await SavedGames.joinedOnline())?.left, isTrue);
    await SavedGames.setJoinedOnline(null);
    expect(await SavedGames.joinedOnline(), isNull);
  });

  test('old online games are not offered', () async {
    final old = DateTime.now().subtract(const Duration(days: 2)).millisecondsSinceEpoch;
    await SavedGames.setJoinedOnline(OnlineGame(host: false, code: 'ABCDE', name: 'Old', at: old));
    expect(await SavedGames.joinedOnline(), isNull);
  });

  test('a hosted online room shows even if its moves are missing (to say why)', () async {
    await SavedGames.setHostedOnline(OnlineGame(host: true, code: 'ABCDE', key: 'secret', name: 'Mine', at: OnlineGame.hourNow));
    expect((await SavedGames.hostedOnline())?.code, 'ABCDE');
    expect(await SavedGames.hosted(), isNull);
  });
}
