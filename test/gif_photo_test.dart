import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:hexlands/ui/photos.dart';

void main() {
  test('an animated GIF stays animated, small and square', () {
    final bytes = File('test/fixtures/animated.gif').readAsBytesSync();
    expect(isGif(bytes), isTrue);
    final small = shrinkGif(bytes);
    expect(small, isNotNull);
    expect(isGif(small!), isTrue, reason: 'it must still be a GIF, not a still JPEG');
    expect(small.length, lessThanOrEqualTo(160 * 1024));
    final back = img.decodeGif(small)!;
    expect(back.frames.length, greaterThan(1));
    expect(back.width, gifSize);
    expect(back.height, gifSize);
  });

  test('a GIF picture reaches other phones as a GIF', () {
    final small = shrinkGif(File('test/fixtures/animated.gif').readAsBytesSync())!;
    final shared = sharedPhoto(base64Encode(small), plus: true, effect: 'orbit')!;
    PhotoBook.instance.put('Gif', shared);
    expect(isGif(PhotoBook.instance.bytesOf('Gif')!), isTrue);
    expect(PhotoBook.instance.effectOf('Gif'), 'orbit');
  });
}
