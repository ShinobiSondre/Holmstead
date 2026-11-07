import 'dart:math';

import 'custom_map.dart';
import 'settings.dart';
import 'types.dart';

/// Board geometry uses pointy-top hexes with a circumradius of 1 unit.
class Hex {
  final int id;
  final int q, r;
  final double x, y;
  Terrain terrain;
  int? number;

  /// Which island this land hex belongs to. 0 is the home island where the
  /// game starts. Null for sea.
  int? island;

  /// Corner vertex ids in clockwise order starting at the upper-right corner.
  final List<int> vertices = [];
  final List<int> neighbors = [];

  Hex(this.id, this.q, this.r, this.x, this.y, this.terrain);

  bool get isSea => terrain == Terrain.sea;
  bool get isLand => !isSea;
}

class Vertex {
  final int id;
  final double x, y;
  final List<int> hexes = [];
  final List<int> edges = [];
  final List<int> neighbors = [];
  Port? port;

  /// Touches at least one land hex, so a settlement can stand here.
  bool isLand = true;

  Vertex(this.id, this.x, this.y);
}

class Edge {
  final int id;
  final int a, b;
  final List<int> hexes = [];

  /// Touches land, so a road can go here.
  bool isRoadEdge = true;

  /// Touches sea, so a ship can go here. Coastlines are both.
  bool isShipEdge = false;

  Edge(this.id, this.a, this.b);

  int other(int v) => v == a ? b : a;
}

/// Fishing Grounds: a fishing ground off the coast, on the sea side of [edge]. The
/// towns on the edge's two corners catch fish when [number] is rolled.
class FishingGround {
  final int edge, number;
  const FishingGround(this.edge, this.number);
}

class Port {
  /// null means a generic 3:1 port.
  final Resource? resource;
  final int edge;

  Port(this.resource, this.edge);

  int get ratio => resource == null ? 3 : 2;
}

/// The size and makeup of one kind of board.
class _Layout {
  /// For a hexagon of land: its radius. Zero for a rectangular sea frame.
  final int radius;
  final int cols, rows;
  final List<Terrain> homeTerrains;
  final int smallIslands;
  final List<int> smallIslandSizes;
  final int goldFields;
  final int ports;

  /// Rows of the 5-6 player island, as hexes per row. Empty for a hexagon.
  final List<int> rowLengths;

  const _Layout.island({required this.radius, required this.homeTerrains, required this.ports, this.rowLengths = const []})
      : cols = 0,
        rows = 0,
        smallIslands = 0,
        smallIslandSizes = const [],
        goldFields = 0;

  const _Layout.sea({
    required this.cols,
    required this.rows,
    required this.homeTerrains,
    required this.smallIslands,
    required this.smallIslandSizes,
    required this.goldFields,
    required this.ports,
  })  : radius = 0,
        rowLengths = const [];

  bool get isSea => radius == 0 && rowLengths.isEmpty;
}

List<Terrain> _pool({int forest = 0, int hills = 0, int pasture = 0, int fields = 0, int mountains = 0, int desert = 0}) => [
      for (var i = 0; i < forest; i++) Terrain.forest,
      for (var i = 0; i < hills; i++) Terrain.hills,
      for (var i = 0; i < pasture; i++) Terrain.pasture,
      for (var i = 0; i < fields; i++) Terrain.fields,
      for (var i = 0; i < mountains; i++) Terrain.mountains,
      for (var i = 0; i < desert; i++) Terrain.desert,
    ];

final _baseTerrains = _pool(forest: 4, hills: 3, pasture: 4, fields: 4, mountains: 3, desert: 1);

/// The 5-6 player extension: a wider island, and more sea and islands.
final _largeLayouts = <(GameMode, bool), _Layout>{
  (GameMode.original, false): _Layout.island(
    radius: 0,
    rowLengths: const [3, 4, 5, 6, 5, 4, 3],
    homeTerrains: _pool(forest: 6, hills: 5, pasture: 6, fields: 6, mountains: 5, desert: 2),
    ports: 11,
  ),
  (GameMode.original, true): _Layout.island(
      radius: 4, homeTerrains: _pool(forest: 12, hills: 10, pasture: 12, fields: 11, mountains: 10, desert: 6), ports: 15),
  (GameMode.seafarers, false): _Layout.sea(
    cols: 14,
    rows: 10,
    homeTerrains: _pool(forest: 6, hills: 5, pasture: 6, fields: 6, mountains: 5, desert: 2),
    smallIslands: 7,
    smallIslandSizes: [3, 3, 2, 4, 2, 3, 3],
    goldFields: 3,
    ports: 11,
  ),
  (GameMode.seafarers, true): _Layout.sea(
    cols: 16,
    rows: 11,
    homeTerrains: _pool(forest: 7, hills: 6, pasture: 7, fields: 7, mountains: 6, desert: 2),
    smallIslands: 9,
    smallIslandSizes: [3, 3, 2, 4, 2, 3, 3, 4, 2],
    goldFields: 4,
    ports: 13,
  ),
};

final _layouts = <(GameMode, bool), _Layout>{
  (GameMode.original, false): _Layout.island(radius: 2, homeTerrains: _baseTerrains, ports: 9),
  (GameMode.original, true): _Layout.island(
      radius: 3, homeTerrains: _pool(forest: 8, hills: 6, pasture: 8, fields: 7, mountains: 6, desert: 2), ports: 11),
  (GameMode.seafarers, false): _Layout.sea(
    cols: 10,
    rows: 8,
    homeTerrains: _baseTerrains,
    smallIslands: 4,
    smallIslandSizes: [3, 2, 2, 3],
    goldFields: 2,
    ports: 9,
  ),
  (GameMode.seafarers, true): _Layout.sea(
    cols: 12,
    rows: 9,
    homeTerrains: _pool(forest: 5, hills: 4, pasture: 5, fields: 5, mountains: 4, desert: 1),
    smallIslands: 6,
    smallIslandSizes: [3, 3, 2, 4, 2, 3],
    goldFields: 3,
    ports: 11,
  ),
};

class Board {
  final List<Hex> hexes;
  final List<Vertex> vertices;
  final List<Edge> edges;
  final List<Port> ports;

  /// Where the pirate starts, on the sea. Null without sea.
  int? pirateStart;

  /// Fishing Grounds only.
  final List<FishingGround> fishingGrounds = [];

  /// Gold Rivers: each river as a chain of hexes from the sea inland,
  /// the hexes they flow through, and the paths that cross them (where
  /// bridges go, roads can't).
  final List<List<int>> rivers = [];
  final Set<int> riverHexes = {};
  final Set<int> bridgeSites = {};

  /// Where each river reaches the sea: one coastal path per river.
  final List<int> riverMouths = [];

  /// Camel Trails: the oasis, and the three paths its arrows point to,
  /// where the three caravans start.
  int? oasisHex;
  final List<int> oasisArrows = [];

  Board._(this.hexes, this.vertices, this.edges, this.ports);

  static const _numberPool = [2, 3, 3, 4, 4, 5, 5, 6, 6, 8, 8, 9, 9, 10, 10, 11, 11, 12];

  static const _portPool = <Resource?>[
    null, null, null, null,
    Resource.wood, Resource.brick, Resource.sheep, Resource.wheat, Resource.ore,
  ];

  /// Gaps (in coastal edges) between consecutive ports going around the base island.
  static const _portSpacing = [3, 3, 4, 3, 3, 4, 3, 3, 4];

  factory Board.generate(Random rng, [GameSettings settings = const GameSettings(), int playerCount = 4]) {
    final custom = settings.map;
    if (custom != null) {
      final board = Board._fromMap(rng, custom, settings);
      if (settings.scenario == Scenario.fishermen) board._addFishing(rng);
      if (settings.scenario == Scenario.rivers) board._addRivers(rng);
      if (settings.scenario == Scenario.caravans) board._addOasis();
      return board;
    }
    final layout = (playerCount > 4 ? _largeLayouts : _layouts)[(settings.mode, settings.bigMap)]!;
    if (!layout.isSea) {
      final board =
          Board._build(layout.rowLengths.isNotEmpty ? _rows(layout.rowLengths) : _hexagon(layout.radius));
      board._randomizeIsland(rng, layout);
      if (settings.scenario == Scenario.fishermen) board._addFishing(rng);
      if (settings.scenario == Scenario.rivers) board._addRivers(rng);
      if (settings.scenario == Scenario.caravans) board._addOasis();
      return board;
    }
    // Islands are placed at random. Now and then the sea gets too crowded
    // for all of them; then try a fresh arrangement, and after a while settle
    // for one island fewer.
    for (var attempt = 0;; attempt++) {
      final board = Board._build(_rectangle(layout.cols, layout.rows));
      if (board._randomizeSea(rng, layout, lastTry: attempt >= 20)) {
        if (settings.scenario == Scenario.fishermen) board._addFishing(rng);
        if (settings.scenario == Scenario.rivers) board._addRivers(rng);
        if (settings.scenario == Scenario.caravans) board._addOasis();
        return board;
      }
      if (attempt > 40) throw StateError('Could not lay out the islands.');
    }
  }

  bool get hasSea => hexes.any((h) => h.isSea);

  // --- Map maker ----------------------------------------------------------------

  /// A board from a home-made map. The painted tiles, ringed by sea; numbers
  /// left open are dealt like on a generated board; each island gets its own
  /// number (the biggest is home, where the game starts); harbors go round
  /// the home coast.
  static Board _fromMap(Random rng, CustomMap map, GameSettings settings) {
    final painted = {for (final t in map.tiles) (t.q, t.r): t};
    final coords = <(int, int)>{...painted.keys};
    // A ring of sea round all the land, for ships and the look of the coast.
    const dirs = [(1, 0), (1, -1), (0, -1), (-1, 0), (-1, 1), (0, 1)];
    for (final t in map.land) {
      for (final (dq, dr) in dirs) {
        coords.add((t.q + dq, t.r + dr));
      }
    }
    final sorted = coords.toList()..sort((a, b) => a.$2 != b.$2 ? a.$2 - b.$2 : a.$1 - b.$1);
    final board = Board._build(sorted);
    for (final h in board.hexes) {
      final t = painted[(h.q, h.r)];
      h.terrain = t?.terrain ?? Terrain.sea;
      h.number = null;
    }
    // Islands: connected land, biggest first.
    final groups = <List<Hex>>[];
    final seen = <int>{};
    for (final h in board.hexes) {
      if (h.isSea || seen.contains(h.id)) continue;
      final group = <Hex>[];
      final todo = [h];
      seen.add(h.id);
      while (todo.isNotEmpty) {
        final x = todo.removeLast();
        group.add(x);
        for (final n in x.neighbors) {
          if (board.hexes[n].isLand && seen.add(n)) todo.add(board.hexes[n]);
        }
      }
      groups.add(group);
    }
    groups.sort((a, b) => b.length - a.length);
    for (var i = 0; i < groups.length; i++) {
      for (final h in groups[i]) {
        h.island = i;
      }
    }
    board._classify();
    // Numbers: the ones painted, then the rest dealt from what's left.
    final open = <Hex>[];
    final fixed = <int>[];
    for (final h in board.hexes) {
      if (h.isSea || h.terrain == Terrain.desert) continue;
      final n = painted[(h.q, h.r)]?.number;
      if (n != null) {
        h.number = n;
        fixed.add(n);
      } else {
        open.add(h);
      }
    }
    final pool = _tokensFor(open.length + fixed.length);
    for (final n in fixed) {
      pool.remove(n);
    }
    pool.shuffle(rng);
    while (pool.length < open.length) {
      pool.add(_numberPool[rng.nextInt(_numberPool.length)]);
    }
    for (var i = 0; i < open.length; i++) {
      open[i].number = pool[i];
    }
    // Harbors round the home island.
    final home = groups.isEmpty ? <Hex>[] : groups.first;
    if (home.isNotEmpty) {
      final cx = home.map((h) => h.x).reduce((a, b) => a + b) / home.length;
      final cy = home.map((h) => h.y).reduce((a, b) => a + b) / home.length;
      final coastal = board.edges
          .where((e) => e.hexes.any((h) => board.hexes[h].island == 0) && e.hexes.any((h) => board.hexes[h].isSea))
          .toList()
        ..sort((e1, e2) => board._edgeAngle(e1, cx, cy).compareTo(board._edgeAngle(e2, cx, cy)));
      board._spreadPorts(rng, coastal, max(3, min(11, (home.length / 2.1).round())));
      // The pirate (Island Hopping) starts at sea, far from home.
      var sea = board.hexes.where((h) => h.isSea && h.neighbors.length == 6).toList();
      if (sea.isEmpty) sea = board.hexes.where((h) => h.isSea).toList();
      if (settings.mode == GameMode.seafarers && sea.isNotEmpty) {
        board.pirateStart = sea.reduce((a, b) => _sq(a.x - cx, a.y - cy) >= _sq(b.x - cx, b.y - cy) ? a : b).id;
      }
    }
    return board;
  }

  int get islandCount => hexes.fold(0, (m, h) => h.island == null ? m : max(m, h.island! + 1));

  // --- Geometry ---------------------------------------------------------------

  static List<(int, int)> _hexagon(int radius) => [
        for (var r = -radius; r <= radius; r++)
          for (var q = -radius; q <= radius; q++)
            if ((-q - r).abs() <= radius) (q, r),
      ];

  /// Centered rows of hexes, e.g. 3-4-5-6-5-4-3. Neighbouring rows differ
  /// by one hex, so every row sits half a hex in from the one next to it.
  static List<(int, int)> _rows(List<int> lengths) {
    final mid = lengths.length ~/ 2;
    return [
      for (var i = 0; i < lengths.length; i++)
        for (var j = 0; j < lengths[i]; j++) (j - (lengths[i] + i - mid) ~/ 2, i - mid),
    ];
  }

  /// A rectangle of [cols] by [rows] hexes, odd rows shifted right.
  static List<(int, int)> _rectangle(int cols, int rows) => [
        for (var row = 0; row < rows; row++)
          for (var col = 0; col < cols; col++) (col - (row - (row & 1)) ~/ 2, row),
      ];

  static Board _build(List<(int, int)> coords) {
    final hexes = <Hex>[];
    for (final (q, r) in coords) {
      final x = sqrt(3) * (q + r / 2);
      final y = 1.5 * r;
      hexes.add(Hex(hexes.length, q, r, x, y, Terrain.desert));
    }

    final vertices = <Vertex>[];
    final vertexByKey = <String, int>{};
    final edges = <Edge>[];
    final edgeByKey = <String, int>{};

    for (final h in hexes) {
      for (var i = 0; i < 6; i++) {
        final angle = (60 * i - 30) * pi / 180;
        final vx = h.x + cos(angle);
        final vy = h.y + sin(angle);
        final key = '${(vx * 100).round()},${(vy * 100).round()}';
        final id = vertexByKey.putIfAbsent(key, () {
          vertices.add(Vertex(vertices.length, vx, vy));
          return vertices.length - 1;
        });
        h.vertices.add(id);
        vertices[id].hexes.add(h.id);
      }
      for (var i = 0; i < 6; i++) {
        final a = h.vertices[i], b = h.vertices[(i + 1) % 6];
        final key = '${min(a, b)}-${max(a, b)}';
        final id = edgeByKey.putIfAbsent(key, () {
          edges.add(Edge(edges.length, min(a, b), max(a, b)));
          vertices[a].edges.add(edges.length - 1);
          vertices[b].edges.add(edges.length - 1);
          vertices[a].neighbors.add(b);
          vertices[b].neighbors.add(a);
          return edges.length - 1;
        });
        edges[id].hexes.add(h.id);
      }
    }

    final byCoord = {for (final h in hexes) (h.q, h.r): h.id};
    const dirs = [(1, 0), (1, -1), (0, -1), (-1, 0), (-1, 1), (0, 1)];
    for (final h in hexes) {
      for (final (dq, dr) in dirs) {
        final n = byCoord[(h.q + dq, h.r + dr)];
        if (n != null) h.neighbors.add(n);
      }
    }

    return Board._(hexes, vertices, edges, []);
  }

  static int _distance(Hex a, Hex b) {
    final dq = a.q - b.q, dr = a.r - b.r;
    return (dq.abs() + dr.abs() + (dq + dr).abs()) ~/ 2;
  }

  /// Marks which edges take roads or ships and which corners take settlements.
  void _classify() {
    for (final v in vertices) {
      v.isLand = v.hexes.any((h) => hexes[h].isLand);
    }
    for (final e in edges) {
      e.isRoadEdge = e.hexes.any((h) => hexes[h].isLand);
      e.isShipEdge = e.hexes.any((h) => hexes[h].isSea);
    }
  }

  // --- One big island -----------------------------------------------------------

  void _randomizeIsland(Random rng, _Layout layout) {
    final terrains = List.of(layout.homeTerrains)..shuffle(rng);
    for (var i = 0; i < hexes.length; i++) {
      hexes[i].terrain = terrains[i];
      hexes[i].island = 0;
    }
    _classify();
    _placeNumbers(rng);

    final coastal = edges.where((e) => e.hexes.length == 1).toList()
      ..sort((e1, e2) => _edgeAngle(e1, 0, 0).compareTo(_edgeAngle(e2, 0, 0)));
    if (layout.radius == 2) {
      // The classic arrangement around the base island.
      final portTypes = List.of(_portPool)..shuffle(rng);
      var idx = 0;
      for (var i = 0; i < _portSpacing.length; i++) {
        _addPort(Port(portTypes[i], coastal[idx % coastal.length].id));
        idx += _portSpacing[i];
      }
    } else {
      _spreadPorts(rng, coastal, layout.ports);
    }
  }

  // --- Island Hopping: a home island and small islands across the sea ------------

  bool _randomizeSea(Random rng, _Layout layout, {required bool lastTry}) {
    for (final h in hexes) {
      h.terrain = Terrain.sea;
    }
    bool onBorder(Hex h) => h.neighbors.length < 6;

    // The home island grows from a spot left of the middle, kept off the
    // frame so ships can sail all the way round it.
    final minQ = hexes.map((h) => h.x).reduce(min), maxQ = hexes.map((h) => h.x).reduce(max);
    final minY = hexes.map((h) => h.y).reduce(min), maxY = hexes.map((h) => h.y).reduce(max);
    final seedX = minQ + (maxQ - minQ) * 0.33, seedY = (minY + maxY) / 2;
    final seed = hexes.where((h) => !onBorder(h)).reduce(
        (a, b) => _sq(a.x - seedX, a.y - seedY) <= _sq(b.x - seedX, b.y - seedY) ? a : b);
    final home = _grow(rng, seed, layout.homeTerrains.length, (h) => !onBorder(h), compact: true);
    if (home.length < layout.homeTerrains.length) return false;
    for (final h in home) {
      h.island = 0;
    }

    // Small islands: at least one sea hex away from all other land.
    var placed = 0;
    for (var i = 0; i < layout.smallIslands; i++) {
      final island = i + 1;
      bool free(Hex h) =>
          h.isSea &&
          h.island == null &&
          !onBorder(h) &&
          h.neighbors.every((n) => hexes[n].island == null || hexes[n].island == island) &&
          hexes.every((o) => o.island == null || o.island == island || _distance(o, h) >= 2);
      final seeds = hexes.where(free).toList()..shuffle(rng);
      if (seeds.isEmpty) break;
      final grown = _grow(rng, seeds.first, layout.smallIslandSizes[i], free, compact: false, mark: island);
      if (grown.isEmpty) break;
      placed++;
    }
    if (placed < layout.smallIslands && !lastTry) return false;

    // Terrain. Home island like the base game; small islands are richer in
    // brick and ore and hold the gold fields.
    final homeHexes = hexes.where((h) => h.island == 0).toList();
    final homeTerrains = List.of(layout.homeTerrains)..shuffle(rng);
    for (var i = 0; i < homeHexes.length; i++) {
      homeHexes[i].terrain = homeTerrains[i];
    }
    final small = hexes.where((h) => (h.island ?? 0) > 0).toList()..shuffle(rng);
    const smallMix = [
      Terrain.hills, Terrain.mountains, Terrain.forest, Terrain.pasture, Terrain.fields,
      Terrain.hills, Terrain.mountains,
    ];
    for (var i = 0; i < small.length; i++) {
      small[i].terrain = i < layout.goldFields ? Terrain.gold : smallMix[rng.nextInt(smallMix.length)];
    }

    _classify();
    _placeNumbers(rng);

    // Ports around the home island's coast.
    final cx = homeHexes.map((h) => h.x).reduce((a, b) => a + b) / homeHexes.length;
    final cy = homeHexes.map((h) => h.y).reduce((a, b) => a + b) / homeHexes.length;
    final coastal = edges
        .where((e) => e.hexes.any((h) => hexes[h].island == 0) && e.hexes.any((h) => hexes[h].isSea))
        .toList()
      ..sort((e1, e2) => _edgeAngle(e1, cx, cy).compareTo(_edgeAngle(e2, cx, cy)));
    _spreadPorts(rng, coastal, layout.ports);

    // The pirate starts out at sea, as far from home as possible.
    pirateStart = hexes
        .where((h) => h.isSea && !onBorder(h))
        .reduce((a, b) => _sq(a.x - cx, a.y - cy) >= _sq(b.x - cx, b.y - cy) ? a : b)
        .id;
    return true;
  }

  static double _sq(double x, double y) => x * x + y * y;

  /// Grows a patch of land of [size] hexes from [start], only onto hexes that
  /// pass [allowed]. Compact patches prefer spots with many land neighbors.
  List<Hex> _grow(Random rng, Hex start, int size, bool Function(Hex) allowed,
      {required bool compact, int? mark}) {
    final patch = <Hex>[start];
    final inPatch = <int>{start.id};
    if (mark != null) start.island = mark;
    while (patch.length < size) {
      final frontier = <Hex>{
        for (final h in patch)
          for (final n in h.neighbors)
            if (!inPatch.contains(n) && allowed(hexes[n])) hexes[n],
      }.toList();
      if (frontier.isEmpty) break;
      Hex pick;
      if (compact) {
        int score(Hex h) => h.neighbors.where(inPatch.contains).length * 10 + rng.nextInt(9);
        pick = frontier.reduce((a, b) => score(a) >= score(b) ? a : b);
      } else {
        pick = frontier[rng.nextInt(frontier.length)];
      }
      patch.add(pick);
      inPatch.add(pick.id);
      if (mark != null) pick.island = mark;
    }
    if (mark != null && patch.length < 2) {
      for (final h in patch) {
        h.island = null;
      }
      return [];
    }
    return patch;
  }

  // --- Shared ---------------------------------------------------------------

  /// Deals number tokens to every land hex except deserts, then moves red
  /// numbers (6 and 8) apart until no two of them touch.
  void _placeNumbers(Random rng) {
    final land = hexes.where((h) => h.isLand && h.terrain != Terrain.desert).toList();
    final tokens = _tokensFor(land.length)..shuffle(rng);
    for (var i = 0; i < land.length; i++) {
      land[i].number = tokens[i];
    }
    bool isRed(int? n) => n == 6 || n == 8;
    bool redNear(Hex h, Hex except) => h.neighbors.any((n) => n != except.id && isRed(hexes[n].number));
    for (var step = 0; step < 2000; step++) {
      final crowded = [for (final h in land) if (isRed(h.number) && redNear(h, h)) h];
      if (crowded.isEmpty) return;
      final from = crowded[rng.nextInt(crowded.length)];
      // Swap with a plain number somewhere no red touches.
      final spots = [for (final h in land) if (!isRed(h.number) && !redNear(h, from)) h];
      if (spots.isEmpty) return;
      final to = spots[rng.nextInt(spots.length)];
      final n = from.number;
      from.number = to.number;
      to.number = n;
    }
  }

  /// Number tokens for [n] tiles: whole sets of the usual 18, then an even
  /// spread of the rest so no number is crowded out.
  static List<int> _tokensFor(int n) {
    const extra = [5, 9, 4, 10, 3, 11, 6, 8, 2, 12, 5, 9, 4, 10, 3, 11, 6, 8];
    return [
      for (var i = 0; i < n ~/ _numberPool.length; i++) ..._numberPool,
      ...extra.take(n % _numberPool.length),
    ];
  }

  /// Puts [count] ports on [coastal] edges (sorted around the coast), evenly
  /// spaced and never sharing a corner.
  void _spreadPorts(Random rng, List<Edge> coastal, int count) {
    final types = [for (var i = 0; i < count; i++) _portPool[i % _portPool.length]]..shuffle(rng);
    final used = <int>{};
    final offset = rng.nextInt(max(1, coastal.length));
    var placed = 0;
    for (var i = 0; i < count && coastal.isNotEmpty; i++) {
      var idx = (offset + (i * coastal.length / count).round()) % coastal.length;
      for (var tries = 0; tries < coastal.length; tries++, idx = (idx + 1) % coastal.length) {
        final e = coastal[idx];
        if (used.contains(e.a) || used.contains(e.b)) continue;
        used
          ..add(e.a)
          ..add(e.b);
        _addPort(Port(types[placed++], e.id));
        break;
      }
    }
  }

  void _addPort(Port port) {
    ports.add(port);
    vertices[edges[port.edge].a].port = port;
    vertices[edges[port.edge].b].port = port;
  }

  double _edgeAngle(Edge e, double cx, double cy) {
    final mx = (vertices[e.a].x + vertices[e.b].x) / 2;
    final my = (vertices[e.a].y + vertices[e.b].y) / 2;
    return atan2(my - cy, mx - cx);
  }

  /// Where the robber starts: the desert, or the lake in Fishing Grounds.
  Hex get desert => desertOrNull ?? hexes.firstWhere((h) => h.isLand);

  /// Where the robber starts, if the board has such a tile (a home-made map
  /// may have none: then the robber waits beside the board).
  Hex? get desertOrNull => hexes.where(
      (h) => h.terrain == Terrain.desert || h.terrain == Terrain.lake || h.terrain == Terrain.swamp || h.terrain == Terrain.oasis).firstOrNull;

  /// Fishing Grounds: the first desert becomes the lake, and fishing grounds go
  /// round the home coast, away from the harbors.
  void _addFishing(Random rng) {
    hexes.firstWhere((h) => h.terrain == Terrain.desert).terrain = Terrain.lake;
    final land = [for (final h in hexes) if (h.isLand && (h.island ?? 0) == 0) h];
    final cx = land.map((h) => h.x).reduce((a, b) => a + b) / land.length;
    final cy = land.map((h) => h.y).reduce((a, b) => a + b) / land.length;
    final coast = edges
        .where((e) =>
            e.hexes.where((h) => hexes[h].isLand && (hexes[h].island ?? 0) == 0).length == 1 &&
            (e.hexes.length == 1 || e.hexes.any((h) => hexes[h].isSea)))
        .toList()
      ..sort((e1, e2) => _edgeAngle(e1, cx, cy).compareTo(_edgeAngle(e2, cx, cy)));
    final harbors = {for (final p in ports) p.edge};
    final used = <int>{};
    final numbers = List.of(Rules.fishingGroundNumbers)..shuffle(rng);
    final count = numbers.length;
    final offset = rng.nextInt(max(1, coast.length));
    var placed = 0;
    for (var i = 0; i < count && coast.isNotEmpty; i++) {
      final start = (offset + (i * coast.length / count).round()) % coast.length;
      // Never two grounds on one corner; the nearest free edge that isn't a
      // harbor itself.
      for (var tries = 0; tries < coast.length; tries++) {
        final e = coast[(start + tries) % coast.length];
        if (harbors.contains(e.id) || used.contains(e.a) || used.contains(e.b)) continue;
        used
          ..add(e.a)
          ..add(e.b);
        fishingGrounds.add(FishingGround(e.id, numbers[placed++]));
        break;
      }
    }
  }

  /// Gold Rivers: the desert and the hex with the 2 become swampland
  /// (the 12 then also pays on a 2), and two rivers, of 4 and 3 hexes, run
  /// in from the coast without touching each other.
  void _addRivers(Random rng) {
    final home = [for (final h in hexes) if (h.isLand && (h.island ?? 0) == 0) h];
    for (final h in home) {
      if (h.terrain == Terrain.desert) h.terrain = Terrain.swamp;
    }
    final two = home.where((h) => h.number == 2).firstOrNull;
    if (two != null) {
      two
        ..terrain = Terrain.swamp
        ..number = null;
    }
    bool usable(Hex h) => h.isLand && (h.island ?? 0) == 0 && h.terrain != Terrain.swamp;
    bool coastal(Hex h) => h.neighbors.length < 6 || h.neighbors.any((n) => hexes[n].isSea);

    // Long rivers first; a small island may only fit shorter ones.
    for (var attempt = 0; attempt < 400; attempt++) {
      final lengths = attempt < 200 ? const [4, 3] : (attempt < 300 ? const [3, 3] : const [3, 2]);
      final chains = <List<int>>[];
      final taken = <int>{};
      var ok = true;
      for (final length in lengths) {
        // Not next to a river already laid.
        bool free(Hex h) => usable(h) && !taken.contains(h.id) && !h.neighbors.any(taken.contains);
        final starts = [for (final h in home) if (coastal(h) && free(h)) h.id]..shuffle(rng);
        List<int>? chain;
        for (final s in starts) {
          final c = <int>[s];
          while (c.length < length) {
            final next = [
              for (final n in hexes[c.last].neighbors)
                if (free(hexes[n]) && !c.contains(n) &&
                    // A river doesn't fold back on itself.
                    hexes[n].neighbors.where(c.contains).length == 1) n,
            ]..shuffle(rng);
            if (next.isEmpty) break;
            c.add(next.first);
          }
          if (c.length == length) {
            chain = c;
            break;
          }
        }
        if (chain == null) {
          ok = false;
          break;
        }
        chains.add(chain);
        taken.addAll(chain);
      }
      if (!ok) continue;
      rivers.addAll(chains);
      riverHexes.addAll(taken);
      final harbors = {for (final p in ports) p.edge};
      for (final c in chains) {
        for (var i = 0; i + 1 < c.length; i++) {
          final shared = [for (final e in edges) if (e.hexes.contains(c[i]) && e.hexes.contains(c[i + 1])) e.id];
          bridgeSites.addAll(shared);
        }
        // The mouth: a coastal path of the first hex, a harbor only if it must.
        final coast = [
          for (final e in edges)
            if (e.hexes.contains(c.first) && e.hexes.where((h) => hexes[h].isLand).length == 1) e.id,
        ]..sort((a, b) => (harbors.contains(a) ? 1 : 0).compareTo(harbors.contains(b) ? 1 : 0));
        if (coast.isNotEmpty) {
          bridgeSites.add(coast.first);
          riverMouths.add(coast.first);
        }
      }
      return;
    }
  }

  /// Camel Trails: the oasis takes the desert's place and moves to the
  /// middle of the island (swapping with the hex that was there). Its three
  /// arrows point at every other corner.
  void _addOasis() {
    final home = [for (final h in hexes) if (h.isLand && (h.island ?? 0) == 0) h];
    if (home.isEmpty) return;
    final cx = home.map((h) => h.x).reduce((a, b) => a + b) / home.length;
    final cy = home.map((h) => h.y).reduce((a, b) => a + b) / home.length;
    final middle = home.reduce((a, b) => (a.x - cx) * (a.x - cx) + (a.y - cy) * (a.y - cy) <= (b.x - cx) * (b.x - cx) + (b.y - cy) * (b.y - cy) ? a : b);
    final desert = home.where((h) => h.terrain == Terrain.desert).firstOrNull;
    if (desert != null && desert != middle) {
      desert
        ..terrain = middle.terrain
        ..number = middle.number;
    }
    middle
      ..terrain = Terrain.oasis
      ..number = null;
    oasisHex = middle.id;
    for (final i in const [0, 2, 4]) {
      final v = middle.vertices[i];
      final out = vertices[v].edges.where((e) => !edges[e].hexes.contains(middle.id)).firstOrNull;
      if (out != null) oasisArrows.add(out);
    }
  }

  int? edgeBetween(int a, int b) {
    for (final e in vertices[a].edges) {
      if (edges[e].other(a) == b) return e;
    }
    return null;
  }
}
