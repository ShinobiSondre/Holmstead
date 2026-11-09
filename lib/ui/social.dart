import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../net/saved_games.dart';
import 'i18n.dart';

/// Telling friends about Holmstead, and asking happy players for a rating.
class Social {
  static const _channel = MethodChannel('holmstead/social');

  /// Where the game is on Google Play.
  static const storeLink = 'https://play.google.com/store/apps/details?id=no.sondre.holmstead';

  static bool get _android => !kIsWeb && Platform.isAndroid;

  /// Opens the phone's share sheet with [text]; where there is none, copies it.
  static Future<void> share(BuildContext context, String text) async {
    if (_android) {
      try {
        if (await _channel.invokeMethod<bool>('share', {'text': text}) == true) return;
      } catch (_) {}
    }
    await Clipboard.setData(ClipboardData(text: text));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Copied. Paste it to a friend!', 'Kopiert. Lim det inn til en venn!'))));
    }
  }

  static bool _justWon = false;

  /// A player on this phone just won a game.
  static void noteWin() => _justWon = true;

  /// Back on the home screen after a win: now and then, Google Play's rating
  /// card. Not after the first win, and at most every two months.
  static Future<void> maybeAskForReview() async {
    if (!_justWon) return;
    _justWon = false;
    if (!_android) return;
    final c = await SavedGames.choices();
    final wins = ((c['winsSinceAsked'] as num?)?.toInt() ?? 0) + 1;
    final asked = (c['reviewAskedAt'] as num?)?.toInt() ?? 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (wins < 2 || now - asked < const Duration(days: 60).inMilliseconds) {
      await SavedGames.remember({'winsSinceAsked': wins});
      return;
    }
    await SavedGames.remember({'winsSinceAsked': 0, 'reviewAskedAt': now});
    try {
      await _channel.invokeMethod('review');
    } catch (_) {}
  }
}
