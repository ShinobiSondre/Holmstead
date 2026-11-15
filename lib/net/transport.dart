import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

/// The radio-independent part of multiplayer: the host side accepts phones
/// and exchanges text messages with each one, the client side finds hosts and
/// talks to one. Bluetooth implements these; tests use [LoopbackHub].

sealed class HostEvent {
  final String peer;
  const HostEvent(this.peer);
}

class PeerConnected extends HostEvent {
  const PeerConnected(super.peer);
}

class PeerMessage extends HostEvent {
  final String text;
  const PeerMessage(super.peer, this.text);
}

class PeerDisconnected extends HostEvent {
  const PeerDisconnected(super.peer);
}

abstract class HostLink {
  Stream<HostEvent> get events;

  /// Starts accepting phones and makes this game visible as [name].
  Future<void> start(String name);

  Future<void> send(String peer, String text);

  Future<void> stop();
}

/// A host link that plays through an online room the phone can take back
/// after the app was closed: its code, secret key and settings.
abstract class RoomLink implements HostLink {
  ValueListenable<String?> get roomCode;
  String? get key;
  String? get room;
  String get password;
  bool get listed;
}

/// A game seen nearby. [handle] is whatever the link needs to connect to it.
class FoundGame {
  final String id;
  final String name;
  final Object? handle;
  const FoundGame(this.id, this.name, [this.handle]);
}

abstract class ClientLink {
  /// Every game seen so far in the current scan.
  Stream<List<FoundGame>> get found;

  Stream<String> get messages;

  /// Fires when an established connection drops.
  Stream<void> get disconnected;

  Future<void> startScan();
  Future<void> stopScan();

  /// Connects and gets ready to exchange messages. Throws on failure.
  Future<void> connect(FoundGame game);

  Future<void> send(String text);

  Future<void> close();
}

/// A link to an online game kept on the server (see map-service/table.js):
/// phones check their own moves and number them.
abstract class TableLink implements ClientLink {}

/// Thrown by links with a message that can be shown to the player as is.
class LinkException implements Exception {
  final String message;
  const LinkException(this.message);
  @override
  String toString() => message;
}

// --- Framing ------------------------------------------------------------------

/// Bluetooth delivers small packets, so each message is UTF-8 encoded, ended
/// with a newline and cut into chunks. JSON never contains a raw newline, so
/// the newline safely marks where a message ends.
List<Uint8List> frame(String message, int chunkSize) {
  final bytes = utf8.encode('$message\n');
  return [
    for (var i = 0; i < bytes.length; i += chunkSize)
      Uint8List.fromList(bytes.sublist(i, i + chunkSize > bytes.length ? bytes.length : i + chunkSize)),
  ];
}

/// Collects chunks and returns complete messages as they finish.
class Deframer {
  final _pending = <int>[];

  List<String> add(List<int> chunk) {
    final out = <String>[];
    for (final b in chunk) {
      if (b == 0x0a) {
        out.add(utf8.decode(_pending, allowMalformed: true));
        _pending.clear();
      } else {
        _pending.add(b);
      }
    }
    return out;
  }

  void reset() => _pending.clear();
}

// --- In-memory links for tests ------------------------------------------------

/// Connects one host and any number of clients inside one process, passing
/// every message through [frame] and [Deframer] with tiny chunks the way
/// Bluetooth would. Delivery is asynchronous and ordered.
class LoopbackHub {
  final int chunkSize;
  late final LoopbackHost host = LoopbackHost._(this);
  final _clients = <String, LoopbackClient>{};
  int _nextId = 0;

  LoopbackHub({this.chunkSize = 20});

  LoopbackClient newClient() {
    final c = LoopbackClient._(this, 'phone${_nextId++}');
    _clients[c.id] = c;
    return c;
  }

  /// Simulates the radio link of [client] dropping.
  void drop(LoopbackClient client) {
    if (!client._connected) return;
    client._connected = false;
    client._deframer.reset();
    host._hostDeframers.remove(client.id);
    host._events.add(PeerDisconnected(client.id));
    client._disconnected.add(null);
  }

  void _deliver(List<Uint8List> chunks, void Function(Uint8List) to) {
    for (final c in chunks) {
      scheduleMicrotask(() => to(c));
    }
  }
}

class LoopbackHost implements HostLink {
  final LoopbackHub _hub;
  final _events = StreamController<HostEvent>.broadcast();
  final _hostDeframers = <String, Deframer>{};
  String? advertisedName;

  LoopbackHost._(this._hub);

  @override
  Stream<HostEvent> get events => _events.stream;

  @override
  Future<void> start(String name) async => advertisedName = name;

  @override
  Future<void> send(String peer, String text) async {
    final c = _hub._clients[peer];
    if (c == null || !c._connected) return;
    _hub._deliver(frame(text, _hub.chunkSize), (chunk) {
      if (!c._connected) return;
      for (final m in c._deframer.add(chunk)) {
        c._messages.add(m);
      }
    });
  }

  @override
  Future<void> stop() async {
    advertisedName = null;
    for (final c in _hub._clients.values) {
      _hub.drop(c);
    }
  }
}

class LoopbackClient implements ClientLink {
  final LoopbackHub _hub;
  final String id;
  bool _connected = false;
  final _deframer = Deframer();
  final _found = StreamController<List<FoundGame>>.broadcast();
  final _messages = StreamController<String>.broadcast();
  final _disconnected = StreamController<void>.broadcast();

  LoopbackClient._(this._hub, this.id);

  @override
  Stream<List<FoundGame>> get found => _found.stream;
  @override
  Stream<String> get messages => _messages.stream;
  @override
  Stream<void> get disconnected => _disconnected.stream;

  @override
  Future<void> startScan() async {
    final name = _hub.host.advertisedName;
    scheduleMicrotask(() => _found.add([if (name != null) FoundGame('host', name)]));
  }

  @override
  Future<void> stopScan() async {}

  @override
  Future<void> connect(FoundGame game) async {
    if (_hub.host.advertisedName == null) throw const LinkException('Game not found');
    _connected = true;
    _hub.host._hostDeframers[id] = Deframer();
    _hub.host._events.add(PeerConnected(id));
  }

  @override
  Future<void> send(String text) async {
    if (!_connected) throw const LinkException('Not connected');
    _hub._deliver(frame(text, _hub.chunkSize), (chunk) {
      final d = _hub.host._hostDeframers[id];
      if (d == null) return;
      for (final m in d.add(chunk)) {
        _hub.host._events.add(PeerMessage(id, m));
      }
    });
  }

  @override
  Future<void> close() async => _hub.drop(this);
}
