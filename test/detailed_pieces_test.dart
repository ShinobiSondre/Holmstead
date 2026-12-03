import 'package:hexlands/ui/detailed_tiles.dart';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/engine/types.dart';
import 'package:hexlands/store/plus.dart';
import 'package:hexlands/ui/board_view.dart';
import 'package:hexlands/ui/detailed_pieces.dart';
import 'package:hexlands/ui/game_controller.dart';
import 'package:hexlands/ui/piece_style_art.dart';
import 'package:hexlands/ui/piece_styles.dart';

void main() {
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
