import 'package:flutter/material.dart';

import '../store/plus.dart';
import 'detailed_tiles.dart';

/// The optional artwork follows the original detailed-skin setting. The
/// inherited signal refreshes open routes without resetting navigation or layout.
class GoldenValleyUi extends InheritedNotifier<Listenable> {
  static final _changes = Listenable.merge([TileStyle.instance, Plus.instance]);
  static const brass = Color(0xFFBA8A48);
  static const paleBrass = Color(0xFFF1D299);
  static const parchment = Color(0xFFF4E5C6);
  static const walnut = Color(0xFF38271C);
  static const path = 'assets/golden_valley_beta';

  GoldenValleyUi({super.key, required super.child}) : super(notifier: _changes);

  static bool enabled(BuildContext context) {
    context.dependOnInheritedWidgetOfExactType<GoldenValleyUi>();
    return TileStyle.on;
  }

}
