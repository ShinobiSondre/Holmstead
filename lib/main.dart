import 'package:flutter/material.dart';

import 'net/profile_file.dart';
import 'net/saved_games.dart';
import 'ui/i18n.dart';
import 'ui/placement_help.dart';
import 'ui/palette.dart';
import 'ui/setup_screen.dart';
import 'ui/sounds.dart';
import 'ui/updater.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  Sounds.instance.enable();
  SavedGames.store = PrefsStore();
  ProfileFile.enabled = true;
  try {
    await PlacementHelp.instance.load();
  } catch (_) {}
  try {
    await Language.instance.load(WidgetsBinding.instance.platformDispatcher.locale.languageCode);
  } catch (_) {}
  runApp(const HexlandsApp());
  // Android only: look for a newer build and install it.
  Updater.instance.start();
}

class HexlandsApp extends StatelessWidget {
  const HexlandsApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Hexlands',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(useMaterial3: true, colorSchemeSeed: Palette.oceanBottom),
      home: const SetupScreen(),
      navigatorObservers: [updaterRouteObserver],
      builder: (context, child) => UpdateOverlay(child: child ?? const SizedBox.shrink()),
    );
  }
}
