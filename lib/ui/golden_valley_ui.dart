import 'package:flutter/material.dart';

import '../store/plus.dart';
import 'detailed_tiles.dart';

/// The optional artwork follows the original detailed-skin setting. The
/// inherited signal refreshes open routes without resetting navigation or layout.
class GoldenValleyUi extends InheritedNotifier<Listenable> {
  static final _changes = Listenable.merge([TileStyle.instance, Plus.instance]);
  static const brass = Color(0xFFB99A70);
  static const paleBrass = Color(0xFFE8D4A9);
  static const parchment = Color(0xFFF8F1E3);
  static const buttonIvory = Color(0xFFF5EDDB);
  static const activeIvory = Color(0xFFEBD9B2);
  static const lanternTeal = Color(0xFF153B42);
  static const lanternGold = Color(0xFFD6A95E);
  static const ink = Color(0xFF253C3B);
  static const walnut = Color(0xFF38271C);
  static const path = 'assets/golden_valley_beta';

  GoldenValleyUi({super.key, required super.child}) : super(notifier: _changes);

  static bool enabled(BuildContext context) {
    context.dependOnInheritedWidgetOfExactType<GoldenValleyUi>();
    return TileStyle.on;
  }

  static BoardSkin skin(BuildContext context) {
    context.dependOnInheritedWidgetOfExactType<GoldenValleyUi>();
    return TileStyle.active;
  }

  // Colors still distinguish the game actions. Dark top tones keep ivory text readable.
  static Color actionTone(Color original) => Color.lerp(original, lanternTeal, 0.62)!;

  static BorderSide line([double opacity = 0.55]) =>
      BorderSide(color: brass.withValues(alpha: opacity));

  static BoxDecoration surface(double radius,
      {bool solid = false, bool selected = false, bool rim = true,
      double strength = 1, Color? tone}) {
    final base = tone ?? lanternTeal;
    return BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      gradient: solid ? LinearGradient(
        begin: Alignment.topCenter, end: Alignment.bottomCenter,
        colors: [Color.lerp(base, paleBrass, 0.08)!, Color.lerp(base, const Color(0xFF0A232B), 0.28)!],
      ) : null,
      border: rim ? Border.all(
        color: brass.withValues(alpha: (selected ? 0.92 : solid ? 0.60 : 0.38) * strength),
        width: selected ? 1.25 : 1,
      ) : null,
    );
  }

  /// Transparent controls only draw an edge. Their existing fill and hit target
  /// are untouched. No bitmap borders to stretch across different shapes.
  static Widget texture(BuildContext context, Widget child, double radius,
      {bool round = false, bool solid = false, bool selected = false, double strength = 1}) {
    if (!enabled(context)) return child;
    return DecoratedBox(
      decoration: surface(round ? 999 : radius, solid: solid, selected: selected, strength: strength),
      child: child,
    );
  }

  static Widget outline(BuildContext context, Widget child, double radius, {bool selected = false}) =>
      texture(context, child, radius, selected: selected);

  static ThemeData finish(ThemeData base) {
    final touch = WidgetStateProperty.resolveWith<Color?>((states) {
      if (states.contains(WidgetState.pressed) || states.contains(WidgetState.selected)) {
        return brass.withValues(alpha: 0.19);
      }
      if (states.contains(WidgetState.hovered) || states.contains(WidgetState.focused)) {
        return brass.withValues(alpha: 0.12);
      }
      return null;
    });
    ButtonStyle styled(ButtonStyle? original, {bool round = false, bool solid = false, bool rim = true}) =>
        (original ?? const ButtonStyle()).copyWith(
          side: const WidgetStatePropertyAll(BorderSide.none),
          elevation: solid ? const WidgetStatePropertyAll(0) : null,
          overlayColor: touch,
          foregroundColor: solid ? WidgetStateProperty.resolveWith<Color?>((states) =>
            states.contains(WidgetState.disabled) ? null : parchment) : null,
          backgroundColor: solid ? const WidgetStatePropertyAll(Colors.transparent) : null,
          backgroundBuilder: (context, states, child) {
            final disabled = states.contains(WidgetState.disabled);
            return DecoratedBox(
              decoration: surface(round ? 999 : 11,
                solid: solid && !disabled, rim: rim,
                selected: states.contains(WidgetState.selected) || states.contains(WidgetState.focused),
                strength: disabled ? 0.38 : 1),
              child: child ?? const SizedBox.shrink(),
            );
          },
        );
    return base.copyWith(
      colorScheme: base.colorScheme.copyWith(primary: lanternTeal, onPrimary: parchment,
        secondaryContainer: const Color(0xFFE6DDC7), onSecondaryContainer: ink),
      filledButtonTheme: FilledButtonThemeData(style: styled(base.filledButtonTheme.style, solid: true)),
      elevatedButtonTheme: ElevatedButtonThemeData(style: styled(base.elevatedButtonTheme.style, solid: true)),
      outlinedButtonTheme: OutlinedButtonThemeData(style: styled(base.outlinedButtonTheme.style)),
      textButtonTheme: TextButtonThemeData(style: styled(base.textButtonTheme.style, rim: false)),
      iconButtonTheme: IconButtonThemeData(style: styled(base.iconButtonTheme.style, round: true, rim: false)),
      segmentedButtonTheme: SegmentedButtonThemeData(style:
        (base.segmentedButtonTheme.style ?? const ButtonStyle()).copyWith(
          side: WidgetStatePropertyAll(line(0.52)), overlayColor: touch)),
      tabBarTheme: base.tabBarTheme.copyWith(overlayColor: touch, indicatorColor: brass),
      chipTheme: base.chipTheme.copyWith(side: line(0.46)),
      dialogTheme: base.dialogTheme.copyWith(backgroundColor: parchment, surfaceTintColor: Colors.transparent),
      navigationBarTheme: base.navigationBarTheme.copyWith(overlayColor: touch),
      switchTheme: base.switchTheme.copyWith(overlayColor: touch,
        trackOutlineColor: WidgetStatePropertyAll(brass.withValues(alpha: 0.45))),
      checkboxTheme: base.checkboxTheme.copyWith(overlayColor: touch),
      radioTheme: base.radioTheme.copyWith(overlayColor: touch),
      floatingActionButtonTheme: base.floatingActionButtonTheme.copyWith(splashColor: brass.withValues(alpha: 0.20)),
    );
  }
}
