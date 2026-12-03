import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/ui/painted_skin.dart';

void main() {
  testWidgets('Stone ship shows player-colored sails, with the same timber hull',
      (tester) async {
    final renders = (await tester.runAsync(() async {
      await PaintedSkin.load();
      Future<Uint8List> ship(Color color, int face) async {
        final recorder = ui.PictureRecorder();
        PaintedSkin.ship(Canvas(recorder), const Offset(80, 92), 200, color, 0,
            face: face);
        final picture = recorder.endRecording();
        final image = await picture.toImage(160, 160);
        picture.dispose();
        final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!
            .buffer.asUint8List();
        image.dispose();
        return data;
      }

      return (
        await ship(Colors.red, -1),
        await ship(Colors.blue, -1),
        await ship(Colors.red, 1),
      );
    }))!;
    final (red, blue, mirrored) = renders;
    int redSailPixels = 0, blueSailPixels = 0, timberPixels = 0;
    int mirroredMatches = 0, visiblePixels = 0;
    for (int x = 0; x < 160; x++) {
      for (int y = 0; y < 160; y++) {
        final p = (y * 160 + x) * 4;
        final q = (y * 160 + 159 - x) * 4;
        if (red[p + 3] < 230 || blue[p + 3] < 230) continue;
        visiblePixels++;
        if ((red[p] - mirrored[q]).abs() < 3 &&
            (red[p + 1] - mirrored[q + 1]).abs() < 3 &&
            (red[p + 2] - mirrored[q + 2]).abs() < 3) {
          mirroredMatches++;
        }
        if (red[p] - blue[p] > 25 && red[p] - red[p + 2] > 25) redSailPixels++;
        if (blue[p + 2] - red[p + 2] > 25 && blue[p + 2] - blue[p] > 25) {
          blueSailPixels++;
        }
        if (y > 95 && red[p] == blue[p] && red[p + 1] == blue[p + 1] &&
            red[p + 2] == blue[p + 2] && red[p] - red[p + 2] > 30) {
          timberPixels++;
        }
      }
    }
    expect(red[3], 0, reason: 'the backdrop must remain transparent');
    expect(redSailPixels, greaterThan(500));
    expect(blueSailPixels, greaterThan(500));
    expect(timberPixels, greaterThan(500));
    expect(mirroredMatches / visiblePixels, greaterThan(0.85));
  });
}
