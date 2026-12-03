import 'dart:math';

import 'package:flutter/material.dart';

import '../engine/types.dart';
import '../store/plus.dart';
import 'i18n.dart';
import 'golden_valley_ui.dart';
import 'map_maker.dart';
import 'plus_effects.dart';
import 'palette.dart';
import 'themes.dart';
import 'detailed_tiles.dart';
import 'weather.dart';
import 'piece_styles.dart';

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
              // A tester unlock looks just like a purchase; long-press the
              // badge to lock Plus again.
              GestureDetector(
                onLongPress: plus.tester ? plus.dropTesterUnlock : null,
                child: const Icon(Icons.workspace_premium, color: Palette.gold, size: 54),
              ),
              Text(plus.owned ? tr('You have Plus. Thank you!', 'Du har Plus. Tusen takk!') : tr('Make Holmstead yours', 'Gjør Holmstead til ditt'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900)),
              const SizedBox(height: 6),
              Text(tr('One purchase, no ads, no subscription. The full game stays free.', 'Ett kjøp, ingen reklame, ikke abonnement. Hele spillet er fortsatt gratis.'),
                  textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
            ]),
          ),
          const SizedBox(height: 14),
          _perk(Icons.auto_awesome, tr('Picture effects', 'Bildeeffekter'), tr('Eight animated effects round your picture, and animated GIFs. Everyone in your games sees them.', 'Åtte animerte effekter rundt bildet ditt, og animerte GIF-er. Alle i spillene dine ser dem.')),
          _perk(Icons.forest, tr('Painted skin', 'Malt stil'), tr('Hand-painted tiles, cards, houses and roads.', 'Håndmalte ruter, kort, hus og veier.')),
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
          Text(tr('Picture effect', 'Bildeeffekt'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
          const SizedBox(height: 4),
          Text(tr('Shown round your picture, for everyone in your games.', 'Vises rundt bildet ditt, for alle i spillene dine.'), style: const TextStyle(color: Palette.inkSoft)),
          const SizedBox(height: 10),
          Wrap(spacing: 10, runSpacing: 10, children: [
            for (final e in PlusEffect.all) _EffectCard(e),
          ]),
          const SizedBox(height: 18),
          Text(tr('Board theme', 'Bretttema'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
          const SizedBox(height: 4),
          const SkinsPicker(),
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

/// One picture effect to choose, shown live on a sample avatar.
class _EffectCard extends StatelessWidget {
  final PlusEffect effect;
  const _EffectCard(this.effect);

  @override
  Widget build(BuildContext context) {
    final plus = Plus.instance;
    final chosen = plus.owned && (plus.effect ?? PlusEffect.fallback) == effect.id;
    return GestureDetector(
      onTap: () async {
        if (!plus.owned && !await requirePlus(context, tr('Picture effects', 'Bildeeffekter'))) return;
        await plus.setEffect(effect.id);
      },
      child: Container(
        width: 104,
        padding: const EdgeInsets.fromLTRB(8, 18, 8, 8),
        decoration: BoxDecoration(
          color: const Color(0xFF12385D),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: chosen ? Palette.gold : Colors.white24, width: chosen ? 3 : 1),
        ),
        child: Column(children: [
          PlusAura(
            size: 46,
            effect: effect.id,
            child: Container(
              width: 46,
              height: 46,
              alignment: Alignment.center,
              decoration: const BoxDecoration(color: Palette.oceanBottom, shape: BoxShape.circle),
              child: const Icon(Icons.person, color: Colors.white, size: 28),
            ),
          ),
          const SizedBox(height: 14),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            if (!plus.owned) const Icon(Icons.lock, size: 13, color: Colors.white70),
            if (chosen) const Icon(Icons.check_circle, size: 14, color: Palette.gold),
            const SizedBox(width: 3),
            Flexible(
              child: Text(effect.name,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12.5)),
            ),
          ]),
        ]),
      ),
    );
  }
}

/// The board skins, theme and appearance controls. On the
/// Plus page, and in a sheet from the game so they can be changed mid-game.
class SkinsPicker extends StatelessWidget {
  const SkinsPicker({super.key});

  @override
  Widget build(BuildContext context) {
    final plus = Plus.instance;
    return AnimatedBuilder(
      animation: Listenable.merge([plus, Themes.instance, TileStyle.instance, TileStyle.moving, Weather.instance, PieceStyles.instance]),
      builder: (context, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const _BoardSkinSlider(),
        const SizedBox(height: 8),
        Wrap(spacing: 10, runSpacing: 10, children: [
          for (final t in Themes.all) _ThemeCard(t),
        ]),
        const SizedBox(height: 16),
        Text(tr('House style', 'Husstil'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
        Text(tr('Your houses, cities and roads with detailed tiles. Everyone in your games sees them this way.',
                'Husene, byene og veiene dine med detaljerte ruter. Alle i spillene dine ser dem slik.'),
            style: const TextStyle(color: Palette.inkSoft)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final st in PieceStyle.values)
            ChoiceChip(
              key: ValueKey('house-${st.name}'),
              avatar: Icon(pieceStyleIcon(st), size: 18),
              label: Text(pieceStyleName(st)),
              selected: plus.owned ? PieceStyles.instance.value == st : st == PieceStyle.farm,
              onSelected: (_) async {
                if (st != PieceStyle.farm && !await requirePlus(context, tr('House styles', 'Husstiler'))) return;
                PieceStyles.instance.set(st);
              },
            ),
        ]),
        const SizedBox(height: 16),
        Text(tr('Weather', 'Vær'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
        Text(tr('Over the island, under the numbers and pieces. Only on this phone.', 'Over øya, under tallene og brikkene. Bare på denne telefonen.'),
            style: const TextStyle(color: Palette.inkSoft)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final k in WeatherKind.values)
            ChoiceChip(
              key: ValueKey('weather-${k.name}'),
              avatar: Icon(weatherIcon(k), size: 18),
              label: Text(weatherName(k)),
              selected: plus.owned ? Weather.instance.value == k : k == WeatherKind.off,
              onSelected: (_) async {
                if (k != WeatherKind.off && !await requirePlus(context, tr('Weather', 'Vær'))) return;
                Weather.instance.set(k);
              },
            ),
        ]),
      ]),
    );
  }
}

class _BoardSkinSlider extends StatefulWidget {
  const _BoardSkinSlider();

  @override
  State<_BoardSkinSlider> createState() => _BoardSkinSliderState();
}

class _BoardSkinSliderState extends State<_BoardSkinSlider> {
  double? _preview;

  static String _label(BoardSkin skin) => switch (skin) {
    BoardSkin.simple => tr('Simple', 'Enkel'),
    BoardSkin.flat => tr('Flat', 'Flat'),
    BoardSkin.painted => tr('Painted', 'Malt'),
  };

  Future<void> _select(BuildContext context, BoardSkin skin) async {
    if (skin == BoardSkin.painted && !TileStyle.canUse) {
      if (!await requirePlus(context, tr('Painted skin', 'Malt stil'))) return;
    }
    await TileStyle.instance.select(skin);
  }

  @override
  Widget build(BuildContext context) {
    final active = TileStyle.active;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.forest, color: Palette.accent),
          title: Text(tr('Board skin', 'Brettstil'),
              style: const TextStyle(fontWeight: FontWeight.w800)),
          subtitle: Text(tr(
            'Choose Simple, Flat, or Painted. Painted requires Plus.',
            'Velg Enkel, Flat eller Malt. Malt krever Plus.',
          )),
        ),
        Slider(
          key: const ValueKey('board-skin-slider'),
          value: _preview ?? active.index.toDouble(),
          max: 2,
          divisions: 2,
          label: _label(BoardSkin.values[_preview?.round() ?? active.index]),
          semanticFormatterCallback: (v) => _label(BoardSkin.values[v.round()]),
          onChanged: (v) => setState(() => _preview = v),
          onChangeEnd: (v) {
            setState(() => _preview = null);
            _select(context, BoardSkin.values[v.round()]);
          },
        ),
        Row(
          children: [
            for (final skin in BoardSkin.values)
              Expanded(
                child: Semantics(
                  selected: skin == active,
                  child: TextButton(
                    key: ValueKey('board-skin-${skin.name}'),
                    onPressed: () => _select(context, skin),
                    child: Text(
                      _label(skin),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontWeight:
                            skin == active ? FontWeight.w900 : FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// The skins in a sheet over the game.
Future<void> showSkins(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Palette.panel,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(tr('Skins', 'Utseende'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 20)),
              const SizedBox(height: 4),
              const SkinsPicker(),
            ]),
          ),
        ),
      ),
    );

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


/// The Plus button by the logo: a golden pill with light sweeping over it and
/// sparkles twinkling round it.
class SparklyPlusButton extends StatefulWidget {
  final bool owned;
  final VoidCallback onTap;
  const SparklyPlusButton({super.key, required this.owned, required this.onTap});

  @override
  State<SparklyPlusButton> createState() => _SparklyPlusButtonState();
}

class _SparklyPlusButtonState extends State<SparklyPlusButton> with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 2800))..repeat();

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final label = widget.owned ? 'Holmstead Plus' : tr('Get Plus', 'Få Plus');
    if (GoldenValleyUi.enabled(context)) {
      return Semantics(
        button: true,
        child: AnimatedBuilder(
          animation: _a,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.workspace_premium, color: GoldenValleyUi.paleBrass, size: 21),
            const SizedBox(width: 7),
            Text(label, style: const TextStyle(color: GoldenValleyUi.parchment,
                fontWeight: FontWeight.w900, fontSize: 16)),
          ]),
          builder: (context, child) {
            final moving = !MediaQuery.disableAnimationsOf(context);
            final phase = moving ? _a.value : 0.70;
            final light = 0.5 - 0.5 * cos(phase * 2 * pi);
            return Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: widget.onTap,
                borderRadius: BorderRadius.circular(13),
                child: CustomPaint(
                  foregroundPainter: moving ? _LanternGlints(phase) : null,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(13),
                      boxShadow: [BoxShadow(color: const Color(0xFFF1A859)
                          .withValues(alpha: 0.11 + light * 0.13), blurRadius: 11)],
                    ),
                    child: GoldenValleyUi.texture(context, Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 12),
                      child: child), 13, solid: true),
                  ),
                ),
              ),
            );
          },
        ),
      );
    }
    return GestureDetector(
      onTap: widget.onTap,
      child: AnimatedBuilder(
        animation: _a,
        builder: (context, _) {
          final t = _a.value;
          final pulse = 1 + 0.04 * sin(t * 2 * pi);
          return Transform.scale(
            scale: pulse,
            child: CustomPaint(
              foregroundPainter: _SparklePainter(t),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(30),
                  gradient: const LinearGradient(colors: [Color(0xFFFFE082), Color(0xFFF2B630), Color(0xFFFFB300)]),
                  boxShadow: [BoxShadow(color: const Color(0xFFFFC107).withValues(alpha: 0.35 + 0.25 * sin(t * 2 * pi).abs()), blurRadius: 16, spreadRadius: 1)],
                ),
                child: ShaderMask(
                  blendMode: BlendMode.srcATop,
                  shaderCallback: (rect) {
                    final x = -0.5 + 2.0 * ((t * 1.4) % 1.4);
                    return LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: const [Color(0x00FFFFFF), Color(0xCCFFFFFF), Color(0x00FFFFFF)],
                      stops: [(x - 0.15).clamp(0.0, 1.0), x.clamp(0.0, 1.0), (x + 0.15).clamp(0.0, 1.0)],
                    ).createShader(rect);
                  },
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.workspace_premium, color: Color(0xFF5D3A00), size: 22),
                    const SizedBox(width: 6),
                    Text(label, style: const TextStyle(color: Color(0xFF5D3A00), fontWeight: FontWeight.w900, fontSize: 16)),
                  ]),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Small warm reflections live on the engraved rim instead of scaling the button.
class _LanternGlints extends CustomPainter {
  final double phase;
  _LanternGlints(this.phase);

  @override
  void paint(Canvas canvas, Size size) {
    const points = [(0.15, 0.17, 0.06), (0.86, 0.18, 0.45), (0.79, 0.83, 0.72)];
    for (final (x, y, delay) in points) {
      final p = Offset(size.width * x, size.height * y);
      final pulse = pow(max(0, sin(2 * pi * (phase - delay))), 5).toDouble();
      final halo = Rect.fromCircle(center: p, radius: 7);
      canvas.drawCircle(p, 7, Paint()..shader = RadialGradient(colors: [
        const Color(0xFFFFD592).withValues(alpha: 0.62 * pulse),
        const Color(0x00FFBD6F),
      ]).createShader(halo));
      canvas.drawOval(Rect.fromCenter(center: p, width: 5 * pulse, height: 1.5),
        Paint()..color = const Color(0xFFFFE1A3).withValues(alpha: 0.85 * pulse));
    }
  }

  @override
  bool shouldRepaint(_LanternGlints oldDelegate) => phase != oldDelegate.phase;
}

class _SparklePainter extends CustomPainter {
  final double t;
  _SparklePainter(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    const spots = [(0.05, 0.1, 0.0), (0.92, 0.0, 0.3), (0.98, 0.85, 0.55), (0.12, 0.95, 0.75), (0.55, -0.1, 0.15)];
    for (final (x, y, phase) in spots) {
      final k = sin(((t + phase) % 1) * pi);
      if (k <= 0.05) continue;
      final p = Offset(x * size.width, y * size.height);
      final r = 6 * k;
      final star = Path()
        ..moveTo(p.dx, p.dy - r)
        ..quadraticBezierTo(p.dx, p.dy, p.dx + r, p.dy)
        ..quadraticBezierTo(p.dx, p.dy, p.dx, p.dy + r)
        ..quadraticBezierTo(p.dx, p.dy, p.dx - r, p.dy)
        ..quadraticBezierTo(p.dx, p.dy, p.dx, p.dy - r);
      canvas.drawPath(star, Paint()..color = Colors.white.withValues(alpha: 0.9 * k));
    }
  }

  @override
  bool shouldRepaint(_SparklePainter old) => old.t != t;
}

/// A small "BETA" marker for skins that are not finished yet.
class BetaBadge extends StatelessWidget {
  const BetaBadge({super.key});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(color: const Color(0xFFE65100), borderRadius: BorderRadius.circular(6)),
        child: const Text('BETA', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 0.8)),
      );
}
