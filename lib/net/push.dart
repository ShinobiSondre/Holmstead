import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'friends.dart';

/// Invite notifications through Firebase Cloud Messaging. Switched on once
/// the app has its Firebase settings (Android: res/values/firebase.xml);
/// without them this quietly does nothing and invites only show while the
/// app is open.
class Push {
  static bool on = false;

  /// What to open when a notification is tapped (set by the home screen).
  static void Function(String room)? onInviteTapped;
  static void Function()? onFriendTapped;

  /// While a game is open: news from another game (your turn there, a
  /// message), to show in the app. Set by the open game.
  static void Function(String room, String title, String body)? onOtherGame;

  static String? _pendingRoom;
  static bool _pendingFriend = false;

  static Future<void> start() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await Firebase.initializeApp();
    } catch (_) {
      return; // No Firebase settings in this build.
    }
    try {
      final m = FirebaseMessaging.instance;
      final perm = await m.requestPermission();
      final allowed = perm.authorizationStatus == AuthorizationStatus.authorized ||
          perm.authorizationStatus == AuthorizationStatus.provisional;
      // With notifications blocked, the server is told there's no phone to
      // notify, so the inviter learns the invite only shows in the app.
      final token = allowed ? await m.getToken() : null;
      on = token != null;
      await Friends.instance.setPush(token);
      if (allowed) m.onTokenRefresh.listen(Friends.instance.setPush);
      // While the app is open, a notification just means "look again".
      FirebaseMessaging.onMessage.listen((m) {
        Friends.instance.refresh();
        final room = m.data['room'] as String?;
        if (m.data['type'] == 'turn' && room != null) {
          onOtherGame?.call(room, m.notification?.title ?? '', m.notification?.body ?? '');
        }
      });
      FirebaseMessaging.onMessageOpenedApp.listen(_open);
      final first = await m.getInitialMessage();
      if (first != null) _open(first);
    } catch (_) {}
  }

  static void _open(RemoteMessage m) {
    final room = m.data['room'] as String?;
    // An invite, or "your turn" in an online game: open that game.
    if ((m.data['type'] == 'invite' || m.data['type'] == 'turn') && room != null) {
      final go = onInviteTapped;
      go == null ? _pendingRoom = room : go(room);
    } else if (m.data['type'] == 'friend' || m.data['type'] == 'online') {
      final go = onFriendTapped;
      go == null ? _pendingFriend = true : go();
    }
  }

  /// The home screen calls this once it can open things.
  static void ready() {
    final room = _pendingRoom;
    _pendingRoom = null;
    if (room != null) onInviteTapped?.call(room);
    if (_pendingFriend) {
      _pendingFriend = false;
      onFriendTapped?.call();
    }
  }
}
