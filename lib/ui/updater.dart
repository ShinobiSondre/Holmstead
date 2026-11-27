import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'i18n.dart';
import 'palette.dart';

/// Where finished builds are published (a public repo, so no token is needed).
const updateRepo = 'ShinobiSondre/Hexlands-releases';

enum UpdateStage { idle, downloading, needsPermission, ready, installing, failed }

/// Tells the updater when the start screen is the one showing.
final updaterRouteObserver = RouteObserver<ModalRoute<void>>();

/// Looks on GitHub for a newer build and, on Android, downloads it and hands
/// it to the installer. It looks when the app starts, every time it comes
/// back from the background, and every 10 minutes, but only while the start
/// screen is showing, so a game is never interrupted. Without internet, or
/// when anything goes wrong while checking, it quietly does nothing.
class Updater extends ChangeNotifier with WidgetsBindingObserver {
  Updater._();
  static final instance = Updater._();

  static const _channel = MethodChannel('hexlands/update');
  static const _every = Duration(minutes: 10);

  /// GitHub allows 60 checks an hour without a login, so switching apps
  /// back and forth quickly doesn't use them all up.
  static const _minGap = Duration(seconds: 30);

  UpdateStage stage = UpdateStage.idle;
  int currentBuild = 0;
  int newBuild = 0;

  /// The first line of what changed, from the release notes.
  String notes = '';

  /// 0..1 while downloading.
  double progress = 0;
  int totalBytes = 0;
  String? error;

  String? _apkPath;
  bool _cancelled = false;
  bool _started = false;
  bool _checking = false;
  bool _homeVisible = false;

  /// A build the player said "Later" to. It isn't offered again until the
  /// app restarts, but a newer one is.
  int _skipped = 0;
  DateTime? _lastCheck;

  /// Which store this build is for: 'play' builds are updated by Google
  /// Play, so they never update themselves.
  static const store = String.fromEnvironment('STORE');

  /// The Mac app's build number (set by the Mac build); 0 in builds made by hand.
  static const macBuild = int.fromEnvironment('MAC_BUILD');

  static bool get _mac => !kIsWeb && Platform.isMacOS;

  static bool get supported => !kIsWeb && ((Platform.isAndroid && store != 'play') || (Platform.isMacOS && macBuild > 0));

  void _set(UpdateStage s) {
    stage = s;
    notifyListeners();
  }

  /// Starts watching for updates. Called once when the app starts.
  Future<void> start() async {
    if (!supported || _started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    Timer.periodic(_every, (_) => check());
    if (_mac) {
      currentBuild = macBuild;
    } else {
      try {
        currentBuild = await _channel.invokeMethod<int>('buildNumber') ?? 0;
      } catch (_) {
        return;
      }
    }
    await check();
  }

  /// The start screen calls this as it shows and hides.
  void setHomeVisible(bool visible) {
    if (_homeVisible == visible) return;
    _homeVisible = visible;
    if (visible) check();
  }

  /// Looks for a newer build and fetches it. Does nothing in a game, while
  /// an update is already under way, or if it looked a moment ago.
  Future<void> check() async {
    if (!_started || !_homeVisible || _checking || stage != UpdateStage.idle || currentBuild == 0) return;
    final last = _lastCheck;
    if (last != null && DateTime.now().difference(last) < _minGap) return;
    _lastCheck = DateTime.now();
    _checking = true;
    try {
      final release = await _latestRelease();
      if (release == null) return;
      final (build, url, size, text) = release;
      if (build <= currentBuild || build <= _skipped || !_homeVisible) return;
      newBuild = build;
      notes = text;
      totalBytes = size;
      await _download(url, size);
    } catch (_) {
      // No internet, GitHub down, or no release yet: just play.
      if (stage == UpdateStage.downloading) _fail(tr('The download stopped.', 'Nedlastingen stoppet.'));
    } finally {
      _checking = false;
    }
  }

  /// (build number, download url, size, notes) of the newest release for
  /// this kind of computer, or null.
  Future<(int, String, int, String)?> _latestRelease() => _mac ? _latestMac() : _latestAndroid();

  /// Mac builds are published as "mac-N" releases (never "latest", which is
  /// the phones'), each with a zip of the app.
  Future<(int, String, int, String)?> _latestMac() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
    try {
      final req = await client
          .getUrl(Uri.parse('https://api.github.com/repos/$updateRepo/releases?per_page=40'))
          .timeout(const Duration(seconds: 5));
      req.headers
        ..set(HttpHeaders.acceptHeader, 'application/vnd.github+json')
        ..set(HttpHeaders.userAgentHeader, 'Holmstead');
      final res = await req.close().timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return null;
      final body = await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 8));
      (int, String, int, String)? best;
      for (final r in (jsonDecode(body) as List).cast<Map<String, dynamic>>()) {
        final tag = RegExp(r'^mac-(\d+)$').firstMatch('${r['tag_name']}');
        if (tag == null) continue;
        final zip = (r['assets'] as List).cast<Map<String, dynamic>>().where((a) => '${a['name']}'.endsWith('.zip')).firstOrNull;
        if (zip == null) continue;
        final n = int.parse(tag.group(1)!);
        if (best == null || n > best.$1) {
          best = (n, '${zip['browser_download_url']}', (zip['size'] as num).toInt(), '${r['body'] ?? ''}'.split('\n').first.trim());
        }
      }
      return best;
    } finally {
      client.close(force: true);
    }
  }

  Future<(int, String, int, String)?> _latestAndroid() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
    try {
      final req = await client
          .getUrl(Uri.parse('https://api.github.com/repos/$updateRepo/releases/latest'))
          .timeout(const Duration(seconds: 5));
      req.headers
        ..set(HttpHeaders.acceptHeader, 'application/vnd.github+json')
        ..set(HttpHeaders.userAgentHeader, 'Holmstead');
      final res = await req.close().timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return null;
      final body = await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 6));
      final json = jsonDecode(body) as Map<String, dynamic>;
      final tag = RegExp(r'(\d+)').firstMatch('${json['tag_name']}');
      if (tag == null) return null;
      final assets = (json['assets'] as List).cast<Map<String, dynamic>>();
      final apk = assets.where((a) => '${a['name']}'.endsWith('.apk')).firstOrNull;
      if (apk == null) return null;
      final text = '${json['body'] ?? ''}'.split('\n').first.trim();
      return (int.parse(tag.group(1)!), '${apk['browser_download_url']}', (apk['size'] as num).toInt(), text);
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _download(String url, int size) async {
    final String? folder;
    if (_mac) {
      final dir = Directory('${Directory.systemTemp.path}/holmstead-update')..createSync(recursive: true);
      folder = dir.path;
    } else {
      folder = await _channel.invokeMethod<String>('updateFolder');
    }
    if (folder == null) return;
    final file = File(_mac ? '$folder/Holmstead-mac-$newBuild.zip' : '$folder/hexlands-build-$newBuild.apk');
    // Old downloads are no use any more.
    for (final f in Directory(folder).listSync()) {
      if (f.path != file.path) {
        try {
          f.deleteSync();
        } catch (_) {}
      }
    }
    if (file.existsSync() && file.lengthSync() == size) {
      progress = 1;
      await _install(file.path);
      return;
    }

    _cancelled = false;
    progress = 0;
    _set(UpdateStage.downloading);
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    final part = File('${file.path}.part');
    final sink = part.openWrite();
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set(HttpHeaders.userAgentHeader, 'Holmstead');
      final res = await req.close().timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
      final total = res.contentLength > 0 ? res.contentLength : size;
      var got = 0;
      var shown = 0.0;
      await for (final chunk in res.timeout(const Duration(seconds: 20))) {
        if (_cancelled) break;
        sink.add(chunk);
        got += chunk.length;
        progress = total > 0 ? got / total : 0;
        if (progress - shown >= 0.01) {
          shown = progress;
          notifyListeners();
        }
      }
      await sink.close();
      if (_cancelled) {
        part.deleteSync();
        _set(UpdateStage.idle);
        return;
      }
      if (part.lengthSync() != total) throw const FileSystemException('incomplete');
      part.renameSync(file.path);
      progress = 1;
      await _install(file.path);
    } catch (_) {
      try {
        await sink.close();
        part.deleteSync();
      } catch (_) {}
      if (!_cancelled) _fail(tr('The download stopped. Try again later.', 'Nedlastingen stoppet. Prøv igjen senere.'));
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _install(String path) async {
    _apkPath = path;
    if (_mac) {
      // Downloaded: the player picks when to restart into it.
      _set(UpdateStage.ready);
      return;
    }
    final allowed = await _channel.invokeMethod<bool>('canInstall') ?? false;
    if (!allowed) {
      _set(UpdateStage.needsPermission);
      return;
    }
    _set(UpdateStage.installing);
    try {
      await _channel.invokeMethod('install', {'path': path});
    } catch (_) {
      _fail(tr("The update couldn't start.", 'Oppdateringen kunne ikke starte.'));
    }
  }

  void _fail(String message) {
    error = message;
    _set(UpdateStage.failed);
  }

  /// Opens Android's "install unknown apps" switch for Holmstead.
  Future<void> allowInstalls() => _channel.invokeMethod('openInstallSettings');

  /// Tries the installer again (after the switch, or after "Cancel" in it).
  /// On a Mac: swaps in the new app and restarts.
  Future<void> installNow() async {
    final p = _apkPath;
    if (p == null) return;
    if (_mac) {
      await _replaceMacApp(p);
    } else {
      await _install(p);
    }
  }

  /// Unzips the new app, and leaves a little script to put it where this one
  /// is once this one has quit, and open it. Then quits.
  Future<void> _replaceMacApp(String zip) async {
    _set(UpdateStage.installing);
    try {
      // .../Holmstead.app/Contents/MacOS/Holmstead -> .../Holmstead.app
      final current = File(Platform.resolvedExecutable).parent.parent.parent.path;
      if (!current.endsWith('.app')) throw const FileSystemException('not an app bundle');
      final dir = Directory('${File(zip).parent.path}/new-$newBuild');
      if (dir.existsSync()) dir.deleteSync(recursive: true);
      dir.createSync(recursive: true);
      final unzip = await Process.run('/usr/bin/ditto', ['-x', '-k', zip, dir.path]);
      if (unzip.exitCode != 0) throw ProcessException('ditto', [], '${unzip.stderr}', unzip.exitCode);
      final fresh = dir.listSync().whereType<Directory>().firstWhere((d) => d.path.endsWith('.app'));
      final script = File('${dir.path}/swap.sh');
      script.writeAsStringSync('''#!/bin/sh
# Wait for Holmstead to quit, put the new one in its place, and open it.
while kill -0 $pid 2>/dev/null; do sleep 0.3; done
OLD="\$1"; NEW="\$2"
if mv "\$OLD" "\$OLD.old" 2>/dev/null; then
  if mv "\$NEW" "\$OLD"; then rm -rf "\$OLD.old"; else mv "\$OLD.old" "\$OLD"; fi
fi
xattr -dr com.apple.quarantine "\$OLD" 2>/dev/null
open "\$OLD"
''');
      await Process.start('/bin/sh', [script.path, current, fresh.path], mode: ProcessStartMode.detached);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      exit(0);
    } catch (_) {
      _fail(tr("The update couldn't be put in place. Download it from the releases page instead.",
          'Oppdateringen kunne ikke legges på plass. Last den ned fra utgivelsessiden i stedet.'));
    }
  }

  /// Stops and hides this update. It is offered again after a restart, or
  /// sooner if an even newer build comes out.
  void later() {
    _cancelled = true;
    if (stage != UpdateStage.failed) _skipped = newBuild;
    _set(UpdateStage.idle);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    // Back from the settings switch: carry on if it was turned on.
    if (stage == UpdateStage.needsPermission) {
      installNow();
    } else if (stage == UpdateStage.installing) {
      // Back from the installer without updating (they tapped Cancel).
      _set(UpdateStage.ready);
    } else {
      // Back from another app or the home screen: look again.
      check();
    }
  }
}

/// Puts the update card over the app while an update is on its way.
class UpdateOverlay extends StatelessWidget {
  final Widget child;
  const UpdateOverlay({super.key, required this.child});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Updater.instance,
        builder: (context, _) {
          final u = Updater.instance;
          final show = u.stage != UpdateStage.idle;
          return Stack(children: [
            child,
            if (show) ...[
              const Positioned.fill(child: ModalBarrier(color: Colors.black45, dismissible: false)),
              Center(child: _UpdateCard(u)),
            ],
          ]);
        },
      );
}

class _UpdateCard extends StatelessWidget {
  final Updater u;
  const _UpdateCard(this.u);

  @override
  Widget build(BuildContext context) {
    final mb = (u.totalBytes / (1024 * 1024));
    final pct = (u.progress * 100).clamp(0, 100).round();
    final (IconData icon, String title, String body) = switch (u.stage) {
      UpdateStage.downloading => (
          Icons.downloading,
          tr('A new Holmstead is here!', 'En ny Holmstead er her!'),
          tr('Downloading build ${u.newBuild}…', 'Laster ned versjon ${u.newBuild}…'),
        ),
      UpdateStage.needsPermission => (
          Icons.lock_open,
          tr('One quick switch', 'Én liten bryter'),
          tr('Android needs to let Holmstead update itself. Tap Allow, turn the switch on, then come back.',
              'Android må la Holmstead oppdatere seg selv. Trykk Tillat, slå på bryteren og kom tilbake.'),
        ),
      UpdateStage.installing when Platform.isMacOS => (
          Icons.system_update,
          tr('Updating…', 'Oppdaterer…'),
          tr('Holmstead restarts in a moment.', 'Holmstead starter på nytt om et øyeblikk.'),
        ),
      UpdateStage.installing => (
          Icons.system_update,
          tr('Installing…', 'Installerer…'),
          tr('Tap Update. When it is done, tap Open to start the new version.',
              'Trykk Oppdater. Når den er ferdig, trykk Åpne for å starte den nye versjonen.'),
        ),
      UpdateStage.ready => (
          Icons.system_update,
          tr('Ready to update', 'Klar til å oppdatere'),
          Platform.isMacOS
              ? tr('Build ${u.newBuild} is downloaded. Update now restarts Holmstead.', 'Versjon ${u.newBuild} er lastet ned. Oppdater nå starter Holmstead på nytt.')
              : tr('Build ${u.newBuild} is downloaded.', 'Versjon ${u.newBuild} er lastet ned.'),
        ),
      UpdateStage.failed => (
          Icons.cloud_off,
          tr('No update this time', 'Ingen oppdatering nå'),
          u.error ?? '',
        ),
      UpdateStage.idle => (Icons.check, '', ''),
    };

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 380),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Material(
          color: Palette.panel,
          elevation: 18,
          borderRadius: BorderRadius.circular(20),
          clipBehavior: Clip.antiAlias,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Palette.oceanTop, Palette.oceanBottom],
                ),
              ),
              child: Column(children: [
                _Badge(icon: icon, spinning: u.stage == UpdateStage.downloading || u.stage == UpdateStage.installing),
                const SizedBox(height: 10),
                Text(title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900)),
                if (u.newBuild > 0 && u.currentBuild > 0) ...[
                  const SizedBox(height: 4),
                  Text('${tr('Build', 'Versjon')} ${u.currentBuild}  →  ${u.newBuild}',
                      style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
                ],
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(body, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, height: 1.35)),
                if (u.notes.isNotEmpty && u.stage != UpdateStage.failed) ...[
                  const SizedBox(height: 10),
                  Text('“${u.notes}”',
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13, color: Palette.inkSoft, fontStyle: FontStyle.italic)),
                ],
                if (u.stage == UpdateStage.downloading) ...[
                  const SizedBox(height: 14),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: u.progress,
                      minHeight: 12,
                      backgroundColor: Palette.panelBorder,
                      color: Palette.accent,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    mb > 0 ? '$pct %  ·  ${(mb * u.progress).toStringAsFixed(1)} / ${mb.toStringAsFixed(1)} MB' : '$pct %',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12.5, color: Palette.inkSoft, fontWeight: FontWeight.w700),
                  ),
                ],
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                if (u.stage != UpdateStage.failed)
                  TextButton(onPressed: u.later, child: Text(tr('Later', 'Senere'))),
                const SizedBox(width: 6),
                switch (u.stage) {
                  UpdateStage.needsPermission =>
                    FilledButton(onPressed: u.allowInstalls, child: Text(tr('Allow', 'Tillat'))),
                  UpdateStage.ready =>
                    FilledButton(onPressed: u.installNow, child: Text(tr('Update now', 'Oppdater nå'))),
                  UpdateStage.failed => FilledButton(onPressed: u.later, child: const Text('OK')),
                  _ => const SizedBox.shrink(),
                },
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// The round icon at the top; it turns slowly while something is happening.
class _Badge extends StatefulWidget {
  final IconData icon;
  final bool spinning;
  const _Badge({required this.icon, required this.spinning});

  @override
  State<_Badge> createState() => _BadgeState();
}

class _BadgeState extends State<_Badge> with SingleTickerProviderStateMixin {
  late final _spin = AnimationController(vsync: this, duration: const Duration(seconds: 3));

  @override
  void initState() {
    super.initState();
    if (widget.spinning) _spin.repeat();
  }

  @override
  void didUpdateWidget(_Badge old) {
    super.didUpdateWidget(old);
    if (widget.spinning && !_spin.isAnimating) _spin.repeat();
    if (!widget.spinning) _spin.stop();
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 72,
        height: 72,
        child: Stack(alignment: Alignment.center, children: [
          // A hex ring that turns, like a tile being placed.
          RotationTransition(
            turns: _spin,
            child: CustomPaint(size: const Size(72, 72), painter: _HexRing()),
          ),
          Icon(widget.icon, color: Colors.white, size: 32),
        ]),
      );
}

class _HexRing extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2 - 3;
    final path = Path();
    for (var i = 0; i < 6; i++) {
      final a = (60 * i - 30) * math.pi / 180;
      final p = c + Offset(r * math.cos(a), r * math.sin(a));
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    path.close();
    canvas
      ..drawPath(path, Paint()..color = Colors.white24)
      ..drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = Palette.gold,
      );
  }

  @override
  bool shouldRepaint(_HexRing old) => false;
}
