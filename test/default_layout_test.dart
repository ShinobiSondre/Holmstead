import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/net/saved_games.dart';
import 'package:hexlands/ui/game_layout.dart';

void main() {
  test('this update puts everyone on the new default layout, once', () async {
    SavedGames.store = MemoryStore();
    SavedGames.gameStore = null;
    // An old layout of their own: everything on the right, nothing tucked.
    await SavedGames.setFlags({
      'customLayout': true,
      'docks': {'menu': 'right', 'info': 'right', 'tools': 'right', 'hand': 'bottom'},
      'tucked': <String>[],
    });
    final l = GameLayout.instance;
    await l.load();
    expect(l.custom, isTrue);
    expect(l.dockOf(Panel.info), Dock.top);
    expect(l.dockOf(Panel.menu), Dock.left);
    expect(l.dockOf(Panel.history), Dock.right);
    expect(l.dockOf(Panel.tools), Dock.bottom);
    expect(l.isSmall(Panel.menu), isTrue);
    expect(l.isSmall(Panel.history), isTrue);
    expect(l.isSmall(Panel.tools), isTrue);
    expect(l.isSmall(Panel.info), isFalse);

    // After that, their own changes stay.
    l.dock(Panel.tools, Dock.left);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await l.load();
    expect(l.dockOf(Panel.tools), Dock.left);
  });
}
