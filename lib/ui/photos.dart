import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import 'gif_writer.dart';
import 'i18n.dart';
import 'photo_cropper.dart';

/// Player pictures for the game on screen, by player name. Pictures are
/// tiny JPEGs (96 x 96) sent as text, so they cross Bluetooth in a moment
/// and are kept here once they've arrived.
class PhotoBook extends ChangeNotifier {
  static final instance = PhotoBook();

  final Map<String, String> _text = {};
  final Map<String, Uint8List> _bytes = {};
  /// Plus players' chosen picture effects, by name.
  final Map<String, String> _plus = {};

  /// Plus players' chosen house styles, by name.
  final Map<String, String> _styles = {};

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
      // The Plus part is "effect" or "effect~house style".
      final parts = effect?.split('~');
      parts != null ? _plus[name] = parts.first : _plus.remove(name);
      parts != null && parts.length > 1 ? _styles[name] = parts[1] : _styles.remove(name);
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

  /// The house style [name] chose, if they have Plus and picked one.
  String? styleOf(String name) => _styles[name];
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
/// With a house style other than the farmstead: `*orbit~castle;<base64>`.
String? sharedPhoto(String? photo, {required bool plus, String effect = 'orbit', String? style}) =>
    plus ? '$plusMark$effect${style == null || style.isEmpty ? '' : '~$style'};${photo ?? ''}' : photo;

/// [photo] (as shared) with the house style changed to [style] (null: the
/// farmstead). Without Plus it stays as it is.
String? restyledPhoto(String? photo, String? style, {required bool plus}) {
  final (effect, body) = photo == null ? (null, '') : splitPlus(photo);
  if (effect == null && !plus) return photo;
  final base = (effect ?? 'orbit').split('~').first;
  return sharedPhoto(body, plus: true, effect: base.isEmpty ? 'orbit' : base, style: style);
}

/// Splits a shared picture into its Plus effect (null without Plus) and the
/// picture itself. An older `*<base64>` mark means the default effect.
(String?, String) splitPlus(String data) {
  if (!data.startsWith(plusMark)) return (null, data);
  final semi = data.indexOf(';');
  if (semi > 1 && semi < 40) return (data.substring(1, semi), data.substring(semi + 1));
  return ('orbit', data.substring(1));
}

/// Whether [bytes] are a GIF (possibly animated).
bool isGif(Uint8List bytes) => bytes.length > 6 && bytes[0] == 0x47 && bytes[1] == 0x49 && bytes[2] == 0x46;

/// Lets the player pick a picture, place it in the circle, and turns it
/// into a small square picture, returned as base64 text. Null if they
/// cancelled or it couldn't be read. With [allowGif] (Plus), an animated
/// GIF stays animated.
Future<String?> pickPhoto(BuildContext context, {bool camera = false, bool allowGif = false}) async {
  XFile? file;
  try {
    file = await ImagePicker().pickImage(
      source: camera ? ImageSource.camera : ImageSource.gallery,
      // GIFs are read whole (resizing here would flatten them).
      maxWidth: allowGif ? null : 2048,
      maxHeight: allowGif ? null : 2048,
      imageQuality: allowGif ? null : 95,
    );
  } catch (_) {
    return null;
  }
  if (file == null || !context.mounted) return null;
  final bytes = await file.readAsBytes();
  if (!context.mounted) return null;
  final crop = await cropPicture(context, bytes);
  if (crop == null || !context.mounted) return null;
  final nav = Navigator.of(context, rootNavigator: true);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => AlertDialog(
      content: Row(children: [
        const CircularProgressIndicator(),
        const SizedBox(width: 18),
        Expanded(child: Text(tr('Getting your picture ready...', 'Gjør klar bildet ditt...'))),
      ]),
    ),
  );
  try {
    final made = await makePicture(bytes, crop, animated: allowGif && isGif(bytes));
    return made == null ? null : base64Encode(made);
  } catch (_) {
    return null;
  } finally {
    nav.pop();
  }
}

/// Side of animated pictures at most (the same as still ones).
const gifSize = photoSize;

/// The player picture from [bytes]: the [crop] square (fractions of the
/// picture's size) at [photoSize]. With [animated], a GIF stays a GIF,
/// as smooth and big as fits; anything else becomes a JPEG.
///
/// The phone's own decoder reads the frames one by one, so big GIFs work
/// and the frames come out exactly as they play.
Future<Uint8List?> makePicture(Uint8List bytes, Rect crop, {bool animated = false, int maxFrames = 60}) async {
  final codec = await ui.instantiateImageCodec(bytes);
  try {
    final n = codec.frameCount;
    final keep = animated && n > 1 ? min(n, maxFrames) : 1;
    final step = (n / keep).ceil();
    final rgba = <Uint8List>[];
    final times = <int>[];
    for (var i = 0; i < n; i++) {
      final f = await codec.getNextFrame();
      // Browsers show a "0" frame time as a tenth of a second; so do we.
      final ms = f.duration.inMilliseconds <= 10 ? 100 : f.duration.inMilliseconds;
      if (i % step == 0) {
        rgba.add(await _square(f.image, crop, photoSize));
        times.add(ms);
      } else {
        times[times.length - 1] += ms;
      }
      f.image.dispose();
      if (keep == 1) break;
    }
    if (rgba.length > 1) {
      final gif = await compute(_bestGif, GifFrames(photoSize, rgba, times));
      if (gif != null) return gif;
    }
    return _jpeg(rgba.first, photoSize);
  } finally {
    codec.dispose();
  }
}

Uint8List? _bestGif(GifFrames f) => bestGif(f);

/// The [crop] part of [image] drawn as a [size] square on white, as RGBA.
Future<Uint8List> _square(ui.Image image, Rect crop, int size) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final out = Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble());
  canvas.drawRect(out, Paint()..color = Colors.white);
  final w = image.width.toDouble(), h = image.height.toDouble();
  final from = Rect.fromLTWH(crop.left * w, crop.top * h, crop.width * w, crop.height * h);
  canvas.drawImageRect(image, from, out, Paint()..filterQuality = FilterQuality.medium);
  final picture = recorder.endRecording();
  final small = await picture.toImage(size, size);
  picture.dispose();
  final data = await small.toByteData(format: ui.ImageByteFormat.rawRgba);
  small.dispose();
  return data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
}

Uint8List _jpeg(Uint8List rgba, int size) =>
    img.encodeJpg(img.Image.fromBytes(width: size, height: size, bytes: rgba.buffer, bytesOffset: rgba.offsetInBytes, numChannels: 4), quality: 80);

/// Crops the middle square and scales it down to [photoSize].
Uint8List? shrinkPhoto(Uint8List bytes) {
  final image = img.decodeImage(bytes);
  if (image == null) return null;
  final square = img.copyResizeCropSquare(img.bakeOrientation(image), size: photoSize);
  return Uint8List.fromList(img.encodeJpg(square, quality: 72));
}
