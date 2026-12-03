import 'package:flutter/material.dart';

import 'ui/golden_valley_ui.dart';
import 'net/profile_file.dart';
import 'net/saved_games.dart';
import 'ui/painted_skin.dart';
import 'ui/i18n.dart';
import 'ui/placement_help.dart';
import 'ui/palette.dart';
import 'ui/setup_screen.dart';
import 'ui/sounds.dart';
import 'ui/updater.dart';
import 'ui/themes.dart';
import 'ui/detailed_tiles.dart';
import 'ui/terrain_skin_art.dart';
import 'ui/weather.dart';
import 'ui/piece_styles.dart';
import 'ui/game_layout.dart';
import 'store/plus.dart';
import 'ui/friends_screen.dart';
import 'net/push.dart';
import 'net/desktop_notify.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  Sounds.instance.enable();
  SavedGames.store = PrefsStore();
  SavedGames.gameStore = FileStore();
  ProfileFile.enabled = true;
  try {
    await PlacementHelp.instance.load();
  } catch (_) {}
  try {
    await Themes.instance.load();
  } catch (_) {}
  // One failing persistence backend must not block bundled painted art.
  PaintedSkin.load();
  try {
    await TileStyle.instance.load();
  } catch (_) {}
  void loadActiveTerrain() { TerrainSkinArt.load(TileStyle.active); }
  TileStyle.instance.addListener(loadActiveTerrain);
  Plus.instance.addListener(loadActiveTerrain);
  loadActiveTerrain();
  try {
    await Weather.instance.load();
  } catch (_) {}
  try {
    await PieceStyles.instance.load();
  } catch (_) {}
  try {
    await GameLayout.instance.load();
  } catch (_) {}
  try {
    await Language.instance.load(WidgetsBinding.instance.platformDispatcher.locale.languageCode);
  } catch (_) {}
  runApp(const HolmsteadApp());
  // On the Mac: its own notifications while it runs in the background.
  DesktopNotify.start();
  // Holmstead Plus: what was bought, and the store's price.
  Plus.instance.start();
  // Invite notifications (once Firebase is set up).
  Push.start();
  // Android only: look for a newer build and install it.
  Updater.instance.start();
}

class HolmsteadApp extends StatelessWidget {
  const HolmsteadApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Holmstead',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(useMaterial3: true, colorSchemeSeed: Palette.oceanBottom),
      home: const SetupScreen(),
      navigatorObservers: [updaterRouteObserver],
      builder: (context, child) => GoldenValleyUi(
        child: Builder(builder: (context) {
          final original = Theme.of(context);
          final theme = GoldenValleyUi.enabled(context) ? GoldenValleyUi.finish(original) : original;
          return Theme(
            data: theme,
            child: UpdateOverlay(child: InviteBanner(child: child ?? const SizedBox.shrink())),
          );
        }),
      ),
    );
  }
}
