import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

/// Player pictures for the game on screen, by player name. Pictures are
/// tiny JPEGs (96 x 96) sent as text, so they cross Bluetooth in a moment
/// and are kept here once they've arrived.
class PhotoBook extends ChangeNotifier {
  static final instance = PhotoBook();

  final Map<String, String> _text = {};
  final Map<String, Uint8List> _bytes = {};
  /// Plus players' chosen picture effects, by name.
  final Map<String, String> _plus = {};

  /// Sets or (with null) clears [name]'s picture. A picture starting with
  /// [plusMark] belongs to a Holmstead Plus player (it may be just the mark).
  void put(String name, String? data) {
    if (data == null || data.isEmpty) {
      final hadText = _text.remove(name) != null;
      final hadPlus = _plus.remove(name) != null;
      if (hadText || hadPlus) {
        _bytes.remove(name);
        notifyListeners();
      }
      return;
    }
    if (_text[name] == data) return;
    final (effect, body) = splitPlus(data);
    try {
      if (body.isEmpty) {
        _bytes.remove(name);
      } else {
        _bytes[name] = base64Decode(body);
      }
      _text[name] = data;
      effect != null ? _plus[name] = effect : _plus.remove(name);
      notifyListeners();
    } catch (_) {
      // A broken picture just isn't shown.
    }
  }

  Uint8List? bytesOf(String name) => _bytes[name];

  /// Whether [name] has Holmstead Plus (their avatar sparkles).
  bool isPlus(String name) => _plus.containsKey(name);

  /// The picture effect [name] chose, if they have Plus.
  String? effectOf(String name) => _plus[name];
  String? of(String name) => _text[name];

  /// All pictures, to hand to a phone that just joined.
  Map<String, String> get all => Map.unmodifiable(_text);
}

/// Side of the square pictures, in pixels.
const photoSize = 96;

/// Put before a picture sent to other phones: this player has Plus.
/// ('*' never appears in base64.)
const plusMark = '*';

/// What this phone sends as its player's picture: the picture, marked when
/// the player has Plus, with their chosen effect: `*orbit;<base64>`.
String? sharedPhoto(String? photo, {required bool plus, String effect = 'orbit'}) =>
    plus ? '$plusMark$effect;${photo ?? ''}' : photo;

/// Splits a shared picture into its Plus effect (null without Plus) and the
/// picture itself. An older `*<base64>` mark means the default effect.
(String?, String) splitPlus(String data) {
  if (!data.startsWith(plusMark)) return (null, data);
  final semi = data.indexOf(';');
  if (semi > 1 && semi < 16) return (data.substring(1, semi), data.substring(semi + 1));
  return ('orbit', data.substring(1));
}

/// Whether [bytes] are a GIF (possibly animated).
bool isGif(Uint8List bytes) => bytes.length > 6 && bytes[0] == 0x47 && bytes[1] == 0x49 && bytes[2] == 0x46;

/// Lets the player pick a picture and shrinks it to a small square JPEG,
/// returned as base64 text. Null if they cancelled or it couldn't be read.
/// With [allowGif] (Plus), an animated GIF stays animated, made small.
Future<String?> pickPhoto({bool camera = false, bool allowGif = false}) async {
  try {
    final file = await ImagePicker().pickImage(
      source: camera ? ImageSource.camera : ImageSource.gallery,
      // GIFs are read whole (resizing here would flatten them).
      maxWidth: allowGif ? null : 512,
      maxHeight: allowGif ? null : 512,
      imageQuality: allowGif ? null : 90,
    );
    if (file == null) return null;
    final bytes = await file.readAsBytes();
    final small = await compute(allowGif && isGif(bytes) ? shrinkGif : shrinkPhoto, bytes);
    return small == null ? null : base64Encode(small);
  } catch (_) {
    return null;
  }
}

/// Side of animated pictures: smaller, so they still cross Bluetooth quickly.
const gifSize = 72;

/// An animated GIF, cropped square and made small: at most 24 frames and
/// about 80 KB (frames are skipped evenly to get there). A GIF that can't be
/// made small enough, or can't be read, becomes a still picture.
Uint8List? shrinkGif(Uint8List bytes) {
  final img.Image? anim;
  try {
    anim = img.decodeGif(bytes);
  } catch (_) {
    return shrinkPhoto(bytes);
  }
  if (anim == null) return shrinkPhoto(bytes);
  final count = anim.frames.length;
  if (count <= 1) return shrinkPhoto(bytes);
  // Each frame on its own (frame 0 would otherwise drag the whole animation along).
  final small = <img.Image>[];
  final every = (count / 48).ceil();
  for (var i = 0; i < count; i += every) {
    final f = anim.frames[i];
    final one = img.Image.from(f, noAnimation: true);
    small.add(img.copyResizeCropSquare(one, size: gifSize)..frameDuration = f.frameDuration * every);
  }
  for (final step in [1, 2, 3, 4, 6]) {
    try {
      final picked = <img.Image>[];
      for (var i = 0; i < small.length && picked.length < 24; i += step) {
        picked.add(img.Image.from(small[i], noAnimation: true)..frameDuration = max(20, small[i].frameDuration * step));
      }
      final out = picked.first;
      out.frameType = img.FrameType.animation;
      out.loopCount = 0;
      for (final f in picked.skip(1)) {
        out.addFrame(f);
      }
      final gif = img.encodeGif(out, samplingFactor: 20);
      if (gif.length <= 80 * 1024 || step == 6) return gif.length <= 160 * 1024 ? Uint8List.fromList(gif) : shrinkPhoto(bytes);
    } catch (_) {
      break;
    }
  }
  return shrinkPhoto(bytes);
}

/// Crops the middle square and scales it down to [photoSize].
Uint8List? shrinkPhoto(Uint8List bytes) {
  final image = img.decodeImage(bytes);
  if (image == null) return null;
  final square = img.copyResizeCropSquare(img.bakeOrientation(image), size: photoSize);
  return Uint8List.fromList(img.encodeJpg(square, quality: 72));
}
