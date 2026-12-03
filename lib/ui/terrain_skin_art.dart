import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../engine/types.dart';
import 'detailed_tiles.dart';

/// In-game crops of the approved terrain and card concepts. The large review
/// sheets aren't bundled and none of the labels are included in these assets.
abstract final class TerrainSkinArt {
  static const _directories = {
    BoardSkin.flat: 'assets/skin_flat',
    BoardSkin.painted: 'assets/skin_painted',
  };
  static const _tiles = {
    Terrain.forest: 'forest', Terrain.hills: 'hills',
    Terrain.pasture: 'pasture', Terrain.fields: 'fields',
    Terrain.mountains: 'mountains', Terrain.desert: 'desert',
    Terrain.sea: 'sea', Terrain.gold: 'gold', Terrain.lake: 'lake',
    Terrain.swamp: 'swamp', Terrain.oasis: 'oasis',
  };
  static final _tilesBySkin = <BoardSkin, Map<Terrain, ui.Image>>{};
  static final _backs = <BoardSkin, ui.Image>{};
  static final changes = ValueNotifier<int>(0);
  static final _loading = <BoardSkin, Future<void>>{};
  static final _paint = ui.Paint()..filterQuality = ui.FilterQuality.medium;

  static String? card(BoardSkin skin, String name) {
    final dir = _directories[skin];
    return dir == null ? null : '$dir/card_$name.webp';
  }

  static Future<void> load(BoardSkin skin) {
    final dir = _directories[skin];
    if (dir == null) return Future.value();
    return _loading.putIfAbsent(skin, () async {
      final art = <Terrain, ui.Image>{};
      await Future.wait([
        for (final tile in _tiles.entries)
          _image('$dir/tile_${tile.value}.webp').then((image) {
            if (image != null) art[tile.key] = image;
          }),
        _image(card(skin, 'back')!).then((image) {
          if (image != null) _backs[skin] = image;
        }),
      ]);
      _tilesBySkin[skin] = art;
      changes.value++;
    });
  }

  static bool ready(BoardSkin skin) => _tilesBySkin[skin]?.length == _tiles.length;
  static ui.Image? back(BoardSkin skin) => _backs[skin];

  static Future<ui.Image?> _image(String path) async {
    try {
      final data = await rootBundle.load(path);
      final codec = await ui.instantiateImageCodec(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
      try {
        return (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    } catch (_) {
      return null;
    }
  }

  /// The existing board hex clips the concept artwork and sets its bounds.
  /// A tiny overscan avoids exposing the dark sheet beyond the tile's rim.
  static bool tile(ui.Canvas canvas, Terrain terrain, ui.Path hex, BoardSkin skin) {
    final image = _tilesBySkin[skin]?[terrain];
    if (image == null) return false;
    final bounds = hex.getBounds();
    final dest = ui.Rect.fromCenter(center: bounds.center,
        width: bounds.width * 1.045, height: bounds.height * 1.045);
    canvas.save();
    canvas.clipPath(hex);
    canvas.drawImageRect(image,
        ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()), dest, _paint);
    canvas.restore();
    return true;
  }
}
