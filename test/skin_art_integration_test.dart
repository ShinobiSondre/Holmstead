import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/engine/types.dart';
import 'package:hexlands/net/saved_games.dart';
import 'package:hexlands/store/plus.dart';
import 'package:hexlands/ui/cards.dart';
import 'package:hexlands/ui/detailed_tiles.dart';
import 'package:hexlands/ui/golden_valley_ui.dart';
import 'package:hexlands/ui/terrain_skin_art.dart';

void main() {
  setUp(() { SavedGames.store = MemoryStore(); SavedGames.gameStore = null; });
  testWidgets('resource card follows the slider and Simple keeps its icon', (tester) async {
    Plus.instance.ownedForTests = true;
    TileStyle.instance.value = false;
    addTearDown(() {
      Plus.instance.ownedForTests = false;
      TileStyle.instance.value = false;
    });
    await tester.pumpWidget(GoldenValleyUi(child: const MaterialApp(
      home: Scaffold(body: Center(child: ResourceCard(Resource.wood))),
    )));
    String? art() {
      final matches = find.descendant(of: find.byType(ResourceCard), matching: find.byType(Image));
      if (matches.evaluate().isEmpty) return null;
      return (tester.widget<Image>(matches).image as AssetImage).assetName;
    }
    expect(art(), isNull);
    await tester.runAsync(() => TileStyle.instance.select(BoardSkin.flat));
    await tester.pump();
    expect(art(), 'assets/skin_flat/card_wood.webp');
    await tester.runAsync(() => TileStyle.instance.select(BoardSkin.painted));
    await tester.pump();
    expect(art(), 'assets/skin_painted/card_wood.webp');
    TileStyle.instance.value = false;
    await tester.pump();
    expect(art(), isNull);
  });

  testWidgets('both new skins load all eleven board tiles and card backs', (tester) async {
    for (final skin in [BoardSkin.flat, BoardSkin.painted]) {
      await tester.runAsync(() => TerrainSkinArt.load(skin));
      expect(TerrainSkinArt.ready(skin), isTrue);
      expect(TerrainSkinArt.back(skin), isNotNull);
    }
    expect(TerrainSkinArt.ready(BoardSkin.simple), isFalse);
    expect(TerrainSkinArt.card(BoardSkin.simple, 'wood'), isNull);
  });
}
