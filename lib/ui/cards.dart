import 'package:flutter/material.dart';

import 'golden_valley_ui.dart';
import 'detailed_tiles.dart';
import 'terrain_skin_art.dart';
import '../engine/types.dart';
import 'palette.dart';
import 'i18n.dart';
import 'pieces.dart';

/// A resource card like the ones in a player's hand.
class ResourceCard extends StatelessWidget {
  final Resource resource;
  final int? count;
  final double width;
  final bool dimmed;
  final VoidCallback? onTap;

  const ResourceCard(this.resource, {super.key, this.count, this.width = 44, this.dimmed = false, this.onTap});

  @override
  Widget build(BuildContext context) {
    final color = Palette.resource(resource);
    final skin = GoldenValleyUi.skin(context);
    final illustrated = skin != BoardSkin.simple;
    final card = Opacity(
      opacity: dimmed ? 0.35 : 1,
      child: Container(
        width: width,
        height: width * 1.4,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(width * 0.14),
          border: Border.all(color: illustrated ? GoldenValleyUi.paleBrass : Colors.white, width: width * 0.06),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 3, offset: Offset(0, 2))],
        ),
        child: illustrated ? ClipRRect(
          borderRadius: BorderRadius.circular(width * 0.09),
          child: PaintedCardArt.resource(resource, skin: skin,
            fallback: Center(child: ResourceIcon(resource, color: Palette.onColor(color), size: width * 0.55))),
        ) : Center(child: ResourceIcon(resource, color: Palette.onColor(color), size: width * 0.55)),
      ),
    );
    return Tooltip(
      message: resourceName(resource),
      child: GestureDetector(
        onTap: onTap,
        child: Stack(clipBehavior: Clip.none, children: [
          card,
          if (count != null)
            Positioned(right: -6, top: -7, child: CountBadge(count!, size: (width * 0.42).clamp(15.0, 24.0))),
        ]),
      ),
    );
  }
}

/// A development card face.
class DevCardTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final int? count;
  final double width;
  final bool enabled;
  final bool isNew;
  final VoidCallback? onTap;

  /// Tapped while greyed out: explains why it can't be played.
  final VoidCallback? onBlocked;

  const DevCardTile({
    super.key,
    required this.icon,
    required this.label,
    this.count,
    this.width = 44,
    this.enabled = true,
    this.isNew = false,
    this.onTap,
    this.onBlocked,
  });

  @override
  Widget build(BuildContext context) {
    final card = Opacity(
      opacity: enabled ? 1 : 0.55,
      child: Container(
        width: width,
        height: width * 1.4,
        decoration: BoxDecoration(
          color: Palette.devCard,
          image: GoldenValleyUi.enabled(context) ? PaintedCardArt.specialFace(Palette.devCard) : null,
          borderRadius: BorderRadius.circular(width * 0.14),
          border: Border.all(color: isNew ? Palette.gold : Colors.white, width: width * 0.06),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 3, offset: Offset(0, 2))],
        ),
        child: Icon(icon, color: Colors.white, size: width * 0.5),
      ),
    );
    return Tooltip(
      message: label,
      child: GestureDetector(
        onTap: enabled ? onTap : onBlocked,
        child: Stack(clipBehavior: Clip.none, children: [
          card,
          if (count != null && count! > 1)
            Positioned(right: -6, top: -7, child: CountBadge(count!, size: (width * 0.42).clamp(15.0, 24.0))),
        ]),
      ),
    );
  }
}

class CountBadge extends StatelessWidget {
  final int count;
  final double size;
  final Color color;
  const CountBadge(this.count, {super.key, this.size = 18, this.color = Palette.ink});

  @override
  Widget build(BuildContext context) => Container(
        constraints: BoxConstraints(minWidth: size, minHeight: size),
        padding: EdgeInsets.symmetric(horizontal: size * 0.2),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(size / 2),
          border: Border.all(color: Colors.white, width: 1.5),
        ),
        alignment: Alignment.center,
        child: Text('$count',
            style: TextStyle(color: Colors.white, fontSize: size * 0.6, fontWeight: FontWeight.w800, height: 1)),
      );
}

/// A tiny colored square with a resource icon, for logs and counters.
class MiniResource extends StatelessWidget {
  final Resource resource;
  final double size;
  const MiniResource(this.resource, {super.key, this.size = 16});

  @override
  Widget build(BuildContext context) {
    final color = Palette.resource(resource);
    return Container(
      width: size,
      height: size * 1.25,
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(size * 0.2)),
      child: Center(child: ResourceIcon(resource, size: size * 0.75, color: Palette.onColor(color))),
    );
  }
}

/// Mini cards for a set of resources: one per card, or "n x" when there are many.
class ResourceSetView extends StatelessWidget {
  final ResourceSet set;
  final double size;
  const ResourceSetView(this.set, {super.key, this.size = 14});

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    for (final MapEntry(key: r, value: n) in set.entries) {
      if (n <= 3) {
        for (var i = 0; i < n; i++) {
          children.add(MiniResource(r, size: size));
        }
      } else {
        children
          ..add(Text('$n', style: TextStyle(fontSize: size * 0.85, fontWeight: FontWeight.w700)))
          ..add(MiniResource(r, size: size));
      }
    }
    return Wrap(spacing: 2, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: children);
  }
}

/// A progress card face, in its track's color.
class ProgressTile extends StatelessWidget {
  final ProgressCard card;
  final int count;
  final double width;
  final bool enabled;
  final VoidCallback? onTap, onBlocked;
  const ProgressTile({
    super.key,
    required this.card,
    this.count = 1,
    this.width = 44,
    this.enabled = true,
    this.onTap,
    this.onBlocked,
  });

  @override
  Widget build(BuildContext context) {
    final color = Palette.track(card.track);
    final painted = GoldenValleyUi.enabled(context);
    final face = Opacity(
      opacity: enabled ? 1 : 0.55,
      child: Container(
        width: width,
        height: width * 1.4,
        decoration: BoxDecoration(
          color: color,
          image: painted ? PaintedCardArt.specialFace(color) : null,
          borderRadius: BorderRadius.circular(width * 0.14),
          border: Border.all(color: Colors.white, width: width * 0.06),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 3, offset: Offset(0, 2))],
        ),
        child: Icon(GameIcons.progress(card), color: painted ? Colors.white : Palette.onColor(color), size: width * 0.5),
      ),
    );
    return Tooltip(
      message: '${progressName(card)}: ${progressHelp(card)}',
      child: GestureDetector(
        onTap: enabled ? onTap : onBlocked,
        child: Stack(clipBehavior: Clip.none, children: [
          face,
          if (count > 1) Positioned(right: -6, top: -7, child: CountBadge(count, size: (width * 0.42).clamp(15.0, 24.0))),
        ]),
      ),
    );
  }
}

/// The back of a progress card of one track, for counts and the bank.
class ProgressBack extends StatelessWidget {
  final Track track;
  final double width;
  final int? count;
  const ProgressBack(this.track, {super.key, this.width = 24, this.count});

  @override
  Widget build(BuildContext context) {
    final color = Palette.track(track);
    return Tooltip(
      message: tr('${trackName(track)} progress cards', 'Fremskrittskort: ${trackName(track)}'),
      child: Stack(clipBehavior: Clip.none, children: [
        Container(
          width: width,
          height: width * 1.4,
          decoration: BoxDecoration(
            color: color,
            image: PaintedCardArt.back(color, skin: GoldenValleyUi.skin(context)),
            borderRadius: BorderRadius.circular(width * 0.14),
            border: Border.all(color: Colors.white, width: width * 0.06),
          ),
          child: Icon(GameIcons.track(track), color: GoldenValleyUi.enabled(context) ? Colors.white : Palette.onColor(color), size: width * 0.55),
        ),
        if (count != null)
          Positioned(right: -6, top: -7, child: CountBadge(count!, size: (width * 0.6).clamp(15.0, 22.0))),
      ]),
    );
  }
}

/// The same artwork is used for stationary cards and the animated overlay.
abstract final class PaintedCardArt {
  static Widget resource(Resource r, {required Widget fallback, required BoardSkin skin}) =>
      Image.asset(TerrainSkinArt.card(skin, r.name) ?? '${GoldenValleyUi.path}/card_${r.name}.png',
        fit: BoxFit.fill, width: double.infinity, height: double.infinity,
        errorBuilder: (_, _, _) => fallback);

  static DecorationImage specialFace(Color track) => DecorationImage(
    image: const AssetImage('${GoldenValleyUi.path}/card_frame.png'),
    fit: BoxFit.fill,
    colorFilter: ColorFilter.mode(track.withValues(alpha: 0.38), BlendMode.multiply),
  );

  static DecorationImage? back(Color? track, {required BoardSkin skin}) {
    final art = TerrainSkinArt.card(skin, 'back');
    if (art == null) return null;
    return DecorationImage(
    image: AssetImage(art),
    fit: BoxFit.fill,
    colorFilter: track == null ? null : ColorFilter.mode(track.withValues(alpha: 0.35), BlendMode.multiply),
    );
  }
}
