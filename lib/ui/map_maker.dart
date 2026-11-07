import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';

import '../engine/custom_map.dart';
import '../engine/types.dart';
import '../net/json_file.dart';
import '../store/plus.dart';
import 'i18n.dart';
import 'map_library.dart';
import 'palette.dart';
import 'plus_screen.dart';

/// The maps kept on this phone: ones made here and ones downloaded.
class MapStore {
  static Future<List<CustomMap>> all() async {
    final dir = await JsonFile.folder('maps');
    if (dir == null) return [];
    final out = <CustomMap>[];
    for (final f in dir.listSync().whereType<File>().where((f) => f.path.endsWith('.json'))) {
      try {
        out.add(CustomMap.fromJson(Map<String, Object?>.from(jsonDecode(f.readAsStringSync()) as Map)));
      } catch (_) {}
    }
    out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return out;
  }

  static Future<void> save(CustomMap m) async {
    final dir = await JsonFile.folder('maps');
    if (dir == null) return;
    await File('${dir.path}/${m.id}.json').writeAsString(jsonEncode(m.toJson()), flush: true);
  }

  static Future<void> delete(CustomMap m) async {
    final dir = await JsonFile.folder('maps');
    final f = dir == null ? null : File('${dir.path}/${m.id}.json');
    if (f != null && f.existsSync()) f.deleteSync();
  }

  static String newId() {
    final r = Random();
    return '${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}${r.nextInt(1 << 30).toRadixString(36)}';
  }
}

/// Lets the host pick a map for the game: a generated board or one of
/// theirs (Plus). Returns null when nothing was picked.
Future<(CustomMap?,)?> chooseMap(BuildContext context, CustomMap? current) async {
  final maps = await MapStore.all();
  if (!context.mounted) return null;
  return showModalBottomSheet<(CustomMap?,)>(
    context: context,
    backgroundColor: Palette.panel,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.75),
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(12), children: [
          Text(tr('Which map?', 'Hvilket kart?'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
          ListTile(
            leading: const Icon(Icons.shuffle),
            title: Text(tr('A new random island', 'En ny tilfeldig øy')),
            trailing: current == null ? const Icon(Icons.check, color: Palette.accent) : null,
            onTap: () => Navigator.pop(context, (null,)),
          ),
          for (final m in maps)
            ListTile(
              leading: SizedBox(width: 48, height: 40, child: MapPreview(m)),
              title: Text(m.name, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(tr('${m.land.length} land tiles', '${m.land.length} landruter') + (m.author.isEmpty ? '' : ' · ${m.author}')),
              trailing: current?.id == m.id ? const Icon(Icons.check, color: Palette.accent) : null,
              onTap: () async {
                if (!await requirePlus(context, tr('Playing your own maps', 'Å spille egne kart'))) return;
                if (m.problem != null) return;
                if (context.mounted) Navigator.pop(context, (m,));
              },
            ),
          ListTile(
            leading: const Icon(Icons.edit_location_alt, color: Palette.oceanBottom),
            title: Text(tr('Make or get maps…', 'Lag eller hent kart…')),
            onTap: () {
              Navigator.pop(context);
              showMyMaps(context);
            },
          ),
        ]),
      ),
    ),
  );
}

Future<void> showMyMaps(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const MyMapsScreen()));

class MyMapsScreen extends StatefulWidget {
  const MyMapsScreen({super.key});

  @override
  State<MyMapsScreen> createState() => _MyMapsScreenState();
}

class _MyMapsScreenState extends State<MyMapsScreen> {
  List<CustomMap> _maps = [];

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final maps = await MapStore.all();
    if (mounted) setState(() => _maps = maps);
  }

  Future<void> _edit([CustomMap? m]) async {
    if (!await requirePlus(context, tr('The map maker', 'Kartlageren'))) return;
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => MapEditor(initial: m)));
    _reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Palette.panel,
        appBar: AppBar(
          backgroundColor: Palette.panel,
          title: Text(tr('My maps', 'Mine kart')),
          actions: [
            TextButton.icon(
              onPressed: () async {
                if (!await requirePlus(context, tr('The map library', 'Kartbiblioteket'))) return;
                if (!context.mounted) return;
                await showMapLibrary(context);
                _reload();
              },
              icon: const Icon(Icons.public),
              label: Text(tr('Library', 'Bibliotek')),
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _edit,
          icon: const Icon(Icons.add),
          label: Text(tr('New map', 'Nytt kart')),
        ),
        body: _maps.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(tr('No maps yet. Make one, or get some from the library.', 'Ingen kart ennå. Lag et, eller hent noen fra biblioteket.'),
                      textAlign: TextAlign.center, style: const TextStyle(color: Palette.inkSoft)),
                ),
              )
            : ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 90), children: [
                for (final m in _maps)
                  Card(
                    child: ListTile(
                      leading: SizedBox(width: 56, height: 48, child: MapPreview(m)),
                      title: Text(m.name, style: const TextStyle(fontWeight: FontWeight.w800)),
                      subtitle: Text(tr('${m.land.length} land tiles', '${m.land.length} landruter') + (m.author.isEmpty ? '' : ' · ${m.author}')),
                      onTap: () => _edit(m),
                      trailing: PopupMenuButton<String>(
                        onSelected: (a) async {
                          if (a == 'share') {
                            if (!await requirePlus(context, tr('Sharing maps', 'Å dele kart'))) return;
                            if (context.mounted) await uploadMap(context, m);
                          } else if (a == 'delete') {
                            await MapStore.delete(m);
                            _reload();
                          }
                        },
                        itemBuilder: (_) => [
                          PopupMenuItem(value: 'share', child: Text(tr('Share in the library', 'Del i biblioteket'))),
                          PopupMenuItem(value: 'delete', child: Text(tr('Delete', 'Slett'))),
                        ],
                      ),
                    ),
                  ),
              ]),
      );
}

/// A small drawing of a map, for lists.
class MapPreview extends StatelessWidget {
  final CustomMap map;
  const MapPreview(this.map, {super.key});

  @override
  Widget build(BuildContext context) => CustomPaint(painter: _MapPainter(map.tiles, null, const {}));
}

/// Where a hex's center is, in hex units (pointy-top).
Offset _center(int q, int r) => Offset(sqrt(3) * (q + r / 2), 1.5 * r);

Path _hexPath(Offset c, double size) {
  final p = Path();
  for (var i = 0; i < 6; i++) {
    final a = (60 * i - 30) * pi / 180;
    final pt = c + Offset(cos(a), sin(a)) * size;
    i == 0 ? p.moveTo(pt.dx, pt.dy) : p.lineTo(pt.dx, pt.dy);
  }
  return p..close();
}

class _MapPainter extends CustomPainter {
  final List<MapTile> tiles;

  /// The editor's empty grid, drawn faintly; null in previews.
  final List<(int, int)>? grid;
  final Set<(int, int)> highlight;
  _MapPainter(this.tiles, this.grid, this.highlight);

  static (double, Offset) fit(Iterable<(int, int)> coords, Size size) {
    if (coords.isEmpty) return (1, Offset(size.width / 2, size.height / 2));
    var minX = double.infinity, maxX = -double.infinity, minY = double.infinity, maxY = -double.infinity;
    for (final (q, r) in coords) {
      final c = _center(q, r);
      minX = min(minX, c.dx - 1);
      maxX = max(maxX, c.dx + 1);
      minY = min(minY, c.dy - 1.15);
      maxY = max(maxY, c.dy + 1.15);
    }
    final scale = min(size.width / (maxX - minX), size.height / (maxY - minY));
    final origin = Offset(size.width / 2 - (minX + maxX) / 2 * scale, size.height / 2 - (minY + maxY) / 2 * scale);
    return (scale, origin);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final coords = grid ?? [for (final t in tiles) (t.q, t.r)];
    final (scale, origin) = fit(coords, size);
    Offset at(int q, int r) => origin + _center(q, r) * scale;
    if (grid != null) {
      for (final (q, r) in grid!) {
        canvas.drawPath(_hexPath(at(q, r), scale * 0.96), Paint()..color = Palette.oceanTop.withValues(alpha: 0.55));
        canvas.drawPath(
            _hexPath(at(q, r), scale * 0.96),
            Paint()
              ..color = Colors.white24
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1);
      }
    }
    for (final t in tiles) {
      final c = at(t.q, t.r);
      final color = t.terrain == Terrain.sea ? Palette.oceanBottom : Palette.terrain(t.terrain);
      canvas.drawPath(_hexPath(c, scale * 0.96), Paint()..color = color);
      if (grid != null && t.terrain != Terrain.sea) {
        final n = t.number;
        canvas.drawCircle(c, scale * 0.36, Paint()..color = n == null ? Colors.white38 : Palette.token);
        final tp = TextPainter(
          text: TextSpan(
              text: n == null ? '?' : '$n',
              style: TextStyle(
                  fontSize: scale * 0.38,
                  fontWeight: FontWeight.w900,
                  color: n == 6 || n == 8 ? Palette.tokenRed : Palette.ink)),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
      }
      if (highlight.contains((t.q, t.r))) {
        canvas.drawPath(
            _hexPath(c, scale * 0.9),
            Paint()
              ..color = Colors.white
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2);
      }
    }
  }

  @override
  bool shouldRepaint(_MapPainter old) => true;
}

/// Paint a map tile by tile: pick a terrain (or the number tool) and tap or
/// drag over the grid.
class MapEditor extends StatefulWidget {
  final CustomMap? initial;
  const MapEditor({super.key, this.initial});

  @override
  State<MapEditor> createState() => _MapEditorState();
}

class _MapEditorState extends State<MapEditor> {
  static const cols = 13, rows = 11;
  late final List<(int, int)> _grid = [
    for (var row = 0; row < rows; row++)
      for (var col = 0; col < cols; col++) (col - (row - (row & 1)) ~/ 2, row),
  ];
  late final Map<(int, int), MapTile> _tiles = {
    for (final t in widget.initial?.tiles ?? const <MapTile>[]) (t.q, t.r): t,
  };
  late final _name = TextEditingController(text: widget.initial?.name ?? tr('My island', 'Min øy'));
  late final String _id = widget.initial?.id ?? MapStore.newId();

  /// The brush: a terrain, or null for the number tool.
  Terrain? _brush = Terrain.forest;
  bool _dirty = false;
  (int, int)? _lastPainted;

  CustomMap get _map => CustomMap(id: _id, name: _name.text.trim().isEmpty ? 'Map' : _name.text.trim(), tiles: [
        for (final t in _tiles.values)
          if (t.terrain != Terrain.sea) t,
      ]);

  (int, int)? _hit(Offset local, Size size) {
    final (scale, origin) = _MapPainter.fit(_grid, size);
    (int, int)? best;
    var bestD = double.infinity;
    for (final (q, r) in _grid) {
      final d = (origin + _center(q, r) * scale - local).distance;
      if (d < bestD) {
        bestD = d;
        best = (q, r);
      }
    }
    return bestD <= scale ? best : null;
  }

  void _paint(Offset local, Size size, {required bool tap}) {
    final spot = _hit(local, size);
    if (spot == null || (!tap && spot == _lastPainted)) return;
    _lastPainted = spot;
    setState(() {
      _dirty = true;
      final brush = _brush;
      final old = _tiles[spot];
      if (brush == null) {
        // Number tool: tap a land tile to step through ? 2 3 4 5 6 8 9 10 11 12.
        if (old == null || old.terrain == Terrain.sea || old.terrain == Terrain.desert || !tap) return;
        const cycle = [null, 2, 3, 4, 5, 6, 8, 9, 10, 11, 12];
        final next = cycle[(cycle.indexOf(old.number) + 1) % cycle.length];
        _tiles[spot] = MapTile(spot.$1, spot.$2, old.terrain, next);
      } else if (brush == Terrain.sea) {
        _tiles.remove(spot);
      } else {
        _tiles[spot] = MapTile(spot.$1, spot.$2, brush, brush == Terrain.desert ? null : old?.number);
      }
    });
  }

  /// Fills the land drawn so far with a fair random mix of terrain.
  void _shuffleTerrain() {
    final land = _tiles.values.where((t) => t.terrain != Terrain.sea).toList();
    if (land.isEmpty) return;
    const mix = [
      Terrain.forest, Terrain.pasture, Terrain.fields, Terrain.hills, Terrain.mountains,
      Terrain.forest, Terrain.pasture, Terrain.fields, Terrain.hills, Terrain.mountains,
      Terrain.forest, Terrain.pasture, Terrain.fields, Terrain.desert,
    ];
    final rng = Random();
    final picks = [for (var i = 0; i < land.length; i++) mix[i % mix.length]]..shuffle(rng);
    setState(() {
      _dirty = true;
      for (var i = 0; i < land.length; i++) {
        _tiles[(land[i].q, land[i].r)] = MapTile(land[i].q, land[i].r, picks[i]);
      }
    });
  }

  Future<void> _save() async {
    await MapStore.save(_map);
    _dirty = false;
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Map saved', 'Kartet er lagret'))));
    }
  }

  String _terrainName(Terrain? t) => switch (t) {
        null => tr('Numbers', 'Tall'),
        Terrain.sea => tr('Sea', 'Hav'),
        Terrain.forest => tr('Forest', 'Skog'),
        Terrain.hills => tr('Hills', 'Åser'),
        Terrain.pasture => tr('Pasture', 'Beite'),
        Terrain.fields => tr('Fields', 'Åker'),
        Terrain.mountains => tr('Mountains', 'Fjell'),
        Terrain.desert => tr('Desert', 'Ørken'),
        Terrain.gold => tr('Gold', 'Gull'),
        _ => t.name,
      };

  @override
  Widget build(BuildContext context) {
    final problem = _map.problem;
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (popped, _) async {
        if (popped) return;
        final leave = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(tr('Leave without saving?', 'Gå ut uten å lagre?')),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Stay', 'Bli'))),
              TextButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('Leave', 'Gå ut'))),
            ],
          ),
        );
        if (leave == true && context.mounted) {
          _dirty = false;
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF1F5C9E),
        appBar: AppBar(
          title: TextField(
            controller: _name,
            onChanged: (_) => _dirty = true,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
            decoration: InputDecoration(border: InputBorder.none, hintText: tr('Map name', 'Kartnavn')),
          ),
          actions: [
            IconButton(tooltip: tr('Random terrain', 'Tilfeldig terreng'), onPressed: _shuffleTerrain, icon: const Icon(Icons.shuffle)),
            IconButton(tooltip: tr('Save', 'Lagre'), onPressed: _save, icon: const Icon(Icons.save)),
          ],
        ),
        body: Column(children: [
          Expanded(
            child: LayoutBuilder(builder: (context, box) {
              final size = Size(box.maxWidth, box.maxHeight);
              return GestureDetector(
                onTapDown: (d) => _paint(d.localPosition, size, tap: true),
                onPanStart: (d) => _paint(d.localPosition, size, tap: false),
                onPanUpdate: (d) => _paint(d.localPosition, size, tap: false),
                onPanEnd: (_) => _lastPainted = null,
                child: CustomPaint(key: const ValueKey('map-canvas'), size: size, painter: _MapPainter(_tiles.values.toList(), _grid, const {})),
              );
            }),
          ),
          Container(
            color: Palette.panel,
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
            child: SafeArea(
              top: false,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(
                  problem == null
                      ? tr('${_map.land.length} land tiles. Ready to play!', '${_map.land.length} landruter. Klart til å spilles!')
                      : tr(problem, problem),
                  style: TextStyle(color: problem == null ? Palette.accent : Palette.inkSoft, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(children: [
                    for (final t in [...CustomMap.paintable, null])
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: ChoiceChip(
                          selected: _brush == t,
                          onSelected: (_) => setState(() => _brush = t),
                          avatar: t == null
                              ? const Icon(Icons.pin, size: 18)
                              : CircleAvatar(backgroundColor: t == Terrain.sea ? Palette.oceanBottom : Palette.terrain(t)),
                          label: Text(_terrainName(t)),
                        ),
                      ),
                  ]),
                ),
                const SizedBox(height: 4),
                Text(
                    _brush == null
                        ? tr('Tap land to set its number. "?" is dealt at random.', 'Trykk på land for å velge tall. «?» deles ut tilfeldig.')
                        : tr('Tap or drag to paint. Sea erases. Harbors are added round the coast.', 'Trykk eller dra for å male. Hav visker ut. Havner legges rundt kysten.'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12, color: Palette.inkSoft)),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Lets tests and the library tell if the player may use maps.
bool get mapsUnlocked => Plus.instance.owned;
