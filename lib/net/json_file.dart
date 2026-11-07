import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'profile_file.dart';

/// A small JSON file of its own in the app's private folder, written safely
/// (spare file first, then swapped in) and read back to check it landed.
/// Off whenever [ProfileFile.enabled] is off (in tests).
class JsonFile {
  final String name;
  const JsonFile(this.name);

  static Future<Directory?> folder([String? sub]) async {
    if (!ProfileFile.enabled) return null;
    var dir = await getApplicationSupportDirectory();
    if (sub != null) dir = Directory('${dir.path}/$sub');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  Future<File?> _file() async {
    final dir = await folder();
    return dir == null ? null : File('${dir.path}/$name');
  }

  Future<Map<String, Object?>?> load() async {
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

  Future<String?> update(Map<String, Object?> values) async {
    final now = await load() ?? {};
    now.addAll(values);
    return save(now);
  }

  Future<String?> save(Map<String, Object?> data) async {
    try {
      final f = await _file();
      if (f == null) return null;
      final text = jsonEncode(data);
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(text, flush: true);
      await tmp.rename(f.path);
      return await f.readAsString() == text ? null : 'the saved file did not match';
    } catch (e) {
      return '$e';
    }
  }
}
