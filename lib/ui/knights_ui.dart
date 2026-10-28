import 'dart:math';

import 'package:flutter/material.dart';

import '../engine/actions.dart';
import '../engine/game.dart';
import '../engine/types.dart';
import 'cards.dart';
import 'dialogs.dart';
import 'game_controller.dart';
import 'palette.dart';
import 'panels.dart';
import 'pieces.dart';
import 'i18n.dart';

// Screens and pickers for Knights & Barbarians.

/// Alchemist: choose the red and the yellow die.
Future<(int, int)?> pickDice(BuildContext context) => showDialog<(int, int)>(
      context: context,
      builder: (_) => const _DicePicker(),
    );

class _DicePicker extends StatefulWidget {
  const _DicePicker();

  @override
  State<_DicePicker> createState() => _DicePickerState();
}

class _DicePickerState extends State<_DicePicker> {
  int red = 3, yellow = 4;

  Widget _row(String label, Color color, Color pips, int value, ValueChanged<int> onPick) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          SizedBox(width: 60, child: Text(label, style: const TextStyle(fontWeight: FontWeight.w800))),
          for (var d = 1; d <= 6; d++)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: GestureDetector(
                onTap: () => onPick(d),
                child: Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    border: Border.all(color: d == value ? Palette.ink : Colors.transparent, width: 2),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: DieFace(d, size: 30, color: color, pips: pips),
                ),
              ),
            ),
        ]),
      );

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(tr('Alchemist', 'Alkymist')),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('Pick what the dice show. The event die is still rolled.', 'Velg hva terningene viser. Hendelsesterningen blir fortsatt kastet.')),
          const SizedBox(height: 8),
          _row(tr('Red', 'Rød'), Palette.redDie, Colors.white, red, (d) => setState(() => red = d)),
          _row(tr('Yellow', 'Gul'), Palette.yellowDie, Palette.ink, yellow, (d) => setState(() => yellow = d)),
          const SizedBox(height: 6),
          Text(tr('Total ${red + yellow}', 'Sum ${red + yellow}'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel', 'Avbryt'))),
          FilledButton(onPressed: () => Navigator.pop(context, (red, yellow)), child: Text(tr('Roll', 'Kast'))),
        ],
      );
}

/// Picks one player from [players].
Future<int?> pickPlayer(BuildContext context, GameController c,
        {required String title, required String subtitle, required List<int> players, String Function(int)? detail}) =>
    showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(subtitle),
          const SizedBox(height: 10),
          if (players.isEmpty) Text(tr('Nobody fits.', 'Ingen passer.'), style: TextStyle(color: Palette.inkSoft)),
          for (final p in players)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                tileColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                leading: PlayerAvatar(c.nameOf(p), c.colorOf(p)),
                title: Text(c.nameOf(p), style: const TextStyle(fontWeight: FontWeight.w800)),
                subtitle: detail == null ? null : Text(detail(p)),
                onTap: () => Navigator.pop(context, p),
              ),
            ),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel', 'Avbryt')))],
      ),
    );

/// Commercial Harbor: which resource to hand each player.
Future<Map<int, Resource>?> pickHarborOffers(BuildContext context, GameController c) =>
    showDialog<Map<int, Resource>>(context: context, builder: (_) => _HarborPicker(c));

class _HarborPicker extends StatefulWidget {
  final GameController c;
  const _HarborPicker(this.c);

  @override
  State<_HarborPicker> createState() => _HarborPickerState();
}

class _HarborPickerState extends State<_HarborPicker> {
  final offers = <int, Resource>{};

  @override
  Widget build(BuildContext context) {
    final g = widget.c.game;
    final me = g.currentPlayer;
    final hand = g.players[me].hand;
    final targets = [for (final o in g.players) if (o.id != me && o.hand.commodityTotal > 0) o.id];
    final used = ResourceSet();
    for (final r in offers.values) {
      used[r]++;
    }
    return AlertDialog(
      title: Text(tr('Commercial Harbor', 'Handelshavn')),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('Give each player a resource. They must give you a commodity of their choice back.', 'Gi hver spiller en råvare. De må gi deg en handelsvare de velger selv tilbake.')),
          if (targets.isEmpty)
            Padding(
              padding: EdgeInsets.only(top: 10),
              child: Text(tr('Nobody has any commodities.', 'Ingen har handelsvarer.'), style: TextStyle(color: Palette.inkSoft)),
            ),
          for (final o in targets) ...[
            const SizedBox(height: 10),
            Row(children: [
              PlayerAvatar(widget.c.nameOf(o), widget.c.colorOf(o), size: 34),
              const SizedBox(width: 8),
              Text(widget.c.nameOf(o), style: const TextStyle(fontWeight: FontWeight.w800)),
            ]),
            const SizedBox(height: 4),
            Wrap(spacing: 6, children: [
              for (final r in Resource.basics)
                Opacity(
                  opacity: offers[o] == r ? 1 : 0.6,
                  child: ResourceCard(
                    r,
                    width: 34,
                    dimmed: hand[r] - used[r] <= 0 && offers[o] != r,
                    count: offers[o] == r ? 1 : null,
                    onTap: () => setState(() {
                      if (offers[o] == r) {
                        offers.remove(o);
                      } else if (hand[r] - used[r] > 0) {
                        offers[o] = r;
                      }
                    }),
                  ),
                ),
            ]),
          ],
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel', 'Avbryt'))),
        FilledButton(
          onPressed: offers.isEmpty ? null : () => Navigator.pop(context, Map.of(offers)),
          child: Text(tr('Trade', 'Bytt')),
        ),
      ],
    );
  }
}

/// Master Merchant: a richer player, and 2 cards from their hand.
Future<(int, List<Resource>)?> pickMasterMerchant(BuildContext context, GameController c) async {
  final g = c.game;
  final me = g.currentPlayer;
  final rich = [for (final o in g.richerPlayers(me)) if (g.players[o].hand.isNotEmpty) o];
  final victim = await pickPlayer(context, c,
      title: tr('Master Merchant', 'Mesterkjøpmann'),
      subtitle: tr('Look at the hand of a player with more points', 'Se på hånden til en spiller med flere poeng'),
      players: rich,
      detail: (p) => tr('${g.victoryPoints(p)} points, ${g.players[p].hand.total} cards', '${g.victoryPoints(p)} poeng, ${g.players[p].hand.total} kort'));
  if (victim == null || !context.mounted) return null;
  final hand = g.players[victim].hand;
  final need = hand.total < 2 ? hand.total : 2;
  final picked = await showDialog<ResourceSet>(
    context: context,
    builder: (_) => _TakeCards(
      title: tr("${c.nameOf(victim)}'s hand", "Hånden til ${c.nameOf(victim)}"),
      subtitle: tr("Take $need card${need == 1 ? '' : 's'}", 'Ta $need kort'),
      from: hand,
      count: need,
      types: g.cardTypes,
    ),
  );
  if (picked == null) return null;
  return (victim, [for (final MapEntry(key: r, value: n) in picked.entries) for (var i = 0; i < n; i++) r]);
}

class _TakeCards extends StatefulWidget {
  final String title, subtitle;
  final ResourceSet from;
  final int count;
  final List<Resource> types;
  const _TakeCards({required this.title, required this.subtitle, required this.from, required this.count, required this.types});

  @override
  State<_TakeCards> createState() => _TakeCardsState();
}

class _TakeCardsState extends State<_TakeCards> {
  var picked = ResourceSet();

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(widget.subtitle),
          const SizedBox(height: 12),
          ResourceSetEditor(
            value: picked,
            limits: widget.from,
            types: widget.types,
            onChanged: (v) => setState(() => picked = v.total <= widget.count ? v : picked),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel', 'Avbryt'))),
          FilledButton(
            onPressed: picked.total == widget.count ? () => Navigator.pop(context, picked) : null,
            child: Text(tr('Take ${picked.total} / ${widget.count}', 'Ta ${picked.total} / ${widget.count}')),
          ),
        ],
      );
}

/// Spy: a player, and one of their progress cards.
Future<(int, ProgressCard)?> pickSpy(BuildContext context, GameController c) async {
  final g = c.game;
  final me = g.currentPlayer;
  final victim = await pickPlayer(context, c,
      title: tr('Spy', 'Spion'),
      subtitle: tr("Look at a player's progress cards", "Se på fremskrittskortene til en spiller"),
      players: [for (final o in g.players) if (o.id != me && g.ck!.hands[o.id].isNotEmpty) o.id],
      detail: (p) => tr('${g.ck!.hands[p].length} progress cards', '${g.ck!.hands[p].length} fremskrittskort'));
  if (victim == null || !context.mounted) return null;
  final card = await showDialog<ProgressCard>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(tr("${c.nameOf(victim)}'s progress cards", "Fremskrittskortene til ${c.nameOf(victim)}")),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(tr('Take one', 'Ta ett')),
        const SizedBox(height: 12),
        Wrap(spacing: 10, runSpacing: 10, children: [
          for (final card in g.ck!.hands[victim].toSet())
            Column(mainAxisSize: MainAxisSize.min, children: [
              ProgressTile(card: card, width: 48, onTap: () => Navigator.pop(context, card)),
              const SizedBox(height: 4),
              Text(progressName(card), style: const TextStyle(fontSize: 11)),
            ]),
        ]),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel', 'Avbryt')))],
    ),
  );
  return card == null ? null : (victim, card);
}

/// The three improvement tracks, and buying the next level.
Future<void> showImprovements(BuildContext context, GameController c) =>
    showDialog(context: context, builder: (_) => AnimatedBuilder(animation: c, builder: (context, _) => _Improvements(c)));

class _Improvements extends StatelessWidget {
  final GameController c;
  const _Improvements(this.c);

  @override
  Widget build(BuildContext context) {
    final g = c.game;
    final viewer = c.viewer;
    final ck = g.ck!;
    return AlertDialog(
      title: Text(tr('City improvements', 'Byforbedringer')),
      contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
                tr('Pay commodities to raise a track. Each level lets you draw progress cards on more rolls of the red die when its city gate comes up. The first to level 4 gets a metropolis (+2 points).', 'Betal handelsvarer for å gå opp et nivå. Hvert nivå lar deg trekke fremskrittskort på flere kast med den røde terningen når byporten i den fargen kommer. Den første til nivå 4 får en storby (+2 poeng).'),
                style: TextStyle(fontSize: 12.5, color: Palette.inkSoft)),
            for (final t in Track.values) _track(context, g, ck, viewer, t),
          ]),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Close', 'Lukk')))],
    );
  }

  Widget _track(BuildContext context, Game g, KnightsState ck, int viewer, Track t) {
    final level = ck.level(viewer, t);
    final color = Palette.track(t);
    final metro = ck.metropolis[t];
    final holder = metro == null ? null : g.vertexOwner[metro];
    final mine = c.controls(g.currentPlayer) && g.currentPlayer == viewer;
    final cost = g.improvementCost(viewer, t);
    final can = mine && g.canImprove(viewer, t);
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(GameIcons.track(t), color: color),
          const SizedBox(width: 6),
          Text(trackName(t), style: TextStyle(fontWeight: FontWeight.w900, color: Palette.darker(color, 0.2))),
          const SizedBox(width: 6),
          MiniResource(t.commodity, size: 14),
          const Spacer(),
          if (holder != null)
            Tooltip(
              message: tr('Metropolis: ${c.nameOf(holder)}', 'Storby: ${c.nameOf(holder)}'),
              child: Row(children: [
                const Icon(Icons.castle, size: 18, color: Palette.gold),
                const SizedBox(width: 2),
                PlayerAvatar(c.nameOf(holder), c.colorOf(holder), size: 26),
              ]),
            ),
        ]),
        const SizedBox(height: 6),
        Row(children: [
          for (var l = 1; l <= Rules.maxImprovement; l++)
            Expanded(
              child: Tooltip(
                message: tr('${improvementName(t, l)}: $l ${resourceName(t.commodity).toLowerCase()}', '${improvementName(t, l)}: $l ${resourceName(t.commodity).toLowerCase()}'),
                child: Container(
                  height: 26,
                  margin: const EdgeInsets.only(right: 3),
                  decoration: BoxDecoration(
                    color: l <= level ? color : Colors.white,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Palette.darker(color, 0.2)),
                  ),
                  alignment: Alignment.center,
                  child: Text('$l',
                      style: TextStyle(
                          fontWeight: FontWeight.w900, color: l <= level ? Palette.onColor(color) : Palette.inkSoft)),
                ),
              ),
            ),
        ]),
        const SizedBox(height: 4),
        Text(
          level == 0
              ? tr('Not started. ${trackPerk(t)}', 'Ikke startet. ${trackPerk(t)}')
              : tr("${improvementName(t, level)}. Draw on red ${level + 1 >= 6 ? 'any number' : '1-${level + 1}'}. ${trackPerk(t)}", "${improvementName(t, level)}. Trekk på rød ${level + 1 >= 6 ? 'alle tall' : '1-${level + 1}'}. ${trackPerk(t)}"),
          style: const TextStyle(fontSize: 12, color: Palette.inkSoft),
        ),
        if (level < Rules.maxImprovement && mine)
          Align(
            alignment: Alignment.centerRight,
            child: Opacity(
              opacity: can ? 1 : 0.5,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: color, foregroundColor: Palette.onColor(color)),
                onPressed: () => can ? c.act(viewer, ImproveCity(t)) : c.explainImprove(t),
                icon: const Icon(Icons.arrow_upward),
                label: Text('${improvementName(t, level + 1)} ($cost)'),
              ),
            ),
          ),
      ]),
    );
  }
}

/// A shared win over the barbarians: pick a deck.
class PickDeckOverlay extends StatelessWidget {
  final GameController c;
  const PickDeckOverlay(this.c, {super.key});

  @override
  Widget build(BuildContext context) {
    final p = c.chooser!;
    return OverlayCard(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.shield, color: Palette.gold, size: 40),
        Text(tr('${c.nameOf(p)}, you helped hold off the barbarians!', '${c.nameOf(p)}, du hjalp til med å stoppe barbarene!'),
            textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(tr('Draw a progress card from the deck of your choice.', 'Trekk et fremskrittskort fra bunken du vil.'), style: TextStyle(color: Palette.inkSoft)),
        const SizedBox(height: 14),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (final t in Track.values)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Column(children: [
                GestureDetector(
                  onTap: () => c.act(p, PickProgressDeck(t)),
                  child: ProgressBack(t, width: 52, count: c.game.ck!.decks[t]!.length),
                ),
                const SizedBox(height: 4),
                Text(trackName(t), style: const TextStyle(fontWeight: FontWeight.w700)),
              ]),
            ),
        ]),
      ]),
    );
  }
}

/// Over the progress card limit: put one back.
class ProgressDiscardOverlay extends StatelessWidget {
  final GameController c;
  const ProgressDiscardOverlay(this.c, {super.key});

  @override
  Widget build(BuildContext context) {
    final p = c.chooser!;
    final hand = c.game.ck!.hands[p];
    return OverlayCard(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(tr('${c.nameOf(p)}, you may hold ${Rules.progressHandLimit} progress cards', '${c.nameOf(p)}, du kan ha ${Rules.progressHandLimit} fremskrittskort'),
            textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(tr('Tap one to put back under its deck.', 'Trykk på ett for å legge det under bunken sin.'), style: TextStyle(color: Palette.inkSoft)),
        const SizedBox(height: 14),
        Wrap(spacing: 10, runSpacing: 10, alignment: WrapAlignment.center, children: [
          for (final card in hand.toSet())
            Column(mainAxisSize: MainAxisSize.min, children: [
              ProgressTile(card: card, width: 48, onTap: () => c.act(p, DiscardProgress(card))),
              const SizedBox(height: 4),
              SizedBox(
                width: 70,
                child: Text(progressName(card), textAlign: TextAlign.center, style: const TextStyle(fontSize: 11)),
              ),
            ]),
        ]),
      ]),
    );
  }
}

/// Wedding or Commercial Harbor: hand over cards.
class GiveCardsOverlay extends StatefulWidget {
  final GameController c;
  const GiveCardsOverlay(this.c, {super.key});

  @override
  State<GiveCardsOverlay> createState() => _GiveCardsOverlayState();
}

class _GiveCardsOverlayState extends State<GiveCardsOverlay> {
  var picked = ResourceSet();
  int? forPlayer;

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final g = c.game;
    final p = c.chooser!;
    if (forPlayer != p) {
      forPlayer = p;
      picked = ResourceSet();
    }
    final req = g.giveRequest(p)!;
    final need = g.giveCount(p);
    return OverlayCard(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(tr("${c.nameOf(p)}, give ${c.nameOf(req.to)} $need ${req.commoditiesOnly ? 'commodit${need == 1 ? 'y' : 'ies'}' : 'card${need == 1 ? '' : 's'}'}", "${c.nameOf(p)}, gi ${c.nameOf(req.to)} $need ${req.commoditiesOnly ? (need == 1 ? 'handelsvare' : 'handelsvarer') : 'kort'}"),
            textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(req.commoditiesOnly ? tr('Commercial Harbor: you got a resource, give a commodity back.', 'Handelshavn: du fikk en råvare, gi en handelsvare tilbake.') : tr('A Wedding: a gift for the bride and groom.', 'Et bryllup: en gave til brudeparet.'),
            style: const TextStyle(color: Palette.inkSoft)),
        const SizedBox(height: 14),
        ResourceSetEditor(
          value: picked,
          limits: g.players[p].hand,
          types: req.commoditiesOnly ? Resource.commodities : g.cardTypes,
          onChanged: (v) => setState(() => picked = v.total <= need ? v : picked),
        ),
        const SizedBox(height: 14),
        FilledButton(
          onPressed: picked.total == need ? () => c.act(p, GiveCards(picked)) : null,
          child: Text(tr('Give ${picked.total} / $need', 'Gi ${picked.total} / $need')),
        ),
      ]),
    );
  }
}

/// The barbarian ship's progress towards the island.
class BarbarianTrack extends StatelessWidget {
  final Game game;
  final double size;
  const BarbarianTrack(this.game, {super.key, this.size = 14});

  @override
  Widget build(BuildContext context) {
    final ck = game.ck!;
    var cities = 0;
    for (final b in game.vertexBuilding) {
      if (b == Building.city) cities++;
    }
    final defense = [for (var p = 0; p < game.playerCount; p++) game.knightStrength(p)].fold(0, (a, b) => a + b);
    return Tooltip(
      message: tr('Barbarians: ${Rules.barbarianDistance - ck.barbarians} steps away. They are as strong as all cities ($cities); active knights: $defense.', 'Barbarer: ${Rules.barbarianDistance - ck.barbarians} steg unna. De er like sterke som alle byene ($cities); aktive riddere: $defense.'),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 0; i <= Rules.barbarianDistance; i++)
          Container(
            width: size,
            height: size,
            margin: const EdgeInsets.only(right: 2),
            decoration: BoxDecoration(
              color: i == Rules.barbarianDistance ? Palette.sand : const Color(0xFF7FB3E6),
              shape: i == Rules.barbarianDistance ? BoxShape.rectangle : BoxShape.circle,
            ),
            child: i == ck.barbarians ? Icon(GameIcons.barbarianShip, size: size * 0.85, color: Palette.barbarian) : null,
          ),
        const SizedBox(width: 6),
        Icon(Icons.location_city, size: size, color: Palette.inkSoft),
        Text('$cities', style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(width: 4),
        Icon(Icons.shield, size: size, color: Palette.inkSoft),
        Text('$defense', style: TextStyle(fontWeight: FontWeight.w800, color: defense >= cities ? Palette.accent : Palette.tokenRed)),
      ]),
    );
  }
}

/// The barbarian ship sailing across the sea towards the island, drawn over
/// the board. It glides one station closer every time the event die shows
/// the ship, bobs on the waves, and sails home after an attack.
class BarbarianVoyage extends StatefulWidget {
  final Game game;
  const BarbarianVoyage(this.game, {super.key});

  @override
  State<BarbarianVoyage> createState() => _BarbarianVoyageState();
}

class _BarbarianVoyageState extends State<BarbarianVoyage> with SingleTickerProviderStateMixin {
  late final AnimationController _waves =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))..repeat();

  @override
  void dispose() {
    _waves.dispose();
    super.dispose();
  }

  static const _step = 30.0;
  static const _shipSize = 34.0;

  @override
  Widget build(BuildContext context) {
    final g = widget.game;
    final ck = g.ck!;
    const stations = Rules.barbarianDistance;
    var cities = 0;
    for (final b in g.vertexBuilding) {
      if (b == Building.city) cities++;
    }
    final defense = [for (var p = 0; p < g.playerCount; p++) g.knightStrength(p)].fold(0, (a, b) => a + b);
    final away = stations - ck.barbarians;
    final danger = away <= 2;
    const width = _step * stations + 40;

    return Tooltip(
      message: tr(
          'The barbarians are $away step${away == 1 ? '' : 's'} away. When they land, all cities ($cities) fight all active knights ($defense).',
          'Barbarene er $away steg unna. Når de går i land, kjemper alle byene ($cities) mot alle aktive riddere ($defense).'),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(16),
          border: danger ? Border.all(color: Palette.tokenRed, width: 2) : null,
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            width: width,
            height: 44,
            child: AnimatedBuilder(
              animation: _waves,
              builder: (context, _) => TweenAnimationBuilder<double>(
                tween: Tween(end: ck.barbarians.toDouble()),
                duration: const Duration(milliseconds: 1100),
                curve: Curves.easeInOutCubic,
                builder: (context, pos, _) {
                  final t = _waves.value * 2 * pi;
                  return Stack(clipBehavior: Clip.none, children: [
                    // The sea lane: one buoy per station.
                    for (var i = 0; i < stations; i++)
                      Positioned(
                        left: 8 + i * _step,
                        top: 24 + sin(t + i) * 1.5,
                        child: Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: i < ck.barbarians ? Palette.tokenRed.withValues(alpha: 0.8) : Colors.white70,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                    // The island they are heading for.
                    Positioned(
                      left: _step * stations - 4,
                      top: 6,
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: Palette.sand,
                          shape: BoxShape.circle,
                          border: Border.all(color: danger ? Palette.tokenRed : Colors.white, width: 2),
                        ),
                        child: const Icon(Icons.castle, size: 20, color: Palette.ink),
                      ),
                    ),
                    // The ship itself, rocking on the waves.
                    Positioned(
                      left: pos * _step - 4,
                      top: 4 + sin(t) * 2.5,
                      child: Transform.rotate(
                        angle: sin(t) * 0.08,
                        child: CustomPaint(
                          size: const Size(_shipSize, _shipSize),
                          painter: _BarbarianShipPainter(),
                        ),
                      ),
                    ),
                  ]);
                },
              ),
            ),
          ),
          const SizedBox(width: 8),
          Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.location_city, size: 15, color: Colors.white),
              Text(' $cities', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
            ]),
            Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.shield, size: 15, color: defense >= cities ? const Color(0xFF9CCC65) : const Color(0xFFFF8A80)),
              Text(' $defense',
                  style: TextStyle(
                      color: defense >= cities ? const Color(0xFF9CCC65) : const Color(0xFFFF8A80),
                      fontWeight: FontWeight.w900)),
            ]),
          ]),
        ]),
      ),
    );
  }
}

/// A dark longship with a red striped sail, seen from the side.
class _BarbarianShipPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final hull = Path()
      ..moveTo(w * 0.02, h * 0.62)
      ..quadraticBezierTo(w * 0.5, h * 0.98, w * 0.98, h * 0.62)
      ..lineTo(w * 0.86, h * 0.62)
      ..quadraticBezierTo(w * 0.5, h * 0.8, w * 0.14, h * 0.62)
      ..close();
    final hullBody = Path()
      ..moveTo(w * 0.1, h * 0.6)
      ..lineTo(w * 0.9, h * 0.6)
      ..quadraticBezierTo(w * 0.75, h * 0.88, w * 0.5, h * 0.88)
      ..quadraticBezierTo(w * 0.25, h * 0.88, w * 0.1, h * 0.6)
      ..close();
    canvas.drawShadow(hullBody, Colors.black, 3, false);
    canvas.drawPath(hullBody, Paint()..color = Palette.barbarian);
    canvas.drawPath(hull, Paint()..color = const Color(0xFF3E2723));
    // Shields along the side.
    for (var i = 0; i < 4; i++) {
      canvas.drawCircle(Offset(w * (0.25 + i * 0.17), h * 0.68), w * 0.05, Paint()..color = const Color(0xFFFFB300));
    }
    // Mast and sail.
    canvas.drawLine(Offset(w * 0.5, h * 0.62), Offset(w * 0.5, h * 0.06),
        Paint()
          ..color = const Color(0xFF3E2723)
          ..strokeWidth = w * 0.05);
    final sail = Rect.fromLTRB(w * 0.24, h * 0.1, w * 0.76, h * 0.5);
    canvas.drawRect(sail, Paint()..color = const Color(0xFFC62828));
    for (var i = 1; i < 4; i++) {
      final x = sail.left + sail.width * i / 4;
      canvas.drawLine(Offset(x, sail.top), Offset(x, sail.bottom),
          Paint()
            ..color = Colors.white70
            ..strokeWidth = w * 0.03);
    }
    canvas.drawRect(
        sail,
        Paint()
          ..color = const Color(0xFF3E2723)
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 0.03);
    // Dragon head at the bow.
    canvas.drawCircle(Offset(w * 0.95, h * 0.5), w * 0.06, Paint()..color = const Color(0xFF3E2723));
  }

  @override
  bool shouldRepaint(_BarbarianShipPainter old) => false;
}
