import 'events.dart';
import 'types.dart';

/// Lower and upper bound for how many of a resource a player can be holding.
class CountRange {
  final int min, max;
  const CountRange(this.min, this.max);
  bool get isExact => min == max;

  @override
  String toString() => isExact ? '$min' : '$min-$max';
}

/// Counts every player's resource cards from one player's point of view,
/// using only what that player could see at the table.
///
/// Everything is public except what gets stolen with the robber. For steals
/// the viewer wasn't part of, the tracker keeps every hand combination that is
/// still possible ("worlds"). Later spending rules some of them out, and the
/// UI shows a range wherever the remaining worlds disagree.
class CardTracker {
  final int playerCount;
  final int viewer;

  /// Each world is a flat list: index player * _n + resource.
  List<List<int>> _worlds;
  int _processed = 0;

  /// Set if the number of worlds had to be capped. Ranges may then be too narrow.
  bool approximate = false;

  static const _maxWorlds = 2000;
  static final _n = Resource.values.length;

  CardTracker(this.playerCount, this.viewer) : _worlds = [List.filled(playerCount * _n, 0)];

  int get worldCount => _worlds.length;

  /// Applies any events added since the last call.
  void sync(List<GameEvent> events) {
    for (; _processed < events.length; _processed++) {
      _apply(events[_processed]);
    }
  }

  CountRange range(int player, Resource r) {
    final i = player * _n + r.index;
    var lo = 1 << 30, hi = 0;
    for (final w in _worlds) {
      if (w[i] < lo) lo = w[i];
      if (w[i] > hi) hi = w[i];
    }
    return CountRange(lo, hi);
  }

  /// True if the tracker knows this player's hand exactly.
  bool isExact(int player) => Resource.values.every((r) => range(player, r).isExact);

  void _apply(GameEvent e) {
    switch (e) {
      case Produced(:final gains):
        gains.forEach((p, set) => _delta(p, set));
      case Built(:final player, :final cost):
        if (cost.isNotEmpty) _delta(player, _neg(cost));
      case DevCardBought(:final player):
        _delta(player, _neg(Costs.devCard));
      case BankTraded(:final player, :final gave, :final got):
        _delta(player, got - gave);
      case PlayersTraded(:final from, :final to, :final fromGave, :final toGave):
        _delta(from, toGave - fromGave);
        _delta(to, fromGave - toGave);
      case Discarded(:final player, :final cards):
        _delta(player, _neg(cards));
      case CamelBidMade(:final player, :final votes):
        _delta(player, _neg(votes));
      case GuardHired(:final player, :final cost):
        _delta(player, _neg(cost));
      case HexDiscovered(:final player, :final resource):
        if (resource != null) _delta(player, ResourceSet.single(resource));
      case LairAttacked(:final player):
        _delta(player, _neg(Costs.crew));
      case YearOfPlentyTaken(:final player, :final cards):
        _delta(player, cards);
      case GoldTaken(:final player, :final cards):
        _delta(player, cards);
      case CoinsSpent(:final player, :final resource):
        _delta(player, ResourceSet.single(resource));
      case MonopolyTaken(:final player, :final resource, :final takenFrom):
        _monopoly(player, resource, takenFrom);
      case Stolen(:final thief, :final victim, :final resource):
        if (e.visibleTo(viewer)) {
          _delta(thief, ResourceSet.single(resource));
          _delta(victim, ResourceSet.single(resource, -1));
        } else {
          _unknownSteal(thief, victim);
        }
      case ProgressGain(:final player, :final cards):
        _delta(player, cards);
      case CardsGiven(:final from, :final to, :final cards):
        if (e.visibleTo(viewer)) {
          _delta(from, _neg(cards));
          _delta(to, cards);
        } else {
          approximate = true;
        }
      // Knights & Barbarians costs that a progress card may have waived.
      case CityImproved() || KnightActivated() || KnightPromoted():
        approximate = true;
      default:
        break;
    }
  }

  ResourceSet _neg(ResourceSet s) => ResourceSet() - s;

  /// Applies a known change to every world, dropping worlds where it would
  /// leave a negative count (those worlds can't be the real one).
  void _delta(int p, ResourceSet d) {
    bool fits(List<int> w) => Resource.values.every((r) => w[p * _n + r.index] + d[r] >= 0);
    void applyTo(List<int> w) {
      for (final r in Resource.values) {
        final i = p * _n + r.index;
        w[i] = (w[i] + d[r]).clamp(0, 1 << 20);
      }
    }

    _filterThen(fits, applyTo);
  }

  void _monopoly(int p, Resource r, Map<int, int> takenFrom) {
    final total = takenFrom.values.fold(0, (a, b) => a + b);
    bool fits(List<int> w) => takenFrom.entries.every((e) => w[e.key * _n + r.index] == e.value);
    void applyTo(List<int> w) {
      for (final victim in takenFrom.keys) {
        w[victim * _n + r.index] = 0;
      }
      w[p * _n + r.index] += total;
    }

    _filterThen(fits, applyTo);
  }

  /// Keeps the worlds consistent with an event and applies it to them. If no
  /// world fits (which a consistent event log never causes), applies the
  /// change to every world and marks the tracker as approximate.
  void _filterThen(bool Function(List<int>) fits, void Function(List<int>) applyTo) {
    var kept = _worlds.where(fits).toList();
    if (kept.isEmpty) {
      approximate = true;
      kept = _worlds;
    }
    kept.forEach(applyTo);
    _worlds = _dedupe(kept);
  }

  List<List<int>> _dedupe(List<List<int>> worlds) {
    if (worlds.length < 2) return worlds;
    final seen = <String>{};
    return [for (final w in worlds) if (seen.add(w.join(','))) w];
  }

  void _unknownSteal(int thief, int victim) {
    final next = <List<int>>[];
    final seen = <String>{};
    for (final w in _worlds) {
      for (final r in Resource.values) {
        if (w[victim * _n + r.index] == 0) continue;
        final copy = List.of(w);
        copy[victim * _n + r.index]--;
        copy[thief * _n + r.index]++;
        if (seen.add(copy.join(','))) next.add(copy);
      }
    }
    _setWorlds(next);
  }

  void _setWorlds(List<List<int>> next) {
    if (next.isEmpty) {
      // A steal from an empty hand: can't happen with a consistent log.
      approximate = true;
      return;
    }
    if (next.length > _maxWorlds) {
      next = next.sublist(0, _maxWorlds);
      approximate = true;
    }
    _worlds = next;
  }
}
