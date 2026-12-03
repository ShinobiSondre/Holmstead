import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/net/saved_games.dart';
import 'package:hexlands/store/plus.dart';
import 'package:hexlands/ui/detailed_tiles.dart';
import 'package:hexlands/ui/plus_screen.dart';

void main() {
  setUp(() async {
    SavedGames.store = MemoryStore();
    SavedGames.gameStore = null;
    Plus.instance.ownedForTests = false;
    await TileStyle.instance.load();
  });

  test('fresh installs default to Simple; explicit legacy opt-in migrates', () {
    expect(TileStyle.active, BoardSkin.simple);
    expect(TileStyle.fromFlags({}), BoardSkin.simple);
    expect(TileStyle.fromFlags({'detailedTiles': false}), BoardSkin.simple);
    expect(TileStyle.fromFlags({'detailedTiles': true}), BoardSkin.painted);
    expect(TileStyle.fromFlags({'boardSkin': 'flat', 'detailedTiles': true}),
        BoardSkin.flat);
  });

  test('Flat notifies the same listeners and survives reload; only Painted needs Plus', () async {
    var notifications = 0;
    void changed() => notifications++;
    TileStyle.instance.addListener(changed);
    addTearDown(() => TileStyle.instance.removeListener(changed));

    await TileStyle.instance.select(BoardSkin.flat);
    expect(TileStyle.flat, isTrue);
    expect(TileStyle.on, isFalse);
    expect(notifications, 1);
    expect((await SavedGames.flags())['boardSkin'], 'flat');

    TileStyle.instance.value = false;
    await TileStyle.instance.load();
    expect(TileStyle.active, BoardSkin.flat);
    await TileStyle.instance.select(BoardSkin.painted);
    expect(TileStyle.active, BoardSkin.flat);
    Plus.instance.ownedForTests = true;
    await TileStyle.instance.select(BoardSkin.painted);
    expect(TileStyle.on, isTrue);
    expect(TileStyle.flat, isFalse);
    expect((await SavedGames.flags())['boardSkin'], 'painted');
    Plus.instance.ownedForTests = false;
    expect(TileStyle.active, BoardSkin.simple);
  });

  testWidgets('picker exposes a three-stop slider and permits free Flat', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(
      body: SingleChildScrollView(child: SkinsPicker()),
    )));
    final control = find.byKey(const ValueKey('board-skin-slider'));
    Slider slider() => tester.widget<Slider>(control);
    expect(find.text('Classic board'), findsNothing);
    expect(slider().divisions, 2);
    expect(slider().value, 0);
    expect(slider().semanticFormatterCallback!(2), 'Painted');

    slider().onChanged!(1);
    await tester.pump();
    expect(slider().value, 1);
    expect(TileStyle.active, BoardSkin.simple);
    slider().onChangeEnd!(1);
    await tester.pumpAndSettle();
    expect(TileStyle.active, BoardSkin.flat);

    await tester.tap(find.byKey(const ValueKey('board-skin-painted')));
    await tester.pumpAndSettle();
    expect(find.text('Painted skin is part of Holmstead Plus'), findsOneWidget);
    expect(TileStyle.active, BoardSkin.flat);
  });
}
