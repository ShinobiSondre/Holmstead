import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import '../engine/custom_map.dart';
import '../net/saved_games.dart';
import '../store/plus.dart';
import 'i18n.dart';
import 'map_maker.dart';
import 'palette.dart';

/// The shared map library. Maps live as plain files in a public GitHub
/// repo, so anyone with Plus can download them straight from there. New maps
/// go through a small web service that checks the Plus purchase before
/// adding them (the app can't hold a key that writes to GitHub).
class MapLibrary {
  /// The public repo with the maps.
  static const repo = 'ShinobiSondre/holmstead-maps';

  /// The upload service (a Cloudflare Worker). Set when the app is built.
  static const _built = String.fromEnvironment('MAP_API');

  /// The build can point elsewhere (the MAP_API variable); otherwise the
  /// Holmstead server on Cloudflare.
  static const api = _built == '' ? 'https://holmstead.shinobisondre.workers.dev' : _built;

  static String _raw(String path) => 'https://raw.githubusercontent.com/$repo/main/$path';

  static Future<Object?> _getJson(String url) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.getUrl(Uri.parse(url));
      final res = await req.close();
      if (res.statusCode != 200) throw 'HTTP ${res.statusCode}';
      return jsonDecode(await res.transform(utf8.decoder).join());
    } finally {
      client.close();
    }
  }

  static Future<Map<String, Object?>> _postJson(String path, Map<String, Object?> body) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.postUrl(Uri.parse('$api$path'));
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));
      final res = await req.close();
      final text = await res.transform(utf8.decoder).join();
      final j = text.isEmpty ? <String, Object?>{} : Map<String, Object?>.from(jsonDecode(text) as Map);
      if (res.statusCode != 200) throw j['error'] ?? 'HTTP ${res.statusCode}';
      return j;
    } finally {
      client.close();
    }
  }

  /// Everything in the library: id, name, author and size of each map.
  static Future<List<Map<String, Object?>>> index() async {
    final j = await _getJson(_raw('index.json'));
    final list = (j is Map ? j['maps'] : j) as List? ?? const [];
    return [for (final e in list) Map<String, Object?>.from(e as Map)];
  }

  static Future<CustomMap> download(String id) async {
    if (!RegExp(r'^[a-z0-9]{4,40}$').hasMatch(id)) throw 'Bad map id';
    final j = await _getJson(_raw('maps/$id.json'));
    return CustomMap.fromJson(Map<String, Object?>.from(j as Map));
  }

  static Future<void> upload(CustomMap m) async {
    if (api.isEmpty) throw 'Sharing maps is not switched on in this version yet.';
    final token = Plus.instance.purchaseToken;
    if (token == null && Plus.instance.tester) throw 'Sharing maps needs a real Plus purchase (tester codes can\'t share).';
    if (token == null) throw 'Restore your Plus purchase first (on the Plus page).';
    await _postJson('/upload', {
      'map': m.toJson(),
      'token': token,
      'platform': Platform.isAndroid ? 'android' : (Platform.isIOS ? 'ios' : 'other'),
    });
  }

  static Future<void> report(String id, String reason) async {
    if (api.isEmpty) return;
    await _postJson('/report', {'id': id, 'reason': reason});
  }

  /// Maps this player has hidden (after reporting them, or just not wanting them).
  static Future<Set<String>> hidden() async {
    final h = (await SavedGames.choices())['hiddenMaps'];
    return h is List ? {for (final x in h) '$x'} : {};
  }

  static Future<void> hide(String id) async {
    final now = await hidden()..add(id);
    SavedGames.remember({'hiddenMaps': now.toList()});
  }
}

Future<void> showMapLibrary(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const MapLibraryScreen()));

/// Shares [m] in the library, after asking for the author name shown with it.
Future<void> uploadMap(BuildContext context, CustomMap m) async {
  final problem = m.problem;
  final messenger = ScaffoldMessenger.of(context);
  if (problem != null) {
    messenger.showSnackBar(SnackBar(content: Text(problem)));
    return;
  }
  final author = TextEditingController(text: m.author);
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(tr('Share "${m.name}"?', 'Dele «${m.name}»?')),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(tr('Everyone with Plus will be able to download and play it. Keep names friendly: maps that break the rules are removed.',
            'Alle med Plus kan laste det ned og spille det. Hold navnene vennlige: kart som bryter reglene fjernes.')),
        const SizedBox(height: 10),
        TextField(
          controller: author,
          maxLength: 24,
          decoration: InputDecoration(labelText: tr('Shown as made by', 'Vises som laget av'), border: const OutlineInputBorder()),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel', 'Avbryt'))),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('Share', 'Del'))),
      ],
    ),
  );
  if (ok != true) return;
  final withAuthor = CustomMap(id: m.id, name: m.name, author: author.text.trim(), tiles: m.tiles);
  try {
    await MapLibrary.upload(withAuthor);
    await MapStore.save(withAuthor);
    messenger.showSnackBar(SnackBar(content: Text(tr('Shared! It shows up in the library in a minute or two.', 'Delt! Det dukker opp i biblioteket om et par minutter.'))));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(tr("Couldn't share the map: $e", 'Kunne ikke dele kartet: $e'))));
  }
}

class MapLibraryScreen extends StatefulWidget {
  const MapLibraryScreen({super.key});

  @override
  State<MapLibraryScreen> createState() => _MapLibraryScreenState();
}

class _MapLibraryScreenState extends State<MapLibraryScreen> {
  List<Map<String, Object?>>? _maps;
  Set<String> _hidden = {};
  Set<String> _mine = {};
  String? _error;
  String _search = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final maps = await MapLibrary.index();
      final hidden = await MapLibrary.hidden();
      final mine = {for (final m in await MapStore.all()) m.id};
      if (mounted) {
        setState(() {
          _maps = maps;
          _hidden = hidden;
          _mine = mine;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = tr("Couldn't reach the library. Check your internet.", 'Fikk ikke kontakt med biblioteket. Sjekk internett.'));
    }
  }

  Future<void> _get(String id) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final m = await MapLibrary.download(id);
      if (m.problem != null) throw m.problem!;
      await MapStore.save(m);
      setState(() => _mine.add(id));
      messenger.showSnackBar(SnackBar(content: Text(tr('"${m.name}" is in your maps.', '«${m.name}» ligger i kartene dine.'))));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(tr("Couldn't download it: $e", 'Kunne ikke laste ned: $e'))));
    }
  }

  Future<void> _report(String id) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text(tr('Report this map', 'Rapporter dette kartet')),
        children: [
          for (final (key, label) in [
            ('offensive', tr('Offensive name', 'Støtende navn')),
            ('spam', tr('Spam or copied', 'Spam eller kopiert')),
            ('broken', tr("Doesn't work", 'Virker ikke')),
          ])
            SimpleDialogOption(onPressed: () => Navigator.pop(c, key), child: Text(label)),
        ],
      ),
    );
    if (reason == null) return;
    try {
      await MapLibrary.report(id, reason);
    } catch (_) {}
    await MapLibrary.hide(id);
    if (!mounted) return;
    setState(() => _hidden.add(id));
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Thanks. The map is hidden for you and will be checked.', 'Takk. Kartet er skjult for deg og blir sjekket.'))));
  }

  @override
  Widget build(BuildContext context) {
    final maps = [
      for (final m in _maps ?? const <Map<String, Object?>>[])
        if (!_hidden.contains(m['id']) && '${m['name']} ${m['by'] ?? ''}'.toLowerCase().contains(_search.toLowerCase())) m,
    ];
    return Scaffold(
      backgroundColor: Palette.panel,
      appBar: AppBar(backgroundColor: Palette.panel, title: Text(tr('Map library', 'Kartbibliotek'))),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: TextField(
            onChanged: (v) => setState(() => _search = v),
            decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: tr('Search maps', 'Søk etter kart'), isDense: true, border: const OutlineInputBorder()),
          ),
        ),
        Expanded(
          child: _error != null
              ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(_error!, textAlign: TextAlign.center),
                  TextButton(onPressed: _load, child: Text(tr('Try again', 'Prøv igjen'))),
                ]))
              : _maps == null
                  ? const Center(child: CircularProgressIndicator())
                  : maps.isEmpty
                      ? Center(child: Text(tr('No maps here yet. Be the first to share one!', 'Ingen kart her ennå. Bli den første til å dele et!')))
                      : RefreshIndicator(
                          onRefresh: _load,
                          child: ListView(padding: const EdgeInsets.all(8), children: [
                            for (final m in maps)
                              Card(
                                child: ListTile(
                                  leading: const Icon(Icons.map, color: Palette.oceanBottom, size: 32),
                                  title: Text('${m['name']}', style: const TextStyle(fontWeight: FontWeight.w800)),
                                  subtitle: Text([
                                    if ((m['by'] as String? ?? '').isNotEmpty) tr('by ${m['by']}', 'av ${m['by']}'),
                                    tr('${m['land']} land tiles', '${m['land']} landruter'),
                                  ].join(' · ')),
                                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                                    _mine.contains(m['id'])
                                        ? const Icon(Icons.check_circle, color: Palette.accent)
                                        : IconButton(
                                            tooltip: tr('Download', 'Last ned'),
                                            icon: const Icon(Icons.download),
                                            onPressed: () => _get('${m['id']}'),
                                          ),
                                    IconButton(
                                      tooltip: tr('Report', 'Rapporter'),
                                      icon: const Icon(Icons.flag_outlined),
                                      onPressed: () => _report('${m['id']}'),
                                    ),
                                  ]),
                                ),
                              ),
                          ]),
                        ),
        ),
      ]),
    );
  }
}
