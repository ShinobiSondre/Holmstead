import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// The player's name, picture, pass and play players and last host settings, kept in a file of
/// their own in the app's private folder on the phone. It is read and written
/// directly by the start screen, apart from all other saved settings, and
/// every save is read back to check it really landed.
class ProfileFile {
  /// Off in tests, which have no app folder.
  static bool enabled = false;

  static Future<File?> _file() async {
    if (!enabled) return null;
    final dir = await getApplicationSupportDirectory();
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return File('${dir.path}/hexlands_profile.json');
  }

  /// The saved profile, or null if there is none (or it can't be read).
  static Future<Map<String, Object?>?> load() async {
    try {
      final f = await _file();
      if (f == null) return null;
      for (final candidate in [f, File('${f.path}.tmp')]) {
        if (!candidate.existsSync()) continue;
        try {
          return Map<String, Object?>.from(jsonDecode(await candidate.readAsString()) as Map);
        } catch (_) {}
      }
    } catch (_) {}
    return null;
  }

  /// Adds [values] to what is saved (keeping everything else). Returns null
  /// when it is safely on the phone, or what went wrong.
  static Future<String?> update(Map<String, Object?> values) async {
    final now = await load() ?? {};
    now.addAll(values);
    return save(now);
  }

  /// Saves [profile] as the whole file. Returns null when it is safely on the
  /// phone, or what went wrong.
  static Future<String?> save(Map<String, Object?> profile) async {
    try {
      final f = await _file();
      if (f == null) return null;
      final text = jsonEncode(profile);
      // Written to a spare file first and swapped in, so a crash halfway
      // never leaves a broken file.
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(text, flush: true);
      await tmp.rename(f.path);
      final back = await f.readAsString();
      return back == text ? null : 'the saved file did not match';
    } catch (e) {
      return '$e';
    }
  }
}
