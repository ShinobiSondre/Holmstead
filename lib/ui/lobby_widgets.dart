import 'package:flutter/material.dart';

import '../engine/settings.dart';
import '../engine/types.dart';
import 'palette.dart';
import 'i18n.dart';
import 'plus_screen.dart';
import 'map_maker.dart';

/// A row of color dots. Colors other players have are faded and can't be picked.
class ColorPicker extends StatelessWidget {
  final int selected;
  final Set<int> taken;
  final ValueChanged<int>? onPick;
  final double size;
  const ColorPicker({super.key, required this.selected, this.taken = const {}, this.onPick, this.size = 30});

  @override
  Widget build(BuildContext context) => Wrap(spacing: 6, runSpacing: 6, children: [
        for (var i = 0; i < Palette.freeColors; i++) _dot(i),
        // A Plus color in use shows here too.
        if (selected >= Palette.freeColors) _dot(selected),
        if (onPick != null)
          Builder(
            builder: (context) => Tooltip(
              message: tr('More colors', 'Flere farger'),
              child: GestureDetector(
                onTap: () async {
                  final c = await pickColor(context, selected: selected, taken: taken);
                  if (c != null) onPick!(c);
                },
                child: Container(
                  width: size,
                  height: size,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: SweepGradient(colors: [Colors.red, Colors.yellow, Colors.green, Colors.cyan, Colors.blue, Colors.purple, Colors.red]),
                  ),
                  child: Icon(Icons.add, size: size * 0.6, color: Colors.white),
                ),
              ),
            ),
          ),
      ]);

  Widget _dot(int i) {
    final c = Palette.playerChoices[i];
    final isSelected = i == selected;
    final isTaken = taken.contains(i) && !isSelected;
    return Tooltip(
      message: isTaken ? tr('Taken', 'Opptatt') : tr('Pick this color', 'Velg denne fargen'),
      child: GestureDetector(
        onTap: isTaken || onPick == null ? null : () => onPick!(i),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: isTaken ? c.withValues(alpha: 0.2) : c,
            shape: BoxShape.circle,
            border: Border.all(
              color: isSelected ? Palette.ink : Palette.darker(c, 0.3),
              width: isSelected ? 3.5 : 1,
            ),
          ),
          child: isSelected ? Icon(Icons.check, size: size * 0.6, color: Palette.onColor(c)) : null,
        ),
      ),
    );
  }
}

/// Game options chosen before the game starts. Read-only when [onChanged] is null.
class SettingsEditor extends StatelessWidget {
  final GameSettings value;
  final ValueChanged<GameSettings>? onChanged;
  const SettingsEditor({super.key, required this.value, this.onChanged});

  @override
  Widget build(BuildContext context) {
    final edit = onChanged;
    final vp = value.pointsToWin;
    final seafarers = value.mode == GameMode.seafarers;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 8),
      SizedBox(
        width: double.infinity,
        child: SegmentedButton<GameMode>(
          segments: [
            ButtonSegment(value: GameMode.original, icon: Icon(Icons.hexagon_outlined), label: Text(tr('Original', 'Original'))),
            ButtonSegment(value: GameMode.seafarers, icon: Icon(Icons.sailing), label: Text(tr('Island Hopping', 'Øyhopping'))),
          ],
          selected: {value.mode},
          onSelectionChanged: edit == null ? null : (m) => edit(_withMode(m.first)),
        ),
      ),
      Padding(
        padding: const EdgeInsets.only(top: 4, left: 2),
        child: Text(
          seafarers
              ? tr('Ships, open sea and small islands. Gold fields pay any resource, the pirate raids ships, and each new island you settle is worth 2 points.', 'Skip, åpent hav og små øyer. Gullfelt gir valgfri råvare, piraten raner skip, og hver nye øy du bosetter deg på gir 2 poeng.')
              : tr('The classic game on one big island.', 'Det klassiske spillet på én stor øy.'),
          style: const TextStyle(color: Palette.inkSoft, fontSize: 12.5),
        ),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        secondary: const Icon(Icons.shield, color: Palette.barbarian),
        title: Text(tr('Strongholds', 'Festninger'), style: TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(tr('Commodities, city improvements, knights and progress cards. Barbarians raid the island: defend it with your knights.', 'Handelsvarer, byforbedringer, riddere og fremskrittskort. Barbarer angriper øya: forsvar den med ridderne dine.')),
        value: value.knights,
        onChanged: edit == null ? null : (v) => edit(_withKnights(v)),
      ),
      // The board: a fresh random island, or a map from the map maker.
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.map, color: Palette.oceanBottom),
        title: Text(tr('Map', 'Kart'), style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(value.map?.name ?? tr('A new random island', 'En ny tilfeldig øy')),
        trailing: edit == null ? null : const Icon(Icons.chevron_right),
        onTap: edit == null
            ? null
            : () async {
                final picked = await chooseMap(context, value.map);
                if (picked == null) return;
                edit(picked.$1 == null ? value.copyWith(clearMap: true) : value.copyWith(map: picked.$1));
              },
      ),
      if (value.map == null)
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(tr('Big map', 'Stort kart'), style: TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(tr('More land and room to spread out, even with 2 players', 'Mer land og plass, også med 2 spillere')),
        value: value.bigMap,
        onChanged: edit == null ? null : (v) => edit(value.copyWith(bigMap: v)),
      ),
      Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: EdgeInsets.zero,
          leading: const Icon(Icons.extension, color: Palette.oceanBottom),
          title: Text(tr('Scenarios', 'Scenarier'), style: TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(_extrasSummary(), style: const TextStyle(fontSize: 12.5, color: Palette.inkSoft)),
          children: [
            DropdownButton<Scenario>(
              value: value.scenario,
              isExpanded: true,
              items: [
                for (final s in Scenario.values) DropdownMenuItem(value: s, child: Text(scenarioName(s))),
              ],
              onChanged: edit == null ? null : (s) => edit(_withScenario(s!)),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 4, left: 2),
              child: Text(scenarioHelp(value.scenario), style: const TextStyle(color: Palette.inkSoft, fontSize: 12.5)),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tr('Duel', 'Duell')),
              subtitle: Text(tr('Only with 2 players: two neutral players grow with you, you roll twice a turn, and trade tokens buy a forced trade or send the robber home',
                  'Bare med 2 spillere: to nøytrale spillere vokser med dere, dere kaster to ganger per tur, og byttemerker gir et tvunget bytte eller sender røveren hjem')),
              value: value.twoPlayer,
              onChanged: edit == null || value.knights ? null : (v) => edit(value.copyWith(twoPlayer: v)),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tr('Friendly robber', 'Snill røver')),
              subtitle: Text(tr('The robber leaves players with 2 points or fewer alone', 'Røveren lar spillere med 2 poeng eller færre være i fred')),
              value: value.friendlyRobber,
              onChanged: edit == null ? null : (v) => edit(value.copyWith(friendlyRobber: v)),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tr('Harbormaster', 'Havnesjef')),
              subtitle: Text(tr('+2 points for the most harbor points (town on a harbor 1, city 2), from 3', '+2 poeng for flest havnepoeng (hus ved havn 1, by 2), fra 3')),
              value: value.harbormaster,
              onChanged: edit == null ? null : (v) => edit(value.copyWith(harbormaster: v)),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tr('Balanced dice', 'Rettferdige terninger')),
              subtitle: Text(tr('A deck of all 36 dice results instead of rolling, so luck evens out', 'En bunke med alle 36 terningkast i stedet for å kaste, så flaksen jevner seg ut')),
              value: value.balancedDice,
              onChanged: edit == null ? null : (v) => edit(value.copyWith(balancedDice: v)),
            ),
          ],
        ),
      ),
      Row(children: [
        const Icon(Icons.emoji_events, color: Palette.gold),
        const SizedBox(width: 8),
        Expanded(child: Text(tr('Points to win', 'Poeng for å vinne'), style: TextStyle(fontWeight: FontWeight.w700))),
        if (edit != null)
          IconButton(
            tooltip: tr('Fewer points', 'Færre poeng'),
            onPressed: vp > Rules.minPointsToWin ? () => edit(value.copyWith(pointsToWin: vp - 1)) : null,
            icon: const Icon(Icons.remove_circle_outline),
          ),
        SizedBox(
          width: 34,
          child: Text('$vp',
              textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
        ),
        if (edit != null)
          IconButton(
            tooltip: tr('More points', 'Flere poeng'),
            onPressed: vp < Rules.maxPointsToWin ? () => edit(value.copyWith(pointsToWin: vp + 1)) : null,
            icon: const Icon(Icons.add_circle_outline),
          ),
      ]),
    ]);
  }

  /// Island Hopping games run longer, so its usual target is suggested when the
  /// player hasn't changed the points themselves.
  GameSettings _withMode(GameMode m) {
    var vp = value.pointsToWin;
    if (value.knights) return value.copyWith(mode: m);
    if (m == GameMode.seafarers && vp == Rules.victoryPointsToWin) vp = seafarersPoints;
    if (m == GameMode.original && vp == seafarersPoints) vp = Rules.victoryPointsToWin;
    return value.copyWith(mode: m, pointsToWin: vp);
  }

  static const seafarersPoints = 13;

  /// Camel Trails is played to 12 (back to 10 when leaving it); Explorers &
  /// Pirates needs the Island Hopping board.
  GameSettings _withScenario(Scenario s) {
    var v = value;
    if (s == Scenario.explorers && v.mode != GameMode.seafarers) v = _withMode(GameMode.seafarers);
    if (s == Scenario.caravans && v.pointsToWin == Rules.victoryPointsToWin) v = v.copyWith(pointsToWin: 12);
    if (s != Scenario.caravans && v.scenario == Scenario.caravans && v.pointsToWin == 12) {
      v = v.copyWith(pointsToWin: Rules.victoryPointsToWin);
    }
    return v.copyWith(scenario: s);
  }

  String _extrasSummary() {
    final on = [
      if (value.scenario != Scenario.none) scenarioName(value.scenario),
      if (value.twoPlayer) tr('Duel', 'Duell'),
      if (value.friendlyRobber) tr('friendly robber', 'snill røver'),
      if (value.harbormaster) tr('harbormaster', 'havnesjef'),
      if (value.balancedDice) tr('balanced dice', 'rettferdige terninger'),
    ];
    return on.isEmpty ? tr('Scenarios and rule variants', 'Scenarioer og regelvarianter') : on.join(', ');
  }

  /// Strongholds games are usually played to 13.
  GameSettings _withKnights(bool on) {
    var vp = value.pointsToWin;
    if (on && vp < Rules.knightsPointsToWin) vp = Rules.knightsPointsToWin;
    if (!on && vp == Rules.knightsPointsToWin && value.mode == GameMode.original) vp = Rules.victoryPointsToWin;
    return value.copyWith(knights: on, pointsToWin: vp);
  }
}
