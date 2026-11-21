import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/engine/types.dart';
import 'package:hexlands/store/plus.dart';
import 'package:hexlands/ui/board_view.dart';
import 'package:hexlands/ui/detailed_pieces.dart';
import 'package:hexlands/ui/game_controller.dart';

void main() {
  testWidgets('Plus: farmsteads, fenced roads and horse carts draw without trouble', (tester) async {
    Plus.instance.ownedForTests = true;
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
    expect(DetailedPieces.on, isTrue);

    // The carts, at many moments: setting out, on the way, home again.
    for (var t = 0.0; t < 400; t += 0.7) {
      final rec = ui.PictureRecorder();
      DetailedPieces.carts(Canvas(rec), g, (i) => Offset(g.board.vertices[i].x * 40, g.board.vertices[i].y * 40), c.pieceColors, 40, t);
      rec.endRecording().dispose();
    }

    await tester.pumpWidget(MaterialApp(home: Scaffold(body: BoardView(controller: c))));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
