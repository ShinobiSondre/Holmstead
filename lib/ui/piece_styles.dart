import 'package:flutter/material.dart';

import '../net/saved_games.dart';
import '../store/plus.dart';
import 'game_controller.dart';
import 'i18n.dart';
import 'photos.dart';

/// The looks for houses, cities and roads in the detailed skin (Plus).
enum PieceStyle { farm, future, castle, japan, modern, mushroom }

String pieceStyleName(PieceStyle s) => switch (s) {
      PieceStyle.farm => tr('Farmstead', 'Gård'),
      PieceStyle.future => tr('Futuristic', 'Futuristisk'),
      PieceStyle.castle => tr('Castle', 'Borg'),
      PieceStyle.japan => tr('Japanese', 'Japansk'),
      PieceStyle.modern => tr('Modern', 'Moderne'),
      PieceStyle.mushroom => tr('Mushrooms', 'Sopphus'),
    };

IconData pieceStyleIcon(PieceStyle s) => switch (s) {
      PieceStyle.farm => Icons.cottage,
      PieceStyle.future => Icons.rocket_launch,
      PieceStyle.castle => Icons.castle,
      PieceStyle.japan => Icons.temple_buddhist,
      PieceStyle.modern => Icons.apartment,
      PieceStyle.mushroom => Icons.forest,
    };

/// The house style this player picked. Each Plus player's style goes to the
/// other phones with their picture, so everyone sees their pieces that way.
class PieceStyles extends ValueNotifier<PieceStyle> {
  PieceStyles() : super(PieceStyle.farm);
  static final instance = PieceStyles();

  Future<void> load() async {
    final v = (await SavedGames.flags())['pieceStyle'];
    if (v is String) value = PieceStyle.values.firstWhere((s) => s.name == v, orElse: () => PieceStyle.farm);
  }

  void set(PieceStyle s) {
    value = s;
    SavedGames.setFlags({'pieceStyle': s.name});
  }

  /// What this phone sends along with its picture (null: the farmstead).
  static String? get shared => Plus.instance.owned && instance.value != PieceStyle.farm ? instance.value.name : null;

  /// The style player [p]'s pieces are drawn in on this phone: their own
  /// choice on other phones, this phone's choice for this phone's player (and
  /// for everyone in a game on one phone).
  static PieceStyle forPlayer(GameController c, int p) {
    final mine = Plus.instance.owned ? instance.value : PieceStyle.farm;
    if (p < 0 || p >= c.game.playerCount) return PieceStyle.farm;
    if (!c.isNetworked || p == c.localSeat) return mine;
    final theirs = PhotoBook.instance.styleOf(c.nameOf(p));
    return PieceStyle.values.firstWhere((s) => s.name == theirs, orElse: () => PieceStyle.farm);
  }
}
