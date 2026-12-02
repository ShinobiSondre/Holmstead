import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'transport.dart';

/// Online play: the same host-runs-the-game setup as Bluetooth, but the
/// messages travel through a small relay on the internet (the Holmstead
/// service). The host gets a five-letter code; the others type it to join.
class Online {
  /// The Holmstead service (a Cloudflare Worker). Set when the app is built.
  static const _built = String.fromEnvironment('MAP_API');

  /// The build can point elsewhere (the MAP_API variable); otherwise the
  /// Holmstead server on Cloudflare.
  static const api = _built == '' ? 'https://holmstead.shinobisondre.workers.dev' : _built;

  static bool get available => api.isNotEmpty;

  static Uri _ws(String path, [Map<String, String>? query]) {
    final base = Uri.parse(api);
    return base.replace(scheme: base.scheme == 'http' ? 'ws' : 'wss', path: path, queryParameters: query);
  }

  static Uri _http(String path) => Uri.parse(api).replace(path: path);

  /// Codes are five letters and digits; spaces and dashes are ignored.
  static String? cleanCode(String raw) {
    final c = raw.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    return RegExp(r'^[A-Z2-9]{5}$').hasMatch(c) ? c : null;
  }
}

/// An open room on the public Rooms list.
class OnlineRoom {
  final String code, name, host;
  final int players;
  final bool locked;
  const OnlineRoom(this.code, this.name, this.host, this.players, this.locked);
}

/// The public list of open rooms.
Future<List<OnlineRoom>> fetchRooms() async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final req = await client.getUrl(Online._http('/rooms'));
    final res = await req.close();
    final j = jsonDecode(await res.transform(utf8.decoder).join()) as Map;
    return [
      for (final r in (j['rooms'] as List? ?? const []))
        OnlineRoom('${(r as Map)['code']}', '${r['name']}', '${r['host'] ?? ''}', (r['players'] as num?)?.toInt() ?? 1, r['locked'] == true),
    ];
  } finally {
    client.close();
  }
}

/// Opens a new online game kept on the server and returns its code. The
/// player then joins it like everyone else; [ownerToken] (their player
/// token) lets them add computer players and start it.
Future<String> createOnlineGame({
  required String ownerToken,
  required String hostName,
  String? room,
  String password = '',
  bool listed = false,
  required Map<String, Object?> settings,
  bool tracker = false,
}) async {
  if (!Online.available) throw const LinkException('Online play is not switched on in this version yet.');
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final req = await client.postUrl(Online._http('/create'));
    req.headers.contentType = ContentType.json;
    req.write(jsonEncode({
      'owner': ownerToken,
      'host': hostName,
      'name': (room ?? '').trim().isEmpty ? hostName : room!.trim(),
      if (password.isNotEmpty) 'pw': password,
      'listed': listed,
      'set': settings,
      'tracker': tracker,
    }));
    final res = await req.close().timeout(const Duration(seconds: 12));
    final j = jsonDecode(await res.transform(utf8.decoder).join()) as Map;
    final code = j['code'];
    if (res.statusCode != 200 || code is! String) throw LinkException('${j['error'] ?? 'The server said no.'}');
    return code;
  } on SocketException {
    throw const LinkException("Couldn't reach the Holmstead server. Check your internet connection.");
  } on TimeoutException {
    throw const LinkException("The Holmstead server didn't answer. Try again.");
  } finally {
    client.close();
  }
}

/// Hosting online. The room code shows in [code] once the relay has given one.
class OnlineHostLink implements RoomLink {
  /// The room's name on the Rooms list, its password (empty: none), and
  /// whether it is listed at all (unlisted rooms are joined by code).
  @override
  final String? room;
  @override
  final String password;
  @override
  final bool listed;

  /// [resumeCode] and [resumeKey] take back a room this phone hosted
  /// before (after the app was closed): the other phones find it again
  /// under the same code.
  OnlineHostLink({this.room, this.password = '', this.listed = false, String? resumeCode, String? resumeKey}) {
    if (resumeCode != null && resumeKey != null && resumeKey.isNotEmpty) {
      code.value = resumeCode;
      _key = resumeKey;
      _started = true;
    }
  }

  final code = ValueNotifier<String?>(null);
  final _events = StreamController<HostEvent>.broadcast();
  WebSocket? _ws;
  String? _name, _key;
  bool _stopped = false;

  /// The game has begun: told to the server again on every reconnect, so a
  /// room opened again never shows up on the public list.
  bool _started = false;

  /// The room's secret, needed to take it back after a restart.
  @override
  String? get key => _key;

  @override
  ValueListenable<String?> get roomCode => code;
  int _failures = 0;

  /// Phones connected through the relay. When the host's own connection
  /// drops, the relay sends them away to reconnect, so they are let go here.
  final _peers = <String>{};

  @override
  Stream<HostEvent> get events => _events.stream;

  @override
  Future<void> start(String name) async {
    if (!Online.available) throw const LinkException('Online play is not switched on in this version yet.');
    _name = name;
    _stopped = false;
    await _connect();
  }

  Future<void> _connect() async {
    final q = {
      'name': _name ?? 'Holmstead game',
      if (room != null && room!.trim().isNotEmpty) 'room': room!.trim(),
      if (password.isNotEmpty) 'pw': password,
      if (listed) 'listed': '1',
      if (code.value != null) 'code': code.value!,
      if (_key != null) 'key': _key!,
    };
    try {
      final ws = await WebSocket.connect(Online._ws('/host', q).toString()).timeout(const Duration(seconds: 10));
      ws.pingInterval = const Duration(seconds: 20);
      _ws = ws;
      _failures = 0;
      ws.listen(_onData, onDone: _onDropped, onError: (_) => _onDropped(), cancelOnError: true);
      if (_started) ws.add(jsonEncode({'t': 'started'}));
    } catch (e) {
      if (code.value == null) {
        throw const LinkException("Couldn't reach the Holmstead server. Check your internet connection.");
      }
      _onDropped();
    }
  }

  void _onData(dynamic data) {
    if (data is! String) return;
    final Map<String, dynamic> m;
    try {
      m = Map<String, dynamic>.from(jsonDecode(data) as Map);
    } catch (_) {
      return;
    }
    final peer = m['p'] as String?;
    switch (m['t']) {
      case 'code':
        _key = m['key'] as String?;
        code.value = m['code'] as String?;
        for (final p in _peers) {
          _events.add(PeerDisconnected(p));
        }
        _peers.clear();
      case 'join' when peer != null:
        _peers.add(peer);
        _events.add(PeerConnected(peer));
      case 'msg' when peer != null && m['d'] is String:
        _events.add(PeerMessage(peer, m['d'] as String));
      case 'leave' when peer != null:
        _peers.remove(peer);
        _events.add(PeerDisconnected(peer));
    }
  }

  /// The connection dropped: the room stays open on the server for a few
  /// minutes, so keep trying to get back to it with the same code.
  void _onDropped() {
    _ws = null;
    if (_stopped) return;
    _failures++;
    final wait = Duration(seconds: _failures < 5 ? 2 : 10);
    Timer(wait, () {
      if (!_stopped && _ws == null) _connect();
    });
  }

  @override
  Future<void> send(String peer, String text) async {
    _ws?.add(jsonEncode({'t': 'msg', 'p': peer, 'd': text}));
  }

  /// The game began: the room leaves the public list.
  void markStarted() {
    _started = true;
    _ws?.add(jsonEncode({'t': 'started'}));
  }

  @override
  Future<void> stop() async {
    _stopped = true;
    await _ws?.close();
    _ws = null;
  }
}

/// Joining an online game by its code. "Scanning" looks the code up; the
/// game shows as found once its host is online.
class OnlineClientLink implements TableLink {
  final String code;
  final String? password;
  OnlineClientLink(this.code, {this.password});

  final _found = StreamController<List<FoundGame>>.broadcast();
  final _messages = StreamController<String>.broadcast();
  final _disconnected = StreamController<void>.broadcast();
  WebSocket? _ws;
  Timer? _scan;

  @override
  Stream<List<FoundGame>> get found => _found.stream;
  @override
  Stream<String> get messages => _messages.stream;
  @override
  Stream<void> get disconnected => _disconnected.stream;

  @override
  Future<void> startScan() async {
    if (!Online.available) throw const LinkException('Online play is not switched on in this version yet.');
    _scan?.cancel();
    await _lookUp();
    _scan = Timer.periodic(const Duration(seconds: 3), (_) => _lookUp());
  }

  Future<void> _lookUp() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final req = await client.getUrl(Online._http('/room/$code'));
      final res = await req.close();
      final text = await res.transform(utf8.decoder).join();
      if (res.statusCode == 200) {
        final name = (jsonDecode(text) as Map)['name'] as String? ?? 'Holmstead game';
        _found.add([FoundGame(code, name, code)]);
      } else if (res.statusCode == 404) {
        // The room is gone (closed before it started, or ended): say so,
        // instead of looking for it forever.
        _scan?.cancel();
        _scan = null;
        _found.addError(const LinkException(
            "That game isn't there any more: it was closed before it started, or it has ended."));
      } else {
        _found.add(const []);
      }
    } catch (_) {
      _found.add(const []);
    } finally {
      client.close();
    }
  }

  @override
  Future<void> stopScan() async {
    _scan?.cancel();
    _scan = null;
  }

  @override
  Future<void> connect(FoundGame game) async {
    await stopScan();
    try {
      final ws = await WebSocket.connect(
              Online._ws('/room/$code/join', password == null || password!.isEmpty ? null : {'pw': password!}).toString())
          .timeout(const Duration(seconds: 10));
      ws.pingInterval = const Duration(seconds: 20);
      _ws = ws;
      ws.listen((d) {
        if (d is String) _messages.add(d);
      }, onDone: () {
        _ws = null;
        _disconnected.add(null);
      }, onError: (_) {}, cancelOnError: false);
    } on WebSocketException catch (e) {
      if ('$e'.contains('401')) throw const LinkException('Wrong password.');
      throw const LinkException("Couldn't join: the game is full or has ended.");
    } on TimeoutException catch (_) {
      throw const LinkException("Couldn't reach the Holmstead server. Check your internet connection.");
    } on SocketException catch (_) {
      throw const LinkException("Couldn't reach the Holmstead server. Check your internet connection.");
    }
  }

  @override
  Future<void> send(String text) async {
    _ws?.add(text);
  }

  @override
  Future<void> close() async {
    await stopScan();
    await _ws?.close();
    _ws = null;
  }
}
