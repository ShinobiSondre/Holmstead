import 'package:flutter/material.dart';

import '../net/saved_games.dart';
import 'i18n.dart';
import 'palette.dart';

/// Where the build buttons go: along the bottom (with your cards), or in a
/// column on the right or left side of the board.
enum ToolbarPlace { bottom, right, left }

/// How the game's history shows on upright screens: its latest line, or a
/// box of it above or below the board.
enum HistoryPlace { line, above, below }

/// The game screen's layout, picked by the player (kept on this phone).
class GameLayout extends ChangeNotifier {
  GameLayout._();
  static final instance = GameLayout._();

  ToolbarPlace toolbar = ToolbarPlace.bottom;
  HistoryPlace history = HistoryPlace.line;

  Future<void> load() async {
    final f = await SavedGames.flags();
    toolbar = ToolbarPlace.values.firstWhere((t) => t.name == f['toolbar'], orElse: () => ToolbarPlace.bottom);
    history = HistoryPlace.values.firstWhere((h) => h.name == f['history'], orElse: () => HistoryPlace.line);
    notifyListeners();
  }

  void set({ToolbarPlace? toolbar, HistoryPlace? history}) {
    if (toolbar != null) this.toolbar = toolbar;
    if (history != null) this.history = history;
    SavedGames.setFlags({'toolbar': this.toolbar.name, 'history': this.history.name});
    notifyListeners();
  }

  /// Ready-made layouts, one tap each.
  static List<(String, IconData, ToolbarPlace, HistoryPlace)> get templates => [
        (tr('Standard', 'Standard'), Icons.view_agenda, ToolbarPlace.bottom, HistoryPlace.line),
        (tr('Right thumb', 'Høyre tommel'), Icons.border_right, ToolbarPlace.right, HistoryPlace.line),
        (tr('Left thumb', 'Venstre tommel'), Icons.border_left, ToolbarPlace.left, HistoryPlace.line),
        (tr('History on top', 'Historikk øverst'), Icons.history, ToolbarPlace.bottom, HistoryPlace.above),
        (tr('Side buttons + history', 'Sideknapper + historikk'), Icons.dashboard, ToolbarPlace.right, HistoryPlace.below),
      ];
}

/// Picks the game screen's layout, in a sheet.
Future<void> showLayoutPicker(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Palette.panel,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
          child: ListenableBuilder(
            listenable: GameLayout.instance,
            builder: (context, _) {
              final l = GameLayout.instance;
              return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(tr('Layout', 'Oppsett'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 20)),
                const SizedBox(height: 10),
                Text(tr('Templates', 'Maler'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                const SizedBox(height: 6),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final (name, icon, t, h) in GameLayout.templates)
                    ChoiceChip(
                      avatar: Icon(icon, size: 18),
                      label: Text(name),
                      selected: l.toolbar == t && l.history == h,
                      onSelected: (_) => l.set(toolbar: t, history: h),
                    ),
                ]),
                const SizedBox(height: 16),
                Text(tr('Build buttons', 'Byggeknapper'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                const SizedBox(height: 6),
                SegmentedButton<ToolbarPlace>(
                  segments: [
                    ButtonSegment(value: ToolbarPlace.bottom, icon: const Icon(Icons.border_bottom), label: Text(tr('Bottom', 'Nederst'))),
                    ButtonSegment(value: ToolbarPlace.right, icon: const Icon(Icons.border_right), label: Text(tr('Right', 'Høyre'))),
                    ButtonSegment(value: ToolbarPlace.left, icon: const Icon(Icons.border_left), label: Text(tr('Left', 'Venstre'))),
                  ],
                  selected: {l.toolbar},
                  onSelectionChanged: (s) => l.set(toolbar: s.first),
                ),
                const SizedBox(height: 16),
                Text(tr('Game history', 'Spillhistorikk'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                Text(tr('On upright screens. Held sideways, it stays in the side panel.', 'På stående skjermer. Liggende står den i sidepanelet.'),
                    style: const TextStyle(color: Palette.inkSoft, fontSize: 12.5)),
                const SizedBox(height: 6),
                SegmentedButton<HistoryPlace>(
                  segments: [
                    ButtonSegment(value: HistoryPlace.line, icon: const Icon(Icons.short_text), label: Text(tr('One line', 'Én linje'))),
                    ButtonSegment(value: HistoryPlace.above, icon: const Icon(Icons.vertical_align_top), label: Text(tr('Above', 'Over'))),
                    ButtonSegment(value: HistoryPlace.below, icon: const Icon(Icons.vertical_align_bottom), label: Text(tr('Below', 'Under'))),
                  ],
                  selected: {l.history},
                  onSelectionChanged: (s) => l.set(history: s.first),
                ),
              ]);
            },
          ),
        ),
      ),
    );
