import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:hexlands/ui/gif_writer.dart';
import 'package:hexlands/ui/photos.dart';

/// The test GIF's frames, cropped square and made [size] pixels, as RGBA.
GifFrames fixtureFrames(int size) {
  final anim = img.decodeGif(File('test/fixtures/animated.gif').readAsBytesSync())!;
  final rgba = <Uint8List>[];
  final times = <int>[];
  for (final f in anim.frames) {
    final square = img.copyResizeCropSquare(img.Image.from(f, noAnimation: true).convert(numChannels: 4), size: size);
    rgba.add(square.getBytes(order: img.ChannelOrder.rgba));
    times.add(f.frameDuration == 0 ? 100 : f.frameDuration);
  }
  return GifFrames(size, rgba, times);
}

void main() {
  test('the GIF writer keeps every frame, and the frames come back right', () {
    final frames = fixtureFrames(96);
    final gif = encodeGifFrames(frames);
    final back = img.decodeGif(gif)!;
    expect(back.width, 96);
    expect(back.frames.length, greaterThan(20), reason: 'frames are kept, not skipped');
    // The first and last frames look like the originals (colors are reduced to 255).
    for (final (k, kb) in [(0, 0), (frames.rgba.length - 1, back.frames.length - 1)]) {
      final f = back.frames[kb].convert(numChannels: 4).getBytes(order: img.ChannelOrder.rgba);
      var diff = 0;
      for (var i = 0; i < f.length; i += 4) {
        diff += (f[i] - frames.rgba[k][i]).abs() + (f[i + 1] - frames.rgba[k][i + 1]).abs() + (f[i + 2] - frames.rgba[k][i + 2]).abs();
      }
      expect(diff / (f.length / 4) / 3, lessThan(12), reason: 'frame $k should match the original');
    }
  });

  test('a GIF stays animated and small enough to send', () {
    final gif = bestGif(fixtureFrames(96))!;
    expect(isGif(gif), isTrue);
    expect(gif.length, lessThanOrEqualTo(200 * 1024));
    expect(img.decodeGif(gif)!.frames.length, greaterThan(20), reason: 'smooth: frames are kept');
  });

  test('a GIF picture reaches other phones as a GIF', () {
    final gif = bestGif(fixtureFrames(96))!;
    final shared = sharedPhoto(base64Encode(gif), plus: true, effect: 'orbit')!;
    PhotoBook.instance.put('Gif', shared);
    expect(isGif(PhotoBook.instance.bytesOf('Gif')!), isTrue);
    expect(PhotoBook.instance.effectOf('Gif'), 'orbit');
  });

  testWidgets('a picked GIF is cropped and stays animated; without Plus it is a still', (tester) async {
    final bytes = File('test/fixtures/animated.gif').readAsBytesSync();
    await tester.runAsync(() async {
      final gif = await makePicture(bytes, const Rect.fromLTWH(0.1, 0.1, 0.6, 0.8), animated: true);
      expect(gif, isNotNull);
      expect(isGif(gif!), isTrue);
      final back = img.decodeGif(gif)!;
      expect(back.width, photoSize);
      expect(back.frames.length, greaterThan(20));
      final still = await makePicture(bytes, const Rect.fromLTWH(0, 0, 0.75, 1), animated: false);
      expect(isGif(still!), isFalse);
      expect(img.decodeJpg(still)!.width, photoSize);
    });
  });
}
