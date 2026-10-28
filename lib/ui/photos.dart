import 'dart:convert';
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

  /// Sets or (with null) clears [name]'s picture.
  void put(String name, String? data) {
    if (data == null || data.isEmpty) {
      if (_text.remove(name) != null) {
        _bytes.remove(name);
        notifyListeners();
      }
      return;
    }
    if (_text[name] == data) return;
    try {
      _bytes[name] = base64Decode(data);
      _text[name] = data;
      notifyListeners();
    } catch (_) {
      // A broken picture just isn't shown.
    }
  }

  Uint8List? bytesOf(String name) => _bytes[name];
  String? of(String name) => _text[name];

  /// All pictures, to hand to a phone that just joined.
  Map<String, String> get all => Map.unmodifiable(_text);
}

/// Side of the square pictures, in pixels.
const photoSize = 96;

/// Lets the player pick a picture and shrinks it to a small square JPEG,
/// returned as base64 text. Null if they cancelled or it couldn't be read.
Future<String?> pickPhoto({bool camera = false}) async {
  try {
    final file = await ImagePicker().pickImage(
      source: camera ? ImageSource.camera : ImageSource.gallery,
      maxWidth: 512,
      maxHeight: 512,
      imageQuality: 90,
    );
    if (file == null) return null;
    final bytes = await file.readAsBytes();
    final small = await compute(shrinkPhoto, bytes);
    return small == null ? null : base64Encode(small);
  } catch (_) {
    return null;
  }
}

/// Crops the middle square and scales it down to [photoSize].
Uint8List? shrinkPhoto(Uint8List bytes) {
  final image = img.decodeImage(bytes);
  if (image == null) return null;
  final square = img.copyResizeCropSquare(img.bakeOrientation(image), size: photoSize);
  return Uint8List.fromList(img.encodeJpg(square, quality: 72));
}
