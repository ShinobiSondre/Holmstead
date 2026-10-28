import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// The player's name, picture and pass and play players, kept in a file of
/// their own in the app's private folder on the phone. Updates keep this
/// folder, and it doesn't depend on the settings store, so the profile is
/// there even if the other saved choices are ever lost.
class ProfileFile {
  /// Off in tests, which have no app folder.
  static bool enabled = false;

  /// The choices that belong to the profile.
  static const keys = ['me', 'photo', 'names', 'photos', 'colors', 'count'];

  static Future<File?> _file() async {
    if (!enabled) return null;
    try {
      final dir = await getApplicationSupportDirectory();
      if (!dir.existsSync()) dir.createSync(recursive: true);
      return File('${dir.path}/hexlands_profile.json');
    } catch (_) {
      return null;
    }
  }

  static Future<Map<String, Object?>> read() async {
    try {
      final f = await _file();
      if (f == null || !f.existsSync()) return {};
      return Map<String, Object?>.from(jsonDecode(await f.readAsString()) as Map);
    } catch (_) {
      return {};
    }
  }

  /// Saves the profile parts of [choices]. Written to a spare file first and
  /// then swapped in, so a crash halfway never leaves a broken file.
  static Future<void> write(Map<String, Object?> choices) async {
    try {
      final f = await _file();
      if (f == null) return;
      final profile = {for (final k in keys) if (choices.containsKey(k)) k: choices[k]};
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode(profile), flush: true);
      await tmp.rename(f.path);
    } catch (_) {}
  }
}
