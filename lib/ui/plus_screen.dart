import 'package:flutter/material.dart';

import '../engine/types.dart';
import '../store/plus.dart';
import 'i18n.dart';
import 'map_maker.dart';
import 'palette.dart';
import 'themes.dart';

/// Opens the Holmstead Plus page: what it unlocks, buy and restore, and the
/// board themes.
Future<void> showPlusScreen(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PlusScreen()));

/// True if Plus is owned; otherwise explains [feature] needs it, offers the
/// Plus page, and says whether it was bought there.
Future<bool> requirePlus(BuildContext context, String feature) async {
  if (Plus.instance.owned) return true;
  final go = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      icon: const Icon(Icons.workspace_premium, color: Palette.gold, size: 40),
      title: Text(tr('$feature is part of Holmstead Plus', '$feature er en del av Holmstead Plus')),
      content: Text(tr('One purchase unlocks board themes, 18 more player colors, the map maker and the shared map library. For good.',
          'Ett kjøp låser opp brettemaer, 18 flere spillerfarger, kartlageren og det delte kartbiblioteket. For alltid.')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('Not now', 'Ikke nå'))),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(tr('See Plus', 'Se Plus'))),
      ],
    ),
  );
  if (go == true && context.mounted) await showPlusScreen(context);
  return Plus.instance.owned;
}

class PlusScreen extends StatelessWidget {
  const PlusScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final plus = Plus.instance;
    return Scaffold(
      backgroundColor: Palette.panel,
      appBar: AppBar(title: const Text('Holmstead Plus'), backgroundColor: Palette.panel),
      body: AnimatedBuilder(
        animation: Listenable.merge([plus, Themes.instance]),
        builder: (context, _) => ListView(padding: const EdgeInsets.all(16), children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [Color(0xFF2F78C4), Color(0xFF16B6B0)]),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(children: [
              const Icon(Icons.workspace_premium, color: Palette.gold, size: 54),
              Text(plus.owned ? tr('You have Plus. Thank you!', 'Du har Plus. Tusen takk!') : tr('Make Holmstead yours', 'Gjør Holmstead til ditt'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900)),
              const SizedBox(height: 6),
              Text(tr('One purchase, no ads, no subscription. The full game stays free.', 'Ett kjøp, ingen reklame, ikke abonnement. Hele spillet er fortsatt gratis.'),
                  textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
            ]),
          ),
          const SizedBox(height: 14),
          _perk(Icons.palette, tr('Board themes', 'Brettemaer'), tr('Autumn, Winter, Volcano, Candy and Tropics.', 'Høst, Vinter, Vulkan, Godteri og Tropene.')),
          _perk(Icons.color_lens, tr('18 more player colors', '18 flere spillerfarger'), tr('Pink, teal, gold, black, navy and more.', 'Rosa, turkis, gull, svart, marine og flere.')),
          _perk(Icons.edit_location_alt, tr('Map maker', 'Kartlager'), tr('Draw your own islands and play them with anyone.', 'Tegn dine egne øyer og spill dem med hvem som helst.')),
          _perk(Icons.public, tr('Map library', 'Kartbibliotek'), tr("Share your maps and play other people's.", 'Del kartene dine og spill andres.')),
          const SizedBox(height: 12),
          if (!plus.owned) ...[
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: Palette.accent, padding: const EdgeInsets.symmetric(vertical: 16)),
              onPressed: plus.busy || !plus.available ? null : plus.buy,
              icon: plus.busy
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.lock_open),
              label: Text(
                  plus.available
                      ? tr('Get Plus for ${plus.price}', 'Kjøp Plus for ${plus.price}')
                      : tr('The store is not available here', 'Butikken er ikke tilgjengelig her'),
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
            ),
            TextButton(onPressed: plus.busy ? null : plus.restore, child: Text(tr('Already bought it? Restore', 'Allerede kjøpt? Gjenopprett'))),
            if (Plus.testerCodesAllowed)
              TextButton(
                onPressed: () => _enterTesterCode(context),
                child: Text(tr('I have a tester code', 'Jeg har en testerkode'), style: const TextStyle(color: Palette.inkSoft)),
              ),
          ],
          if (plus.tester)
            TextButton(
              onPressed: plus.dropTesterUnlock,
              child: Text(tr('Unlocked with a tester code. Lock again', 'Låst opp med testerkode. Lås igjen'), style: const TextStyle(color: Palette.inkSoft)),
            ),
          if (plus.error != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(plus.error!, textAlign: TextAlign.center, style: const TextStyle(color: Palette.tokenRed)),
            ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () => showMyMaps(context),
            icon: const Icon(Icons.edit_location_alt),
            label: Text(tr('My maps and the map library', 'Mine kart og kartbiblioteket')),
          ),
          const SizedBox(height: 18),
          Text(tr('Board theme', 'Bretttema'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
          const SizedBox(height: 8),
          Wrap(spacing: 10, runSpacing: 10, children: [
            for (final t in Themes.all) _ThemeCard(t),
          ]),
          const SizedBox(height: 24),
        ]),
      ),
    );
  }

  Future<void> _enterTesterCode(BuildContext context) async {
    final code = TextEditingController();
    final entered = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('Tester code', 'Testerkode')),
        content: TextField(
          controller: code,
          autofocus: true,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(hintText: 'HEX-XXXX-XXXX', border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Cancel', 'Avbryt'))),
          FilledButton(onPressed: () => Navigator.pop(c, code.text), child: Text(tr('Unlock', 'Lås opp'))),
        ],
      ),
    );
    if (entered == null || !context.mounted) return;
    final ok = await Plus.instance.redeemTesterCode(entered);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(ok ? tr('Plus is unlocked for testing.', 'Plus er låst opp for testing.') : tr("That code didn't work.", 'Den koden virket ikke.'))));
  }

  Widget _perk(IconData icon, String title, String text) => ListTile(
        contentPadding: EdgeInsets.zero,
        leading: CircleAvatar(backgroundColor: Palette.gold.withValues(alpha: 0.25), child: Icon(icon, color: Palette.ink)),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
        subtitle: Text(text),
      );
}

class _ThemeCard extends StatelessWidget {
  final BoardTheme theme;
  const _ThemeCard(this.theme);

  @override
  Widget build(BuildContext context) {
    final chosen = Themes.instance.value == theme.id;
    final locked = !theme.free && !Plus.instance.owned;
    Color land(Terrain t) => theme.terrain[t] ?? Palette.terrain(t);
    return GestureDetector(
      onTap: () async {
        if (locked && !await requirePlus(context, tr('This theme', 'Dette temaet'))) return;
        Themes.instance.set(theme.id);
      },
      child: Container(
        width: 104,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: Color.lerp(Palette.oceanTop, theme.waterTint, theme.tint),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: chosen ? Palette.gold : Colors.white, width: chosen ? 3 : 1),
        ),
        child: Column(children: [
          Wrap(alignment: WrapAlignment.center, spacing: 3, runSpacing: 3, children: [
            for (final t in const [Terrain.forest, Terrain.hills, Terrain.pasture, Terrain.fields, Terrain.mountains, Terrain.desert])
              Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(color: land(t), shape: BoxShape.circle, border: Border.all(color: theme.sand, width: 2)),
              ),
          ]),
          const SizedBox(height: 6),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            if (locked) const Icon(Icons.lock, size: 14, color: Colors.white),
            if (chosen) const Icon(Icons.check_circle, size: 14, color: Palette.gold),
            const SizedBox(width: 3),
            Flexible(
              child: Text(theme.name,
                  overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
            ),
          ]),
        ]),
      ),
    );
  }
}

/// The full color grid, with Plus colors locked unless Plus is owned.
Future<int?> pickColor(BuildContext context, {required int selected, Set<int> taken = const {}}) => showModalBottomSheet<int>(
      context: context,
      backgroundColor: Palette.panel,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('Pick a color', 'Velg en farge'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
            const SizedBox(height: 12),
            Wrap(spacing: 10, runSpacing: 10, children: [
              for (var i = 0; i < Palette.playerChoices.length; i++)
                Builder(builder: (context) {
                  final c = Palette.playerChoices[i];
                  final locked = i >= Palette.freeColors && !Plus.instance.owned;
                  final isTaken = taken.contains(i) && i != selected;
                  return GestureDetector(
                    onTap: isTaken
                        ? null
                        : () async {
                            if (locked && !await requirePlus(context, tr('This color', 'Denne fargen'))) return;
                            if (context.mounted) Navigator.pop(context, i);
                          },
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: isTaken ? c.withValues(alpha: 0.2) : c,
                        shape: BoxShape.circle,
                        border: Border.all(color: i == selected ? Palette.ink : Palette.darker(c, 0.3), width: i == selected ? 3.5 : 1),
                      ),
                      child: locked
                          ? Icon(Icons.lock, size: 16, color: Palette.onColor(c))
                          : (i == selected ? Icon(Icons.check, size: 22, color: Palette.onColor(c)) : null),
                    ),
                  );
                }),
            ]),
          ]),
        ),
      ),
    );
