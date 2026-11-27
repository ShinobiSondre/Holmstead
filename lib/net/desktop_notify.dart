import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener, AppLifecycleState;

/// Notifications on the Mac. Phones get theirs from the server (Push); the
/// Mac app has no push without an Apple developer account, so while it runs
/// in the background it shows its own: your turn, hurry up, game invites.
class DesktopNotify {
  static const _channel = MethodChannel('hexlands/notify');
  static bool _started = false;
  static bool _front = true;
  static AppLifecycleListener? _life;

  static bool get _mac => !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS;

  static Future<void> start() async {
    if (!_mac || _started) return;
    _started = true;
    _life = AppLifecycleListener(onStateChange: (s) => _front = s == AppLifecycleState.resumed);
    try {
      await _channel.invokeMethod('allow');
    } catch (_) {}
  }

  /// Shows [title] and [body], unless Holmstead is the app in front (the
  /// player sees it already). [id]: a newer one with the same id replaces it.
  static void show(String title, String body, {String? id}) {
    if (!_mac || !_started || _front) return;
    _channel.invokeMethod('show', {'title': title, 'body': body, if (id != null) 'id': id}).catchError((_) {});
  }

  @visibleForTesting
  static void stop() {
    _life?.dispose();
    _life = null;
    _started = false;
  }
}
