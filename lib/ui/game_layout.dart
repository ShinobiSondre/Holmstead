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

/// The parts of the game screen that can be moved around (own layout).
enum Panel { menu, info, history, tools, hand }

/// The edges a panel can sit at.
enum Dock { top, bottom, left, right }

String panelName(Panel p) => switch (p) {
      Panel.menu => tr('Buttons', 'Knapper'),
      Panel.info => tr('Players and bank', 'Spillere og bank'),
      Panel.history => tr('History', 'Historikk'),
      Panel.tools => tr('Build buttons', 'Byggeknapper'),
      Panel.hand => tr('Your cards', 'Kortene dine'),
    };

IconData panelIcon(Panel p) => switch (p) {
      Panel.menu => Icons.apps,
      Panel.info => Icons.groups,
      Panel.history => Icons.history,
      Panel.tools => Icons.construction,
      Panel.hand => Icons.style,
    };

String dockName(Dock d) => switch (d) {
      Dock.top => tr('Top', 'Øverst'),
      Dock.bottom => tr('Bottom', 'Nederst'),
      Dock.left => tr('Left', 'Venstre'),
      Dock.right => tr('Right', 'Høyre'),
    };

/// The game screen's layout, picked by the player (kept on this phone).
/// Automatic: the layout that suits the screen ([toolbar] and [history]
/// tune it). Own ([custom]): each panel at the edge the player dragged it
/// to, or tucked away to a small tab.
class GameLayout extends ChangeNotifier {
  GameLayout._();
  static final instance = GameLayout._();

  ToolbarPlace toolbar = ToolbarPlace.bottom;
  HistoryPlace history = HistoryPlace.line;

  bool custom = false;

  /// Moving panels around right now (not kept).
  bool editing = false;

  /// The layout everyone starts with: players as pictures along the top,
  /// the buttons and the history tucked into tabs at the sides, build
  /// buttons and cards along the bottom. Upright or sideways alike.
  static const defaultDocks = {
    Panel.menu: Dock.left,
    Panel.info: Dock.top,
    Panel.history: Dock.right,
    Panel.tools: Dock.bottom,
    Panel.hand: Dock.bottom,
  };
  static const defaultSmall = {Panel.menu, Panel.history};

  /// Raised when the default changes: everyone's saved layout is replaced
  /// by the new default once.
  static const layoutVersion = 2;
  final Map<Panel, Dock> _docks = {...defaultDocks};
  final Set<Panel> _small = {};

  Dock dockOf(Panel p) => _docks[p] ?? defaultDocks[p]!;
  bool isSmall(Panel p) => _small.contains(p);

  /// Your cards need a wide row: only the top or the bottom.
  bool allows(Panel p, Dock d) => p != Panel.hand || d == Dock.top || d == Dock.bottom;

  Future<void> load() async {
    final f = await SavedGames.flags();
    if (f['layoutVersion'] != layoutVersion) {
      // A new default: start everyone on it (they can change it again).
      _docks
        ..clear()
        ..addAll(defaultDocks);
      _small
        ..clear()
        ..addAll(defaultSmall);
      custom = true;
      _save();
      notifyListeners();
      return;
    }
    toolbar = ToolbarPlace.values.firstWhere((t) => t.name == f['toolbar'], orElse: () => ToolbarPlace.bottom);
    history = HistoryPlace.values.firstWhere((h) => h.name == f['history'], orElse: () => HistoryPlace.line);
    custom = f['customLayout'] == true;
    final docks = f['docks'];
    if (docks is Map) {
      for (final p in Panel.values) {
        final d = Dock.values.where((d) => d.name == docks[p.name]).firstOrNull;
        if (d != null && allows(p, d)) _docks[p] = d;
      }
      // Saved before the history had a panel of its own: it stays with the players.
      if (docks['history'] == null) _docks[Panel.history] = dockOf(Panel.info);
    }
    final small = f['tucked'];
    if (small is List) _small.addAll(Panel.values.where((p) => small.contains(p.name)));
    if (small is List && small.contains('info') && !(docks is Map && docks['history'] != null)) _small.add(Panel.history);
    notifyListeners();
  }

  void _save() => SavedGames.setFlags({
        'toolbar': toolbar.name,
        'history': history.name,
        'customLayout': custom,
        'docks': {for (final p in Panel.values) p.name: dockOf(p).name},
        'tucked': [for (final p in _small) p.name],
        'layoutVersion': layoutVersion,
      });

  /// The automatic layout, tuned.
  void set({ToolbarPlace? toolbar, HistoryPlace? history}) {
    if (toolbar != null) this.toolbar = toolbar;
    if (history != null) this.history = history;
    custom = false;
    _save();
    notifyListeners();
  }

  /// An own layout: where each panel goes, and which are tucked away.
  void setDocks(Map<Panel, Dock> docks, {Set<Panel> small = const {}}) {
    _docks
      ..clear()
      ..addAll({...defaultDocks, ...docks});
    // The history goes with the players unless it's placed itself.
    if (!docks.containsKey(Panel.history) && docks.containsKey(Panel.info)) _docks[Panel.history] = docks[Panel.info]!;
    _small
      ..clear()
      ..addAll(small);
    custom = true;
    _save();
    notifyListeners();
  }

  void dock(Panel p, Dock d) {
    if (!allows(p, d)) return;
    _docks[p] = d;
    custom = true;
    _save();
    notifyListeners();
  }

  void toggleSmall(Panel p) {
    _small.contains(p) ? _small.remove(p) : _small.add(p);
    custom = true;
    _save();
    notifyListeners();
  }

  void startEditing() {
    custom = true;
    editing = true;
    _save();
    notifyListeners();
  }

  void stopEditing() {
    editing = false;
    notifyListeners();
  }

  void resetDocks() => setDocks(defaultDocks, small: defaultSmall);

  /// Ready-made layouts, one tap each.
  static List<(String, IconData, VoidCallback, bool Function())> get templates {
    final l = instance;
    bool docked(Map<Panel, Dock> d, [Set<Panel> small = const {}]) =>
        l.custom && Panel.values.every((p) => l.dockOf(p) == (d[p] ?? defaultDocks[p])) && l._small.length == small.length && l._small.containsAll(small);
    const rightThumb = {Panel.menu: Dock.top, Panel.info: Dock.left, Panel.tools: Dock.right, Panel.hand: Dock.bottom};
    const leftThumb = {Panel.menu: Dock.top, Panel.info: Dock.right, Panel.tools: Dock.left, Panel.hand: Dock.bottom};
    const buttonsBelow = {Panel.menu: Dock.bottom, Panel.info: Dock.top, Panel.tools: Dock.bottom, Panel.hand: Dock.bottom};
    const bigBoard = {Panel.menu: Dock.top, Panel.info: Dock.right, Panel.tools: Dock.right, Panel.hand: Dock.bottom};
    return [
      (tr('Automatic', 'Automatisk'), Icons.auto_awesome, () => l.set(toolbar: ToolbarPlace.bottom, history: HistoryPlace.line),
          () => !l.custom && l.toolbar == ToolbarPlace.bottom && l.history == HistoryPlace.line),
      (tr('Right thumb', 'Høyre tommel'), Icons.border_right, () => l.setDocks(rightThumb), () => docked(rightThumb)),
      (tr('Left thumb', 'Venstre tommel'), Icons.border_left, () => l.setDocks(leftThumb), () => docked(leftThumb)),
      (tr('Buttons at the bottom', 'Knapper nederst'), Icons.border_bottom, () => l.setDocks(buttonsBelow), () => docked(buttonsBelow)),
      (tr('Big board', 'Stort brett'), Icons.fullscreen, () => l.setDocks(bigBoard, small: {Panel.menu, Panel.info}),
          () => docked(bigBoard, {Panel.menu, Panel.info})),
    ];
  }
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
                  for (final (name, icon, apply, selected) in GameLayout.templates)
                    ChoiceChip(
                      avatar: Icon(icon, size: 18),
                      label: Text(name),
                      selected: selected(),
                      onSelected: (_) => apply(),
                    ),
                ]),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: Palette.accent, padding: const EdgeInsets.symmetric(vertical: 12)),
                    onPressed: () {
                      Navigator.pop(context);
                      l.startEditing();
                    },
                    icon: const Icon(Icons.open_with),
                    label: Text(tr('Edit: drag panels to any edge', 'Rediger: dra panelene til en kant'), style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                    tr('Your layout is kept on this phone. Double-tap the board to hide everything for a moment.',
                        'Oppsettet lagres på denne telefonen. Dobbelttrykk på brettet for å skjule alt en stund.'),
                    style: const TextStyle(color: Palette.inkSoft, fontSize: 12.5)),
                if (!l.custom) ...[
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
                ],
              ]);
            },
          ),
        ),
      ),
    );
