import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'golden_valley_ui.dart';
import 'package:flutter/services.dart';

import '../engine/actions.dart';
import '../engine/game.dart';
import '../engine/types.dart';
import 'cards.dart';
import 'dialogs.dart';
import 'game_controller.dart';
import 'knights_ui.dart';
import 'scenario_ui.dart';
import 'palette.dart';
import 'pieces.dart';
import 'i18n.dart';
import 'sounds.dart';

/// The build buttons in a column at the side of the board (layouts with the
/// buttons on the right or left), scrolling if there are many.
class ToolColumn extends StatelessWidget {
  final GameController controller;
  const ToolColumn({super.key, required this.controller});

  @override
  Widget build(BuildContext context) => Container(
        width: 64,
        margin: const EdgeInsets.symmetric(vertical: 6),
        decoration: BoxDecoration(
          color: Palette.panel.withValues(alpha: 0.94),
          borderRadius: BorderRadius.circular(14),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6, offset: Offset(0, 2))],
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Center(child: _Actions(controller, part: _Part.rest)),
        ),
      );
}

/// The build buttons in a row (docked at the top or bottom), scrolling
/// sideways if there are many.
class ToolRow extends StatelessWidget {
  final GameController controller;

  /// A faint, see-through bar: the map shows through, the buttons stay solid.
  final bool seeThrough;
  const ToolRow({super.key, required this.controller, this.seeThrough = false});

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        decoration: BoxDecoration(
          color: Palette.panel.withValues(alpha: seeThrough ? 0.22 : 0.94),
          borderRadius: BorderRadius.circular(14),
          boxShadow: seeThrough ? null : const [BoxShadow(color: Colors.black26, blurRadius: 6, offset: Offset(0, 2))],
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.all(6),
          child: _Actions(controller, part: _Part.rest),
        ),
      );
}

/// The bottom bar: your cards on the left, actions and dice on the right.
class HandBar extends StatelessWidget {
  final GameController controller;
  final bool stacked;

  /// Small screens (a Galaxy Z Flip's outer screen): cards over one row of
  /// buttons that scrolls sideways, with less padding.
  final bool compact;

  /// The build buttons are in a column at the side ([ToolColumn]): only the
  /// main button (Roll, End turn) stays here, beside the cards.
  final bool sideTools;

  /// A faint, see-through bar: the map shows through, the cards stay solid.
  final bool seeThrough;

  /// A button beside the main one (Roll, End turn): switch games.
  final Widget? beside;

  /// Small buttons for the row above the cards (chat, emoji), with only the
  /// main button here ([sideTools]).
  final List<Widget> topRow;
  const HandBar(
      {super.key,
      required this.controller,
      this.stacked = false,
      this.compact = false,
      this.sideTools = false,
      this.seeThrough = false,
      this.beside,
      this.topRow = const []});

  @override
  Widget build(BuildContext context) {
    final hand = _Hand(controller);
    final Widget main = sideTools ? _Actions(controller, part: _Part.main, compact: true) : _Actions(controller);
    final extra = beside;
    // With only the main button here (the build buttons are elsewhere, or
    // tucked away): a development card button beside it, so buying one
    // doesn't need the build buttons.
    final dev = sideTools && !controller.game.isKnights ? DevCardButton(controller: controller, size: 38) : null;
    // Beside the main button when only that is here; with the whole row of
    // buttons, beside the cards instead (no room next to the buttons).
    final actions = !sideTools || (extra == null && dev == null)
        ? main
        : Row(mainAxisSize: MainAxisSize.min, children: [
            if (dev != null) ...[dev, const SizedBox(width: 8)],
            if (extra != null) ...[extra, const SizedBox(width: 8)],
            main,
          ]);
    final Widget cards = extra == null || sideTools || compact ? hand : Row(children: [Expanded(child: hand), const SizedBox(width: 8), extra]);
    return Container(
      decoration: BoxDecoration(
        color: seeThrough ? Palette.panel.withValues(alpha: 0.22) : Palette.panel,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
        boxShadow: seeThrough ? null : const [BoxShadow(color: Colors.black38, blurRadius: 8, offset: Offset(0, -2))],
      ),
      padding: compact ? const EdgeInsets.fromLTRB(6, 4, 6, 4) : const EdgeInsets.fromLTRB(10, 12, 10, 8),
      child: SafeArea(
        top: false,
        child: sideTools
            // The buttons in a thin row above the cards, the cards below
            // with the whole width.
            ? Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                // Pieces left on the left, the buttons on the right; both
                // shrink a little on narrow screens so every button shows.
                Row(children: [
                  Flexible(flex: 2, child: PiecesLeft(controller: controller)),
                  const SizedBox(width: 6),
                  Flexible(
                    flex: 5,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          for (final w in topRow) ...[w, const SizedBox(width: 6)],
                          _ActionButton(
                            key: const ValueKey('bar-undo'),
                            size: 38,
                            tooltip: tr('Undo your last move', 'Angre siste trekk'),
                            enabled: controller.canUndo,
                            onTap: controller.undo,
                            onBlocked: controller.explainUndo,
                            child: const Icon(Icons.undo, size: 20, color: Palette.ink),
                          ),
                          const SizedBox(width: 6),
                          if (dev != null) ...[dev, const SizedBox(width: 6)],
                          if (extra != null) ...[extra, const SizedBox(width: 6)],
                          main,
                        ]),
                      ),
                    ),
                  ),
                ]),
                const SizedBox(height: 6),
                hand,
              ])
            : compact
            ? Column(mainAxisSize: MainAxisSize.min, children: [
                hand,
                const SizedBox(height: 4),
                Row(children: [
                  Expanded(
                    child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: _Actions(controller, part: _Part.rest)),
                  ),
                  const SizedBox(width: 6),
                  if (extra != null) ...[extra, const SizedBox(width: 6)],
                  _Actions(controller, part: _Part.main),
                ]),
              ])
            : stacked
            ? Column(mainAxisSize: MainAxisSize.min, children: [cards, const SizedBox(height: 10), actions])
            : Row(children: [Expanded(child: cards), const SizedBox(width: 10), actions]),
      ),
    );
  }
}

class _Hand extends StatelessWidget {
  final GameController c;
  const _Hand(this.c);

  @override
  Widget build(BuildContext context) {
    if (c.needsHandoff) {
      return SizedBox(
        height: 62,
        child: Center(child: Text(tr('Cards hidden', 'Kortene er skjult'), style: TextStyle(color: Palette.inkSoft))),
      );
    }
    final g = c.game;
    final viewer = c.viewer;
    final pl = g.players[viewer];
    // Cards still flying here from the board aren't in the hand yet; each
    // pile gives a little bounce when a card lands on it.
    final hand = c.shownHand(viewer);
    final cards = <Widget>[
      for (final r in Resource.values)
        if (hand[r] > 0)
          TweenAnimationBuilder<double>(
            key: ValueKey('${r.name}-${hand[r]}'),
            tween: Tween(begin: 1.3, end: 1),
            duration: const Duration(milliseconds: 450),
            curve: Curves.elasticOut,
            builder: (context, scale, child) => Transform.scale(scale: scale, child: child),
            child: _PressCard(
              onTap: () => quickBankTrade(context, c, r),
              child: ResourceCard(r, count: hand[r]),
            ),
          ),
    ];
    final devCounts = <DevCard, (int, int)>{};
    for (final d in pl.devCards) {
      final (a, b) = devCounts[d] ?? (0, 0);
      devCounts[d] = (a + 1, b);
    }
    for (final d in pl.newDevCards) {
      final (a, b) = devCounts[d] ?? (0, 0);
      devCounts[d] = (a, b + 1);
    }
    final devTiles = <Widget>[
      for (final MapEntry(key: card, value: (playable, fresh)) in devCounts.entries)
        DevCardTile(
          icon: GameIcons.devCard(card),
          label: tr("${devCardName(card)}: ${devCardHelp(card)}${fresh > 0 && playable == 0 ? ' (bought this turn)' : ''}", "${devCardName(card)}: ${devCardHelp(card)}${fresh > 0 && playable == 0 ? ' (kjøpt denne turen)' : ''}"),
          count: playable + fresh,
          isNew: playable == 0,
          enabled: card == DevCard.victoryPoint || g.canPlayDevCard(viewer, card),
          onTap: () => card == DevCard.victoryPoint ? c.explainDevCard(card) : playDevCard(context, c, card),
          onBlocked: () => c.explainDevCard(card),
        ),
    ];

    final ck = g.ck;
    if (ck != null) {
      final counts = <ProgressCard, int>{};
      for (final card in ck.hands[viewer]) {
        counts[card] = (counts[card] ?? 0) + 1;
      }
      for (final MapEntry(key: card, value: n) in counts.entries) {
        devTiles.add(ProgressTile(
          card: card,
          count: n,
          enabled: g.canPlayProgress(viewer, card),
          onTap: () => playProgress(context, c, card),
          onBlocked: () => c.explainProgress(card),
        ));
      }
    }

    // With nothing in hand the bar stays slim, leaving room for the board.
    return AnimatedSize(
      duration: const Duration(milliseconds: 250),
      alignment: Alignment.bottomCenter,
      child: SizedBox(
      height: cards.isEmpty && devTiles.isEmpty ? 28 : 66,
      child: Row(children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.only(top: 6, right: 6),
            child: Row(children: [
              if (cards.isEmpty && devTiles.isEmpty)
                Text(tr('No cards yet', 'Ingen kort ennå'), style: TextStyle(color: Palette.inkSoft, fontSize: 13)),
              for (final w in cards) Padding(padding: const EdgeInsets.only(right: 8), child: w),
              if (cards.isNotEmpty && devTiles.isNotEmpty) const SizedBox(width: 8),
              for (final w in devTiles) Padding(padding: const EdgeInsets.only(right: 8), child: w),
            ]),
          ),
        ),
      ]),
      ),
    );
  }
}

/// A card in your hand that dips when pressed. [onTap] returns false when
/// it can't be used, and the card then gives a little shake.
class _PressCard extends StatefulWidget {
  final bool Function() onTap;
  final Widget child;
  const _PressCard({required this.onTap, required this.child});

  @override
  State<_PressCard> createState() => _PressCardState();
}

class _PressCardState extends State<_PressCard> with SingleTickerProviderStateMixin {
  bool _down = false;
  late final AnimationController _shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));

  @override
  void dispose() {
    _shake.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _down = true),
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) {
          setState(() => _down = false);
          if (!widget.onTap()) _shake.forward(from: 0);
        },
        child: AnimatedBuilder(
          animation: _shake,
          builder: (context, child) => Transform.translate(
            offset: Offset(sin(_shake.value * pi * 6) * 6 * (1 - _shake.value), 0),
            child: child,
          ),
          child: AnimatedScale(
            scale: _down ? 0.88 : 1,
            duration: const Duration(milliseconds: 110),
            child: AnimatedSlide(
              offset: _down ? const Offset(0, 0.08) : Offset.zero,
              duration: const Duration(milliseconds: 110),
              child: widget.child,
            ),
          ),
        ),
      );
}

/// Tapping a card in your hand: trade a full lot of it with the bank (4, or
/// 3 or 2 with a harbor) for one card you pick. Returns false (and says why)
/// when that can't be done right now.
bool quickBankTrade(BuildContext context, GameController c, Resource r) {
  final g = c.game;
  final p = c.viewer;
  final title = tr("Can't trade with the bank", 'Kan ikke bytte med banken');
  if (!c.myTurn || g.currentPlayer != p) {
    c.showInfo(tr('On your turn, tap a card to trade it with the bank.', 'På din tur kan du trykke på et kort for å bytte det med banken.'));
    return false;
  }
  if (g.phase != Phase.main) {
    c.explainTrade();
    return false;
  }
  if (g.tradeOffer != null) {
    c.explain(title, tr('Finish or cancel the trade offer first.', 'Gjør ferdig eller avbryt byttetilbudet først.'));
    return false;
  }
  final ratio = g.tradeRatios(p)[r]!;
  final have = g.players[p].hand[r];
  if (have < ratio) {
    c.explain(
        title,
        tr('The bank takes $ratio ${resourceName(r)} for 1 card of your choice. You have $have.',
            'Banken tar $ratio ${resourceName(r)} for 1 kort du velger. Du har $have.'));
    return false;
  }
  showModalBottomSheet(
    context: context,
    backgroundColor: Palette.panel,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    builder: (_) => _QuickBankSheet(c: c, give: r, ratio: ratio),
  );
  return true;
}

class _QuickBankSheet extends StatefulWidget {
  final GameController c;
  final Resource give;
  final int ratio;
  const _QuickBankSheet({required this.c, required this.give, required this.ratio});

  @override
  State<_QuickBankSheet> createState() => _QuickBankSheetState();
}

class _QuickBankSheetState extends State<_QuickBankSheet> with SingleTickerProviderStateMixin {
  late final AnimationController _in = AnimationController(vsync: this, duration: const Duration(milliseconds: 700))..forward();

  @override
  void dispose() {
    _in.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final g = c.game;
    final r = widget.give;
    final n = widget.ratio;
    final options = [for (final t in g.cardTypes) if (t != r) t];
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(tr('Trade with the bank', 'Bytt med banken'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
          const SizedBox(height: 12),
          // The cards you give fan out one by one, then point at the bank.
          AnimatedBuilder(
            animation: _in,
            builder: (context, _) => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              SizedBox(
                width: 46.0 + 22 * (n - 1),
                height: 70,
                child: Stack(clipBehavior: Clip.none, children: [
                  for (var i = 0; i < n; i++)
                    Builder(builder: (_) {
                      final k = ((_in.value - i * 0.12) / 0.5).clamp(0.0, 1.0);
                      final pop = Curves.easeOutBack.transform(k);
                      return Positioned(
                        left: 22.0 * i * pop,
                        top: 6 + (1 - pop) * 30,
                        child: Opacity(
                          opacity: k,
                          child: Transform.rotate(angle: (i - (n - 1) / 2) * 0.12 * pop, child: ResourceCard(r, width: 42)),
                        ),
                      );
                    }),
                ]),
              ),
              const SizedBox(width: 10),
              Opacity(
                opacity: ((_in.value - 0.5) / 0.3).clamp(0.0, 1.0),
                child: Transform.translate(
                  offset: Offset(-12 * (1 - ((_in.value - 0.5) / 0.5).clamp(0.0, 1.0)), 0),
                  child: const Icon(Icons.arrow_forward_rounded, size: 34, color: Palette.inkSoft),
                ),
              ),
              const SizedBox(width: 6),
              Opacity(
                opacity: ((_in.value - 0.6) / 0.4).clamp(0.0, 1.0),
                child: const Icon(Icons.account_balance, size: 34, color: Palette.oceanBottom),
              ),
            ]),
          ),
          const SizedBox(height: 6),
          Text(tr('You give $n ${resourceName(r)}. Pick the card you want:', 'Du gir $n ${resourceName(r)}. Velg kortet du vil ha:'),
              textAlign: TextAlign.center, style: const TextStyle(color: Palette.inkSoft)),
          const SizedBox(height: 12),
          Wrap(alignment: WrapAlignment.center, spacing: 12, runSpacing: 10, children: [
            for (final o in options)
              _PressCard(
                onTap: () {
                  if (g.bank[o] == 0) return false;
                  final error = c.act(c.viewer, BankTrade(ResourceSet.single(r, n), ResourceSet.single(o)));
                  if (error == null) Navigator.of(context).pop();
                  return error == null;
                },
                child: ResourceCard(o, width: 52, count: g.bank[o], dimmed: g.bank[o] == 0),
              ),
          ]),
          const SizedBox(height: 8),
          TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Cancel', 'Avbryt'))),
        ]),
      ),
    );
  }
}

Future<void> playDevCard(BuildContext context, GameController c, DevCard card) async {
  final p = c.game.currentPlayer;
  switch (card) {
    case DevCard.knight:
      c.act(p, const PlayKnight());
    case DevCard.roadBuilding:
      c.act(p, const PlayRoadBuilding());
    case DevCard.yearOfPlenty:
      final picked = await pickResources(context, title: tr('Bountiful Harvest', 'Rik høst'), subtitle: tr('Take 2 cards from the bank', 'Ta 2 kort fra banken'), count: 2);
      if (picked != null) c.act(p, PlayYearOfPlenty(picked[0], picked[1]));
    case DevCard.monopoly:
      final picked = await pickResources(context, title: tr('Hoard', 'Hamstring'), subtitle: tr('Take every card of one type', 'Ta alle kort av én type'), count: 1);
      if (picked != null) c.act(p, PlayMonopoly(picked[0]));
    case DevCard.victoryPoint:
      break;
  }
}

/// Plays a progress card, asking for whatever the card needs first.
Future<void> playProgress(BuildContext context, GameController c, ProgressCard card) async {
  final g = c.game;
  final p = g.currentPlayer;
  switch (card) {
    case ProgressCard.alchemist:
      final dice = await pickDice(context);
      if (dice != null) c.act(p, PlayProgress(card, targets: [dice.$1, dice.$2]));
    case ProgressCard.engineer ||
          ProgressCard.medicine ||
          ProgressCard.smith ||
          ProgressCard.intrigue ||
          ProgressCard.inventor ||
          ProgressCard.merchant ||
          ProgressCard.bishop ||
          ProgressCard.diplomat:
      c.pickForProgress(card);
    case ProgressCard.merchantFleet:
      final r = await pickResources(context,
          title: tr('Cargo Fleet', 'Lasteflåte'), subtitle: tr('Trade this kind of card 2:1 with the bank this turn', 'Bytt denne korttypen 2:1 med banken denne turen'), count: 1, types: Resource.values);
      if (r != null) c.act(p, PlayProgress(card, resources: r));
    case ProgressCard.resourceMonopoly:
      final r = await pickResources(context, title: tr('Requisition', 'Rekvirering'), subtitle: tr('Everyone gives you 2 of this', 'Alle gir deg 2 av denne'), count: 1);
      if (r != null) c.act(p, PlayProgress(card, resources: r));
    case ProgressCard.tradeMonopoly:
      final r = await pickResources(context,
          title: tr('Market Squeeze', 'Markedspress'), subtitle: tr('Everyone gives you 1 of this', 'Alle gir deg 1 av denne'), count: 1, types: Resource.commodities);
      if (r != null) c.act(p, PlayProgress(card, resources: r));
    case ProgressCard.commercialHarbor:
      final offers = await pickHarborOffers(context, c);
      if (offers != null && offers.isNotEmpty) {
        c.act(p, PlayProgress(card, targets: offers.keys.toList(), resources: offers.values.toList()));
      }
    case ProgressCard.masterMerchant:
      final picked = await pickMasterMerchant(context, c);
      if (picked != null) c.act(p, PlayProgress(card, targets: [picked.$1], resources: picked.$2));
    case ProgressCard.spy:
      final picked = await pickSpy(context, c);
      if (picked != null) c.act(p, PlayProgress(card, targets: [picked.$1, picked.$2.index]));
    case ProgressCard.deserter:
      final victim = await pickPlayer(context, c,
          title: tr('Turncoat', 'Overløper'),
          subtitle: tr('Who loses a knight to you?', 'Hvem mister en ridder til deg?'),
          players: {for (final k in g.ck!.knights.values) if (k.owner != p) k.owner}.toList()..sort());
      if (victim != null) c.act(p, PlayProgress(card, targets: [victim]));
    default:
      c.act(p, PlayProgress(card));
  }
}

/// Which buttons: all of them, all but the main one (Roll, End turn), or
/// only the main one.
enum _Part { all, rest, main }

class _Actions extends StatelessWidget {
  final GameController c;
  final _Part part;
  /// The main button as a square icon (End turn, Roll), for the row above
  /// the cards.
  final bool compact;
  const _Actions(this.c, {this.part = _Part.all, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final g = c.game;
    final p = g.currentPlayer;
    final color = c.colorOf(p);
    final pl = g.players[p];
    final myTurn = c.myTurn;
    final inMain = myTurn && g.phase == Phase.main;
    // 5-6 players: building (but not trading) between turns.
    final bonus = myTurn && g.phase == Phase.specialBuild;
    final canBuildNow = inMain || bonus;

    Widget build(BuildMode mode, PieceKind kind, int left) => _ActionButton(
          tooltip: tr('${kind.name[0].toUpperCase()}${kind.name.substring(1)}: ${_costText(Costs.of(kind))}', "${const {PieceKind.road: 'Vei', PieceKind.settlement: 'Hus', PieceKind.city: 'By'}[kind] ?? kind.name}: ${_costText(Costs.of(kind))}"),
          selected: c.mode == mode,
          enabled: canBuildNow && c.canBuild(kind),
          onTap: () => c.setMode(mode),
          onBlocked: () => c.explainBuild(kind),
          badge: left,
          child: PieceIcon(kind, color, size: 26),
        );

    final rollPhase = myTurn && g.phase == Phase.roll;

    final Widget main = g.phase == Phase.specialBuild
        ?         _BigButton(
          label: tr('Done', 'Ferdig'),
          iconOnly: compact,
          icon: Icons.check,
          color: const Color(0xFF3F51B5),
          onTap: bonus ? () => c.act(p, const EndTurn()) : null,
          onBlocked: () => c.explain(tr('Not your bonus build', 'Ikke din byggerunde'), tr("It's ${c.nameOf(p)}'s turn to build. Wait for yours.", "Det er ${c.nameOf(p)} sin tur til å bygge. Vent på din.")),
        )
      : (g.phase == Phase.roll || !g.hasRolled && !g.isSetup && g.phase != Phase.main)
        ?         _RollNudge(
          key: ValueKey('roll-${g.turn}-$p'),
          active: rollPhase,
          // Just the glowing, bouncing Roll button: no text box as well.
          onNudge: () {},
          child: _BigButton(
            label: tr('Roll', 'Kast'),
            iconOnly: compact,
            icon: Icons.casino,
            color: Palette.accent,
            onTap: rollPhase ? () => c.act(p, const RollDice()) : null,
            onBlocked: c.explainRoll,
          ),
        )
      : _RollNudge(
          // Lights up and pulses once there's nothing more you can build or
          // buy; otherwise after two minutes it lights up and wiggles too.
          key: ValueKey('end-${g.turn}-$p-${inMain && _doneAll(c)}'),
          active: inMain && g.tradeOffer == null,
          wait: _doneAll(c) ? Duration.zero : const Duration(minutes: 2),
          quiet: _doneAll(c),
          onNudge: () {},
          child: _BigButton(
            label: tr('End turn', 'Avslutt tur'),
            iconOnly: compact,
            icon: Icons.skip_next,
            color: const Color(0xFF3F51B5),
            onTap: inMain ? () => c.act(p, const EndTurn()) : null,
            onBlocked: c.explainEndTurn,
          ),
        );
    if (part == _Part.main) return main;
    return Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
      _ActionButton(
        tooltip: tr('Trade', 'Bytt'),
        enabled: inMain && g.tradeOffer == null && pl.hand.isNotEmpty,
        onTap: () => showTradeDialog(context, c),
        onBlocked: c.explainTrade,
        child: const Icon(Icons.swap_horiz, size: 26, color: Palette.ink),
      ),
      build(BuildMode.road, PieceKind.road, pl.roadsLeft),
      build(BuildMode.settlement, PieceKind.settlement, pl.settlementsLeft),
      build(BuildMode.city, PieceKind.city, pl.citiesLeft),
      if (g.isSeafarers) ...[
        _ActionButton(
          tooltip: tr('Ship: ${_costText(Costs.ship)}', 'Skip: ${_costText(Costs.ship)}'),
          selected: c.mode == BuildMode.ship,
          // Also a free choice when placing a starting piece or with Road Crew.
          enabled: canBuildNow
              ? c.canBuild(PieceKind.ship)
              : myTurn &&
                  (g.phase == Phase.setupRoad || g.phase == Phase.roadBuilding) &&
                  pl.shipsLeft > 0 &&
                  g.legalShipSpots(p).isNotEmpty,
          onTap: () => c.setMode(BuildMode.ship),
          onBlocked: () => myTurn && (g.phase == Phase.setupRoad || g.phase == Phase.roadBuilding)
              ? c.explain(tr("Can't place a ship", "Kan ikke sette ut et skip"), tr('There is no free sea edge to put one on here.', 'Det er ingen ledig havkant å sette et skip på her.'))
              : c.explainBuild(PieceKind.ship),
          badge: pl.shipsLeft,
          child: PieceIcon(PieceKind.ship, color, size: 26),
        ),
        _ActionButton(
          tooltip: tr('Move a ship (once per turn)', 'Flytt et skip (én gang per tur)'),
          selected: c.mode == BuildMode.moveShip,
          enabled: inMain && g.canMoveShip(p),
          onTap: () => c.setMode(BuildMode.moveShip),
          onBlocked: c.explainMoveShip,
          child: const Icon(GameIcons.moveShip, size: 24, color: Palette.oceanBottom),
        ),
      ],
      if (g.isKnights) ..._knightButtons(context, canBuildNow, inMain, color),
      if (g.isDuo)
        _ActionButton(
          tooltip: tr('Trade tokens: ${g.tradeTokens[c.viewer]}', 'Byttemerker: ${g.tradeTokens[c.viewer]}'),
          enabled: inMain,
          onTap: () => showTokenDialog(context, c),
          onBlocked: () => c.explain(tr('Trade tokens', 'Byttemerker'), g.tokenBlockedReason(p) ?? tr('Use them on your turn.', 'Bruk dem på din tur.')),
          badge: g.tradeTokens[c.viewer],
          child: const Icon(Icons.token, size: 24, color: Palette.accent),
        ),
      if (g.isBarbarianAttack)
        _ActionButton(
          tooltip: tr('Knight: 1 wool, 1 grain, 1 ore (${g.knightsLeft(p)} left, ${g.prisoners[c.viewer]} prisoners)', 'Ridder: 1 ull, 1 korn, 1 malm (${g.knightsLeft(p)} igjen, ${g.prisoners[c.viewer]} fanger)'),
          selected: c.mode == BuildMode.guard,
          enabled: canBuildNow && g.canHireGuard(p),
          onTap: () => c.setMode(BuildMode.guard),
          onBlocked: () => c.explain(tr("Can't hire a knight", 'Kan ikke leie ridder'),
              tr('A knight costs 1 wool, 1 grain and 1 ore and stands on one of your roads, one per road. You have 6.', 'En ridder koster 1 ull, 1 korn og 1 malm og står på en av veiene dine, én per vei. Du har 6.')),
          badge: g.knightsLeft(p),
          child: const Icon(Icons.shield, size: 24, color: Palette.oceanBottom),
        ),
      if (g.isExplorers)
        _ActionButton(
          tooltip: tr('Attack a pirate lair: 1 wool, 1 ore', 'Angrip et piratrede: 1 ull, 1 malm'),
          selected: c.mode == BuildMode.lair,
          enabled: inMain && g.lairBlockedReason(p) == null,
          onTap: () => c.setMode(BuildMode.lair),
          onBlocked: () => c.explain(tr("Can't attack a lair", 'Kan ikke angripe et rede'),
              g.lairBlockedReason(p) ?? tr('Use it on your turn.', 'Bruk det på din tur.')),
          badge: g.lairsTaken[c.viewer],
          child: const Icon(Icons.dangerous, size: 24, color: Palette.oceanBottom),
        ),
      if (g.isRivers) ...[
        _ActionButton(
          tooltip: tr('Bridge: 2 brick, 1 wood (earns 3 coins, ${g.bridgesLeft(p)} left)', 'Bro: 2 murstein, 1 skog (gir 3 mynter, ${g.bridgesLeft(p)} igjen)'),
          selected: c.mode == BuildMode.bridge,
          enabled: canBuildNow && g.canBuildBridge(p),
          onTap: () => c.setMode(BuildMode.bridge),
          onBlocked: () => c.explain(tr("Can't build a bridge", 'Kan ikke bygge bro'),
              tr('A bridge costs 2 brick and 1 wood, crosses a river where it meets your roads or houses, and you have 3.', 'En bro koster 2 murstein og 1 skog, går over en elv der den møter veiene eller husene dine, og du har 3.')),
          badge: g.bridgesLeft(p),
          child: const Icon(Icons.water, size: 24, color: Palette.oceanBottom),
        ),
        _ActionButton(
          tooltip: tr('Gold coins: ${g.coins[c.viewer]}. 2 coins buy any resource, twice a turn.', 'Gullmynter: ${g.coins[c.viewer]}. 2 mynter kjøper en valgfri råvare, to ganger per tur.'),
          enabled: inMain && g.coinBuyBlockedReason(p) == null,
          onTap: () async {
            final picked = await pickResources(context,
                title: tr('Buy with gold', 'Kjøp med gull'),
                subtitle: tr('2 coins for one resource of your choice.', '2 mynter for én valgfri råvare.'),
                count: 1);
            if (picked != null && picked.isNotEmpty) c.act(p, BuyWithCoins(picked.first));
          },
          onBlocked: () => c.explain(tr("Can't buy with gold", 'Kan ikke kjøpe med gull'), g.coinBuyBlockedReason(p) ?? ''),
          badge: g.coins[c.viewer],
          child: const Icon(Icons.paid, size: 24, color: Palette.gold),
        ),
      ],
      if (g.isFishermen)
        _ActionButton(
          tooltip: tr("Fish: ${g.fishCount(c.viewer)}${g.bootHolder == c.viewer ? ' (you have the old boot)' : ''}", "Fisk: ${g.fishCount(c.viewer)}${g.bootHolder == c.viewer ? ' (du har den gamle støvelen)' : ''}"),
          enabled: true,
          onTap: () => showFishDialog(context, c),
          badge: g.fishCount(c.viewer),
          child: Icon(g.bootHolder == c.viewer ? Icons.hiking : Icons.phishing, size: 24, color: Palette.oceanBottom),
        ),
      if (!g.isKnights)
      _ActionButton(
        tooltip: tr('Development card: ${_costText(Costs.devCard)}', 'Utviklingskort: ${_costText(Costs.devCard)}'),
        enabled: canBuildNow && g.canBuyDevCard(p),
        onTap: () => c.act(p, const BuyDevCard()),
        onBlocked: c.explainDevCardBuy,
        badge: g.devDeck.length,
        child: const Icon(GameIcons.dev, size: 24, color: Palette.devCard),
      ),
      _ActionButton(
        tooltip: tr('Undo your last move', 'Angre siste trekk'),
        enabled: c.canUndo,
        onTap: c.undo,
        onBlocked: c.explainUndo,
        child: const Icon(Icons.undo, size: 24, color: Palette.ink),
      ),
      if (part != _Part.rest) ...[const SizedBox(width: 4), main],
    ]);
  }

  List<Widget> _knightButtons(BuildContext context, bool canBuildNow, bool inMain, Color color) {
    final g = c.game;
    final p = g.currentPlayer;
    final hand = g.players[p].hand;
    Widget knightMode(BuildMode mode, String tip, bool enabled, Widget child, VoidCallback blocked, {int? badge}) =>
        _ActionButton(
          tooltip: tip,
          selected: c.mode == mode,
          enabled: enabled,
          onTap: () => c.setMode(mode),
          onBlocked: blocked,
          badge: badge,
          child: child,
        );
    final free = Rules.knightsPerLevel - g.knightCount(p, 1);
    return [
      knightMode(BuildMode.knight, tr('Knight: ${_costText(Costs.knight)}', 'Ridder: ${_costText(Costs.knight)}'), canBuildNow && c.canBuild(PieceKind.knight),
          PieceIcon(PieceKind.knight, color, size: 26), () => c.explainBuild(PieceKind.knight),
          badge: free),
      knightMode(
          BuildMode.activateKnight,
          tr('Activate a knight: 1 grain', 'Aktiver en ridder: 1 strå'),
          canBuildNow && hand.covers(Costs.activateKnight) && g.activatableKnights(p).isNotEmpty,
          const Icon(Icons.flash_on, size: 24, color: Palette.gold),
          () => c.explainKnight(BuildMode.activateKnight)),
      knightMode(
          BuildMode.promoteKnight,
          tr('Promote a knight: ${_costText(Costs.promoteKnight)}', 'Forfrem en ridder: ${_costText(Costs.promoteKnight)}'),
          canBuildNow && hand.covers(Costs.promoteKnight) && g.promotableKnights(p).isNotEmpty,
          const Icon(Icons.keyboard_double_arrow_up, size: 24, color: Palette.ink),
          () => c.explainKnight(BuildMode.promoteKnight)),
      knightMode(BuildMode.knightAction, tr('Move a knight, chase off a knight or chase the robber', 'Flytt en ridder, jag bort en ridder eller jag røveren'),
          inMain && g.actingKnights(p).isNotEmpty, const Icon(Icons.open_with, size: 24, color: Palette.ink),
          () => c.explainKnight(BuildMode.knightAction)),
      knightMode(BuildMode.wall, tr('City wall: ${_costText(Costs.cityWall)} (keeps 2 more cards on a 7)', 'Bymur: ${_costText(Costs.cityWall)} (behold 2 kort til når noen kaster 7)'),
          canBuildNow && c.canBuild(PieceKind.cityWall), PieceIcon(PieceKind.cityWall, color, size: 26),
          () => c.explainBuild(PieceKind.cityWall),
          badge: Rules.maxCityWalls - g.wallCount(p)),
      _ActionButton(
        tooltip: tr('City improvements', 'Byforbedringer'),
        enabled: true,
        onTap: () => showImprovements(context, c),
        child: const Icon(GameIcons.improve, size: 24, color: Palette.ink),
      ),
    ];
  }

  /// Nothing left to build or buy with the cards in hand.
  static bool _doneAll(GameController c) =>
      !c.canBuild(PieceKind.road) &&
      !c.canBuild(PieceKind.settlement) &&
      !c.canBuild(PieceKind.city) &&
      !(c.game.isSeafarers && c.canBuild(PieceKind.ship)) &&
      !(c.game.ck == null && c.game.canBuyDevCard(c.game.currentPlayer));

  static String _costText(ResourceSet s) => s.entries.map((e) => '${e.value} ${resourceName(e.key)}').join(', ');
}

/// Buy a development card, in one tap (beside the main button).
class DevCardButton extends StatelessWidget {
  final GameController controller;
  final double size;
  const DevCardButton({super.key, required this.controller, this.size = 46});

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final g = c.game;
    final p = g.currentPlayer;
    final canBuildNow = c.myTurn && (g.phase == Phase.main || g.phase == Phase.specialBuild);
    return _ActionButton(
      key: const ValueKey('buy-dev-card'),
      tooltip: tr('Buy a development card: ${_Actions._costText(Costs.devCard)}', 'Kjøp et utviklingskort: ${_Actions._costText(Costs.devCard)}'),
      enabled: canBuildNow && g.canBuyDevCard(p),
      onTap: () => c.act(p, const BuyDevCard()),
      onBlocked: c.explainDevCardBuy,
      badge: g.devDeck.length,
      size: size,
      child: Icon(GameIcons.dev, size: size * 0.52, color: Palette.devCard),
    );
  }
}

/// How many houses, cities, roads (and ships) the player on this phone has
/// left, as little pieces in their color with a number.
class PiecesLeft extends StatelessWidget {
  final GameController controller;
  const PiecesLeft({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final g = c.game;
    final me = c.viewer;
    if (me < 0 || me >= g.playerCount) return const SizedBox.shrink();
    final pl = g.players[me];
    final color = c.colorOf(me);
    Widget chip(PieceKind kind, int left, String what) => Tooltip(
          message: tr('$left $what left', '$left $what igjen'),
          child: Container(
            margin: const EdgeInsets.only(right: 5),
            padding: const EdgeInsets.fromLTRB(5, 2, 8, 2),
            // None left: the whole chip turns red, so it's seen at once.
            decoration: BoxDecoration(
              color: left == 0 ? const Color(0xFFFCE3E1) : Palette.panel,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: left == 0 ? Palette.tokenRed : Palette.panelBorder, width: left == 0 ? 2 : 1),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Opacity(opacity: left == 0 ? 0.45 : 1, child: PieceIcon(kind, color, size: 20)),
              const SizedBox(width: 3),
              Text('$left',
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14, color: left == 0 ? Palette.tokenRed : Palette.ink)),
            ]),
          ),
        );
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        chip(PieceKind.settlement, pl.settlementsLeft, tr('houses', 'hus')),
        chip(PieceKind.city, pl.citiesLeft, tr('cities', 'byer')),
        chip(PieceKind.road, pl.roadsLeft, tr('roads', 'veier')),
        if (g.isSeafarers) chip(PieceKind.ship, pl.shipsLeft, tr('ships', 'skip')),
      ]),
    );
  }
}

/// A small square button for the row above the cards (chat, emoji).
class BarButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final Color color;
  final int badge;
  const BarButton({super.key, required this.icon, required this.tooltip, required this.onTap, this.color = Palette.ink, this.badge = 0});

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: Material(
          color: GoldenValleyUi.enabled(context) ? GoldenValleyUi.lanternTeal : Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: GoldenValleyUi.enabled(context) ? BorderSide.none : const BorderSide(color: Palette.panelBorder)),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: onTap,
            child: SizedBox(
              width: 38,
              height: 38,
              child: GoldenValleyUi.texture(context, Center(
                child: Badge(isLabelVisible: badge > 0, label: Text('$badge'),
                    child: Icon(icon, size: 20, color: GoldenValleyUi.enabled(context) ? GoldenValleyUi.parchment : color)),
              ), 10, solid: true),
            ),
          ),
        ),
      );
}

class _ActionButton extends StatelessWidget {
  final Widget child;
  final String tooltip;
  final bool enabled;
  final bool selected;
  final int? badge;
  final VoidCallback onTap;

  /// Tapped while greyed out: explains why it can't be used.
  final VoidCallback? onBlocked;
  final double size;
  const _ActionButton({
    super.key,
    this.size = 46,
    required this.child,
    required this.tooltip,
    required this.enabled,
    required this.onTap,
    this.onBlocked,
    this.selected = false,
    this.badge,
  });

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: Opacity(
          opacity: enabled ? 1 : 0.4,
          child: Material(
            color: GoldenValleyUi.enabled(context)
                ? (selected ? GoldenValleyUi.activeIvory : GoldenValleyUi.buttonIvory)
                : (selected ? const Color(0xFFFFE9A8) : Colors.white),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: GoldenValleyUi.enabled(context) ? BorderSide.none : BorderSide(
                color: selected ? Palette.gold : Palette.panelBorder,
                width: selected ? 2.5 : 1,
              ),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: enabled ? onTap : onBlocked,
              child: SizedBox(
                width: size,
                height: size,
                child: GoldenValleyUi.texture(context, Stack(children: [
                  Center(child: child),
                  if (badge != null)
                    Positioned(
                      right: 3,
                      bottom: 2,
                      child: Text('$badge',
                          style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Palette.inkSoft)),
                    ),
                ]), 10, selected: selected),
              ),
            ),
          ),
        ),
      );
}

/// Wraps the Roll button: if it's your turn and you haven't rolled after
/// 5 seconds, it starts to wiggle and glow, the phone buzzes and a chime
/// plays, and again every 15 seconds until you roll.
class _RollNudge extends StatefulWidget {
  final bool active;
  final VoidCallback onNudge;
  final Widget child;

  /// How long before it starts; and [quiet]: no sound or buzz.
  final Duration wait;
  final bool quiet;
  const _RollNudge(
      {super.key, required this.active, required this.onNudge, required this.child, this.wait = const Duration(seconds: 5), this.quiet = false});

  @override
  State<_RollNudge> createState() => _RollNudgeState();
}

class _RollNudgeState extends State<_RollNudge> with SingleTickerProviderStateMixin {
  static const _again = Duration(seconds: 15);
  late final AnimationController _shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  Timer? _timer;
  bool _nudging = false;

  @override
  void initState() {
    super.initState();
    _arm();
  }

  @override
  void didUpdateWidget(_RollNudge old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) _arm();
  }

  void _arm() {
    _timer?.cancel();
    _timer = null;
    if (!widget.active) {
      _nudging = false;
      _shake.stop();
      _shake.value = 0;
      return;
    }
    _timer = Timer(widget.wait, _nudge);
  }

  void _nudge() {
    if (!mounted || !widget.active) return;
    setState(() => _nudging = true);
    _shake.repeat();
    if (!widget.quiet) {
      Sounds.instance.play(Sfx.yourTurn);
      HapticFeedback.heavyImpact().catchError((_) {});
    }
    widget.onNudge();
    _timer = Timer(_again, _nudge);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _shake.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_nudging) return widget.child;
    return AnimatedBuilder(
      animation: _shake,
      child: widget.child,
      builder: (context, child) {
        final t = _shake.value;
        // A quick wiggle at the start of each beat, then a soft pulse.
        // Quiet: only the glow (lit up, not moving).
        final wiggle = widget.quiet ? 0.0 : (t < 0.35 ? sin(t / 0.35 * pi * 4) * 0.08 * (1 - t / 0.35) : 0.0);
        final pulse = widget.quiet ? 1.0 : 1 + 0.07 * sin(t * pi * 2).abs();
        return Transform.rotate(
          angle: wiggle,
          child: Transform.scale(
            scale: pulse,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(color: Palette.gold.withValues(alpha: 0.5 + 0.4 * sin(t * pi * 2).abs()), blurRadius: 18, spreadRadius: 3),
                ],
              ),
              child: child,
            ),
          ),
        );
      },
    );
  }
}

class _BigButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;

  /// Tapped while greyed out: explains why it can't be used.
  final VoidCallback? onBlocked;

  /// Just the icon, in a square (the label as a tooltip).
  final bool iconOnly;
  const _BigButton({required this.label, required this.icon, required this.color, this.onTap, this.onBlocked, this.iconOnly = false});

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final painted = GoldenValleyUi.enabled(context);
    if (iconOnly) {
      return Tooltip(
        message: label,
        child: Opacity(
          opacity: enabled ? 1 : 0.45,
          child: Material(
            color: painted ? GoldenValleyUi.actionTone(color) : color,
            borderRadius: painted ? null : BorderRadius.circular(10),
            shape: painted ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ) : null,
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: onTap ?? onBlocked,
              child: SizedBox(width: 46, height: 38, child: GoldenValleyUi.texture(
                context, Icon(icon, color: Colors.white, size: 24), 10)),
            ),
          ),
        ),
      );
    }
    return SizedBox(
      height: 46,
      child: Opacity(
        opacity: enabled ? 1 : 0.45,
        child: FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: painted ? Colors.transparent : color,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            padding: const EdgeInsets.symmetric(horizontal: 14),
          ),
          // Still tappable when not available, to say why.
          onPressed: onTap ?? onBlocked,
          icon: Icon(icon),
          label: Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
        ),
      ),
    );
  }
}


/// Duel: what trade tokens can do this turn.
Future<void> showTokenDialog(BuildContext context, GameController c) => showDialog(
      context: context,
      builder: (context) => AnimatedBuilder(
        animation: c,
        builder: (context, _) {
          final g = c.game;
          final p = c.game.currentPlayer;
          final cost = g.tokenCost(p);
          final blocked = g.tokenBlockedReason(p);
          final n = g.forcedTradeSize(p);
          return AlertDialog(
            title: Text(tr('Trade tokens: ${g.tradeTokens[p]}', 'Byttemerker: ${g.tradeTokens[p]}')),
            content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                tr('One token action a turn. It costs $cost token${cost == 1 ? '' : 's'} now (1 while you are not ahead, 2 when you are).',
                    'Én handling per tur. Den koster $cost merke${cost == 1 ? '' : 'r'} nå (1 når du ikke leder, 2 når du leder).'),
                style: const TextStyle(color: Palette.inkSoft),
              ),
              const SizedBox(height: 10),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.swap_horiz, color: Palette.accent),
                title: Text(tr('Forced trade', 'Tvunget bytte')),
                subtitle: Text(tr('Take $n random card${n == 1 ? '' : 's'} from ${c.nameOf(g.opponentOf(p))}, give back $n of your choice.',
                    'Ta $n tilfeldig${n == 1 ? '' : 'e'} kort fra ${c.nameOf(g.opponentOf(p))}, gi tilbake $n du velger.')),
                enabled: blocked == null && n > 0,
                onTap: () async {
                  final give = await pickResources(context,
                      title: tr('Cards to give', 'Kort å gi'),
                      subtitle: tr('Pick $n from your hand.', 'Velg $n fra hånden din.'),
                      count: n,
                      types: [for (final r in Resource.values) if (g.players[p].hand[r] > 0) r]);
                  if (give == null) return;
                  final set = ResourceSet();
                  for (final r in give) {
                    set[r]++;
                  }
                  if (c.act(p, ForcedTrade(set)) == null && context.mounted) Navigator.of(context).pop();
                },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.local_police, color: Palette.ink),
                title: Text(tr('Send the robber to the desert', 'Send røveren til ørkenen')),
                enabled: blocked == null,
                onTap: () {
                  if (c.act(p, const RobberToDesert()) == null) Navigator.of(context).pop();
                },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.shield, color: Palette.inkSoft),
                title: Text(tr('Turn in a played soldier: +2 tokens', 'Lever inn en spilt soldat: +2 merker')),
                subtitle: Text(tr('Once a turn. You have ${g.players[p].knightsPlayed} played.', 'Én gang per tur. Du har ${g.players[p].knightsPlayed} spilt.')),
                enabled: g.phase == Phase.main && !g.tokensReplenished && g.players[p].knightsPlayed > 0,
                onTap: () => c.act(p, const ReplenishTokens()),
              ),
              if (blocked != null) Text(blocked, style: const TextStyle(color: Palette.tokenRed, fontSize: 12.5)),
            ]),
            actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Close', 'Lukk')))],
          );
        },
      ),
    );
