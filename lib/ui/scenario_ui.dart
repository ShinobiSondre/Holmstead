import 'package:flutter/material.dart';

import '../engine/actions.dart';
import '../engine/game.dart';
import '../engine/types.dart';
import 'dialogs.dart';
import 'game_controller.dart';
import 'knights_ui.dart';
import 'palette.dart';
import 'i18n.dart';

// Screens for the Merchants & Raiders scenarios.

String fishUseName(FishUse u) => switch (u) {
      FishUse.chaseRobber => tr('Chase the robber off the island', 'Jag røveren bort fra øya'),
      FishUse.steal => tr('Steal a card from a player', 'Stjel et kort fra en spiller'),
      FishUse.takeResource => tr('Take any resource from the bank', 'Ta en valgfri råvare fra banken'),
      FishUse.freeRoad => tr('Build a road for free', 'Bygg en vei gratis'),
      FishUse.devCard => tr('Draw a development card', 'Trekk et utviklingskort'),
    };

/// Fishermen: trade in fish, or pass on the old boot.
Future<void> showFishDialog(BuildContext context, GameController c) => showDialog(
      context: context,
      builder: (_) => AnimatedBuilder(animation: c, builder: (context, _) => _FishDialog(c)),
    );

class _FishDialog extends StatelessWidget {
  final GameController c;
  const _FishDialog(this.c);

  @override
  Widget build(BuildContext context) {
    final g = c.game;
    final viewer = c.viewer;
    final mine = viewer == g.currentPlayer && c.myTurn;
    final tokens = List.of(g.fish[viewer])..sort();
    return AlertDialog(
      title: Row(children: [
        Icon(Icons.phishing, color: Palette.oceanBottom),
        SizedBox(width: 8),
        Text(tr('Fish', 'Fisk')),
      ]),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('You have ${g.fishCount(viewer)} fish', 'Du har ${g.fishCount(viewer)} fisk'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
          if (tokens.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(spacing: 4, runSpacing: 4, children: [for (final t in tokens) _FishToken(t)]),
            ),
          const SizedBox(height: 4),
          Text(
              tr('Towns on a fishing ground or on the lake catch fish when its number is rolled. Spent fish are not given change.', 'Hus ved en fiskeplass eller ved innsjøen fanger fisk når tallet kommer. Du får ikke vekslepenger for fisk.'),
              style: TextStyle(fontSize: 12, color: Palette.inkSoft)),
          const SizedBox(height: 10),
          for (final use in FishUse.values)
            if (use != FishUse.devCard || !g.isKnights) _useRow(context, g, viewer, mine, use),
          if (g.bootHolder == viewer) ...[
            const Divider(height: 24),
            Row(children: [
              Icon(Icons.hiking, color: Palette.tokenRed),
              SizedBox(width: 6),
              Expanded(
                child: Text(tr('You have the old boot: you need 1 more point to win.', 'Du har den gamle støvelen: du trenger 1 poeng ekstra for å vinne.'),
                    style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ]),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                onPressed: mine && g.bootTargets(viewer).isNotEmpty
                    ? () async {
                        final to = await pickPlayer(context, c,
                            title: tr('Pass the old boot', 'Gi bort den gamle støvelen'),
                            subtitle: tr('To a player with at least as many points as you', 'Til en spiller med minst like mange poeng som deg'),
                            players: g.bootTargets(viewer),
                            detail: (p) => tr('${g.victoryPoints(p, includeHidden: false)} points', '${g.victoryPoints(p, includeHidden: false)} poeng'));
                        if (to != null) c.act(viewer, PassBoot(to));
                      }
                    : () => c.explain(tr("Can't pass the boot", "Kan ikke gi bort støvelen"),
                        mine ? tr('Nobody has as many points as you.', 'Ingen har like mange poeng som deg.') : tr('Pass it on during your own turn.', 'Gi den bort på din egen tur.')),
                icon: const Icon(Icons.send),
                label: Text(tr('Pass it on', 'Gi den bort')),
              ),
            ),
          ],
        ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Close', 'Lukk')))],
    );
  }

  Widget _useRow(BuildContext context, Game g, int viewer, bool mine, FishUse use) {
    final reason = mine ? g.fishBlockedReason(viewer, use) : tr("It's not your turn.", "Det er ikke din tur.");
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Opacity(
        opacity: reason == null ? 1 : 0.5,
        child: ListTile(
          dense: true,
          tileColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          leading: CircleAvatar(
            backgroundColor: Palette.oceanBottom,
            child: Text('${use.cost}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
          ),
          title: Text(fishUseName(use), style: const TextStyle(fontWeight: FontWeight.w700)),
          onTap: () async {
            if (reason != null) {
              c.explain(tr("Can't do that", "Det går ikke"), reason);
              return;
            }
            final p = viewer;
            switch (use) {
              case FishUse.steal:
                final victim = await pickPlayer(context, c,
                    title: tr('Steal with fish', 'Stjel med fisk'),
                    subtitle: tr('Who do you steal a card from?', 'Hvem stjeler du et kort fra?'),
                    players: [for (final o in g.players) if (o.id != p && o.hand.isNotEmpty) o.id],
                    detail: (o) => tr('${g.players[o].hand.total} cards', '${g.players[o].hand.total} kort'));
                if (victim != null) c.act(p, SpendFish(use, target: victim));
              case FishUse.takeResource:
                final r = await pickResources(context, title: tr('Fish for a resource', 'Fisk mot en råvare'), subtitle: tr('Take one card', 'Ta ett kort'), count: 1);
                if (r != null) c.act(p, SpendFish(use, resource: r.single));
              default:
                c.act(p, SpendFish(use));
            }
            if (context.mounted && use != FishUse.steal && use != FishUse.takeResource) Navigator.pop(context);
          },
        ),
      ),
    );
  }
}

class _FishToken extends StatelessWidget {
  final int fish;
  const _FishToken(this.fish);

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        decoration: BoxDecoration(color: const Color(0xFFD6EAF8), borderRadius: BorderRadius.circular(8)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < fish; i++) const Icon(Icons.phishing, size: 14, color: Palette.oceanBottom),
        ]),
      );
}
