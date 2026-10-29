import 'dart:math';

import 'game.dart';
import 'types.dart';

/// How good a corner is for a player's next settlement (or city), the way a
/// strong player thinks about it. Used for the placement help stars and by
/// the computer players.
///
/// - Production: the dots of each number around the corner, worth more for
///   resources that are scarce on this board.
/// - Fit: resources the player doesn't produce yet are worth more than more
///   of what they already have, and the classic pairs (lumber + brick to
///   expand, grain + ore for cities) get a bonus. This matters most for the
///   second settlement, which has to complete the first.
/// - Spread: numbers the player already has are worth a little less, so one
///   roll doesn't decide everything.
/// - Harbors that fit the production, room to grow, the robber, and (for the
///   second settlement) the cards it pays at once.
double placementScore(Game g, int p, int v) {
  final board = g.board;
  final vertex = board.vertices[v];

  // What the board makes of each resource, to judge scarcity.
  final boardPips = {for (final r in Resource.basics) r: 0};
  for (final h in board.hexes) {
    final r = h.terrain.resource;
    if (r != null && boardPips.containsKey(r)) boardPips[r] = boardPips[r]! + _pips(h.number);
  }
  final avg = boardPips.values.fold(0, (a, b) => a + b) / boardPips.length;

  // What the player already makes, and on which numbers.
  final have = {for (final r in Resource.basics) r: 0.0};
  final myNumbers = <int, int>{};
  var owned = 0;
  for (var w = 0; w < g.vertexOwner.length; w++) {
    if (g.vertexOwner[w] != p) continue;
    owned++;
    final mult = g.vertexBuilding[w] == Building.city ? 2 : 1;
    for (final h in board.vertices[w].hexes) {
      final hex = board.hexes[h];
      final r = hex.terrain.resource;
      if (hex.number == null) continue;
      if (r != null && have.containsKey(r)) have[r] = have[r]! + _pips(hex.number) * mult;
      myNumbers[hex.number!] = (myNumbers[hex.number!] ?? 0) + 1;
    }
  }

  var score = 0.0;
  final here = <Resource, double>{};
  var goldPips = 0;
  for (final h in vertex.hexes) {
    final hex = board.hexes[h];
    if (hex.isSea || hex.number == null) continue;
    if (g.fog.contains(h) || g.barbarians.containsKey(h)) continue;
    var pips = _pips(hex.number).toDouble();
    if (h == g.robberHex) pips *= 0.5;
    // The same number twice: a little less, it all comes at once or not at all.
    if (myNumbers.containsKey(hex.number)) pips *= 0.85;
    if (hex.terrain == Terrain.gold) {
      goldPips += pips.round();
      continue;
    }
    final r = hex.terrain.resource;
    if (r == null || !have.containsKey(r)) continue;
    here[r] = (here[r] ?? 0) + pips;
  }

  for (final MapEntry(key: r, value: pips) in here.entries) {
    final scarcity = boardPips[r]! == 0 ? 1.0 : (avg / boardPips[r]!).clamp(0.7, 1.6);
    // Diminishing returns: the more you have, the less each dot adds.
    final fit = 1 / (1 + have[r]! / 8);
    score += pips * scarcity * (0.55 + 0.75 * fit);
    if (have[r]! == 0) score += 1.5; // A new resource.
  }
  score += goldPips * 1.3;

  // The pairs that win games.
  bool after(Resource r) => have[r]! > 0 || here.containsKey(r);
  bool before(Resource r) => have[r]! > 0;
  if (after(Resource.wood) && after(Resource.brick) && !(before(Resource.wood) && before(Resource.brick))) score += 2;
  if (after(Resource.wheat) && after(Resource.ore) && !(before(Resource.wheat) && before(Resource.ore))) score += 2;
  final kinds = Resource.basics.where(after).length;
  score += kinds * (owned >= 1 ? 0.8 : 0.3);

  // Harbors: a 2:1 for something you make a lot of, or a 3:1.
  final port = vertex.port;
  if (port != null) {
    if (port.resource == null) {
      score += 1.2;
    } else {
      final make = (have[port.resource] ?? 0) + (here[port.resource] ?? 0);
      score += 0.25 * make;
    }
  }

  // Room to grow: free corners two steps away.
  var room = 0;
  for (final n in vertex.neighbors) {
    for (final m in board.vertices[n].neighbors) {
      if (m == v || !board.vertices[m].isLand || g.vertexOwner[m] != null) continue;
      if (board.vertices[m].neighbors.any((x) => g.vertexOwner[x] != null)) continue;
      room++;
    }
  }
  score += min(room, 4) * 0.3;

  // The second settlement pays its cards straight away.
  if (g.phase == Phase.setupSettlement && g.setupRound == 2) score += 0.4 * here.length;
  return score;
}

int _pips(int? n) => n == null || n == 7 ? 0 : 6 - (7 - n).abs();
