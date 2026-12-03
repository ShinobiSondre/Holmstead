import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/engine/types.dart';
import 'package:hexlands/engine/settings.dart';
import 'package:hexlands/net/saved_games.dart';
import 'package:hexlands/store/plus.dart';
import 'package:hexlands/ui/cards.dart';
import 'package:hexlands/ui/board_view.dart';
import 'package:hexlands/ui/game_controller.dart';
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

  testWidgets('both new skins load all land tiles and card backs', (tester) async {
    for (final skin in [BoardSkin.flat, BoardSkin.painted]) {
      await tester.runAsync(() => TerrainSkinArt.load(skin));
      expect(TerrainSkinArt.ready(skin), isTrue);
      expect(TerrainSkinArt.back(skin), isNotNull);
    }
    expect(TerrainSkinArt.ready(BoardSkin.simple), isFalse);
    expect(TerrainSkinArt.card(BoardSkin.simple, 'wood'), isNull);
  });
  testWidgets('Flat leaves playable open-sea hexes clear like Simple', (tester) async {
    final game = GameController(
      players: [const PlayerSetup('A', Colors.red), const PlayerSetup('B', Colors.blue)],
      seed: 4, settings: GameSettings(mode: GameMode.seafarers), hideHandsBetweenTurns: false,
    );
    addTearDown(game.dispose);
    TileStyle.instance.value = false;
    addTearDown(() => TileStyle.instance.value = false);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(760, 840);
    addTearDown(tester.view.reset);
    await tester.runAsync(() => TerrainSkinArt.load(BoardSkin.flat));
    final board = game.game.board;
    final sea = board.hexes.firstWhere((h) => h.isSea &&
        h.neighbors.isNotEmpty && h.neighbors.every((i) => board.hexes[i].isSea));
    const key = ValueKey('water-proof');
    const water = Color(0xFF17374D);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: RepaintBoundary(
      key: key, child: ColoredBox(color: water, child: BoardView(controller: game)),
    ))));
    Future<List<int>> sample() async {
      final b = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
      final p = b.globalToLocal(game.hexOnScreen!(sea.id)!);
      return (await tester.runAsync(() async {
        final image = await b.toImage();
        try {
          final raw = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
          final offset = (p.dy.round() * image.width + p.dx.round()) * 4;
          return [for (var i = 0; i < 4; i++) raw.getUint8(offset + i)];
        } finally {
          image.dispose();
        }
      }))!;
    }
    const unchanged = [0x17, 0x37, 0x4D, 0xFF];
    expect(await sample(), unchanged);
    await tester.runAsync(() => TileStyle.instance.select(BoardSkin.flat));
    await tester.pump();
    expect(await sample(), unchanged);
    await tester.pumpWidget(const SizedBox());
  });
}
