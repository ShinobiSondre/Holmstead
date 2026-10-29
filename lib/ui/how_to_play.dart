import 'package:flutter/material.dart';

import '../engine/settings.dart';
import 'help_text.dart';
import 'i18n.dart';
import 'palette.dart';

/// Opens "How to play". With [settings] (during a game or in a lobby) the
/// chapters for that game come first and start open.
///
/// On wide screens it slides in as a sidebar next to the board; on phones it
/// comes up as a tall sheet that can be dragged away.
Future<void> showHowToPlay(BuildContext context, {GameSettings? settings, int players = 4}) {
  final wide = MediaQuery.sizeOf(context).width >= 900;
  final view = HowToPlayView(settings: settings, players: players);
  if (wide) {
    return showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close',
      barrierColor: Colors.black26,
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (context, _, _) => Align(
        alignment: Alignment.centerRight,
        child: Material(
          color: Palette.panel,
          elevation: 16,
          child: SizedBox(width: 440, height: double.infinity, child: SafeArea(child: view)),
        ),
      ),
      transitionBuilder: (context, anim, _, child) => SlideTransition(
        position: Tween(begin: const Offset(1, 0), end: Offset.zero)
            .animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
        child: child,
      ),
    );
  }
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Palette.panel,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    builder: (context) => FractionallySizedBox(heightFactor: 0.92, child: view),
  );
}

class HowToPlayView extends StatefulWidget {
  final GameSettings? settings;
  final int players;
  const HowToPlayView({super.key, this.settings, this.players = 4});

  @override
  State<HowToPlayView> createState() => _HowToPlayViewState();
}

class _HowToPlayViewState extends State<HowToPlayView> {
  /// The help follows the app's language; switching here switches the app.
  HelpLanguage get _lang => Language.instance.norwegian ? HelpLanguage.norwegian : HelpLanguage.english;

  void _setLanguage(HelpLanguage l) {
    Language.instance.set(l == HelpLanguage.norwegian ? Lang.no : Lang.en);
    setState(() {});
  }

  /// The chapters that matter for the game being played.
  Set<String> get _inThisGame {
    final s = widget.settings;
    if (s == null) return {};
    return {
      'basics',
      if (widget.players > 4) 'large',
      if (s.mode == GameMode.seafarers) 'seafarers',
      if (s.knights) 'knights',
      if (s.scenario == Scenario.fishermen) 'fishermen',
      if (s.scenario == Scenario.rivers) 'rivers',
      if (s.scenario == Scenario.caravans) 'caravans',
      if (s.scenario == Scenario.barbarians) 'barbarians',
      if (s.scenario == Scenario.explorers) 'explorers',
      if (s.twoPlayer && widget.players == 2) 'duo',
      if (s.friendlyRobber || s.harbormaster || s.balancedDice) 'variants',
    };
  }

  @override
  Widget build(BuildContext context) {
    final lang = _lang;
    final no = lang == HelpLanguage.norwegian;
    final chapters = helpChapters(lang);
    final now = _inThisGame;
    final mine = [for (final c in chapters) if (now.contains(c.id)) c];
    final rest = [for (final c in chapters) if (!now.contains(c.id)) c];

    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
        child: Row(children: [
          const Icon(Icons.menu_book, color: Palette.oceanBottom),
          const SizedBox(width: 8),
          Expanded(
            child: Text(no ? 'Slik spiller du' : 'How to play',
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
          ),
          IconButton(
            tooltip: no ? 'Lukk' : 'Close',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close),
          ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: SizedBox(
          width: double.infinity,
          child: SegmentedButton<HelpLanguage>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: HelpLanguage.english, label: Text('English')),
              ButtonSegment(value: HelpLanguage.norwegian, label: Text('Norsk')),
            ],
            selected: {lang},
            onSelectionChanged: (s) => _setLanguage(s.first),
          ),
        ),
      ),
      const SizedBox(height: 6),
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(12, 4, 12, 24), children: [
          if (mine.isNotEmpty) ...[
            _label(no ? 'I DETTE SPILLET' : 'IN THIS GAME'),
            for (final c in mine) _chapter(c, open: true),
            const SizedBox(height: 10),
            _label(no ? 'ANDRE SPILLMÅTER' : 'OTHER WAYS TO PLAY'),
          ],
          for (final c in rest) _chapter(c, open: false),
        ]),
      ),
    ]);
  }

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(6, 10, 6, 6),
        child: Text(text,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: Palette.inkSoft, letterSpacing: 1)),
      );

  Widget _chapter(HelpChapter c, {required bool open}) => Card(
        margin: const EdgeInsets.only(bottom: 8),
        color: Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: Palette.panelBorder),
        ),
        clipBehavior: Clip.antiAlias,
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            key: PageStorageKey('${c.id}-${_lang.name}'),
            initiallyExpanded: open,
            leading: Icon(c.icon, color: Palette.oceanBottom),
            title: Text(c.title, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
            subtitle: Text(c.intro, style: const TextStyle(fontSize: 12.5, color: Palette.inkSoft)),
            childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
            children: [for (final t in c.topics) _topic(t)],
          ),
        ),
      );

  Widget _topic(HelpTopic t) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(t.icon, size: 18, color: Palette.accent),
            const SizedBox(width: 6),
            Expanded(child: Text(t.title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
          ]),
          const SizedBox(height: 4),
          for (final line in t.lines)
            Padding(
              padding: const EdgeInsets.only(left: 24, bottom: 4),
              child: Text(line, style: const TextStyle(fontSize: 14.5, height: 1.35)),
            ),
        ]),
      );
}

/// A small "How to play" button for toolbars.
class HowToPlayButton extends StatelessWidget {
  final GameSettings? settings;
  final int players;
  final Color color;
  const HowToPlayButton({super.key, this.settings, this.players = 4, this.color = Colors.white});

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: tr('How to play', 'Slik spiller du'),
        color: color,
        onPressed: () => showHowToPlay(context, settings: settings, players: players),
        icon: const Icon(Icons.help_outline),
      );
}
