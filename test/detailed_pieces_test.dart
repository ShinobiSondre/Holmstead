import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/engine/types.dart';
import 'package:hexlands/store/plus.dart';
import 'package:hexlands/ui/board_view.dart';
import 'package:hexlands/ui/detailed_pieces.dart';
import 'package:hexlands/ui/detailed_tiles.dart';
import 'package:hexlands/ui/painted_skin.dart';
import 'package:hexlands/ui/game_controller.dart';
import 'package:hexlands/ui/piece_style_art.dart';
import 'package:hexlands/ui/piece_styles.dart';

void main() {
  testWidgets('Painted Stone robber has transparent headroom above its hood', (tester) async {
    final alphaAboveHood = await tester.runAsync(() async {
      final data = await rootBundle.load('assets/skin_beta/robber.png');
      final codec = await ui.instantiateImageCodec(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
      final image = (await codec.getNextFrame()).image;
      final pixels = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      final width = image.width;
      final height = image.height;
      int? firstVisible;
      for (var y = 0; y < height && firstVisible == null; y++) {
        for (var x = 0; x < width; x++) {
          if (pixels.getUint8((y * width + x) * 4 + 3) > 32) {
            firstVisible = y;
            break;
          }
        }
      }
      image.dispose();
      codec.dispose();
      return firstVisible;
    });
    expect(alphaAboveHood, inInclusiveRange(4, 16));
  });


  testWidgets('Painted Stone buildings tint roofs and doors but keep neutral walls', (tester) async {
    await tester.runAsync(PaintedSkin.load);
    expect(PaintedSkin.ready, isTrue);
    Future<Uint8List> render(Color color, {bool city = false}) async {
      final recorder = ui.PictureRecorder();
      PaintedSkin.building(Canvas(recorder), const Offset(70, 83), 155, color, city);
      final picture = recorder.endRecording();
      final frame = await picture.toImage(140, 140);
      picture.dispose();
      final bytes = (await frame.toByteData(format: ui.ImageByteFormat.rawRgba))!
          .buffer.asUint8List();
      frame.dispose();
      return bytes;
    }
    for (final city in [false, true]) {
      final frames = (await tester.runAsync(() async => [
          await render(Colors.red, city: city), await render(Colors.blue, city: city),
      ]))!;
      final red = frames[0], blue = frames[1];
      var roof = 0, door = 0, wall = 0;
      for (var p = 0; p < red.length; p += 4) {
        if (red[p + 3] < 230 || blue[p + 3] < 230) continue;
        final x = p ~/ 4 % 140, y = p ~/ (140 * 4);
        final redDelta = (red[p] - blue[p]).abs();
        final blueDelta = (red[p + 2] - blue[p + 2]).abs();
        final inDoor = city
            ? x >= 65 && x <= 72 && y >= 98 && y <= 110
            : x >= 47 && x <= 56 && y >= 87 && y <= 104;
        if (redDelta > 22 && blueDelta > 22) {
          if (y < 71) roof++;
          if (inDoor) door++;
        }
        if (y >= 73 && !inDoor && redDelta <= 3 && blueDelta <= 3 &&
            red[p] > 95 && blue[p] > 95) wall++;
      }
      expect(roof, greaterThan(250), reason: 'the roof clearly identifies the player');
      expect(door, greaterThan(20), reason: 'the door carries the player color too');
      expect(wall, greaterThan(350), reason: 'the limestone walls stay neutral');
    }
  });

  testWidgets('Plus: farmsteads, fenced roads and horse carts draw without trouble', (tester) async {
    Plus.instance.ownedForTests = true;
    TileStyle.instance.value = true;
    addTearDown(() => Plus.instance.ownedForTests = false);
    tester.view.physicalSize = const Size(420 * 3, 800 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final players = [const PlayerSetup('A', Color(0xFFE0443E)), const PlayerSetup('B', Color(0xFF2F6FDE))];
    final c = GameController(players: players, seed: 4, hideHandsBetweenTurns: false);
    final g = c.game;
    // A house, three roads in a row and a city at the far end for player 0.
    final e0 = g.board.edges.firstWhere((e) => e.isRoadEdge);
    var v = e0.a;
    g.vertexOwner[v] = 0;
    g.vertexBuilding[v] = Building.settlement;
    final used = <int>{};
    for (var i = 0; i < 3; i++) {
      final e = g.board.edges.firstWhere((e) => !used.contains(e.id) && e.isRoadEdge && (e.a == v || e.b == v));
      used.add(e.id);
      g.edgeOwner[e.id] = 0;
      v = e.a == v ? e.b : e.a;
    }
    g.vertexOwner[v] = 0;
    g.vertexBuilding[v] = Building.city;
    // Player 1: a house and a single road ending nowhere, so the cart has to
    // turn round and come home (this once broke the drawing of every house).
    final far = g.board.vertices.lastWhere((x) => x.isLand && g.vertexOwner[x.id] == null);
    g.vertexOwner[far.id] = 1;
    g.vertexBuilding[far.id] = Building.settlement;
    final lone = g.board.edges.firstWhere((e) => e.isRoadEdge && (e.a == far.id || e.b == far.id) && g.edgeOwner[e.id] == null);
    g.edgeOwner[lone.id] = 1;
    // A ship of player 1 on a coast edge.
    final coast = g.board.edges.where((e) => e.isShipEdge && g.edgeOwner[e.id] == null);
    if (coast.isNotEmpty) g.shipOwner[coast.first.id] = 1;
    expect(DetailedPieces.on, isTrue);

    // The carts, at many moments: setting out, on the way, home again.
    for (var t = 0.0; t < 400; t += 0.7) {
      final rec = ui.PictureRecorder();
      DetailedPieces.carts(Canvas(rec), g, (i) => Offset(g.board.vertices[i].x * 40, g.board.vertices[i].y * 40), c.pieceColors, 40, t);
      rec.endRecording().dispose();
    }
    expect(DetailedPieces.cartTrouble, isFalse);
    // Longships, both ways, at many moments.
    for (var t = 0.0; t < 20; t += 0.3) {
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec);
      DetailedPieces.ship(canvas, const Offset(100, 100), 60, const Color(0xFFE0443E), t, face: 1, seed: 3);
      DetailedPieces.ship(canvas, const Offset(200, 100), 60, const Color(0xFF2F6FDE), t, face: -1, seed: 4);
      rec.endRecording().dispose();
    }
    // Every house style: houses, cities, roads (and what stands beside them).
    for (final st in PieceStyle.values) {
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec);
      PieceStyleArt.building(canvas, st, const Color(0xFFE0443E), false);
      PieceStyleArt.building(canvas, st, const Color(0xFF2F6FDE), true);
      PieceStyleArt.road(canvas, st, const Color(0xFFE0443E), 3);
      PieceStyleArt.roadUpright(canvas, st, const Color(0xFFE0443E), const Offset(10, 10), const Offset(90, 50), 0.8);
      DetailedPieces.building(canvas, const Offset(50, 50), 60, 12, const Color(0xFFE0443E), Building.city, 1, style: st);
      DetailedPieces.road(canvas, 5, const Offset(0, 0), const Offset(60, 0), const Color(0xFFE0443E), style: st);
      rec.endRecording().dispose();
    }
    expect(DetailedPieces.shipFace(Offset.zero, const Offset(10, 6), 0), 1);
    expect(DetailedPieces.shipFace(Offset.zero, const Offset(-10, 6), 0), -1);

    await tester.pumpWidget(MaterialApp(home: Scaffold(body: BoardView(controller: c))));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.takeException(), isNull);
    expect(DetailedPieces.cartTrouble, isFalse);
    await tester.pumpWidget(const SizedBox());
  });
}
