import 'types.dart';

/// One tile of a home-made map: where it is (axial hex coordinates), what it
/// is, and its number (null: placed at random when the game starts).
class MapTile {
  final int q, r;
  final Terrain terrain;
  final int? number;
  const MapTile(this.q, this.r, this.terrain, [this.number]);

  List<int> toJson() => [q, r, terrain.index, number ?? 0];

  factory MapTile.fromJson(List<dynamic> j) {
    final t = (j[2] as int).clamp(0, Terrain.values.length - 1);
    final n = j.length > 3 ? j[3] as int : 0;
    return MapTile(j[0] as int, j[1] as int, Terrain.values[t], n >= 2 && n <= 12 && n != 7 ? n : null);
  }
}

/// A map made in the map maker. Tiles not listed are open sea. Harbors are
/// spread round the coasts when the game starts.
class CustomMap {
  final String id;
  final String name;
  final String author;
  final List<MapTile> tiles;
  const CustomMap({required this.id, required this.name, this.author = '', required this.tiles});

  static const maxTiles = 120;

  /// Terrains the map maker paints with.
  static const paintable = [
    Terrain.sea, Terrain.forest, Terrain.hills, Terrain.pasture, Terrain.fields,
    Terrain.mountains, Terrain.desert, Terrain.gold,
  ];

  Iterable<MapTile> get land => tiles.where((t) => t.terrain != Terrain.sea);

  /// Why the map can't be played yet, or null when it is fine.
  String? get problem {
    final l = land.toList();
    if (l.length < 7) return 'A map needs at least 7 land tiles.';
    if (tiles.length > maxTiles) return 'A map can have at most $maxTiles tiles.';
    for (final t in const [Terrain.forest, Terrain.hills, Terrain.pasture, Terrain.fields, Terrain.mountains]) {
      if (!l.any((x) => x.terrain == t)) return 'Every resource needs at least one tile (${t.name} is missing).';
    }
    final seen = <(int, int)>{};
    for (final t in tiles) {
      if (!seen.add((t.q, t.r))) return 'Two tiles share a spot.';
    }
    return null;
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        if (author.isNotEmpty) 'by': author,
        'v': 1,
        't': [for (final t in tiles) t.toJson()],
      };

  factory CustomMap.fromJson(Map<String, Object?> j) => CustomMap(
        id: j['id'] as String? ?? '',
        name: (j['name'] as String? ?? 'Map').trim(),
        author: j['by'] as String? ?? '',
        tiles: [for (final t in (j['t'] as List? ?? const [])) MapTile.fromJson(t as List)].take(maxTiles + 1).toList(),
      );

  @override
  bool operator ==(Object other) => other is CustomMap && other.toJson().toString() == toJson().toString();

  @override
  int get hashCode => toJson().toString().hashCode;
}
