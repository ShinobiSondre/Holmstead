import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:hexlands/engine/settings.dart';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/store/plus.dart';
import 'package:hexlands/ui/board_view.dart';
import 'package:hexlands/ui/detailed_tiles.dart';
import 'package:hexlands/ui/game_controller.dart';
import 'package:hexlands/ui/painted_skin.dart';

void main() {
  testWidgets('painted terrain is retained across animation frames and updates on fog changes', (tester) async {
    Plus.instance.ownedForTests = true;
    TileStyle.instance.value = true;
    addTearDown(() {
      TileStyle.instance.value = true;
      Plus.instance.ownedForTests = false;
    });
    await tester.runAsync(PaintedSkin.load);
    expect(PaintedSkin.coastReady, isTrue);

    final controller = GameController(
      players: [const PlayerSetup('A', Colors.red), const PlayerSetup('B', Colors.blue)],
      seed: 4,
      hideHandsBetweenTurns: false,
    );
    addTearDown(controller.dispose);

    Widget board() => MaterialApp(home: Scaffold(body: BoardView(controller: controller)));
    await tester.pumpWidget(board());
    final terrain = find.byKey(const ValueKey('painted-terrain-layer'));
    final gameplay = find.byKey(const ValueKey('board-gameplay-layer'));
    int paints(Finder finder) {
      final boundary = tester.renderObject<RenderRepaintBoundary>(finder);
      return boundary.debugAsymmetricPaintCount + boundary.debugSymmetricPaintCount;
    }

    final initialTerrain = paints(terrain);
    final initialGameplay = paints(gameplay);
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(paints(terrain), initialTerrain);
    expect(paints(gameplay), greaterThan(initialGameplay));

    controller.game.fog.add(controller.game.board.hexes.firstWhere((h) => h.isLand).id);
    await tester.pumpWidget(board());
    expect(paints(terrain), greaterThan(initialTerrain));

    TileStyle.instance.value = false;
    await tester.pump();
    expect(terrain, findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('painted ocean limits ambient repaints and honors disabled motion', (tester) async {
    Plus.instance.ownedForTests = true;
    TileStyle.instance.value = true;
    TileStyle.moving.value = true;
    addTearDown(() {
      TileStyle.moving.value = true;
      Plus.instance.ownedForTests = false;
    });
    await tester.runAsync(PaintedSkin.load);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: OceanBackdrop())));
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.descendant(of: find.byType(OceanBackdrop), matching: find.byType(RepaintBoundary)),
    );
    int paints() => boundary.debugAsymmetricPaintCount + boundary.debugSymmetricPaintCount;

    Future<List<int>> pixels() async => (await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 0.5);
      try {
        return (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
      } finally {
        image.dispose();
      }
    }))!;

    final openingWater = await pixels();
    final before = paints();
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(microseconds: 8333));
    }
    expect(paints() - before, inInclusiveRange(6, 10));
    expect(listEquals(await pixels(), openingWater), isFalse);

    TileStyle.moving.value = false;
    await tester.pump();
    final still = paints();
    final stillWater = await pixels();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 250));
    expect(paints(), still);
    expect(listEquals(await pixels(), stillWater), isTrue);

    TileStyle.moving.value = true;
    await tester.pump(const Duration(milliseconds: 250));
    expect(listEquals(await pixels(), stillWater), isFalse);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  for (final (mode, size) in [
    (GameMode.original, const Size(390, 820)),
    (GameMode.seafarers, const Size(760, 840)),
  ]) {
    testWidgets('visible shoreline advances and recedes on ${mode.name}', (tester) async {
      Plus.instance.ownedForTests = true;
      TileStyle.instance.value = true;
      TileStyle.moving.value = true;
      addTearDown(() {
        Plus.instance.ownedForTests = false;
        TileStyle.moving.value = true;
        tester.view.reset();
      });
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      await tester.runAsync(PaintedSkin.load);
      final controller = GameController(
        players: [const PlayerSetup('A', Colors.red), const PlayerSetup('B', Colors.blue)],
        seed: 4, settings: GameSettings(mode: mode), hideHandsBetweenTurns: false,
      );
      addTearDown(controller.dispose);

      const capture = ValueKey('captured-board');
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: RepaintBoundary(
        key: capture,
        child: Stack(fit: StackFit.expand, children: [
          const ColoredBox(color: Color(0xFF1A5E73)),
          BoardView(controller: controller),
        ]),
      ))));

      final composite = tester.renderObject<RenderRepaintBoundary>(find.byKey(capture));
      final surf = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('painted-surf-layer')));
      final gameplay = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('board-gameplay-layer')));
      int paints(RenderRepaintBoundary b) => b.debugAsymmetricPaintCount + b.debugSymmetricPaintCount;
      Future<Uint8List> pixels(RenderRepaintBoundary b) async => (await tester.runAsync(() async {
        final image = await b.toImage();
        try {
          return (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
        } finally {
          image.dispose();
        }
      }))!;

      final beforeSurf = await pixels(surf);
      final beforeBoard = await pixels(composite);
      final beforeGameplayPaints = paints(gameplay);
      final beforeSurfPaints = paints(surf);
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(microseconds: 8333));
      }
      expect(paints(gameplay) - beforeGameplayPaints, inInclusiveRange(13, 17));
      expect(paints(surf) - beforeSurfPaints, inInclusiveRange(3, 5));
      final afterSurf = await pixels(surf);
      final afterBoard = await pixels(composite);
      var visibleChanges = 0;
      for (var i = 0; i < beforeSurf.length; i += 4) {
        if ((beforeSurf[i + 3] - afterSurf[i + 3]).abs() < 12) continue;
        if ((beforeBoard[i + 1] - afterBoard[i + 1]).abs() >= 8) visibleChanges++;
      }
      expect(visibleChanges, greaterThan(100),
          reason: 'foam needs to visibly move above the beach, not just change an obscured atlas frame');

      TileStyle.moving.value = false;
      await tester.pump();
      final still = await pixels(surf);
      await tester.pump(const Duration(milliseconds: 500));
      expect(listEquals(await pixels(surf), still), isTrue);
      TileStyle.moving.value = true;
      await tester.pump(const Duration(milliseconds: 500));
      expect(listEquals(await pixels(surf), still), isFalse);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
