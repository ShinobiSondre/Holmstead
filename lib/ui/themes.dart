import 'package:flutter/material.dart';

import '../engine/types.dart';
import '../net/saved_games.dart';
import '../store/plus.dart';
import 'i18n.dart';

/// A look for the board: land colors, the beach, and a tint over the sea.
class BoardTheme {
  final String id;
  final String nameEn, nameNo;
  final Map<Terrain, Color> terrain;
  final Color sand;
  final Color waterTint;
  final double tint;

  /// Free for everyone, or part of Holmstead Plus.
  final bool free;
  const BoardTheme({
    required this.id,
    required this.nameEn,
    required this.nameNo,
    this.terrain = const {},
    this.sand = const Color(0xFFE9D7A6),
    this.waterTint = const Color(0x00000000),
    this.tint = 0,
    this.free = false,
  });

  String get name => tr(nameEn, nameNo);
}

/// Every board theme, and the one in use on this phone.
class Themes extends ValueNotifier<String> {
  Themes() : super('classic');
  static final instance = Themes();

  static const all = <BoardTheme>[
    BoardTheme(id: 'classic', nameEn: 'Classic', nameNo: 'Klassisk', free: true),
    BoardTheme(
      id: 'autumn',
      nameEn: 'Autumn',
      nameNo: 'Høst',
      terrain: {
        Terrain.forest: Color(0xFFB5541C),
        Terrain.pasture: Color(0xFFA9B64A),
        Terrain.fields: Color(0xFFE09B2D),
        Terrain.hills: Color(0xFF9C3D23),
        Terrain.mountains: Color(0xFF7C7A86),
        Terrain.desert: Color(0xFFD9B98A),
      },
      sand: Color(0xFFE3C48F),
      waterTint: Color(0xFF3E5A4C),
      tint: 0.35,
    ),
    BoardTheme(
      id: 'winter',
      nameEn: 'Winter',
      nameNo: 'Vinter',
      terrain: {
        Terrain.forest: Color(0xFF2E6B5E),
        Terrain.pasture: Color(0xFFCFE3D6),
        Terrain.fields: Color(0xFFE8DDB0),
        Terrain.hills: Color(0xFFB37A68),
        Terrain.mountains: Color(0xFFD7E4F0),
        Terrain.desert: Color(0xFFF2EEE6),
      },
      sand: Color(0xFFF7F9FC),
      waterTint: Color(0xFF9CC9E8),
      tint: 0.4,
    ),
    BoardTheme(
      id: 'volcano',
      nameEn: 'Volcano',
      nameNo: 'Vulkan',
      terrain: {
        Terrain.forest: Color(0xFF2F5130),
        Terrain.pasture: Color(0xFF6F8A3A),
        Terrain.fields: Color(0xFFC98B2B),
        Terrain.hills: Color(0xFFD9481F),
        Terrain.mountains: Color(0xFF4A4448),
        Terrain.desert: Color(0xFF5E514A),
      },
      sand: Color(0xFF3B3533),
      waterTint: Color(0xFF0E3B44),
      tint: 0.45,
    ),
    BoardTheme(
      id: 'candy',
      nameEn: 'Candy',
      nameNo: 'Godteri',
      terrain: {
        Terrain.forest: Color(0xFF6FCF97),
        Terrain.pasture: Color(0xFFB8F2C9),
        Terrain.fields: Color(0xFFFFE08A),
        Terrain.hills: Color(0xFFFF9AA2),
        Terrain.mountains: Color(0xFFC3B1E1),
        Terrain.desert: Color(0xFFFFE9D1),
      },
      sand: Color(0xFFFFF4E6),
      waterTint: Color(0xFFFF9ECF),
      tint: 0.3,
    ),
    BoardTheme(
      id: 'tropics',
      nameEn: 'Tropics',
      nameNo: 'Tropene',
      terrain: {
        Terrain.forest: Color(0xFF138A4B),
        Terrain.pasture: Color(0xFF7ED957),
        Terrain.fields: Color(0xFFFFC93C),
        Terrain.hills: Color(0xFFE86A33),
        Terrain.mountains: Color(0xFF8D99AE),
        Terrain.desert: Color(0xFFFFE5A8),
      },
      sand: Color(0xFFFFF0C2),
      waterTint: Color(0xFF00D1C1),
      tint: 0.35,
    ),
  ];

  /// The theme the board uses: the chosen one, if it's free or Plus is owned.
  static BoardTheme get current {
    final t = all.firstWhere((t) => t.id == instance.value, orElse: () => all.first);
    return t.free || Plus.instance.owned ? t : all.first;
  }

  Future<void> load() async {
    final saved = (await SavedGames.choices())['theme'];
    if (saved is String && all.any((t) => t.id == saved)) value = saved;
  }

  void set(String id) {
    if (value == id) return;
    value = id;
    SavedGames.remember({'theme': id});
  }
}
