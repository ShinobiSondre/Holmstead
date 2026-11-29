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
    await SavedGames.forgetJoinedOnline('K7P2Q');
    expect(await SavedGames.joinedOnline(), isNull);
  });

  test('several games at once, with the same people or not', () async {
    final now = OnlineGame.hourNow;
    await SavedGames.setJoinedOnline(OnlineGame(host: false, code: 'AAAAA', name: 'Friday', at: now - 3600000));
    await SavedGames.setJoinedOnline(OnlineGame(host: false, code: 'BBBBB', name: 'Friday', at: now));
    await SavedGames.setJoinedOnline(OnlineGame(host: false, code: 'CCCCC', name: 'Work', at: now));
    var all = await SavedGames.joinedOnlineGames();
    expect(all.map((g) => g.code).toSet(), {'AAAAA', 'BBBBB', 'CCCCC'});
    expect(all.last.code, 'AAAAA', reason: 'newest first');
    // A move in one game updates that one only.
    await SavedGames.setJoinedOnline(OnlineGame(host: false, code: 'AAAAA', name: 'Friday', left: true, at: now));
    all = await SavedGames.joinedOnlineGames();
    expect(all.length, 3);
    expect(all.firstWhere((g) => g.code == 'AAAAA').left, isTrue);
    await SavedGames.forgetJoinedOnline('BBBBB');
    expect((await SavedGames.joinedOnlineGames()).map((g) => g.code).toSet(), {'AAAAA', 'CCCCC'});
  });

  test('old online games are not offered', () async {
    final old = DateTime.now().subtract(const Duration(days: 20)).millisecondsSinceEpoch;
    await SavedGames.setJoinedOnline(OnlineGame(host: false, code: 'ABCDE', name: 'Old', at: old));
    expect(await SavedGames.joinedOnline(), isNull);
  });

  test('a hosted online room shows even if its moves are missing (to say why)', () async {
    await SavedGames.setHostedOnline(OnlineGame(host: true, code: 'ABCDE', key: 'secret', name: 'Mine', at: OnlineGame.hourNow));
    expect((await SavedGames.hostedOnline())?.code, 'ABCDE');
    expect(await SavedGames.hosted(), isNull);
  });
}
