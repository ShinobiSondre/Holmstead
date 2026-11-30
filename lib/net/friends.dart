import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';

import '../ui/i18n.dart';
import 'desktop_notify.dart';
import 'json_file.dart';
import 'online_transport.dart';

class Friend {
  final String code, name;
  const Friend(this.code, this.name);
}

/// A friend asking this player to join their online game.
/// A friend who has Holmstead open right now: in an online room they're
/// waiting in ([open]: others can join), in a game ([playing]), or neither.
class FriendOnline {
  final String? room;
  final bool open, playing;
  const FriendOnline({this.room, this.open = false, this.playing = false});
  bool get canJoin => open && room != null;
}

class GameInvite {
  final String from, name, room;
  final DateTime at;
  const GameInvite(this.from, this.name, this.room, this.at);
}

/// Friends and game invites, through the Holmstead server. Each phone gets a
/// friend code (and a secret key, kept on the phone) the first time; friends
/// are added by code. While the app is open it checks for invites every few
/// seconds; when it's closed, invites arrive as notifications (see Push).
class Friends extends ChangeNotifier with WidgetsBindingObserver {
  Friends._();
  static final instance = Friends._();

  static const _file = JsonFile('holmstead_friends.json');

  String? code;
  String? _key;

  /// This phone's secret key for its friend code.
  String? get key => _key;
  String _name = '';
  String? _push;

  List<Friend> friends = [];
  List<Friend> requests = [];
  List<Friend> sent = [];
  List<GameInvite> invites = [];

  /// Friends with Holmstead open right now, by friend code.
  Map<String, FriendOnline> online = {};

  /// Where this player is, for friends to see: an online room's code, and
  /// whether it's still open to join (a lobby) or being played.
  String? _room;
  bool _roomOpen = false, _playing = false;

  /// Holmstead is the app in front (not in the background).
  bool _front = true;

  /// This player is now in online room [room] (null: in none), waiting in its
  /// lobby ([open]) or playing it.
  void at({String? room, bool open = false, bool playing = false}) {
    final r = room?.toUpperCase();
    if (r == _room && open == _roomOpen && playing == _playing) return;
    _room = r;
    _roomOpen = open;
    _playing = playing;
    if (_started) refresh();
  }

  /// Whether the server has this phone's notification address.
  bool serverHasPush = false;

  /// Rooms this phone has already been shown, so each invite pops up once.
  final _seen = <String>{};

  /// A new invite, for the banner over every screen.
  GameInvite? fresh;

  String? error;
  bool get ready => code != null;

  /// Set by the home screen: joins an online game by its code.
  static void Function(String room)? onJoin;

  Timer? _timer;
  bool _started = false;

  Future<void> start(String name) async {
    if (_started || !Online.available) return;
    _started = true;
    _name = name;
    final saved = await _file.load();
    code = saved?['code'] as String?;
    _key = saved?['key'] as String?;
    _seen.addAll([for (final r in (saved?['seen'] as List? ?? const [])) '$r']);
    onlineAlerts = saved?['onlineAlerts'] != false;
    WidgetsBinding.instance.addObserver(this);
    await _ensureRegistered();
    // The push token may have arrived before the friend code was loaded.
    if (_push != null) await setPush(_push);
    _poll();
  }

  Future<void> _ensureRegistered() async {
    if (code != null) return;
    try {
      final r = await _post('register', {'name': _name});
      code = r['code'] as String;
      _key = r['key'] as String;
      await _file.save({'code': code, 'key': _key});
      notifyListeners();
      if (_push != null) await setPush(_push);
    } catch (e) {
      error = "Couldn't reach the Holmstead server.";
      notifyListeners();
    }
  }

  void _poll() {
    _timer?.cancel();
    refresh();
    _timer = Timer.periodic(const Duration(seconds: 20), (_) => refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _front = true;
      _poll();
    } else if (state == AppLifecycleState.paused) {
      // Gone to the background: friends no longer see this player online.
      _front = false;
      _timer?.cancel();
      refresh();
    }
  }

  Map<String, Object?> get _me => {'code': code, 'key': _key};

  /// The state check also says where this player is.
  Map<String, Object?> get _here => {..._me, 'here': _front, 'room': _room, 'open': _roomOpen, 'playing': _playing};

  static Future<Map<String, Object?>> _post(String op, Map<String, Object?> body) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.postUrl(Uri.parse('${Online.api}/p/$op'));
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));
      final res = await req.close();
      final text = await res.transform(utf8.decoder).join();
      final j = text.isEmpty ? <String, Object?>{} : Map<String, Object?>.from(jsonDecode(text) as Map);
      if (res.statusCode != 200) throw FriendsException('${j['error'] ?? 'Something went wrong (${res.statusCode}).'}');
      return j;
    } on SocketException {
      throw const FriendsException("Couldn't reach the Holmstead server. Check your internet connection.");
    } on TimeoutException {
      throw const FriendsException("Couldn't reach the Holmstead server. Check your internet connection.");
    } finally {
      client.close();
    }
  }

  List<Friend> _list(Object? l) => [
        for (final e in (l as List? ?? const []))
          Friend('${(e as Map)['code']}', '${e['name']}'),
      ];

  Future<void> refresh() async {
    if (code == null) return _ensureRegistered();
    try {
      final s = await _post('state', _here);
      friends = _list(s['friends'])..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      requests = _list(s['requests']);
      sent = _list(s['sent']);
      serverHasPush = s['push'] == true;
      invites = [
        for (final e in (s['invites'] as List? ?? const []))
          GameInvite('${(e as Map)['from']}', '${e['name']}', '${e['room']}', DateTime.fromMillisecondsSinceEpoch((e['at'] as num).toInt())),
      ];
      online = {
        for (final MapEntry(:key, :value) in Map<String, Object?>.from(s['online'] as Map? ?? const {}).entries)
          if (value is Map)
            key: FriendOnline(room: value['room'] as String?, open: value['open'] == true, playing: value['playing'] == true),
      };
      error = null;
      // Invites to the game this phone is already in are done with.
      invites.where((i) => i.room.toUpperCase() == _inRoom).toList().forEach(dismiss);
      for (final i in invites) {
        // Each invite pops up once; inviting again to the same room is a new invite.
        if (_seen.add('${i.room}@${i.at.millisecondsSinceEpoch}')) {
          fresh = i;
          DesktopNotify.show(tr('Game invite', 'Spillinvitasjon'), tr('${i.from} invites you to ${i.name}', '${i.from} inviterer deg til ${i.name}'), id: 'invite-${i.room}');
        }
      }
      if (fresh != null) await _file.update({'seen': _seen.toList().reversed.take(50).toList()});
      notifyListeners();
    } catch (e) {
      error = '$e';
      notifyListeners();
    }
  }

  Future<String?> _do(String op, Map<String, Object?> extra) async {
    await _ensureRegistered();
    if (code == null) return error;
    try {
      await _post(op, {..._me, ...extra});
      await refresh();
      return null;
    } catch (e) {
      return '$e';
    }
  }

  /// Sends a friend request (or accepts theirs). Null when it worked.
  Future<String?> add(String friendCode) => _do('request', {'to': friendCode});
  Future<String?> answer(String from, bool yes) => _do('answer', {'from': from, 'yes': yes});
  Future<String?> remove(String friend) => _do('remove', {'friend': friend});
  /// Invites a friend to a room. [pushed] says whether it reached their
  /// phone as a notification (false when they have notifications off).
  Future<({String? error, bool pushed})> invite(String friend, String room) async {
    await _ensureRegistered();
    if (code == null) return (error: error, pushed: false);
    try {
      final r = await _post('invite', {..._me, 'to': friend, 'room': room});
      return (error: null, pushed: r['pushed'] == true);
    } catch (e) {
      return (error: '$e', pushed: false);
    }
  }

  Future<void> dismiss(GameInvite i) async {
    if (fresh?.room == i.room) fresh = null;
    invites.removeWhere((x) => x.room == i.room);
    notifyListeners();
    try {
      await _post('dismiss', {..._me, 'room': i.room});
    } catch (_) {}
  }

  /// The online game this phone joined last: its invites don't pop up.
  String? _inRoom;

  /// This phone is going into online game [room] (however it got there: an
  /// invite, a notification, the Rooms list or a code): its invites are done.
  void joining(String room) {
    _inRoom = room.toUpperCase();
    if (fresh?.room.toUpperCase() == _inRoom) fresh = null;
    for (final i in invites.where((i) => i.room.toUpperCase() == _inRoom).toList()) {
      dismiss(i);
    }
    notifyListeners();
  }

  void clearFresh() {
    fresh = null;
    notifyListeners();
  }

  /// The player's name changed: friends see the new one.
  Future<void> rename(String name) async {
    final n = name.trim();
    if (n.isEmpty || n == _name) return;
    _name = n;
    if (code == null) return;
    try {
      await _post('update', {..._me, 'name': n});
    } catch (_) {}
  }

  /// Whether to get a notification when a friend comes online (the app
  /// closed). On unless switched off; kept on the server.
  bool onlineAlerts = true;

  Future<void> setOnlineAlerts(bool on) async {
    onlineAlerts = on;
    notifyListeners();
    await _file.update({'onlineAlerts': on});
    await _ensureRegistered();
    if (code == null) return;
    try {
      await _post('update', {..._me, 'quietOnline': !on});
    } catch (_) {}
  }

  /// The phone's push token, so invites arrive while the app is closed.
  Future<void> setPush(String? token) async {
    _push = token;
    if (code == null || token == null) return;
    try {
      await _post('update', {..._me, 'push': token});
    } catch (_) {}
  }

  /// A finished game with other people, for the ranking.
  Future<void> reportResult(bool won) async {
    await _ensureRegistered();
    if (code == null) return;
    try {
      await _post('result', {..._me, 'won': won});
    } catch (_) {}
  }

  /// The ranking: everyone (top 100), or just you and your friends.
  Future<List<RankRow>> ranking({bool friendsOnly = false}) async {
    if (friendsOnly) {
      await _ensureRegistered();
      if (code == null) throw const FriendsException("Couldn't reach the Holmstead server.");
    }
    final Map<String, Object?> j;
    if (friendsOnly) {
      j = await _post('board', _me);
    } else {
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
      try {
        final req = await client.getUrl(Uri.parse('${Online.api}/board'));
        final res = await req.close();
        j = Map<String, Object?>.from(jsonDecode(await res.transform(utf8.decoder).join()) as Map);
      } on SocketException {
        throw const FriendsException("Couldn't reach the Holmstead server. Check your internet connection.");
      } finally {
        client.close();
      }
    }
    return [
      for (final r in (j['players'] as List? ?? const []))
        RankRow('${(r as Map)['code']}', '${r['name']}', (r['wins'] as num?)?.toInt() ?? 0, (r['played'] as num?)?.toInt() ?? 0),
    ];
  }

  /// Friend codes are 8 letters and digits; spaces and dashes are ignored.
  static String? cleanCode(String raw) {
    final c = raw.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    return RegExp(r'^[A-Z2-9]{8}$').hasMatch(c) ? c : null;
  }

  /// What a friend code's QR code holds.
  static String qrText(String code) => 'holmstead://friend/$code';

  /// The friend code in a scanned QR code (ours, or just a code), or null.
  static String? codeFromQr(String raw) {
    final m = RegExp(r'friend/([A-Za-z2-9]{8})').firstMatch(raw);
    return m != null ? m.group(1)!.toUpperCase() : cleanCode(raw);
  }

  /// A friend code shown in two halves: ABCD-EFGH.
  static String pretty(String code) => code.length == 8 ? '${code.substring(0, 4)}-${code.substring(4)}' : code;
}

class RankRow {
  final String code, name;
  final int wins, played;
  const RankRow(this.code, this.name, this.wins, this.played);
}

class FriendsException implements Exception {
  final String message;
  const FriendsException(this.message);
  @override
  String toString() => message;
}
