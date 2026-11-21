import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/store/plus.dart';
import 'package:hexlands/ui/board_view.dart';
import 'package:hexlands/ui/game_controller.dart';
import 'package:hexlands/ui/weather.dart';

void main() {
  test('every kind of weather draws, lightning and changing weather included', () {
    final land = Path()..addRect(const Rect.fromLTWH(20, 30, 400, 360));
    const spots = [Offset(100, 100), Offset(300, 250)];
    for (final k in WeatherKind.values) {
      Weather.instance.value = k;
      // Many moments: strikes, blends between spells.
      for (var t = 0.0; t < 1000; t += 0.37) {
        final rec = ui.PictureRecorder();
        Weather.paint(Canvas(rec), land, spots, 60, t);
        rec.endRecording().dispose();
      }
    }
    Weather.instance.value = WeatherKind.off;
  });

  testWidgets('with Plus, the board draws with weather', (tester) async {
    Plus.instance.ownedForTests = true;
    addTearDown(() => Plus.instance.ownedForTests = false);
    tester.view.physicalSize = const Size(420 * 3, 800 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final players = [const PlayerSetup('A', Color(0xFFE0443E)), const PlayerSetup('B', Color(0xFF2F6FDE))];
    final c = GameController(players: players, seed: 4, hideHandsBetweenTurns: false);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: BoardView(controller: c))));
    for (final k in WeatherKind.values) {
      Weather.instance.value = k;
      expect(Weather.on, k != WeatherKind.off);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.takeException(), isNull);
    }
    Weather.instance.value = WeatherKind.off;
    await tester.pumpWidget(const SizedBox());
  });
}
