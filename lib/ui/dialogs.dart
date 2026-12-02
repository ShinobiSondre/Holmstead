import 'dart:math';

import 'package:flutter/material.dart';

import '../engine/actions.dart';
import '../engine/events.dart';
import '../engine/game.dart';
import '../engine/types.dart';
import 'cards.dart';
import 'fx_layer.dart';
import 'game_controller.dart';
import 'knights_ui.dart';
import 'palette.dart';
import 'lobby_widgets.dart';
import 'panels.dart';
import 'pieces.dart';
import 'recap.dart';
import 'stats.dart';
import 'i18n.dart';
import 'golden_valley_ui.dart';

/// A resource card with - and + under it.
class ResourceStepper extends StatelessWidget {
  final Resource resource;
  final int value;
  final int max;
  final String? caption;

  /// How many cards a tap on the card itself adds, e.g. 4 for a 4:1 bank
  /// trade. The - and + buttons always move one card at a time.
  final int lot;
  final ValueChanged<int> onChanged;
  const ResourceStepper({
    super.key,
    required this.resource,
    required this.value,
    required this.max,
    required this.onChanged,
    this.caption,
    this.lot = 1,
  });

  /// Where a tap on the card goes: up to the next whole lot if the hand has
  /// enough, otherwise one more card.
  int? get _tapValue {
    final nextLot = (value ~/ lot + 1) * lot;
    if (nextLot <= max) return nextLot;
    return value < max ? value + 1 : null;
  }

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        ResourceCard(resource,
            width: 40,
            count: value > 0 ? value : null,
            dimmed: max == 0,
            onTap: _tapValue == null ? null : () => onChanged(_tapValue!)),
        if (caption != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(caption!, style: const TextStyle(fontSize: 10, color: Palette.inkSoft, fontWeight: FontWeight.w700)),
          ),
        Row(mainAxisSize: MainAxisSize.min, children: [
          _tinyButton(Icons.remove, value > 0 ? () => onChanged(value - 1) : null),
          _tinyButton(Icons.add, value < max ? () => onChanged(value + 1) : null),
        ]),
      ]);

  Widget _tinyButton(IconData icon, VoidCallback? onTap) => SizedBox(
        width: 24,
        height: 26,
        child: IconButton(padding: EdgeInsets.zero, iconSize: 16, onPressed: onTap, icon: Icon(icon)),
      );
}

class ResourceSetEditor extends StatelessWidget {
  final ResourceSet value;
  final ResourceSet? limits;
  final Map<Resource, String>? captions;

  /// Cards added per tap on each resource card (see [ResourceStepper.lot]).
  final Map<Resource, int>? lots;

  /// Which kinds of cards to show: commodities only in Strongholds.
  final List<Resource> types;
  final ValueChanged<ResourceSet> onChanged;
  const ResourceSetEditor(
      {super.key,
      required this.value,
      required this.onChanged,
      this.limits,
      this.captions,
      this.lots,
      this.types = Resource.basics});

  @override
  Widget build(BuildContext context) => Wrap(spacing: 6, runSpacing: 6, children: [
        for (final r in types)
          ResourceStepper(
            resource: r,
            value: value[r],
            max: limits?[r] ?? 19,
            caption: captions?[r],
            lot: lots?[r] ?? 1,
            onChanged: (n) => onChanged(value.copy()..[r] = n),
          ),
      ]);
}

/// Trade screen in the style of the online game: pick what you give and what
/// you want, then trade with the bank or offer it to the other players.
Future<void> showTradeDialog(BuildContext context, GameController c) {
  return showDialog(
    context: context,
    builder: (context) => _TradeDialog(c),
  );
}

class _TradeDialog extends StatefulWidget {
  final GameController c;
  const _TradeDialog(this.c);

  @override
  State<_TradeDialog> createState() => _TradeDialogState();
}

class _TradeDialogState extends State<_TradeDialog> {
  var give = ResourceSet();
  var want = ResourceSet();

  @override
  Widget build(BuildContext context) {
    final g = widget.c.game;
    final p = g.currentPlayer;
    final hand = g.players[p].hand;
    final ratios = g.tradeRatios(p);
    final overlap = Resource.values.any((r) => give[r] > 0 && want[r] > 0);

    // Bank trade is valid when every given resource splits into whole lots.
    var lots = 0;
    var divisible = true;
    for (final r in Resource.values) {
      if (give[r] % ratios[r]! != 0) divisible = false;
      lots += give[r] ~/ ratios[r]!;
    }
    final bankOk =
        give.isNotEmpty && want.isNotEmpty && !overlap && divisible && lots == want.total && g.bank.covers(want);
    // Wanting cards but giving none asks everyone: "I need wheat".
    final offerOk = want.isNotEmpty && !overlap;
    final asking = give.isEmpty;

    return AlertDialog(
      title: Text(tr('Trade', 'Bytt')),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('You give', 'Du gir'), style: TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          ResourceSetEditor(
            value: give,
            limits: hand,
            captions: {for (final r in Resource.values) r: '${ratios[r]}:1'},
            // Tapping a card adds a whole bank lot at your ratio (4, 3 or 2).
            lots: ratios,
            types: g.cardTypes,
            onChanged: (v) => setState(() => give = v),
          ),
          const SizedBox(height: 14),
          Text(tr('You get', 'Du får'), style: TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          ResourceSetEditor(value: want, types: g.cardTypes, onChanged: (v) => setState(() => want = v)),
          const SizedBox(height: 10),
          Text(
            overlap
                ? tr("You can't trade a resource for itself.", "Du kan ikke bytte et kort mot det samme kortet.")
                : tr('Tap a card to add a full bank lot at the ratio under it (ports improve it). Use - and + for single cards.', 'Trykk på et kort for å legge til en hel bunke etter prisen under det (havner gjør det billigere). Bruk - og + for ett og ett kort.'),
            style: TextStyle(fontSize: 12, color: overlap ? Palette.tokenRed : Palette.inkSoft),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel', 'Avbryt'))),
        OutlinedButton.icon(
          onPressed: bankOk
              ? () {
                  if (widget.c.act(p, BankTrade(give, want)) == null) Navigator.pop(context);
                }
              : null,
          icon: const Icon(Icons.account_balance),
          label: Text(tr('Bank', 'Bank')),
        ),
        FilledButton.icon(
          onPressed: offerOk
              ? () {
                  if (widget.c.act(p, ProposeTrade(give, want)) == null) Navigator.pop(context);
                }
              : null,
          icon: Icon(asking ? Icons.campaign : Icons.groups),
          label: Text(asking ? tr('Ask everyone', 'Spør alle') : tr('Offer to players', 'Tilby spillerne')),
        ),
      ],
    );
  }
}

/// Lets the player pick [count] resources (repeats allowed). Returns null if cancelled.
Future<List<Resource>?> pickResources(BuildContext context,
    {required String title, required String subtitle, required int count, List<Resource> types = Resource.basics}) {
  return showDialog<List<Resource>>(
    context: context,
    builder: (context) => _ResourcePicker(title: title, subtitle: subtitle, count: count, types: types),
  );
}

class _ResourcePicker extends StatefulWidget {
  final String title, subtitle;
  final int count;
  final List<Resource> types;
  const _ResourcePicker({required this.title, required this.subtitle, required this.count, required this.types});

  @override
  State<_ResourcePicker> createState() => _ResourcePickerState();
}

class _ResourcePickerState extends State<_ResourcePicker> {
  final picked = <Resource>[];

  @override
  Widget build(BuildContext context) {
    final set = ResourceSet();
    for (final r in picked) {
      set[r]++;
    }
    return AlertDialog(
      title: Text(widget.title),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(widget.subtitle),
        const SizedBox(height: 14),
        Wrap(spacing: 10, runSpacing: 10, children: [
          for (final r in widget.types)
            ResourceCard(r,
                width: 44,
                count: set[r] > 0 ? set[r] : null,
                onTap: () => setState(() {
                      if (picked.length == widget.count) picked.removeAt(0);
                      picked.add(r);
                    })),
        ]),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel', 'Avbryt'))),
        FilledButton(
          onPressed: picked.length == widget.count ? () => Navigator.pop(context, picked) : null,
          child: Text(tr('Play', 'Spill')),
        ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// Overlays that appear automatically depending on the game phase.

class OverlayCard extends StatelessWidget {
  final Widget child;
  final bool dim;
  const OverlayCard({super.key, required this.child, this.dim = true});

  @override
  Widget build(BuildContext context) => Container(
        color: dim ? Colors.black54 : Colors.transparent,
        alignment: Alignment.center,
        padding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Material(
            color: Palette.panel,
            elevation: 12,
            borderRadius: BorderRadius.circular(16),
            child: Padding(padding: const EdgeInsets.all(20), child: SingleChildScrollView(child: child)),
          ),
        ),
      );
}

/// Shows everyone's starting roll and who won it, before the first
/// settlement. Each player's dice tumble and land in turn, then the winner
/// lights up.
class StartingRollOverlay extends StatefulWidget {
  final GameController c;
  final StartingRoll roll;
  const StartingRollOverlay(this.c, this.roll, {super.key});

  @override
  State<StartingRollOverlay> createState() => _StartingRollOverlayState();
}

class _StartingRollOverlayState extends State<StartingRollOverlay> with SingleTickerProviderStateMixin {
  static const _first = 700, _gap = 550;

  late final int _rows = widget.roll.rounds.fold(0, (n, r) => n + r.length);
  late final AnimationController _a = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: _first + _gap * _rows + 900),
  )..forward();

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  double get _ms => _a.value * _a.duration!.inMilliseconds;

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final roll = widget.roll;
    final first = roll.first;
    return AnimatedBuilder(
      animation: _a,
      builder: (context, _) {
        final ms = _ms;
        var row = 0;
        final allLanded = ms >= _first + _gap * _rows;
        final rows = <Widget>[];
        for (var i = 0; i < roll.rounds.length; i++) {
          if (i > 0) {
            rows.add(AnimatedOpacity(
              duration: const Duration(milliseconds: 200),
              opacity: ms >= _first + _gap * row - 200 ? 1 : 0,
              child: Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(tr('Tie! They roll again', 'Likt! De kaster igjen'),
                    style: const TextStyle(fontWeight: FontWeight.w800, color: Palette.tokenRed)),
              ),
            ));
          }
          rows.add(const SizedBox(height: 8));
          for (final MapEntry(key: p, value: d) in roll.rounds[i].entries) {
            final landAt = _first + _gap * row;
            row++;
            final started = ms >= landAt - 650;
            final landed = ms >= landAt;
            final winner = allLanded && p == first && i == roll.rounds.length - 1;
            rows.add(AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              margin: const EdgeInsets.symmetric(vertical: 2),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              decoration: BoxDecoration(
                color: winner ? Palette.gold.withValues(alpha: 0.45) : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(children: [
                PlayerAvatar(c.nameOf(p), c.colorOf(p), size: 40),
                const SizedBox(width: 8),
                Expanded(child: Text(c.nameOf(p), style: const TextStyle(fontWeight: FontWeight.w700))),
                if (started) ...[
                  RollingDie(d.$1, settleAfter: const Duration(milliseconds: 560), size: 28),
                  const SizedBox(width: 4),
                  RollingDie(d.$2, settleAfter: const Duration(milliseconds: 650), size: 28),
                ] else
                  const SizedBox(width: 60),
                SizedBox(
                  width: 34,
                  child: AnimatedScale(
                    duration: const Duration(milliseconds: 350),
                    curve: Curves.elasticOut,
                    scale: landed ? 1 : 0,
                    child: Text('${d.$1 + d.$2}',
                        textAlign: TextAlign.right, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                  ),
                ),
              ]),
            ));
          }
        }
        return OverlayCard(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(tr('Who goes first?', 'Hvem starter?'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
            const SizedBox(height: 4),
            Text(
                widget.roll.order.isNotEmpty && c.game.settings.rollOrder
                    ? tr('Everyone rolls the dice. Highest roll starts, then the next highest.', 'Alle kaster terningene. Høyest kast starter, så den nest høyeste.')
                    : tr('Everyone rolls the dice. Highest roll starts.', 'Alle kaster terningene. Høyest kast starter.'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Palette.inkSoft)),
            ...rows,
            const Divider(height: 24),
            AnimatedScale(
              duration: const Duration(milliseconds: 500),
              curve: Curves.elasticOut,
              scale: allLanded ? 1 : 0,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                const Icon(Icons.emoji_events, color: Palette.gold, size: 30),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(tr('${c.nameOf(first)} goes first!', '${c.nameOf(first)} starter!'),
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: readableColor(c.colorOf(first)))),
                ),
              ]),
            ),
            // The whole order, once the dice have landed.
            if (widget.roll.order.length > 2 && c.game.settings.rollOrder)
              AnimatedOpacity(
                duration: const Duration(milliseconds: 400),
                opacity: allLanded ? 1 : 0,
                child: Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    '${tr('Order', 'Rekkefølge')}: ${[for (final p in widget.roll.order) c.nameOf(p)].join(' → ')}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            const SizedBox(height: 14),
            FilledButton(onPressed: c.dismissStartingRoll, child: Text(tr("Let's go", "Kjør på"))),
          ]),
        );
      },
    );
  }
}

class HandoffOverlay extends StatelessWidget {
  final GameController c;
  const HandoffOverlay(this.c, {super.key});

  @override
  Widget build(BuildContext context) {
    final v = c.viewer;
    final painted = GoldenValleyUi.enabled(context);
    return Container(
      color: (painted ? GoldenValleyUi.lanternTeal : Palette.oceanBottom).withValues(alpha: 0.96),
      alignment: Alignment.center,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        PlayerAvatar(c.nameOf(v), c.colorOf(v), size: 88),
        const SizedBox(height: 16),
        Text(tr('Pass the device to ${c.nameOf(v)}', 'Gi telefonen til ${c.nameOf(v)}'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
        const SizedBox(height: 20),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: painted ? Colors.transparent : Colors.white,
            foregroundColor: painted ? GoldenValleyUi.parchment : Palette.ink),
          onPressed: c.reveal,
          icon: const Icon(Icons.visibility),
          label: Text(tr("I'm ${c.nameOf(v)}, show my cards", "Jeg er ${c.nameOf(v)}, vis kortene mine")),
        ),
        if (c.canUndo) ...[
          const SizedBox(height: 12),
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            onPressed: c.undo,
            icon: const Icon(Icons.undo),
            label: Text(tr('Wait, undo the last move', 'Vent, angre siste trekk')),
          ),
        ],
      ]),
    );
  }
}

class DiscardOverlay extends StatefulWidget {
  final GameController c;
  const DiscardOverlay(this.c, {super.key});

  @override
  State<DiscardOverlay> createState() => _DiscardOverlayState();
}

class _DiscardOverlayState extends State<DiscardOverlay> {
  var picked = ResourceSet();
  int? forPlayer;

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final p = c.viewer;
    if (forPlayer != p) {
      forPlayer = p;
      picked = ResourceSet();
    }
    final need = c.game.pendingDiscards[p] ?? 0;
    return OverlayCard(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(tr('${c.nameOf(p)}, discard $need cards', '${c.nameOf(p)}, kast $need kort'),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(
            c.game.isKnights && c.game.phase == Phase.discard && c.game.ck!.sabotage
                ? tr('A Saboteur strikes: you have as many points as them or more.', 'En sabotør slår til: du har like mange poeng som dem eller flere.')
                : tr('A 7 was rolled and you have more than ${c.game.discardLimit(p)} cards.', 'Noen kastet 7, og du har mer enn ${c.game.discardLimit(p)} kort.'),
            style: const TextStyle(color: Palette.inkSoft)),
        const SizedBox(height: 14),
        ResourceSetEditor(
            value: picked,
            limits: c.game.players[p].hand,
            types: c.game.cardTypes,
            onChanged: (v) => setState(() => picked = v)),
        const SizedBox(height: 14),
        FilledButton(
          onPressed: picked.total == need ? () => c.act(p, DiscardCards(picked)) : null,
          child: Text(tr('Discard ${picked.total} / $need', 'Kast ${picked.total} / $need')),
        ),
      ]),
    );
  }
}

/// Island Hopping: a gold field paid out; choose which resources to take.
class GoldOverlay extends StatefulWidget {
  final GameController c;
  const GoldOverlay(this.c, {super.key});

  @override
  State<GoldOverlay> createState() => _GoldOverlayState();
}

class _GoldOverlayState extends State<GoldOverlay> {
  var picked = ResourceSet();
  int? forPlayer;

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final p = c.viewer;
    if (forPlayer != p) {
      forPlayer = p;
      picked = ResourceSet();
    }
    final need = c.game.goldOwed(p);
    return OverlayCard(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.diamond, color: Palette.gold, size: 40),
        Text(
            c.game.isKnights && !c.game.isSeafarers
                ? tr('${c.nameOf(p)}, your aqueduct pays you!', '${c.nameOf(p)}, akvedukten din gir deg et kort!')
                : tr('${c.nameOf(p)}, the gold field pays you!', '${c.nameOf(p)}, gullfeltet gir deg kort!'),
            textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(tr("Pick any $need card${need == 1 ? '' : 's'} from the bank.", 'Velg $need valgfrie kort fra banken.'), style: const TextStyle(color: Palette.inkSoft)),
        const SizedBox(height: 14),
        ResourceSetEditor(
          value: picked,
          limits: c.game.bank,
          onChanged: (v) => setState(() => picked = v.total <= need ? v : picked),
        ),
        const SizedBox(height: 14),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Palette.accent),
          onPressed: picked.total == need ? () => c.act(p, PickGold(picked)) : null,
          child: Text(tr('Take ${picked.total} / $need', 'Ta ${picked.total} / $need')),
        ),
      ]),
    );
  }
}

/// Camel Trails: bid wool and grain on who places the next camel.
class CamelVoteOverlay extends StatefulWidget {
  final GameController c;
  const CamelVoteOverlay(this.c, {super.key});

  @override
  State<CamelVoteOverlay> createState() => _CamelVoteOverlayState();
}

class _CamelVoteOverlayState extends State<CamelVoteOverlay> {
  var bid = ResourceSet();
  int? forPlayer;

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final g = c.game;
    final p = c.chooser!;
    if (forPlayer != p) {
      forPlayer = p;
      bid = ResourceSet();
    }
    final so = [
      for (final MapEntry(key: o, value: v) in g.camelBids.entries) '${c.nameOf(o)} $v',
    ];
    return OverlayCard(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('🐪', style: TextStyle(fontSize: 40)),
        Text(tr('${c.nameOf(p)}, where should the camel go?', '${c.nameOf(p)}, hvor skal kamelen gå?'),
            textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(
            tr('Bid wool and grain. The biggest bid places the camel; a tie goes to ${c.nameOf(g.camelFinisher!)}. Bids are spent either way.',
                'By ull og korn. Høyeste bud setter ut kamelen; ved likt bud bestemmer ${c.nameOf(g.camelFinisher!)}. Budet brukes uansett.'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Palette.inkSoft)),
        if (so.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(tr('Bids so far: ${so.join(', ')}', 'Bud så langt: ${so.join(', ')}'), style: const TextStyle(fontWeight: FontWeight.w700)),
        ],
        const SizedBox(height: 14),
        ResourceSetEditor(
          value: bid,
          limits: g.players[p].hand,
          types: const [Resource.sheep, Resource.wheat],
          onChanged: (v) => setState(() => bid = v),
        ),
        const SizedBox(height: 14),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Palette.accent),
          onPressed: () => c.act(p, CamelBid(bid)),
          child: Text(bid.total == 0 ? tr('Pass', 'Stå over') : tr('Bid ${bid.total}', 'By ${bid.total}')),
        ),
      ]),
    );
  }
}

class StealOverlay extends StatelessWidget {
  final GameController c;
  const StealOverlay(this.c, {super.key});

  @override
  Widget build(BuildContext context) {
    final g = c.game;
    return OverlayCard(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(tr('Steal a card from', 'Stjel et kort fra'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 14),
        for (final v in g.stealCandidates)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              tileColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              leading: PlayerAvatar(c.nameOf(v), c.colorOf(v)),
              title: Text(c.nameOf(v), style: const TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text(tr('${g.players[v].hand.total} cards', '${g.players[v].hand.total} kort')),
              onTap: () => c.act(g.currentPlayer, StealFrom(v)),
            ),
          ),
        if (c.canUndo)
          TextButton.icon(
            onPressed: c.undo,
            icon: const Icon(Icons.undo),
            label: Text(tr('Move the robber again', 'Flytt røveren på nytt')),
          ),
      ]),
    );
  }
}

class TradeOfferOverlay extends StatelessWidget {
  final GameController c;
  const TradeOfferOverlay(this.c, {super.key});

  @override
  Widget build(BuildContext context) {
    final g = c.game;
    final offer = g.tradeOffer!;
    return OverlayCard(
      dim: false,
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text.rich(
          TextSpan(children: [
            TextSpan(
                text: c.nameOf(offer.from),
                style: TextStyle(fontWeight: FontWeight.w800, color: readableColor(c.colorOf(offer.from)))),
            TextSpan(text: offer.isRequest ? tr(' is looking for cards', ' ser etter kort') : tr(' offers a trade', ' tilbyr et bytte')),
          ]),
          style: const TextStyle(fontSize: 17),
        ),
        const SizedBox(height: 10),
        if (!offer.isRequest) ...[
          Row(children: [
            SizedBox(width: 60, child: Text(tr('Gives', 'Gir'), style: TextStyle(fontWeight: FontWeight.w700))),
            ResourceSetView(offer.give, size: 20),
          ]),
          const SizedBox(height: 6),
        ],
        Row(children: [
          SizedBox(width: 60, child: Text(tr('Wants', 'Vil ha'), style: TextStyle(fontWeight: FontWeight.w700))),
          ResourceSetView(offer.want, size: 20),
        ]),
        const Divider(height: 22),
        for (final pl in g.players)
          if (pl.id != offer.from) _responseRow(context, pl.id, offer),
        const SizedBox(height: 8),
        if (c.controls(offer.from))
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(onPressed: () => c.act(offer.from, const CancelTrade()), child: Text(tr('Cancel offer', 'Avbryt tilbudet'))),
          ),
      ]),
    );
  }

  Widget _responseRow(BuildContext context, int p, TradeOffer offer) {
    final g = c.game;
    final response = offer.responses[p];
    final counter = offer.counters[p];
    final canPay = !offer.isRequest && g.players[p].hand.covers(offer.want);
    final counterButton = IconButton(
      tooltip: tr('Make a counter-offer', 'Kom med et motbud'),
      onPressed: () => _counter(context, p, offer),
      color: Palette.oceanBottom,
      icon: const Icon(Icons.reply),
    );
    if (counter != null) {
      final (give, want) = counter;
      final canTake = g.players[offer.from].hand.covers(want);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          PlayerAvatar(c.nameOf(p), c.colorOf(p), size: 36),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(c.nameOf(p), style: const TextStyle(fontWeight: FontWeight.w700)),
              Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 4, children: [
                Text(tr('gives', 'gir'), style: const TextStyle(fontSize: 12, color: Palette.inkSoft)),
                ResourceSetView(give, size: 16),
                Text(tr('for', 'mot'), style: const TextStyle(fontSize: 12, color: Palette.inkSoft)),
                ResourceSetView(want, size: 16),
              ]),
            ]),
          ),
          if (c.controls(offer.from))
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Palette.accent),
              onPressed: canTake ? () => c.act(offer.from, TakeCounter(p)) : null,
              child: Text(tr('Take', 'Ta')),
            )
          else if (c.controls(p))
            counterButton,
        ]),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(children: [
        PlayerAvatar(c.nameOf(p), c.colorOf(p), size: 36),
        const SizedBox(width: 8),
        Expanded(child: Text(c.nameOf(p), style: const TextStyle(fontWeight: FontWeight.w700))),
        if (offer.isRequest && c.controls(p) && !c.controls(offer.from))
          FilledButton.icon(
            onPressed: () => _counter(context, p, offer),
            icon: const Icon(Icons.reply, size: 18),
            label: Text(tr('Offer', 'Tilby')),
          )
        else if (response == true && c.controls(offer.from))
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Palette.accent),
            onPressed: () => c.act(offer.from, ConfirmTrade(p)),
            child: Text(tr('Trade', 'Bytt')),
          )
        else if (response == true)
          Text(tr('Accepted', 'Sa ja'), style: TextStyle(color: Palette.accent, fontWeight: FontWeight.w700))
        else if (response == false)
          Text(tr('Declined', 'Sa nei'), style: TextStyle(color: Palette.inkSoft))
        else if (!c.controls(p))
          Text(tr('Thinking...', 'Tenker...'), style: TextStyle(color: Palette.inkSoft))
        else ...[
          IconButton(
            tooltip: canPay ? tr('Accept', 'Godta') : tr("Doesn't have the cards", "Har ikke kortene"),
            onPressed: canPay ? () => c.act(p, const RespondToTrade(true)) : null,
            color: Palette.accent,
            icon: const Icon(Icons.check_circle),
          ),
          counterButton,
          IconButton(
            tooltip: tr('Decline', 'Avslå'),
            onPressed: () => c.act(p, const RespondToTrade(false)),
            color: Palette.tokenRed,
            icon: const Icon(Icons.cancel),
          ),
        ],
      ]),
    );
  }

  /// Lets player [p] answer with their own deal, starting from the offer
  /// turned round (they give what was wanted, want what was offered).
  Future<void> _counter(BuildContext context, int p, TradeOffer offer) async {
    final g = c.game;
    var give = ResourceSet();
    for (final r in Resource.values) {
      give[r] = min(offer.want[r], g.players[p].hand[r]);
    }
    var want = offer.give.copy();
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) {
          final ok = give.isNotEmpty && want.isNotEmpty && !Resource.values.any((r) => give[r] > 0 && want[r] > 0);
          return AlertDialog(
            title: Text(tr('Your counter-offer', 'Ditt motbud')),
            content: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('You give ${c.nameOf(offer.from)}', 'Du gir ${c.nameOf(offer.from)}'), style: const TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                ResourceSetEditor(value: give, limits: g.players[p].hand, types: g.cardTypes, onChanged: (v) => setState(() => give = v)),
                const SizedBox(height: 12),
                Text(tr('You want', 'Du vil ha'), style: const TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                ResourceSetEditor(value: want, types: g.cardTypes, onChanged: (v) => setState(() => want = v)),
              ]),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel', 'Avbryt'))),
              FilledButton.icon(
                onPressed: ok
                    ? () {
                        if (c.act(p, CounterTrade(give, want)) == null) Navigator.pop(context);
                      }
                    : null,
                icon: const Icon(Icons.reply),
                label: Text(tr('Send', 'Send')),
              ),
            ],
          );
        },
      ),
    );
  }
}

class GameOverOverlay extends StatelessWidget {
  final GameController c;
  final VoidCallback onNewGame;
  const GameOverOverlay(this.c, {super.key, required this.onNewGame});

  @override
  Widget build(BuildContext context) {
    final g = c.game;
    final ranking = [for (final p in g.players) p.id]
      ..sort((a, b) => g.victoryPoints(b).compareTo(g.victoryPoints(a)));
    // First, second and third stand on a podium that rises up; anyone else
    // is listed below it.
    Widget step(int rank, double height, double avatar) {
      if (rank >= ranking.length) return const Expanded(child: SizedBox());
      final p = ranking[rank];
      final color = c.colorOf(p);
      return Expanded(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: Duration(milliseconds: 700 + 250 * (2 - rank)),
          curve: Curves.easeOutBack,
          builder: (context, k, _) => Column(mainAxisAlignment: MainAxisAlignment.end, children: [
            if (rank == 0) Icon(Icons.emoji_events, color: Palette.gold, size: 30 * k),
            Transform.scale(scale: k, child: PlayerAvatar(c.nameOf(p), color, size: avatar)),
            const SizedBox(height: 4),
            Text(c.nameOf(p), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Container(
              height: height * k,
              margin: const EdgeInsets.symmetric(horizontal: 3),
              alignment: Alignment.topCenter,
              padding: const EdgeInsets.only(top: 6),
              decoration: BoxDecoration(
                color: color,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
                boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4, offset: Offset(0, 2))],
              ),
              child: k < 0.6
                  ? null
                  : Column(mainAxisSize: MainAxisSize.min, children: [
                      Text('${rank + 1}', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: Palette.onColor(color))),
                      Text(tr('${g.victoryPoints(p)} VP', '${g.victoryPoints(p)} poeng'),
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Palette.onColor(color))),
                    ]),
            ),
          ]),
        ),
      );
    }

    return OverlayCard(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(tr('${c.nameOf(g.winner!)} wins!', '${c.nameOf(g.winner!)} vinner!'), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900)),
        const SizedBox(height: 10),
        SizedBox(
          height: 230,
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            step(1, 70, 52),
            step(0, 100, 68),
            step(2, 50, 46),
          ]),
        ),
        const SizedBox(height: 8),
        if (c.earnedBadges.isNotEmpty) ...[
          Text(tr('New badges!', 'Nye merker!'), style: const TextStyle(fontWeight: FontWeight.w900, color: Palette.accent)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, alignment: WrapAlignment.center, children: [
            for (final b in badges.where((b) => c.earnedBadges.contains(b.id)))
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 700),
                curve: Curves.elasticOut,
                builder: (context, k, child) => Transform.scale(scale: k, child: child),
                child: Chip(
                  avatar: CircleAvatar(backgroundColor: Palette.gold, child: Icon(b.icon, size: 16, color: Palette.ink)),
                  label: Text(b.name(), style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
          ]),
          const SizedBox(height: 10),
        ],
        for (final p in ranking.skip(3))
          ListTile(
            dense: true,
            leading: PlayerAvatar(c.nameOf(p), c.colorOf(p), size: 38),
            title: Text(c.nameOf(p), style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: g.players[p].hiddenVictoryPoints > 0
                ? Text(tr('incl. ${g.players[p].hiddenVictoryPoints} victory point card(s)', 'inkl. ${g.players[p].hiddenVictoryPoints} seierspoengkort'))
                : null,
            trailing: Text(tr('${g.victoryPoints(p)} VP', '${g.victoryPoints(p)} poeng'), style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
        const SizedBox(height: 12),
        RecapView(c),
        const SizedBox(height: 12),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          OutlinedButton.icon(
            onPressed: () => showStats(context, c),
            icon: const Icon(Icons.bar_chart),
            label: Text(tr('Statistics', 'Statistikk')),
          ),
          const SizedBox(width: 10),
          if (c.requestRematch != null) ...[
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: Palette.accent),
              onPressed: () => playAgain(context, c),
              icon: const Icon(Icons.replay),
              label: Text(tr('Play again', 'Spill igjen')),
            ),
            const SizedBox(width: 10),
            TextButton(onPressed: onNewGame, child: Text(tr('Leave', 'Gå ut'))),
          ] else
            FilledButton(onPressed: onNewGame, child: Text(tr('New game', 'Nytt spill'))),
        ]),
      ]),
    );
  }
}

/// Play again with the same people. Whoever may choose (the host, the
/// room's creator) can first change the game: another map, islands,
/// expansions, points to win.
Future<void> playAgain(BuildContext context, GameController c) async {
  final withSettings = c.requestRematchWith;
  if (withSettings == null) {
    c.requestRematch?.call();
    return;
  }
  var settings = c.game.settings;
  final go = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Palette.panel,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    builder: (sheet) => StatefulBuilder(
      builder: (sheet, setState) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * 0.85),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
              child: Text(tr('Next game', 'Neste spill'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(tr('Same players. Change the game first if you like: another map, islands, more points...',
                      'Samme spillere. Endre spillet først om du vil: et annet kart, øyer, flere poeng...'),
                  style: const TextStyle(color: Palette.inkSoft)),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: SettingsEditor(value: settings, onChanged: (v) => setState(() => settings = v)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: FilledButton.icon(
                key: const ValueKey('start-next-game'),
                style: FilledButton.styleFrom(backgroundColor: Palette.accent, padding: const EdgeInsets.symmetric(vertical: 14)),
                onPressed: settings.isValid ? () => Navigator.pop(sheet, true) : null,
                icon: const Icon(Icons.play_arrow),
                label: Text(tr('Start the next game', 'Start neste spill'), style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
          ]),
        ),
      ),
    ),
  );
  if (go == true) withSettings(settings);
}

/// Which overlay (if any) the game phase calls for.
Widget? phaseOverlay(GameController c, {required VoidCallback onNewGame}) {
  final g = c.game;
  if (g.phase == Phase.gameOver) return GameOverOverlay(c, onNewGame: onNewGame);
  final roll = c.startingRoll;
  if (roll != null) return StartingRollOverlay(c, roll);
  if (c.needsHandoff) return HandoffOverlay(c);
  if (g.phase == Phase.discard && g.pendingDiscards.containsKey(c.viewer)) return DiscardOverlay(c);
  if (g.phase == Phase.goldPick && c.game.goldOwed(c.viewer) > 0) return GoldOverlay(c);
  if (g.phase == Phase.steal && c.myTurn) return StealOverlay(c);
  final who = c.chooser;
  if (who != null && c.controls(who)) {
    if (g.phase == Phase.pickProgress) return PickDeckOverlay(c);
    if (g.phase == Phase.progressDiscard) return ProgressDiscardOverlay(c);
    if (g.phase == Phase.giveCards) return GiveCardsOverlay(c);
    if (g.phase == Phase.camelVote) return CamelVoteOverlay(c);
  }
  // A trade offer waits until the cards in the air have landed, so the
  // window doesn't pop up on top of them.
  if (g.tradeOffer != null) return c.cardsFlying ? null : TradeOfferOverlay(c);
  return null;
}
