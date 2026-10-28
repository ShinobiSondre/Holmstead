import 'package:flutter/material.dart';

import 'net/saved_games.dart';
import 'ui/i18n.dart';
import 'ui/palette.dart';
import 'ui/setup_screen.dart';
import 'ui/sounds.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  Sounds.instance.enable();
  SavedGames.store = PrefsStore();
  try {
    await Language.instance.load(WidgetsBinding.instance.platformDispatcher.locale.languageCode);
  } catch (_) {}
  runApp(const HexlandsApp());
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
    );
  }
}
