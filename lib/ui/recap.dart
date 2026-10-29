import 'dart:math';

import 'package:flutter/material.dart';

import '../engine/game.dart';
import '../engine/types.dart';
import '../net/profile_file.dart';
import 'game_controller.dart';
import 'i18n.dart';
import 'palette.dart';
import 'panels.dart';
import 'stats.dart';

/// A fun award at the end of a game: "Luckiest roller", "Most robbed"...
class GameAward {
  final IconData icon;
  final String title, detail;
  final int player;
  const GameAward(this.icon, this.title, this.player, this.detail);
}

/// The awards for a finished game, worked out from what happened.
List<GameAward> gameAwards(Game g) {
  final s = GameStats(g);
  final out = <GameAward>[];
  int? top(int Function(PlayerStats p) by) {
    var best = 0;
    int? who;
    var tie = false;
    for (var i = 0; i < s.players.length; i++) {
      final v = by(s.players[i]);
      if (v > best) {
        best = v;
        who = i;
        tie = false;
      } else if (v == best && v > 0) {
        tie = true;
      }
    }
    return tie ? null : who;
  }

  final lucky = top((p) => p.produced.total);
  if (lucky != null) {
    out.add(GameAward(Icons.casino, tr('Luckiest roller', 'Mest flaks med terningene'), lucky,
        tr('${s.players[lucky].produced.total} cards from the dice', '${s.players[lucky].produced.total} kort fra terningene')));
  }
  final robbed = top((p) => p.robbed);
  if (robbed != null) {
    out.add(GameAward(Icons.sentiment_very_dissatisfied, tr('Most robbed', 'Mest ranet'), robbed,
        tr('robbed ${s.players[robbed].robbed} times', 'ranet ${s.players[robbed].robbed} ganger')));
  }
  final thief = top((p) => p.stole);
  if (thief != null) {
    out.add(GameAward(Icons.local_police, tr('Master thief', 'Mestertyv'), thief,
        tr('stole ${s.players[thief].stole} cards', 'stjal ${s.players[thief].stole} kort')));
  }
  final trader = top((p) => p.trades + p.bankTrades);
  if (trader != null) {
    final n = s.players[trader].trades + s.players[trader].bankTrades;
    out.add(GameAward(Icons.swap_horiz, tr('Biggest trader', 'Største handelsmann'), trader, tr('$n trades', '$n bytter')));
  }
  final builder = top((p) => p.built.values.fold(0, (a, b) => a + b));
  if (builder != null) {
    final n = s.players[builder].built.values.fold(0, (a, b) => a + b);
    out.add(GameAward(Icons.construction, tr('Busy builder', 'Flittig bygger'), builder, tr('built $n pieces', 'bygde $n brikker')));
  }
  final cards = top((p) => p.devCards);
  if (cards != null) {
    out.add(GameAward(Icons.auto_awesome, tr('Card collector', 'Kortsamler'), cards,
        tr('${s.players[cards].devCards} development cards', '${s.players[cards].devCards} utviklingskort')));
  }
  return out;
}

/// The end-of-game recap: the awards, and a chart of everyone's points.
class RecapView extends StatelessWidget {
  final GameController c;
  const RecapView(this.c, {super.key});

  @override
  Widget build(BuildContext context) {
    final awards = gameAwards(c.game);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      if (awards.isNotEmpty) ...[
        Text(tr('Awards', 'Utmerkelser'), style: const TextStyle(fontWeight: FontWeight.w900)),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final a in awards)
            Container(
              padding: const EdgeInsets.fromLTRB(6, 4, 10, 4),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: c.colorOf(a.player), width: 2),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                PlayerAvatar(c.nameOf(a.player), c.colorOf(a.player), size: 26),
                const SizedBox(width: 6),
                Icon(a.icon, size: 16, color: Palette.inkSoft),
                const SizedBox(width: 4),
                Flexible(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(a.title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
                    Text(a.detail, style: const TextStyle(fontSize: 11, color: Palette.inkSoft)),
                  ]),
                ),
              ]),
            ),
        ]),
      ],
      if (c.pointsHistory.length >= 2) ...[
        const SizedBox(height: 12),
        Text(tr('Points over the game', 'Poeng gjennom spillet'), style: const TextStyle(fontWeight: FontWeight.w900)),
        const SizedBox(height: 6),
        SizedBox(
          height: 120,
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 1400),
            curve: Curves.easeOutCubic,
            builder: (context, k, _) => CustomPaint(
              size: Size.infinite,
              painter: _ScoreChart(c.pointsHistory, [for (var p = 0; p < c.game.playerCount; p++) c.colorOf(p)], k),
            ),
          ),
        ),
      ],
    ]);
  }
}

/// Everyone's points turn by turn, drawn in as the recap opens.
class _ScoreChart extends CustomPainter {
  final List<List<int>> history;
  final List<Color> colors;
  final double k;
  _ScoreChart(this.history, this.colors, this.k);

  @override
  void paint(Canvas canvas, Size size) {
    final most = max(1, history.expand((r) => r).fold(0, max));
    const left = 22.0, bottom = 14.0;
    final w = size.width - left, h = size.height - bottom;
    final grid = Paint()
      ..color = Palette.panelBorder
      ..strokeWidth = 1;
    for (var v = 0; v <= most; v += max(1, (most / 4).ceil())) {
      final y = h - h * v / most;
      canvas.drawLine(Offset(left, y), Offset(size.width, y), grid);
      final tp = TextPainter(
        text: TextSpan(text: '$v', style: const TextStyle(fontSize: 10, color: Palette.inkSoft)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(0, y - tp.height / 2));
    }
    final turns = history.length - 1;
    final shown = turns * k;
    for (var p = 0; p < colors.length; p++) {
      final path = Path();
      for (var i = 0; i <= shown.floor() && i < history.length; i++) {
        final pt = Offset(left + w * i / turns, h - h * history[i][p] / most);
        i == 0 ? path.moveTo(pt.dx, pt.dy) : path.lineTo(pt.dx, pt.dy);
      }
      final i = shown.floor();
      if (i < turns) {
        final f = shown - i;
        final a = Offset(left + w * i / turns, h - h * history[i][p] / most);
        final b = Offset(left + w * (i + 1) / turns, h - h * history[i + 1][p] / most);
        path.lineTo(a.dx + (b.dx - a.dx) * f, a.dy + (b.dy - a.dy) * f);
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeJoin = StrokeJoin.round
          ..color = colors[p],
      );
    }
    final tp = TextPainter(
      text: TextSpan(text: tr('turns', 'turer'), style: const TextStyle(fontSize: 10, color: Palette.inkSoft)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(size.width - tp.width, size.height - tp.height));
  }

  @override
  bool shouldRepaint(_ScoreChart old) => old.k != k;
}

// --- Records and badges ---------------------------------------------------------

/// A badge a player can earn, kept with their profile.
class HexBadge {
  final String id;
  final IconData icon;
  final String Function() name, how;
  const HexBadge(this.id, this.icon, this.name, this.how);
}

final badges = <HexBadge>[
  HexBadge('first_win', Icons.emoji_events, () => tr('First victory', 'Første seier'), () => tr('Win a game', 'Vinn et spill')),
  HexBadge('five_wins', Icons.military_tech, () => tr('Seasoned settler', 'Erfaren nybygger'), () => tr('Win 5 games', 'Vinn 5 spill')),
  HexBadge('road', Icons.add_road, () => tr('Road builder', 'Veibygger'), () => tr('End a game with Longest Road', 'Avslutt et spill med Lengste vei')),
  HexBadge('army', Icons.shield, () => tr('General', 'General'), () => tr('End a game with Largest Army', 'Avslutt et spill med Største hær')),
  HexBadge('cities', Icons.location_city, () => tr('City planner', 'Byplanlegger'), () => tr('Have 4 cities in one game', 'Ha 4 byer i ett spill')),
  HexBadge('trader', Icons.swap_horiz, () => tr('Merchant', 'Kjøpmann'), () => tr('Make 6 trades in one game', 'Gjør 6 bytter i ett spill')),
  HexBadge('comeback', Icons.trending_up, () => tr('Comeback', 'Comeback'), () => tr('Win after being last halfway through', 'Vinn etter å ha ligget sist halvveis')),
  HexBadge('quick', Icons.bolt, () => tr('Lightning', 'Lynrask'), () => tr('Win in 25 turns or fewer', 'Vinn på 25 turer eller færre')),
  HexBadge('ten_games', Icons.favorite, () => tr('Regular', 'Stamgjest'), () => tr('Play 10 games', 'Spill 10 spill')),
];

/// Wins, games and badges kept in the profile file.
class PlayerRecord {
  final int played, won;
  final Set<String> badges;
  const PlayerRecord(this.played, this.won, this.badges);

  static PlayerRecord from(Map<String, Object?>? profile) {
    final r = profile?['record'];
    if (r is! Map) return const PlayerRecord(0, 0, {});
    return PlayerRecord(
      (r['played'] as num?)?.toInt() ?? 0,
      (r['won'] as num?)?.toInt() ?? 0,
      {for (final b in (r['badges'] as List?) ?? const []) '$b'},
    );
  }

  Map<String, Object?> toJson() => {'played': played, 'won': won, 'badges': badges.toList()};
}

/// Adds a finished game to the profile of player [me] on this phone and
/// returns the badges earned for the first time.
Future<List<HexBadge>> recordGame(GameController c, int me) async {
  final g = c.game;
  final profile = await ProfileFile.load();
  final old = PlayerRecord.from(profile);
  final won = g.winner == me;
  final s = GameStats(g);
  final earned = <String>{
    if (won) 'first_win',
    if (won && old.won + 1 >= 5) 'five_wins',
    if (g.longestRoadHolder == me) 'road',
    if (g.largestArmyHolder == me) 'army',
    if ([for (var v = 0; v < g.vertexOwner.length; v++) if (g.vertexOwner[v] == me && g.vertexBuilding[v] == Building.city) v].length >= 4) 'cities',
    if (s.players[me].trades + s.players[me].bankTrades >= 6) 'trader',
    if (won && g.turn <= 25) 'quick',
    if (old.played + 1 >= 10) 'ten_games',
    if (won && _wasLastHalfway(c.pointsHistory, me)) 'comeback',
  };
  final fresh = earned.difference(old.badges);
  final now = PlayerRecord(old.played + 1, old.won + (won ? 1 : 0), {...old.badges, ...earned});
  await ProfileFile.update({'record': now.toJson()});
  return [for (final b in badges) if (fresh.contains(b.id)) b];
}

bool _wasLastHalfway(List<List<int>> history, int me) {
  if (history.length < 4) return false;
  final mid = history[history.length ~/ 2];
  return mid.every((v) => v >= mid[me]) && mid.where((v) => v == mid[me]).length == 1;
}

/// Shows the player's record and all badges, earned ones in color.
Future<void> showRecord(BuildContext context, PlayerRecord r) => showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Your record', 'Dine resultater')),
        content: SizedBox(
          width: 380,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(tr('${r.won} wins in ${r.played} games', '${r.won} seire på ${r.played} spill'),
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
              const SizedBox(height: 12),
              for (final b in badges)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    backgroundColor: r.badges.contains(b.id) ? Palette.gold : Palette.panelBorder,
                    child: Icon(b.icon, color: r.badges.contains(b.id) ? Palette.ink : Colors.white),
                  ),
                  title: Text(b.name(), style: TextStyle(fontWeight: FontWeight.w800, color: r.badges.contains(b.id) ? Palette.ink : Palette.inkSoft)),
                  subtitle: Text(b.how()),
                ),
            ]),
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Close', 'Lukk')))],
      ),
    );
