import 'dart:async';

import 'package:bluetooth_low_energy/bluetooth_low_energy.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'transport.dart';

/// Bluetooth Low Energy links. The host phone acts as a BLE peripheral with
/// one service: joining phones write their messages to [_toHostUuid] and
/// receive the host's messages as notifications on [_toClientUuid]. This is
/// the one Bluetooth setup iPhones and Android phones can both do with each
/// other without pairing.

final _serviceUuid = UUID.fromString('a3c1e7d0-5b2f-4c8e-9a41-6d2f8b0c1e01');
final _toHostUuid = UUID.fromString('a3c1e7d0-5b2f-4c8e-9a41-6d2f8b0c1e02');
final _toClientUuid = UUID.fromString('a3c1e7d0-5b2f-4c8e-9a41-6d2f8b0c1e03');

const _permissions = MethodChannel('hexlands/permissions');

bool get _isAndroid => defaultTargetPlatform == TargetPlatform.android;
bool get _isIOS => defaultTargetPlatform == TargetPlatform.iOS;
bool get _isApple => _isIOS || defaultTargetPlatform == TargetPlatform.macOS;

/// Gets permission and waits for Bluetooth to be on, or throws a
/// [LinkException] that says what the player should do.
///
/// On Android this must run before the plugin's managers are created: the
/// plugin only notices the permission when it starts up.
Future<void> _requestPermission() async {
  if (!_isAndroid) return;
  final granted = await _permissions.invokeMethod<bool>('requestBluetooth') ?? false;
  if (!granted) {
    throw const LinkException(
        'Holmstead needs the "Nearby devices" permission. Allow it in Settings > Apps > Holmstead > Permissions.');
  }
}

Future<void> _waitUntilOn(BluetoothLowEnergyManager m) async {
  var state = m.state;
  if (state == BluetoothLowEnergyState.unknown) {
    // The plugin reports the real state shortly after it starts. On an
    // iPhone's first run that waits for the player to answer the Bluetooth
    // permission prompt, so give it time.
    for (var i = 0; i < 240 && m.state == BluetoothLowEnergyState.unknown; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    state = m.state;
  }
  switch (state) {
    case BluetoothLowEnergyState.poweredOn:
      return;
    case BluetoothLowEnergyState.poweredOff:
      throw const LinkException('Bluetooth is off. Turn it on and try again.');
    case BluetoothLowEnergyState.unauthorized:
      throw LinkException(_isIOS
          ? 'Holmstead is not allowed to use Bluetooth. Turn it on in Settings > Holmstead > Bluetooth.'
          : defaultTargetPlatform == TargetPlatform.macOS
          ? 'Holmstead is not allowed to use Bluetooth. Turn it on in System Settings > Privacy & Security > Bluetooth.'
          : 'Holmstead needs the "Nearby devices" permission. Allow it in Settings > Apps > Holmstead > Permissions.');
    case BluetoothLowEnergyState.unsupported:
      throw const LinkException("This phone doesn't support Bluetooth Low Energy.");
    case BluetoothLowEnergyState.unknown:
      throw const LinkException("Bluetooth isn't ready yet. Try again in a moment.");
  }
}

/// Runs async jobs one after another. Bluetooth stacks fail when a second
/// operation starts before the first one finishes, and message chunks must
/// go out in order.
class _Serial {
  Future<void> _tail = Future.value();

  Future<T> run<T>(Future<T> Function() job) {
    final result = _tail.then((_) => job());
    _tail = result.then((_) {}, onError: (_) {});
    return result;
  }
}

/// Retries a Bluetooth call a few times; radios are briefly busy now and then.
Future<void> _retry(Future<void> Function() call) async {
  for (var attempt = 0;; attempt++) {
    try {
      return await call();
    } catch (_) {
      if (attempt >= 4) rethrow;
      await Future<void>.delayed(Duration(milliseconds: 30 * (attempt + 1)));
    }
  }
}

int _chunkSize(int reported) => reported.clamp(20, 500);

// --- Host ---------------------------------------------------------------------

class BleHostLink implements HostLink {
  PeripheralManager? _manager;
  final _events = StreamController<HostEvent>.broadcast();
  final _centrals = <String, Central>{};
  final _deframers = <String, Deframer>{};
  final _serial = _Serial();
  final _subs = <StreamSubscription>[];
  late final GATTCharacteristic _toHost = GATTCharacteristic.mutable(
    uuid: _toHostUuid,
    properties: [GATTCharacteristicProperty.write],
    permissions: [GATTCharacteristicPermission.write],
    descriptors: [],
  );
  late final GATTCharacteristic _toClient = GATTCharacteristic.mutable(
    uuid: _toClientUuid,
    properties: [GATTCharacteristicProperty.notify],
    permissions: [GATTCharacteristicPermission.read],
    descriptors: [],
  );

  @override
  Stream<HostEvent> get events => _events.stream;

  @override
  Future<void> start(String name) async {
    await _requestPermission();
    final m = _manager ??= PeripheralManager();
    await _waitUntilOn(m);

    _subs
      ..add(m.characteristicWriteRequested.listen((e) async {
        if (e.characteristic.uuid != _toHostUuid) return;
        final peer = e.central.uuid.toString();
        _centrals[peer] = e.central;
        try {
          await m.respondWriteRequest(e.request);
        } catch (_) {}
        for (final text in (_deframers[peer] ??= Deframer()).add(e.request.value)) {
          _events.add(PeerMessage(peer, text));
        }
      }))
      // A phone counts as connected once it listens for our messages. iOS
      // doesn't report connections directly, but it does report this, and an
      // unsubscribe when the phone goes away.
      ..add(m.characteristicNotifyStateChanged.listen((e) {
        if (e.characteristic.uuid != _toClientUuid) return;
        final peer = e.central.uuid.toString();
        if (e.state) {
          _centrals[peer] = e.central;
          _deframers[peer] = Deframer();
          _events.add(PeerConnected(peer));
        } else {
          _gone(peer);
        }
      }));
    if (_isAndroid) {
      _subs.add(m.connectionStateChanged.listen((e) {
        if (e.state == ConnectionState.disconnected) _gone(e.central.uuid.toString());
      }));
    }

    try {
      await m.removeAllServices();
      await m.addService(GATTService(
        uuid: _serviceUuid,
        isPrimary: true,
        includedServices: [],
        characteristics: [_toHost, _toClient],
      ));
      // Android would rename the whole phone to show a name here, so only
      // iPhones and Macs put the game's name in the advertisement.
      await m.startAdvertising(Advertisement(
        name: _isApple ? _shortName(name) : null,
        serviceUUIDs: [_serviceUuid],
      ));
    } catch (e) {
      throw LinkException("Couldn't start hosting over Bluetooth ($e). Check that Bluetooth is on.");
    }
  }

  void _gone(String peer) {
    if (_centrals.remove(peer) == null) return;
    _deframers.remove(peer);
    _events.add(PeerDisconnected(peer));
  }

  @override
  Future<void> send(String peer, String text) => _serial.run(() async {
        final m = _manager;
        final central = _centrals[peer];
        if (m == null || central == null) return;
        final size = _chunkSize(await m.getMaximumNotifyLength(central));
        for (final chunk in frame(text, size)) {
          if (!_centrals.containsKey(peer)) return;
          await _retry(() => m.notifyCharacteristic(central, _toClient, value: chunk));
        }
      });

  @override
  Future<void> stop() async {
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    final m = _manager;
    if (m == null) return;
    try {
      await m.stopAdvertising();
    } catch (_) {}
    if (_isAndroid) {
      for (final c in _centrals.values.toList()) {
        try {
          await m.disconnect(c);
        } catch (_) {}
      }
    }
    try {
      await m.removeAllServices();
    } catch (_) {}
    _centrals.clear();
    _deframers.clear();
  }
}

/// Apple devices fit only a short name into a Bluetooth advertisement.
String _shortName(String name) => name.length <= 12 ? name : name.substring(0, 12);

// --- Client -------------------------------------------------------------------

class BleClientLink implements ClientLink {
  CentralManager? _manager;
  final _found = StreamController<List<FoundGame>>.broadcast();
  final _messages = StreamController<String>.broadcast();
  final _disconnected = StreamController<void>.broadcast();
  final _seen = <String, FoundGame>{};
  final _deframer = Deframer();
  final _serial = _Serial();
  final _subs = <StreamSubscription>[];
  StreamSubscription? _scanSub;

  Peripheral? _peripheral;
  GATTCharacteristic? _toHost;
  int _writeSize = 20;

  @override
  Stream<List<FoundGame>> get found => _found.stream;
  @override
  Stream<String> get messages => _messages.stream;
  @override
  Stream<void> get disconnected => _disconnected.stream;

  Future<CentralManager> _ready() async {
    final existing = _manager;
    if (existing != null) {
      await _waitUntilOn(existing);
      return existing;
    }
    await _requestPermission();
    final m = _manager = CentralManager();
    await _waitUntilOn(m);
    _subs
      ..add(m.characteristicNotified.listen((e) {
        final p = _peripheral;
        if (p == null || e.peripheral.uuid != p.uuid || e.characteristic.uuid != _toClientUuid) return;
        for (final text in _deframer.add(e.value)) {
          _messages.add(text);
        }
      }))
      ..add(m.connectionStateChanged.listen((e) {
        final p = _peripheral;
        if (p == null || e.peripheral.uuid != p.uuid || e.state != ConnectionState.disconnected) return;
        _peripheral = null;
        _toHost = null;
        _deframer.reset();
        _disconnected.add(null);
      }));
    return m;
  }

  @override
  Future<void> startScan() async {
    final m = await _ready();
    _seen.clear();
    _found.add(const []);
    await _scanSub?.cancel();
    _scanSub = m.discovered.listen((e) {
      if (!e.advertisement.serviceUUIDs.contains(_serviceUuid)) return;
      final id = e.peripheral.uuid.toString();
      final name = e.advertisement.name;
      final known = _seen[id];
      // Keep a name we saw earlier; scan responses don't always carry it.
      final shown = (name != null && name.isNotEmpty) ? name : (known?.name ?? 'Holmstead game');
      if (known != null && known.name == shown) return;
      _seen[id] = FoundGame(id, shown, e.peripheral);
      _found.add(_seen.values.toList());
    });
    // A search left running (going back and in again, Try again) makes
    // Android refuse a new one ("already started", code 1); stop it first.
    try {
      await m.stopDiscovery();
    } catch (_) {}
    for (var attempt = 0; ; attempt++) {
      try {
        await m.startDiscovery(serviceUUIDs: [_serviceUuid]);
        return;
      } catch (e) {
        final text = '$e';
        final code = RegExp(r'error code: (\d+)').firstMatch(text)?.group(1);
        // Already searching: the results keep coming, so carry on.
        if (code == '1' && attempt > 0) return;
        if (attempt < 3 && (code == '1' || code == '2' || code == '6')) {
          // 1: still running, 2: Bluetooth busy starting up, 6: Android
          // allows only a few searches every 30 seconds. Wait and retry.
          try {
            await m.stopDiscovery();
          } catch (_) {}
          await Future<void>.delayed(Duration(milliseconds: code == '6' ? 6000 : 700));
          continue;
        }
        throw LinkException(code == '6'
            ? "Bluetooth was asked to search too often. Wait half a minute and tap Try again."
            : "Couldn't search for games${code == null ? '' : ' (error $code)'}. Check that Bluetooth is on, then tap Try again.");
      }
    }
  }

  @override
  Future<void> stopScan() async {
    await _scanSub?.cancel();
    _scanSub = null;
    try {
      await _manager?.stopDiscovery();
    } catch (_) {}
  }

  @override
  Future<void> connect(FoundGame game) async {
    final m = await _ready();
    final p = game.handle as Peripheral;
    _deframer.reset();
    try {
      await m.connect(p).timeout(const Duration(seconds: 15));
      _peripheral = p;
      if (_isAndroid) {
        // Bigger packets make catching up on a long game much faster.
        try {
          await m.requestMTU(p, mtu: 517);
        } catch (_) {}
      }
      final services = await m.discoverGATT(p);
      final service = services.where((s) => s.uuid == _serviceUuid).firstOrNull;
      final toHost = service?.characteristics.where((c) => c.uuid == _toHostUuid).firstOrNull;
      final toClient = service?.characteristics.where((c) => c.uuid == _toClientUuid).firstOrNull;
      if (toHost == null || toClient == null) throw const LinkException('That phone is not hosting a game.');
      await m.setCharacteristicNotifyState(p, toClient, state: true);
      _toHost = toHost;
      // One write per packet: longer writes need a feature not every phone has.
      _writeSize = _chunkSize(await m.getMaximumWriteLength(p, type: GATTCharacteristicWriteType.withoutResponse));
    } catch (e) {
      _peripheral = null;
      _toHost = null;
      try {
        await m.disconnect(p);
      } catch (_) {}
      if (e is LinkException) rethrow;
      if (e is TimeoutException) throw const LinkException('The other phone did not answer. Is it still hosting?');
      throw LinkException('$e');
    }
  }

  @override
  Future<void> send(String text) => _serial.run(() async {
        final m = _manager;
        final p = _peripheral;
        final c = _toHost;
        if (m == null || p == null || c == null) throw const LinkException('Not connected');
        for (final chunk in frame(text, _writeSize)) {
          await _retry(() => m.writeCharacteristic(p, c, value: Uint8List.fromList(chunk),
              type: GATTCharacteristicWriteType.withResponse));
        }
      });

  @override
  Future<void> close() async {
    await stopScan();
    final m = _manager;
    final p = _peripheral;
    _peripheral = null;
    _toHost = null;
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    _manager = null;
    if (m != null && p != null) {
      try {
        await m.disconnect(p);
      } catch (_) {}
    }
  }
}
