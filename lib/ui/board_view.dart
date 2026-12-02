import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../store/plus.dart';

import '../engine/board.dart';
import '../engine/game.dart';
import '../engine/types.dart';
import 'game_controller.dart';
import 'classic_tiles.dart';
import 'detailed_tiles.dart';
import 'detailed_pieces.dart';
import 'painted_skin.dart';
import 'piece_styles.dart';
import 'photos.dart';
import 'weather.dart';
import 'i18n.dart';
import 'palette.dart';
import 'pieces.dart';
import '../engine/strategy.dart';
import 'placement_help.dart';
import 'themes.dart';

part 'board_effects.dart';

/// The hex board. Fits itself to the available space, supports pinch zoom,
/// and turns taps into placements on highlighted spots.
class BoardView extends StatefulWidget {
  final GameController controller;

  /// Space at the edges kept clear when the whole board is shown (under the
  /// buttons and instructions). Zoomed in, the board still uses every pixel.
  final EdgeInsets fitInsets;

  /// Set to whether the board is zoomed in, so the screen can make room.
  final ValueNotifier<bool>? zoomed;

  /// Full-board mode: a double-tap on the board hides every button and panel
  /// and zooms in there; another double-tap brings them back and zooms out.
  final ValueNotifier<bool>? fullBoard;
  const BoardView({super.key, required this.controller, this.fitInsets = EdgeInsets.zero, this.zoomed, this.fullBoard});

  @override
  State<BoardView> createState() => _BoardViewState();
}

/// The light rippling on the sea floor (a GPU shader), loaded once.
ui.FragmentProgram? _causticsProgram;
bool _causticsAsked = false;

void _loadCaustics(VoidCallback ready) {
  if (_causticsAsked) return;
  _causticsAsked = true;
  ui.FragmentProgram.fromAsset('shaders/caustics.frag').then((p) {
    _causticsProgram = p;
    ready();
  }).catchError((_) {});
}

/// The lagoon behind the whole game screen: clear turquoise water, deeper
/// towards the edges, with light rippling across the sea floor. The board
/// draws the shallows and surf round the island on top of it.
class OceanBackdrop extends StatefulWidget {
  const OceanBackdrop({super.key});

  @override
  State<OceanBackdrop> createState() => _OceanBackdropState();
}

class _OceanBackdropState extends State<OceanBackdrop> with SingleTickerProviderStateMixin {
  final _time = ValueNotifier<double>(0);
  late final _ticker = createTicker(_tick);
  int? _paintSlot;

  void _tick(Duration elapsed) {
    if (PaintedSkin.on) {
      // The slow offshore swells don't need one full-screen vector repaint
      // per display refresh, particularly on high refresh-rate phones.
      final slot = TileStyle.moving.value
          ? (elapsed.inMicroseconds * 30 / Duration.microsecondsPerSecond).round()
          : elapsed.inMinutes;
      if (_paintSlot == slot) return;
      _paintSlot = slot;
    }
    _time.value = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
  }

  late final _appearance = Listenable.merge([
    TileStyle.instance, TileStyle.moving, PaintedSkin.assetsLoaded, Plus.instance, Themes.instance,
  ]);

  void _refreshAppearance() {
    _paintSlot = null;
    if (mounted) setState(() {});
  }
  ui.FragmentShader? _shader;

  @override
  void initState() {
    super.initState();
    _shader = _causticsProgram?.fragmentShader();
    _loadCaustics(() {
      if (mounted) setState(() => _shader = _causticsProgram?.fragmentShader());
    });
    _appearance.addListener(_refreshAppearance);
    _ticker.start();
  }

  @override
  void dispose() {
    _appearance.removeListener(_refreshAppearance);
    _ticker.dispose();
    _shader?.dispose();
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      painter: _OceanPainter(_time, _shader, (PaintedSkin.on, TileStyle.moving.value, Themes.instance.value)),
      size: Size.infinite,
    ),
  );
}

class _OceanPainter extends CustomPainter {
  final ValueNotifier<double> time;
  final ui.FragmentShader? shader;
  final (bool, bool, String) appearance;
  _OceanPainter(this.time, this.shader, this.appearance) : super(repaint: time);

  /// The water through the day, following the phone's clock: (hour,
  /// colors from the middle outwards, how bright the sea-floor light is,
  /// how many stars show).
  static const _sky = <(double, List<Color>, double, double)>[
    (0, [Color(0xFF1D4A6B), Color(0xFF123352), Color(0xFF081A30)], 0.3, 1),
    (5.5, [Color(0xFF1D4A6B), Color(0xFF123352), Color(0xFF081A30)], 0.3, 1),
    (7, [Color(0xFF8FCBD8), Color(0xFF4A8FB8), Color(0xFF2B4F80)], 0.7, 0.2),
    (9, [Color(0xFF5FD3D0), Color(0xFF2AA7BF), Color(0xFF155F8F)], 1, 0),
    (16.5, [Color(0xFF5FD3D0), Color(0xFF2AA7BF), Color(0xFF155F8F)], 1, 0),
    (18.5, [Color(0xFFE9AE74), Color(0xFF3E83B0), Color(0xFF1C4678)], 0.8, 0),
    (20, [Color(0xFF41658C), Color(0xFF244B75), Color(0xFF102A4A)], 0.5, 0.5),
    (21.5, [Color(0xFF1D4A6B), Color(0xFF123352), Color(0xFF081A30)], 0.3, 1),
    (24, [Color(0xFF1D4A6B), Color(0xFF123352), Color(0xFF081A30)], 0.3, 1),
  ];

  static (List<Color>, double, double) _now() {
    final d = DateTime.now();
    final h = d.hour + d.minute / 60;
    for (var i = 0; i < _sky.length - 1; i++) {
      final (a, ca, la, sa) = _sky[i];
      final (b, cb, lb, sb) = _sky[i + 1];
      if (h < a || h > b) continue;
      final k = b == a ? 0.0 : (h - a) / (b - a);
      return ([for (var j = 0; j < 3; j++) Color.lerp(ca[j], cb[j], k)!], la + (lb - la) * k, sa + (sb - sa) * k);
    }
    return (_sky.first.$2, _sky.first.$3, _sky.first.$4);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    var (colors, light, stars) = _now();
    final theme = Themes.current;
    final painted = PaintedSkin.on;
    if (painted) {
      const daytime = [Color(0xFF267C85), Color(0xFF1A5E73), Color(0xFF14435B)];
      const night = [Color(0xFF194659), Color(0xFF14384D), Color(0xFF0A2338)];
      final daylight = ((light - 0.3) / 0.7).clamp(0.0, 1.0).toDouble();
      colors = [for (var i = 0; i < 3; i++) Color.lerp(night[i], daytime[i], daylight)!];
    }
    if (theme.tint > 0) colors = [for (final c in colors) Color.lerp(c, theme.waterTint, theme.tint)!];
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, 0.05),
          radius: 0.95,
          colors: colors,
          stops: const [0.1, 0.5, 1],
        ).createShader(rect),
    );
    // The detailed skin (beta): the painted sea, rolling.
    if (painted) {
      PaintedSkin.sea(canvas, rect, time.value, light);
    }
    final caustics = shader;
    if (caustics != null && !painted) {
      caustics
        ..setFloat(0, time.value % 1000)
        ..setFloat(1, max(24.0, size.shortestSide / 11));
      canvas.drawRect(rect, Paint()
        ..shader = caustics
        ..color = Colors.white.withValues(alpha: light));
    }
    // At night, stars reflected on the water, twinkling.
    if (stars > 0.01 && (!painted || TileStyle.moving.value)) {
      final rng = Random(21);
      final t = time.value;
      for (var i = 0; i < 70; i++) {
        final p = Offset(rng.nextDouble() * size.width, rng.nextDouble() * size.height);
        final tw = 0.5 + 0.5 * sin(t * (0.6 + rng.nextDouble() * 1.6) + i);
        canvas.drawCircle(p, 0.8 + 1.4 * tw * rng.nextDouble(), Paint()..color = Colors.white.withValues(alpha: stars * (painted ? 0.56 : 1) * (0.15 + 0.6 * tw)));
      }
    }
  }

  @override
  bool shouldRepaint(_OceanPainter old) => old.shader != shader || old.appearance != appearance;
}

class _BoardViewState extends State<BoardView> with TickerProviderStateMixin {
  late final AnimationController _pulse =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat(reverse: true);

  final _ambientFrame = ValueNotifier<int>(0);
  late final _ambientClock = createTicker(_tickAmbient)..start();

  void _tickAmbient(Duration elapsed) {
    if (!PaintedSkin.on) return;
    // Touch, zoom, and gameplay effects keep their own display-rate clocks.
    final ms = elapsed.inMilliseconds;
    _ambientFrame.value = (ms * 30 / 1000).round();
  }
  late final _appearance = Listenable.merge([
    TileStyle.instance, TileStyle.moving, PaintedSkin.assetsLoaded,
    ClassicTiles.instance, Plus.instance, Themes.instance,
  ]);

  /// Pinch zoom, and the zoom-in that comes before placing on a phone.
  final _zoom = TransformationController();
  /// Ticks while animations play on the board.
  late final AnimationController _fx =
      AnimationController(vsync: this, duration: const Duration(seconds: 1))..addListener(_onFxTick);

  late final AnimationController _zoomAnim =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 260));
  Animation<Matrix4>? _zoomTween;

  /// On phones the spots are small under a finger, so the first tap zooms in
  /// on that area and only a tap while zoomed in places the piece.
  static bool get _zoomBeforePlacing =>
      defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;
  static const _placeZoom = 2.3;

  @override
  /// A new house style (this player's, or another player's picture with
  /// theirs) shows at once.
  void _restyled() {
    if (mounted) setState(() {});
  }

  void initState() {
    super.initState();
    _appearance.addListener(_restyled);
    _ambientClock;
    PieceStyles.instance.addListener(_restyled);
    PhotoBook.instance.addListener(_restyled);
    _zoomAnim.addListener(() {
      final t = _zoomTween;
      if (t != null) _zoom.value = t.value;
    });
    _zoom.addListener(() {
      final z = widget.zoomed;
      if (z != null) z.value = _zoom.value.getMaxScaleOnAxis() > 1.05;
    });
  }

  void _onFxTick() {
    final c = widget.controller;
    final now = DateTime.now();
    if (c.effects.every((e) => e.done(now))) {
      c.pruneEffects();
      _fx.stop();
    }
  }

  /// A quick shake of the board while the robber lands.
  Offset _shake(double u) {
    final now = DateTime.now();
    for (final e in widget.controller.effects.reversed) {
      if (e.kind != EffectKind.robber) continue;
      final t = e.progress(now) / 0.3;
      if (t < 0 || t >= 1) continue;
      return Offset(sin(t * pi * 9) * (1 - t) * u * 0.07, cos(t * pi * 7) * (1 - t) * u * 0.03);
    }
    return Offset.zero;
  }

  @override
  void dispose() {
    _appearance.removeListener(_restyled);
    PieceStyles.instance.removeListener(_restyled);
    PhotoBook.instance.removeListener(_restyled);
    _fx.dispose();
    _pulse.dispose();
    _ambientClock.dispose();
    _ambientFrame.dispose();
    _zoomAnim.dispose();
    _zoom.dispose();
    super.dispose();
  }

  void _animateZoom(Matrix4 to) {
    _zoomTween = Matrix4Tween(begin: _zoom.value, end: to)
        .animate(CurvedAnimation(parent: _zoomAnim, curve: Curves.easeOutCubic));
    _zoomAnim.forward(from: 0);
  }

  /// Zooms in to [scale] with [focus] (in board-view pixels) in the middle,
  /// kept inside the board.
  void _zoomTo(Offset focus, Size size, double scale) {
    final tx = (size.width / 2 - focus.dx * scale).clamp(size.width - size.width * scale, 0.0);
    final ty = (size.height / 2 - focus.dy * scale).clamp(size.height - size.height * scale, 0.0);
    _animateZoom(Matrix4(scale, 0, 0, 0, 0, scale, 0, 0, 0, 0, 1, 0, tx, ty, 0, 1));
  }

  bool get _zoomedIn => _zoom.value.getMaxScaleOnAxis() > 1.6;

  /// Set while zoomed in by a placing tap. Once there's nothing left to
  /// place (piece built, turn over) the board zooms back out.
  bool _zoomedForPlacing = false;

  /// The board's size last time, to notice a fold, unfold or turn.
  Size? _lastSize;

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return LayoutBuilder(builder: (context, constraints) {
      final size = Size(constraints.maxWidth, constraints.maxHeight);
      final geo = _BoardGeometry(c.game.board, size, widget.fitInsets);
      final plan = _plan;
      final planning = plan != null && DateTime.now().isBefore(_planUntil);
      if (planning && _lastSize != size) {
        // Just went full-board (or back): the board has its new size now, so
        // zoom in on the double-tapped spot, or back to where it was.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && identical(_plan, plan)) _runPlan(plan, size, geo);
        });
      } else if (!planning && _lastSize != null && _lastSize!.width != size.width && _zoom.value != Matrix4.identity()) {
        // Folding or unfolding the phone (or turning it) changes the board's
        // width; a zoom made for the old width would point at the wrong spot.
        // (The height changes all the time, as the hand grows and shrinks:
        // the zoom stays then. The board never zooms out by itself.)
        _zoomedForPlacing = false;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _zoom.value = Matrix4.identity();
        });
      }
      _geo = geo;
      _lastSize = size;
      // Lets cards fly out of the hex that made them, zoomed in or not.
      c.hexOnScreen = (hex) {
        final box = this.context.findRenderObject() as RenderBox?;
        if (box == null || !box.attached || !box.hasSize || hex < 0 || hex >= c.game.board.hexes.length) return null;
        return box.localToGlobal(MatrixUtils.transformPoint(_zoom.value, geo.hexCenter(hex)));
      };
      final targets = c.targets;
      // Spots lit up by tapping a road or a tile; gone once it's not time
      // to build any more.
      if (_quickShow != null && !c.canQuickBuild) _quickShow = null;
      final shown = _quickShow ?? targets;
      // After placing, the board stays zoomed in: the player zooms out
      // themselves when they want to (pinch).
      if (_zoomedForPlacing && targets.vertices.isEmpty && targets.edges.isEmpty) _zoomedForPlacing = false;
      if (c.effects.isNotEmpty && !_fx.isAnimating) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_fx.isAnimating) _fx.repeat();
        });
      }
      // Keep the legacy and classic rendering paths unchanged. Only the
      // full painted skin has both a sprite coastline and still terrain.
      final layered = PaintedSkin.coastReady && !ClassicTiles.on;
      final painter = _BoardPainter(c.game, c.pieceColors, geo, shown, _pulse, c.actingKnight, c.diceShow,
          help: PlacementHelp.instance.value && c.controls(c.game.currentPlayer),
          effects: c.effects,
          styles: [for (var p = 0; p < c.game.playerCount; p++) PieceStyles.forPlayer(c, p)],
          hints: _quickShow == null ? _buildHints(c) : BoardTargets.none,
          layeredGround: layered,
          repaintClock: PaintedSkin.on ? _ambientFrame : _pulse);
      final ground = layered ? _PaintedGround(geo, c.game.fog) : null;
      return InteractiveViewer(
        transformationController: _zoom,
        minScale: 1,
        // Pinch in far for a close look; double-tap still goes to a
        // comfortable zoom.
        maxScale: 8,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => _onTap(geo, targets, d.localPosition, size),
          child: AnimatedBuilder(
            animation: _fx,
            builder: (context, child) => Transform.translate(offset: _shake(geo.scale), child: child),
            child: Stack(children: [
              if (ground != null) ...[
                RepaintBoundary(child: CustomPaint(size: size, isComplex: true,
                    painter: _PaintedGroundPainter(ground, painter, terrain: false))),
                RepaintBoundary(key: const ValueKey('painted-surf-layer'),
                    child: CustomPaint(size: size, isComplex: true,
                    painter: _PaintedSurfPainter(ground))),
                RepaintBoundary(key: const ValueKey('painted-terrain-layer'),
                    child: CustomPaint(size: size, isComplex: true,
                      painter: _PaintedGroundPainter(ground, painter, terrain: true))),
              ],
              RepaintBoundary(key: const ValueKey('board-gameplay-layer'),
                  child: CustomPaint(size: size, painter: painter)),
              IgnorePointer(
                child: RepaintBoundary(child: CustomPaint(size: size, painter: _EffectsPainter(c, geo, _fx))),
              ),
            ]),
          ),
        ),
      );
    });
  }

  void _onTap(_BoardGeometry geo, BoardTargets targets, Offset pos, Size size) {
    final c = widget.controller;
    final b = c.game.board;
    final p = geo.toBoard(pos);

    // Placing on a phone: zoom in on the tapped area first.
    final placing = targets.vertices.isNotEmpty || targets.edges.isNotEmpty;
    if (_zoomBeforePlacing && placing && !_zoomedIn) {
      _zoomTo(pos, size, _placeZoom);
      _zoomedForPlacing = true;
      return;
    }

    int? nearest(Iterable<int> ids, Offset Function(int) at, double maxDist) {
      int? best;
      var bestD = maxDist;
      for (final id in ids) {
        final d = (at(id) - p).distance;
        if (d < bestD) {
          bestD = d;
          best = id;
        }
      }
      return best;
    }

    final v = nearest(targets.vertices, (id) => Offset(b.vertices[id].x, b.vertices[id].y), 0.45);
    if (v != null) return c.tapVertex(v);
    final e = nearest(targets.edges, (id) => geo.edgeMid(id), 0.45);
    if (e != null) {
      // By the water, where a road and a ship both fit: ask which.
      if (c.roadOrShipAt(e)) {
        _chooseRoadOrShip(pos).then((ship) {
          if (ship != null && mounted) c.placeRoadOrShip(e, ship: ship);
        });
        return;
      }
      return c.tapEdge(e);
    }
    final h = nearest(targets.hexes, (id) => Offset(b.hexes[id].x, b.hexes[id].y), 0.9);
    if (h != null) return c.tapHex(h);

    // On your turn, building by tapping the board:
    //  * spots lit up (by tapping a road or a tile): tap one to build there;
    //  * your own road: lights up where you can build on from it;
    //  * right on a corner or side: what can be built there;
    //  * inside a tile: lights up where you can build around it.
    final lit = _quickShow;
    if (lit != null) {
      final qv = nearest(lit.vertices, (id) => Offset(b.vertices[id].x, b.vertices[id].y), 0.45);
      final qe = qv == null ? nearest(lit.edges, (id) => geo.edgeMid(id), 0.45) : null;
      setState(() => _quickShow = null);
      if (qv != null || qe != null) {
        _buildNow(c.quickBuildsAt(vertex: qv, edge: qe), pos);
        return;
      }
      if (_isDoubleTap(pos)) _toggleFullBoard(p, size);
      return;
    }
    final spots = c.quickSpots;
    if (spots.vertices.isNotEmpty || spots.edges.isNotEmpty) {
      final mine = c.game.currentPlayer;
      final road = nearest(
          [for (var e = 0; e < b.edges.length; e++) if (c.game.edgeOwner[e] == mine || c.game.shipOwner[e] == mine) e],
          (id) => geo.edgeMid(id),
          0.3);
      final from = road == null ? null : c.quickFromRoad(road);
      if (from != null && (from.vertices.isNotEmpty || from.edges.isNotEmpty)) {
        _light(from, pos, size);
        return;
      }
      // A marked spot (you have the cards): build there at once. Any other
      // spot you could build on: what's needed, or the build menu.
      final hint = _buildHints(c);
      final hv = nearest(hint.vertices, (id) => Offset(b.vertices[id].x, b.vertices[id].y), 0.4);
      final he = hv == null ? nearest(hint.edges, (id) => geo.edgeMid(id), 0.35) : null;
      if (hv != null || he != null) {
        _buildNow(c.quickBuildsAt(vertex: hv, edge: he), pos);
        return;
      }
      final qv = nearest(spots.vertices, (id) => Offset(b.vertices[id].x, b.vertices[id].y), 0.3);
      final qe = qv == null ? nearest(spots.edges, (id) => geo.edgeMid(id), 0.25) : null;
      if ((qv != null || qe != null) && (!_zoomBeforePlacing || _zoomedIn)) {
        _buildNow(c.quickBuildsAt(vertex: qv, edge: qe), pos);
        return;
      }
      final hex = nearest([for (var h = 0; h < b.hexes.length; h++) h], (id) => Offset(b.hexes[id].x, b.hexes[id].y), 0.95);
      final around = hex == null ? null : c.quickAroundHex(hex);
      if (around != null && (around.vertices.isNotEmpty || around.edges.isNotEmpty)) {
        if (_isDoubleTap(pos)) {
          _toggleFullBoard(p, size);
          return;
        }
        _light(around, pos, size);
        return;
      }
    }

    // Two quick taps on the board where nothing can be placed: full-board
    // mode on or off. (Taps that place or pick something never count, so
    // a double-tap can't place a piece by accident.)
    if (_isDoubleTap(pos)) _toggleFullBoard(p, size);
  }

  /// Builds the first thing that fits (a road before a ship on a coast,
  /// what you have the cards for first); without the cards, says what's
  /// missing. No menu to tap through.
  void _buildNow(List<QuickBuild> options, [Offset? at]) {
    if (options.isEmpty) return;
    final c = widget.controller;
    // A road and a ship both fit and both are affordable: ask which. Only
    // water around: it's a ship (the only option).
    // On a coast (both a road and a ship fit) always ask, whatever the
    // cards: picking one you can't pay for says what's missing.
    final road = options.where((o) => o.kind == PieceKind.road).firstOrNull;
    final ship = options.where((o) => o.kind == PieceKind.ship).firstOrNull;
    if (road != null && ship != null && at != null) {
      _chooseRoadOrShip(at).then((isShip) {
        if (isShip != null && mounted) c.quickBuild(isShip ? ship : road);
      });
      return;
    }
    final pick = options.where((o) => o.affordable).firstOrNull ?? options.first;
    c.quickBuild(pick);
  }

  /// A little menu at [pos] (on the board): a road or a ship? Null if
  /// dismissed.
  Future<bool?> _chooseRoadOrShip(Offset pos) {
    final c = widget.controller;
    final color = c.colorOf(c.game.currentPlayer);
    final box = context.findRenderObject() as RenderBox?;
    final at = box == null ? pos : box.localToGlobal(pos);
    PopupMenuItem<bool> item(bool ship) => PopupMenuItem<bool>(
          value: ship,
          height: 52,
          child: Row(children: [
            PieceIcon(ship ? PieceKind.ship : PieceKind.road, color, size: 30),
            const SizedBox(width: 12),
            Text(ship ? tr('Ship', 'Skip') : tr('Road', 'Vei'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          ]),
        );
    return showMenu<bool>(
      context: context,
      position: RelativeRect.fromLTRB(at.dx - 60, at.dy - 20, at.dx + 60, at.dy + 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      items: [item(false), item(true)],
    );
  }

  /// Where the player could build right now, with the cards in hand (only
  /// on their turn, with no build button on).
  BoardTargets _buildHints(GameController c) {
    if (!c.canQuickBuild) return BoardTargets.none;
    final g = c.game, p = g.currentPlayer;
    return BoardTargets(
      vertices: {
        if (c.canBuild(PieceKind.settlement)) ...g.legalSettlementSpots(p),
        if (c.canBuild(PieceKind.city)) ...g.legalCitySpots(p),
      },
      edges: {
        if (c.canBuild(PieceKind.road)) ...g.legalRoadSpots(p),
        if (c.canBuild(PieceKind.ship)) ...g.legalShipSpots(p),
      },
    );
  }

  /// Whether this tap is the second of two quick ones in the same place.
  bool _isDoubleTap(Offset pos) {
    final now = DateTime.now();
    final last = _lastEmptyTap;
    if (last != null && now.difference(last.$1) < const Duration(milliseconds: 350) && (last.$2 - pos).distance < 48) {
      _lastEmptyTap = null;
      return true;
    }
    _lastEmptyTap = (now, pos);
    return false;
  }

  /// Spots lit up by tapping a road or a tile, to tap one and build there.
  BoardTargets? _quickShow;

  void _light(({Set<int> vertices, Set<int> edges}) spots, Offset pos, Size size) {
    setState(() => _quickShow = BoardTargets(vertices: spots.vertices, edges: spots.edges));
    // Phones: zoom in so the lit spots are easy to hit.
    if (_zoomBeforePlacing && !_zoomedIn) _zoomTo(pos, size, _placeZoom);
  }


  /// When and where the last tap that hit nothing was, to spot a double-tap.
  (DateTime, Offset)? _lastEmptyTap;

  /// What a double-tap asked for, done once the board has its new size:
  /// a spot to zoom in on (in board units), or the zoom to go back to.
  Object? _plan;
  DateTime _planUntil = DateTime(0);
  double _planScale = _placeZoom;

  /// The zoom (and position) from before the double-tap zoomed in.
  Matrix4? _beforeDouble;

  /// The board's geometry as last built.
  _BoardGeometry? _geo;

  void _runPlan(Object plan, Size size, _BoardGeometry geo) {
    if (plan is Offset) {
      _zoomTo(geo.toScreen(plan.dx, plan.dy), size, _planScale);
    } else if (plan is Matrix4) {
      _animateZoom(plan);
    }
  }

  void _toggleFullBoard(Offset boardPoint, Size size) {
    final full = widget.fullBoard;
    final Object plan;
    if (full == null ? _beforeDouble == null : !full.value) {
      // Zoom in, and remember where we were.
      _beforeDouble = _zoom.value.clone();
      _planScale = min(3.0, max(_placeZoom, _zoom.value.getMaxScaleOnAxis() * 1.5));
      plan = boardPoint;
      full?.value = true;
    } else {
      // Zoom back out to exactly where we were before.
      plan = _beforeDouble ?? Matrix4.identity();
      _beforeDouble = null;
      _zoomedForPlacing = false;
      full?.value = false;
    }
    _plan = plan;
    _planUntil = DateTime.now().add(const Duration(milliseconds: 900));
    // If the board keeps its size (nothing to hide around it), go now.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final geo = _geo, s = _lastSize;
      if (!mounted || !identical(_plan, plan) || geo == null || s == null || s != size) return;
      _runPlan(plan, s, geo);
    });
  }
}

/// Maps board units (hex circumradius = 1) to screen pixels.
class _BoardGeometry {
  final Board board;
  late final double scale;
  late final Offset origin;

  static const _margin = 1.15; // room for ports outside the coast

  _BoardGeometry(this.board, Size size, [EdgeInsets insets = EdgeInsets.zero]) {
    var minX = double.infinity, maxX = -double.infinity, minY = double.infinity, maxY = -double.infinity;
    for (final v in board.vertices) {
      minX = min(minX, v.x);
      maxX = max(maxX, v.x);
      minY = min(minY, v.y);
      maxY = max(maxY, v.y);
    }
    final w = maxX - minX + 2 * _margin, h = maxY - minY + 2 * _margin;
    // Fit inside the free part of the area; the rest is still drawn on.
    final free = Size(max(1, size.width - insets.horizontal), max(1, size.height - insets.vertical));
    scale = min(free.width / w, free.height / h);
    origin = Offset(insets.left + free.width / 2 - (minX + maxX) / 2 * scale,
        insets.top + free.height / 2 - (minY + maxY) / 2 * scale);
  }

  Offset toScreen(double x, double y) => origin + Offset(x * scale, y * scale);
  Offset toBoard(Offset screen) => (screen - origin) / scale;

  Offset vertex(int id) => toScreen(board.vertices[id].x, board.vertices[id].y);
  Offset hexCenter(int id) => toScreen(board.hexes[id].x, board.hexes[id].y);

  Offset edgeMid(int id) {
    final e = board.edges[id];
    final a = board.vertices[e.a], b = board.vertices[e.b];
    return Offset((a.x + b.x) / 2, (a.y + b.y) / 2);
  }

  final _hexPaths = <(int, double), Path>{};

  // Fixed board-space geometry survives animation ticks and stays sharp
  // when InteractiveViewer scales it. The old continuously sized wake is
  // deliberately not cached, since its radius changes every frame.
  Path hexPath(Hex h, double inset, {bool cache = true}) => cache
      ? _hexPaths.putIfAbsent((h.id, inset), () => _makeHexPath(h, inset))
      : _makeHexPath(h, inset);

  Path _makeHexPath(Hex h, double inset) {
    final path = Path();
    for (var i = 0; i < 6; i++) {
      final angle = (60 * i - 30) * pi / 180;
      final pt = toScreen(h.x + cos(angle) * inset, h.y + sin(angle) * inset);
      i == 0 ? path.moveTo(pt.dx, pt.dy) : path.lineTo(pt.dx, pt.dy);
    }
    return path..close();
  }
}

/// Invalidation depends on the actual board, fog, fit, and palette, not
/// on the timer, dice, hand, or whose turn it is.
class _PaintedGround {
  final _BoardGeometry geo;
  final Set<int> fog;
  final Color sand = Palette.sand;
  _PaintedGround(this.geo, Set<int> fog) : fog = Set.of(fog);

  // Orient each exposed edge so that the painted strip always faces land.
  late final List<List<Offset>> coasts = _traceCoasts();

  List<List<Offset>> _traceCoasts() {
    final edges = <(int, int)>[];
    for (final e in geo.board.edges) {
      final land = e.hexes.where((id) => geo.board.hexes[id].isLand).toList();
      if (land.length != 1 || fog.contains(land.single)) continue;
      final a = geo.vertex(e.a), b = geo.vertex(e.b);
      final d = b - a, inland = geo.hexCenter(land.single) - a;
      edges.add(d.dx * inland.dy - d.dy * inland.dx > 0
          ? (e.a, e.b) : (e.b, e.a));
    }
    final from = <int, List<(int, int)>>{}, to = <int, List<(int, int)>>{};
    for (final edge in edges) {
      (from[edge.$1] ??= []).add(edge);
      (to[edge.$2] ??= []).add(edge);
    }
    bool joins(int v) => from[v]?.length == 1 && to[v]?.length == 1;
    final pending = edges.toSet();
    final paths = <List<Offset>>[];
    void trace((int, int) first) {
      if (!pending.remove(first)) return;
      final points = [geo.vertex(first.$1), geo.vertex(first.$2)];
      var end = first.$2;
      while (joins(end)) {
        final edge = from[end]!.single;
        if (!pending.remove(edge)) break;
        end = edge.$2;
        points.add(geo.vertex(end));
      }
      paths.add(points);
    }
    // Trace open stretches first, then the remaining closed islands.
    for (final e in edges) {
      if (!joins(e.$1)) trace(e);
    }
    for (final e in edges) {
      trace(e);
    }
    return paths;
  }

  bool sameAs(_PaintedGround old) => identical(geo.board, old.geo.board)
      && geo.scale == old.geo.scale && geo.origin == old.geo.origin
      && sand == old.sand && setEquals(fog, old.fog);
}

class _PaintedGroundPainter extends CustomPainter {
  final _PaintedGround ground;
  final _BoardPainter board;
  final bool terrain;
  _PaintedGroundPainter(this.ground, this.board, {required this.terrain});

  @override
  void paint(Canvas canvas, Size size) {
    if (terrain) {
      board._paintTerrain(canvas, 0);
    } else {
      board._paintBeach(canvas, true, ground.coasts, 0);
    }
  }

  @override
  bool shouldRepaint(_PaintedGroundPainter old) => terrain != old.terrain || !ground.sameAs(old.ground);
}

class _PaintedSurfPainter extends CustomPainter {
  final _PaintedGround ground;
  _PaintedSurfPainter(this.ground);

  @override
  void paint(Canvas canvas, Size size) {
    for (final coast in ground.coasts) {
      PaintedSkin.coast(canvas, coast, ground.geo.scale);
    }
  }

  @override
  bool shouldRepaint(_PaintedSurfPainter old) => !ground.sameAs(old.ground);
}

class _BoardPainter extends CustomPainter {
  final Game game;
  final List<Color> colors;
  final _BoardGeometry geo;
  final BoardTargets targets;
  final Animation<double> pulse;
  final bool layeredGround;

  /// Strongholds: the knight picked to act, ringed.
  final int? selectedKnight;

  /// The dice still rolling: the numbers they hit aren't marked until they land.
  final DiceShow? dice;

  /// Placement help: show how good each corner is while placing.
  final bool help;

  /// Animations playing: pieces still falling and the robber still hopping
  /// are drawn by the animation, not here.
  final List<BoardEffect> effects;

  /// Each player's house style (Plus), when the detailed skin is on.
  final List<PieceStyle> styles;

  /// On your turn: where you could build right now with the cards you
  /// have, shown softly so it's clear the map can be tapped.
  final BoardTargets hints;

  PieceStyle _style(int p) => p < styles.length ? styles[p] : PieceStyle.farm;

  _BoardPainter(this.game, this.colors, this.geo, this.targets, this.pulse, this.selectedKnight, this.dice,
      {this.help = false, this.effects = const [], this.styles = const [], this.hints = BoardTargets.none, this.layeredGround = false, required Listenable repaintClock})
      : super(repaint: repaintClock);

  bool _arriving(EffectKind kind, bool Function(BoardEffect e) where, double until) {
    final now = DateTime.now();
    for (final e in effects) {
      if (e.kind != kind || !where(e)) continue;
      final t = e.progress(now);
      if (t < until) return true;
    }
    return false;
  }

  double get u => geo.scale;

  void _paintBeach(Canvas canvas, bool paintedCoast, List<List<Offset>> coasts, double now) {
    final board = game.board;
    // Sea hexes only keep a faint outline, so the water runs through them.
    for (final h in board.hexes) {
      if (!h.isSea) continue;
      canvas.drawPath(
          geo.hexPath(h, 0.99),
          Paint()
            ..color = Colors.white.withValues(alpha: 0.12)
            ..style = PaintingStyle.stroke
            ..strokeWidth = u * 0.025);
    }

    if (paintedCoast) {
      final shoreline = Path();
      for (final coast in coasts) {
        shoreline.addPath(PaintedSkin.roundedCoast(coast, u), Offset.zero);
      }
      if (coasts.isNotEmpty) PaintedSkin.shallows(canvas, shoreline, u);
    } else {
      Path coast(double scale) {
        final all = Path();
        for (final h in board.hexes) {
          if (h.isLand) all.addPath(geo.hexPath(h, scale, cache: false), Offset.zero);
        }
        return all;
      }

      canvas.drawPath(coast(1.55), Paint()..color = const Color(0xFFA0F0E6).withValues(alpha: 0.32));
      for (var k = 0; k < 3; k++) {
        final p = (now * 0.25 + k / 3) % 1.0;
        final ripple = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = u * 0.035
          ..color = Colors.white.withValues(alpha: 0.5 * sin(p * pi));
        for (final h in board.hexes) {
          if (h.isLand) canvas.drawPath(geo.hexPath(h, 1.18 + 0.32 * p, cache: false), ripple);
        }
      }
      canvas.drawPath(coast(1.19 + 0.025 * sin(now * 1.6)), Paint()..color = Colors.white.withValues(alpha: 0.55));
    }

    // Beach rim under the land.
    final sand = Paint()..color = Palette.sand;
    for (final h in board.hexes) {
      if (h.isLand && !game.fog.contains(h.id)) canvas.drawPath(geo.hexPath(h, 1.13), sand);
    }
  }

  void _paintTerrain(Canvas canvas, double now) {
    final board = game.board;
    // Holmstead Plus: detailed tiles where trees sway and sheep wander.
    final detailed = TileStyle.on;
    // Holmstead Plus: the classic board, painted tiles in cream frames.
    final classic = ClassicTiles.on;
    if (detailed && PaintedSkin.ready && !classic) {
      // Just enough contact shadow to separate the painted tiles without
      // changing hit targets, gaps, or the footprint of the board.
      // Two faint offset copies instead of a blur filter: a blur per tile
      // was redone on every frame.
      final shadow = Paint()..color = const Color(0x33302115);
      for (final h in board.hexes) {
        if (h.isSea || game.fog.contains(h.id) || !PaintedSkin.supports(h.terrain)) continue;
        final hex = geo.hexPath(h, 0.975);
        canvas.drawPath(hex.shift(Offset(u * 0.011, u * 0.014)), shadow);
        canvas.drawPath(hex.shift(Offset(u * 0.02, u * 0.025)), shadow);
      }
    }

    for (final h in board.hexes) {
      if (h.isSea || game.fog.contains(h.id)) continue;
      final path = geo.hexPath(h, 0.97);
      final color = Palette.terrain(h.terrain);
      final center = geo.hexCenter(h.id);
      if (classic && ClassicTiles.supports(h.terrain)) {
        ClassicTiles.paint(canvas, h.id, h.terrain, path, geo.hexPath(h, 0.97 * 0.86), center, u * 0.97 * 0.86);
        continue;
      }
      final painted = detailed && PaintedSkin.ready && PaintedSkin.supports(h.terrain);
      if (painted || (detailed && DetailedTiles.supports(h.terrain))) {
        if (painted) {
          PaintedSkin.tile(canvas, h.id, h.terrain, path);
          // Widen the sand rim into the artwork, not toward its neighbors.
          // Hold the old outside extent while adjusting the stroke thickness.
          const sandWidth = 0.064;
          final sandRadius = 0.948 + (0.036 - sandWidth) / sqrt(3);
          canvas.drawPath(
              geo.hexPath(h, sandRadius),
              Paint()
                ..color = Palette.sand
                ..style = PaintingStyle.stroke
                ..strokeWidth = u * sandWidth
                ..strokeJoin = StrokeJoin.round);
        } else {
          DetailedTiles.paint(canvas, h.id, h.terrain, path, center, u, now, color);
          canvas.drawPath(
              path,
              Paint()
                ..color = const Color(0xFF3B2A14).withValues(alpha: 0.45)
                ..style = PaintingStyle.stroke
                ..strokeWidth = u * 0.03);
        }
      } else {
        canvas.drawPath(path, Paint()..color = color);
        canvas.drawPath(
            path,
            Paint()
              ..color = Palette.darker(color, 0.25)
              ..style = PaintingStyle.stroke
              ..strokeWidth = u * 0.05);
      }
      if (painted || (detailed && DetailedTiles.supports(h.terrain))) {
        // The tile shows what it gives; no symbol needed.
      } else if (h.terrain == Terrain.pasture) {
        PiecePainter.sheep(canvas, center - Offset(0, u * 0.5), u * 0.46, Palette.darker(color, 0.3).withValues(alpha: 0.75));
      } else {
        PiecePainter.icon(canvas, GameIcons.terrain(h.terrain), center - Offset(0, u * 0.5), u * 0.42,
            Palette.darker(color, 0.3).withValues(alpha: 0.7));
      }

    }

    // Add a thin, neutral seam on shared painted edges.
    // Coast, art, geometry, and all later gameplay layers stay untouched.
    if (detailed && PaintedSkin.ready && !classic) {
      final seam = Paint()
        ..color = const Color(0x8942342A)
        ..strokeWidth = (u * 0.047).clamp(0.85, 1.65).toDouble()
        ..strokeCap = StrokeCap.round;
      for (final e in board.edges) {
        if (e.hexes.length != 2 || e.hexes.any((id) => game.fog.contains(id) ||
            !PaintedSkin.supports(board.hexes[id].terrain))) continue;
        canvas.drawLine(geo.vertex(e.a), geo.vertex(e.b), seam);
      }
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final board = game.board;

    // A calm lagoon: clear turquoise water, light rippling on the sea
    // floor, lighter shallows round the island and foam lapping the beach.
    final now = (DateTime.now().millisecondsSinceEpoch % 100000000) / 1000.0;

    if (!layeredGround) {
      final paintedCoast = PaintedSkin.coastReady;
      final coasts = paintedCoast
          ? _PaintedGround(geo, game.fog).coasts
          : const <List<Offset>>[];
      _paintBeach(canvas, paintedCoast, coasts, now);
      for (final coast in coasts) {
        PaintedSkin.coast(canvas, coast, u);
      }
      _paintTerrain(canvas, now);
    }

    var rolled = game.hasRolled ? game.lastRoll : null;
    final d = dice;
    if (rolled != null && d != null && d.d1 == rolled.$1 && d.d2 == rolled.$2 &&
        DateTime.now().difference(d.start) < DiceShow.resultsAfter) {
      rolled = null;
    }
    final rolledTotal = rolled == null ? null : rolled.$1 + rolled.$2;

    final classic = ClassicTiles.on;

    // Holmstead Plus: weather over the island, under the numbers and pieces.
    if (Weather.on) {
      final land = Path();
      final spots = <Offset>[];
      for (final h in board.hexes) {
        if (h.isSea || game.fog.contains(h.id)) continue;
        land.addPath(geo.hexPath(h, 1.13), Offset.zero);
        spots.add(geo.hexCenter(h.id));
      }
      Weather.paint(canvas, land, spots, u, now);
    }

    for (final h in board.hexes) {
      if (h.isSea || game.fog.contains(h.id)) continue;
      final path = geo.hexPath(h, 0.97);
      final center = geo.hexCenter(h.id);
      final occupiedByRobber = h.id == game.robberHex;
      final paintedRobber = _usesPaintedRobber;
      final hopping = occupiedByRobber && _arriving(EffectKind.robber,
          (e) => e.hex == h.id && e.fromHex != null && e.amount == 0, BoardEffect.landing);
      if (occupiedByRobber && paintedRobber && !hopping) {
        _drawOccupiedHex(canvas, path, geo.hexPath(h, 0.88), center, u);
        final anchor = _robberAnchor(center, u);
        _paintedRobber(canvas, anchor, anchor, u);
      }
      final numberHit = rolledTotal != null && h.number == rolledTotal && !occupiedByRobber;
      final paintedNumber = PaintedSkin.numberTokenReady && !classic;
      if (h.number != null) {
        final tokenCenter = center + Offset(0, u * 0.08);
        if (paintedNumber) {
          final hitTime = d == null || !numberHit
              ? -1.0
              : (DateTime.now().difference(d.start).inMilliseconds - DiceShow.resultsAfter.inMilliseconds) / 1000.0;
          _drawPaintedToken(canvas, tokenCenter, h.number!, hitTime, numberHit);
        } else {
          _drawToken(canvas, tokenCenter, h.number!);
        }
      }
      if (h.terrain == Terrain.lake) {
        PiecePainter.text(canvas, '2 3 11 12', center + Offset(0, u * 0.12),
            TextStyle(fontSize: u * 0.2, fontWeight: FontWeight.w900, color: Colors.white));
      }

      if (numberHit && !paintedNumber) {
        canvas.drawPath(
            geo.hexPath(h, 0.9),
            Paint()
              ..color = Colors.white.withValues(alpha: 0.85)
              ..style = PaintingStyle.stroke
              ..strokeWidth = u * 0.07);
      }
      if (occupiedByRobber && !paintedRobber) {
        canvas.drawPath(path, Paint()..color = Colors.black.withValues(alpha: 0.22));
        if (!hopping) {
          // Preserve the existing appearance for the classic/simple skins.
          final at = center + Offset(-u * 0.42, u * 0.12);
          if (PaintedSkin.on) {
            PaintedSkin.robber(canvas, at, u);
          } else {
            robberFigure(canvas, at, u);
          }
        }
      }
    }

    for (final port in board.ports) {
      _drawPort(canvas, port);
    }
    for (final f in board.fishingGrounds) {
      _drawFishingGround(canvas, f);
    }

    _drawRivers(canvas);
    _drawFog(canvas);

    final cobbleEdges = <(int, int, int, Offset, Offset)>[];
    final cobbleJoints = <(int, int), List<Offset>>{};
    for (final e in board.edges) {
      final falling = _arriving(EffectKind.build, (f) => f.edge == e.id && f.piece != null, BoardEffect.landing);
      final owner = game.edgeOwner[e.id];
      if (owner != null && !falling) {
        if (DetailedPieces.on && PaintedSkin.cobbleReady && _style(owner) == PieceStyle.farm) {
          Offset end(int v, int other) {
            final here = geo.vertex(v);
            final buildingOwner = game.vertexOwner[v];
            final otherOwner = board.vertices[v].edges.any((id) {
              final p = game.edgeOwner[id];
              return p != null && p != owner;
            });
            final gap = otherOwner || (buildingOwner != null && buildingOwner != owner);
            return gap ? Offset.lerp(here, geo.vertex(other), 0.11)! : here;
          }
          final a = end(e.a, e.b), b = end(e.b, e.a);
          final originalA = geo.vertex(e.a), originalB = geo.vertex(e.b);
          // A shortened endpoint intentionally stops before a rival road.
          cobbleEdges.add((owner, a == originalA ? e.a : -2 * e.id - 1,
              b == originalB ? e.b : -2 * e.id - 2, a, b));
          if (a == originalA) {
            cobbleJoints.putIfAbsent((owner, e.a), () => []).add(originalB - originalA);
          }
          if (b == originalB) {
            cobbleJoints.putIfAbsent((owner, e.b), () => []).add(originalA - originalB);
          }
        } else if (DetailedPieces.on) {
          DetailedPieces.road(canvas, e.id, geo.vertex(e.a), geo.vertex(e.b), colors[owner], style: _style(owner));
        } else {
          PiecePainter.road(canvas, geo.vertex(e.a), geo.vertex(e.b), u * 0.15, colors[owner]);
        }
      }
      final captain = game.shipOwner[e.id];
      if (captain != null && !falling) {
        final a = geo.vertex(e.a), b = geo.vertex(e.b);
        if (DetailedPieces.on) {
          DetailedPieces.ship(canvas, Offset.lerp(a, b, 0.5)!, u, colors[captain], now, face: DetailedPieces.shipFace(a, b, e.id), seed: e.id);
        } else {
          PiecePainter.ship(canvas, Offset.lerp(a, b, 0.5)!, atan2(b.dy - a.dy, b.dx - a.dx), u * 0.28, colors[captain]);
        }
      }
    }

    final roadsAt = <(int, int), List<int>>{};
    for (var i = 0; i < cobbleEdges.length; i++) {
      final (owner, a, b, _, _) = cobbleEdges[i];
      roadsAt.putIfAbsent((owner, a), () => []).add(i);
      roadsAt.putIfAbsent((owner, b), () => []).add(i);
    }
    final traced = <int>{};
    void paintChain(int owner, int start, int first) {
      final points = <Offset>[];
      var at = start, next = first;
      while (traced.add(next)) {
        final (_, a, b, p, q) = cobbleEdges[next];
        if (points.isEmpty) points.add(at == a ? p : q);
        points.add(at == a ? q : p);
        at = at == a ? b : a;
        final options = roadsAt[(owner, at)]!;
        if (options.length != 2) break;
        next = options[0] == next ? options[1] : options[0];
      }
      if (points.length >= 2) PaintedSkin.cobbleRibbon(canvas, points, u, colors[owner]);
    }
    for (final entry in roadsAt.entries) {
      if (entry.value.length == 2) continue;
      final (owner, vertex) = entry.key;
      for (final edge in entry.value) {
        if (!traced.contains(edge)) paintChain(owner, vertex, edge);
      }
    }
    // A closed loop has no free endpoint.
    for (var i = 0; i < cobbleEdges.length; i++) {
      if (traced.contains(i)) continue;
      final (owner, start, _, _, _) = cobbleEdges[i];
      paintChain(owner, start, i);
    }

    // Cover the three butt ends with one Y-shaped surface. Two-edge
    // bends and shortened rival endpoints still use the exact old ribbons.
    for (final entry in cobbleJoints.entries) {
      final (owner, vertex) = entry.key;
      if (entry.value.length != 3) continue;
      PaintedSkin.cobbleFork(canvas, geo.vertex(vertex), entry.value, u, colors[owner]);
    }

    // Bridges: planks across the road where it crosses the river.
    for (final e in game.bridges) {
      final owner = game.edgeOwner[e];
      if (owner == null) continue;
      final edge = board.edges[e];
      final a = geo.vertex(edge.a), b = geo.vertex(edge.b);
      final dir = (b - a) / (b - a).distance;
      final side = Offset(-dir.dy, dir.dx);
      final plank = Paint()
        ..color = const Color(0xFF8D6E63)
        ..strokeWidth = u * 0.05
        ..strokeCap = StrokeCap.round;
      for (var i = 1; i <= 5; i++) {
        final m = Offset.lerp(a, b, i / 6)!;
        canvas.drawLine(m - side * u * 0.14, m + side * u * 0.14, plank);
      }
    }

    // Now and then a horse and cart drives out along a player's roads.
    if (DetailedPieces.on) DetailedPieces.carts(canvas, game, geo.vertex, colors, u, now, styles: styles);

    _drawCaravans(canvas);
    _drawBarbarians(canvas);

    final pirate = game.pirateHex;
    if (pirate != null) {
      final at = geo.hexCenter(pirate);
      if (_usesPaintedRobber) {
        final sailing = _arriving(EffectKind.robber,
            (e) => e.hex == pirate && e.fromHex != null && e.amount == 1, BoardEffect.landing);
        if (!sailing) _paintedPirate(canvas, at, u, now);
      } else {
        PiecePainter.ship(canvas, at, -0.52, u * 0.34, const Color(0xFF2B2B2B), sail: const Color(0xFF555555));
        PiecePainter.text(canvas, '☠', at + Offset(-u * 0.12, u * 0.06), TextStyle(fontSize: u * 0.26, color: Colors.white));
      }
    }

    final ck = game.ck;
    for (final v in ck?.walls ?? const <int>{}) {
      PiecePainter.wall(canvas, geo.vertex(v), u * 0.2);
    }
    for (var v = 0; v < board.vertices.length; v++) {
      final owner = game.vertexOwner[v];
      if (owner == null) continue;
      if (_arriving(EffectKind.build, (f) => f.vertex == v && f.piece != null, BoardEffect.landing)) continue;
      final at = geo.vertex(v);
      DetailedPieces.building(canvas, at, u, u * 0.2, colors[owner], game.vertexBuilding[v] ?? Building.settlement, now, style: _style(owner));
    }
    if (ck != null) {
      for (final MapEntry(key: t, value: v) in ck.metropolis.entries) {
        final at = geo.vertex(v) + Offset(u * 0.2, -u * 0.26);
        canvas.drawCircle(at, u * 0.13, Paint()..color = Colors.white);
        PiecePainter.icon(canvas, Icons.castle, at, u * 0.2, Palette.track(t));
      }
      for (final MapEntry(key: v, value: k) in ck.knights.entries) {
        PiecePainter.knight(canvas, geo.vertex(v), u * 0.17, colors[k.owner], level: k.level, active: k.active);
      }
      final m = ck.merchantHex;
      if (m != null) {
        final at = geo.hexCenter(m) + Offset(u * 0.42, u * 0.12);
        canvas.drawCircle(at, u * 0.16, Paint()..color = colors[ck.merchantOwner!]);
        canvas.drawCircle(
            at,
            u * 0.16,
            Paint()
              ..color = Palette.ink
              ..style = PaintingStyle.stroke
              ..strokeWidth = u * 0.03);
        PiecePainter.icon(canvas, Icons.person, at, u * 0.22, Palette.onColor(colors[ck.merchantOwner!]));
      }
    }

    if (TileStyle.decor) _islandLife(canvas, size);
    _drawTargets(canvas);
    final acting = selectedKnight;
    if (acting != null) {
      canvas.drawCircle(
          geo.vertex(acting),
          u * 0.26,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = u * 0.05);
    }
  }

  void _drawPaintedToken(Canvas canvas, Offset c, int n, double hitTime, bool hit) {
    final t = (hitTime / 0.9).clamp(0.0, 1.0).toDouble();
    final pulse = !TileStyle.moving.value || hitTime < 0 || hitTime >= 0.9
        ? 0.0 : sin(pi * t);
    final radius = u * (0.30 + 0.024 * pulse);
    if (hit) {
      canvas.drawCircle(
        c, radius + u * (0.02 + 0.10 * t),
        Paint()
          ..color = const Color(0xFFFFC965).withValues(alpha: 0.21 + 0.53 * pulse)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, (u * 0.06).clamp(1.5, 5.0).toDouble()),
      );
      canvas.drawCircle(c, radius * 1.07,
        Paint()
          ..color = const Color(0xFFFFD37A).withValues(alpha: 0.48 + 0.39 * pulse)
          ..style = PaintingStyle.stroke
          ..strokeWidth = u * 0.017);
    }
    PaintedSkin.numberToken(canvas, c, radius);
    final color = n == 6 || n == 8 ? const Color(0xFF852D1D) : const Color(0xFF38291B);
    PiecePainter.text(canvas, '$n', c - Offset(0, u * 0.048),
      TextStyle(fontSize: u * 0.30, fontWeight: FontWeight.w800, color: color,
        fontFamily: 'serif', fontFamilyFallback: const ['Georgia', 'Times New Roman']));
    final pips = 6 - (7 - n).abs();
    for (var i = 0; i < pips; i++) {
      canvas.drawCircle(c + Offset((i - (pips - 1) / 2) * u * 0.053, u * 0.145),
        u * 0.017, Paint()..color = color);
    }
  }

  void _drawToken(Canvas canvas, Offset c, int n) {
    if (ClassicTiles.on) return _drawClassicToken(canvas, c, n);
    final r = u * 0.3;
    canvas.drawCircle(c + Offset(0, u * 0.02), r, Paint()..color = Colors.black26);
    canvas.drawCircle(c, r, Paint()..color = Palette.token);
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..color = const Color(0xFFBFA77A)
          ..style = PaintingStyle.stroke
          ..strokeWidth = u * 0.025);
    final red = n == 6 || n == 8;
    final color = red ? Palette.tokenRed : Palette.ink;
    PiecePainter.text(canvas, '$n', c - Offset(0, u * 0.05),
        TextStyle(fontSize: u * (red ? 0.3 : 0.26), fontWeight: FontWeight.w800, color: color));
    final pips = 6 - (7 - n).abs();
    final pipR = u * 0.025;
    final startX = c.dx - (pips - 1) * pipR * 1.5;
    for (var i = 0; i < pips; i++) {
      canvas.drawCircle(Offset(startX + i * pipR * 3, c.dy + u * 0.17), pipR, Paint()..color = color);
    }
  }

  /// The classic board's token: a cream disc with a printed serif number.
  void _drawClassicToken(Canvas canvas, Offset c, int n) {
    final r = u * 0.3;
    canvas.drawCircle(c + Offset(u * 0.02, u * 0.03), r, Paint()..color = Colors.black.withValues(alpha: 0.3));
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = ui.Gradient.radial(c - Offset(r * 0.3, r * 0.3), r * 1.1, [const Color(0xFFF8F0DC), const Color(0xFFE2D4B0)]));
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..color = const Color(0xFF785F37).withValues(alpha: 0.5)
          ..style = PaintingStyle.stroke
          ..strokeWidth = u * 0.012);
    final red = n == 6 || n == 8;
    final color = red ? const Color(0xFFB3202A) : const Color(0xFF231A12);
    PiecePainter.text(canvas, '$n', c - Offset(0, u * 0.045),
        TextStyle(fontSize: u * 0.3, fontWeight: FontWeight.w700, color: color, fontFamily: 'serif', fontFamilyFallback: const ['Georgia', 'Times New Roman']));
    final pips = 6 - (7 - n).abs();
    final pipR = u * 0.02;
    final startX = c.dx - (pips - 1) * pipR * 1.5;
    for (var i = 0; i < pips; i++) {
      canvas.drawCircle(Offset(startX + i * pipR * 3, c.dy + u * 0.18), pipR, Paint()..color = color);
    }
  }

  static final _cloudFeather = ui.Gradient.radial(
    Offset.zero, 0.5,
    const [Color(0x160A2540), Color(0x080A2540), Color(0x000A2540)],
    const [0, 0.53, 1],
  );

  /// Life on the island: smoke curling up from city chimneys, the shadows
  /// of clouds drifting over, and now and then a seagull gliding past.
  void _islandLife(Canvas canvas, Size size) {
    final now = (DateTime.now().millisecondsSinceEpoch % 100000000) / 1000.0;
    // Chimney smoke.
    for (var v = 0; v < game.board.vertices.length; v++) {
      if (game.vertexBuilding[v] != Building.city) continue;
      final base = geo.vertex(v) + Offset(u * 0.1, -u * 0.32);
      for (var i = 0; i < 4; i++) {
        final k = (now * 0.35 + i / 4 + v * 0.13) % 1.0;
        final p = base + Offset(sin(k * 5 + v) * u * 0.06 + k * u * 0.12, -k * u * 0.55);
        canvas.drawCircle(p, u * (0.04 + 0.08 * k), Paint()..color = Colors.white.withValues(alpha: 0.45 * (1 - k)));
      }
    }
    // Cloud shadows, slow and soft.
    for (var i = 0; i < 3; i++) {
      final span = size.width + u * 6;
      final x = (now * u * (0.12 + i * 0.04) + i * span / 3) % span - u * 3;
      final y = size.height * (0.25 + 0.25 * i) + sin(now * 0.05 + i) * u;
      if (PaintedSkin.on) {
        // Preserve the soft drifting shadow without filtering a moving
        // mask six times per frame, especially costly on a zoomed board.
        final cloud = Paint()..shader = _cloudFeather;
        void lobe(Offset center, double width, double height) {
          canvas.save();
          canvas.translate(center.dx, center.dy);
          canvas.scale(width, height);
          canvas.drawCircle(Offset.zero, 0.5, cloud);
          canvas.restore();
        }
        lobe(Offset(x, y), u * 4.4, u * 2.2);
        lobe(Offset(x + u * 1.1, y - u * 0.3), u * 3.1, u * 2.1);
      } else {
        final cloud = Paint()
          ..color = const Color(0xFF0A2540).withValues(alpha: 0.09)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.35);
        canvas.drawOval(Rect.fromCenter(center: Offset(x, y), width: u * 3.2, height: u * 1.3), cloud);
        canvas.drawOval(Rect.fromCenter(center: Offset(x + u * 1.1, y - u * 0.3), width: u * 2, height: u * 1.1), cloud);
      }
    }
    // A seagull crossing every 20 seconds or so.
    final cycle = now % 20;
    if (cycle < 9) {
      final k = cycle / 9;
      final lap = (now / 20).floor();
      final dir = lap.isEven ? 1.0 : -1.0;
      final x = dir > 0 ? -u + k * (size.width + 2 * u) : size.width + u - k * (size.width + 2 * u);
      final y = size.height * (0.2 + 0.5 * ((lap * 37) % 10) / 10) + sin(k * 9) * u * 0.25;
      final flap = sin(now * 7) * u * 0.08;
      final gull = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = u * 0.045
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: 0.9);
      final w = u * 0.22;
      canvas.drawPath(
        Path()
          ..moveTo(x - w, y - flap)
          ..quadraticBezierTo(x - w / 2, y - w * 0.5 - flap, x, y)
          ..quadraticBezierTo(x + w / 2, y - w * 0.5 - flap, x + w, y - flap),
        gull,
      );
      // Its shadow on the water below.
      canvas.drawOval(Rect.fromCenter(center: Offset(x + u * 0.4, y + u * 0.9), width: w * 1.4, height: w * 0.3),
          Paint()..color = Colors.black.withValues(alpha: 0.08));
    }
  }

  /// Gold Rivers: blue water winding from the coast through each river
  /// hex, gently flowing, and a mark on every crossing still free for a bridge.
  void _drawRivers(Canvas canvas) {
    final board = game.board;
    if (board.rivers.isEmpty) return;
    final now = (DateTime.now().millisecondsSinceEpoch % 100000000) / 1000.0;
    for (var r = 0; r < board.rivers.length; r++) {
      final chain = board.rivers[r];
      final pts = <Offset>[];
      if (r < board.riverMouths.length) {
        final m = geo.edgeMid(board.riverMouths[r]);
        pts.add(geo.toScreen(m.dx, m.dy));
      }
      pts.addAll([for (final h in chain) geo.hexCenter(h)]);
      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (var i = 1; i < pts.length; i++) {
        final a = pts[i - 1], b = pts[i];
        final mid = Offset.lerp(a, b, 0.5)!;
        final d = b - a;
        final bend = Offset(-d.dy, d.dx) * (i.isEven ? 0.12 : -0.12);
        path.quadraticBezierTo(mid.dx + bend.dx, mid.dy + bend.dy, b.dx, b.dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = u * 0.26
          ..color = const Color(0xFF2F7FC4).withValues(alpha: 0.85),
      );
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = u * 0.15
          ..color = const Color(0xFF6EC1F0),
      );
      // Light glinting as it flows towards the sea.
      for (final metric in path.computeMetrics()) {
        final len = metric.length;
        for (var k = 0.0; k < len; k += u * 0.6) {
          final at = (len - ((k + now * u * 0.5) % len));
          final pos = metric.getTangentForOffset(at)?.position;
          if (pos != null) canvas.drawCircle(pos, u * 0.03, Paint()..color = Colors.white.withValues(alpha: 0.7));
        }
      }
    }
    // Free crossings: a faint dashed mark where a bridge can go.
    for (final e in board.bridgeSites) {
      if (game.edgeOwner[e] != null) continue;
      final edge = board.edges[e];
      final a = geo.vertex(edge.a), b = geo.vertex(edge.b);
      for (var i = 0; i < 4; i++) {
        canvas.drawLine(Offset.lerp(a, b, 0.2 + i * 0.17)!, Offset.lerp(a, b, 0.28 + i * 0.17)!, Paint()
          ..color = const Color(0xFF8D6E63).withValues(alpha: 0.7)
          ..strokeWidth = u * 0.05
          ..strokeCap = StrokeCap.round);
      }
    }
  }

  /// Into the Fog: unexplored tiles under drifting cloud, and the
  /// pirate lairs that have been found.
  void _drawFog(Canvas canvas) {
    final board = game.board;
    if (game.fog.isNotEmpty) {
      final now = (DateTime.now().millisecondsSinceEpoch % 100000000) / 1000.0;
      for (final h in game.fog) {
        final hex = board.hexes[h];
        final c = geo.hexCenter(h);
        canvas.drawPath(geo.hexPath(hex, 1.02), Paint()..color = const Color(0xFFDDE6EE).withValues(alpha: 0.93));
        final drift = sin(now * 0.5 + h) * u * 0.12;
        for (var i = 0; i < 3; i++) {
          canvas.drawCircle(c + Offset(drift + (i - 1) * u * 0.32, (i == 1 ? -0.12 : 0.06) * u), u * (i == 1 ? 0.3 : 0.22),
              Paint()..color = Colors.white.withValues(alpha: 0.8));
        }
        PiecePainter.text(canvas, '?', c + Offset(0, u * 0.28),
            TextStyle(fontSize: u * 0.3, fontWeight: FontWeight.w900, color: const Color(0xFF9AA9B8)));
      }
    }
    for (final MapEntry(key: h, value: strength) in game.lairs.entries) {
      if (game.fog.contains(h)) continue;
      final c = geo.hexCenter(h);
      if (_usesPaintedRobber) {
        _modeMedallion(canvas, c, u * 0.34, const Color(0xFF292D38));
        _pirateInsignia(canvas, c - Offset(0, u * 0.08), u * 0.36);
      } else {
        canvas.drawCircle(c, u * 0.34, Paint()..color = const Color(0xFF2B2B2B).withValues(alpha: 0.85));
        PiecePainter.text(canvas, '☠', c - Offset(0, u * 0.05), TextStyle(fontSize: u * 0.36, color: Colors.white));
      }
      for (var i = 0; i < strength; i++) {
        canvas.drawCircle(c + Offset((i - (strength - 1) / 2) * u * 0.16, u * 0.24), u * 0.05, Paint()..color = const Color(0xFFE53935));
      }
    }
  }

  /// Coastal Raids: barbarians on the coast, knights on the roads.
  void _drawBarbarians(Canvas canvas) {
    for (final MapEntry(key: h, value: n) in game.barbarians.entries) {
      final c = geo.hexCenter(h) + Offset(u * 0.4, -u * 0.05);
      for (var i = 0; i < n; i++) {
        final at = c + Offset(0, (i - (n - 1) / 2) * u * 0.26);
        if (_usesPaintedRobber) {
          _modeMedallion(canvas, at, u * 0.125, const Color(0xFF763D32));
        } else {
          canvas.drawCircle(at, u * 0.13, Paint()..color = const Color(0xFF6D2E1F));
        }
        PiecePainter.text(canvas, '⚔', at,
            TextStyle(fontSize: u * 0.16, color: _usesPaintedRobber ? const Color(0xFFF3E4C4) : Colors.white));
      }
    }
    for (final MapEntry(key: e, value: owner) in game.guards.entries) {
      final edge = game.board.edges[e];
      final mid = Offset.lerp(geo.vertex(edge.a), geo.vertex(edge.b), 0.5)!;
      final guardColor = _usesPaintedRobber
          ? Color.lerp(colors[owner], const Color(0xFF382E27), 0.24)!
          : colors[owner];
      if (_usesPaintedRobber) {
        _modeMedallion(canvas, mid, u * 0.15, guardColor);
      } else {
        canvas.drawCircle(mid, u * 0.15, Paint()..color = guardColor);
        canvas.drawCircle(mid, u * 0.15, Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = u * 0.03);
      }
      PiecePainter.icon(canvas, Icons.shield, mid, u * 0.18, Palette.onColor(guardColor));
    }
  }

  static const _caravanColors = [Color(0xFFD4A04C), Color(0xFFB5651D), Color(0xFF8E6F4E)];

  /// Camel Trails: the oasis arrows, then each camel on its path.
  void _drawCaravans(Canvas canvas) {
    final board = game.board;
    final oasis = board.oasisHex;
    if (oasis == null) return;
    final center = geo.hexCenter(oasis);
    for (var c = 0; c < board.oasisArrows.length; c++) {
      if (game.caravanFront[c] != null) continue;
      final edge = board.edges[board.oasisArrows[c]];
      final a = geo.vertex(edge.a), b = geo.vertex(edge.b);
      final near = (a - center).distance < (b - center).distance ? a : b;
      final far = near == a ? b : a;
      final dir = (far - near) / (far - near).distance;
      final side = Offset(-dir.dy, dir.dx);
      final tip = Offset.lerp(near, far, 0.7)!;
      canvas.drawPath(
          Path()
            ..moveTo(tip.dx, tip.dy)
            ..lineTo(tip.dx - dir.dx * u * 0.22 + side.dx * u * 0.12, tip.dy - dir.dy * u * 0.22 + side.dy * u * 0.12)
            ..lineTo(tip.dx - dir.dx * u * 0.22 - side.dx * u * 0.12, tip.dy - dir.dy * u * 0.22 - side.dy * u * 0.12)
            ..close(),
          Paint()..color = _caravanColors[c].withValues(alpha: 0.9));
    }
    for (final MapEntry(key: e, value: c) in game.camels.entries) {
      final edge = board.edges[e];
      final mid = Offset.lerp(geo.vertex(edge.a), geo.vertex(edge.b), 0.5)!;
      final caravanColor = _caravanColors[c % 3];
      if (_usesPaintedRobber) {
        _modeMedallion(canvas, mid, u * 0.17, caravanColor);
      } else {
        canvas.drawCircle(mid, u * 0.17, Paint()..color = caravanColor);
        canvas.drawCircle(mid, u * 0.17, Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = u * 0.03);
      }
      PiecePainter.text(canvas, '🐪', mid, TextStyle(fontSize: u * 0.22));
    }
  }

  void _drawStar(Canvas canvas, Offset c, double r, Color color) {
    final path = Path();
    for (var i = 0; i < 10; i++) {
      final a = -pi / 2 + i * pi / 5;
      final d = i.isEven ? r : r * 0.45;
      final pt = c + Offset(cos(a) * d, sin(a) * d);
      i == 0 ? path.moveTo(pt.dx, pt.dy) : path.lineTo(pt.dx, pt.dy);
    }
    path.close();
    canvas.drawPath(path, Paint()..color = color);
    canvas.drawPath(path, Paint()
      ..color = Palette.darker(Palette.gold, 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = u * 0.025
      ..strokeJoin = StrokeJoin.round);
  }

  static bool get _usesPaintedRobber => PaintedSkin.on && !ClassicTiles.on;

  /// Shared neutral-hazard marker, so the pirate stays readable even when
  /// another player chooses dark sails.
  static void _modeMedallion(Canvas canvas, Offset center, double r, Color base) {
    canvas.drawCircle(center + Offset(0, r * 0.13), r * 1.04, Paint()..color = const Color(0x72132425));
    canvas.drawCircle(center, r, Paint()
      ..shader = RadialGradient(
        center: Alignment.topLeft,
        radius: 1.2,
        colors: [Color.lerp(base, const Color(0xFFF0DAAF), 0.20)!, base],
      ).createShader(Rect.fromCircle(center: center, radius: r)));
    canvas.drawCircle(center, r, Paint()
      ..color = const Color(0xC7DEBD8C)
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.15);
  }

  static void _pirateInsignia(Canvas canvas, Offset center, double r) {
    const ivory = Color(0xFFF3E4C4), ink = Color(0xFF292D38);
    final white = Paint()..color = ivory;
    canvas.drawOval(Rect.fromCenter(center: center - Offset(0, r * 0.12),
        width: r * 0.94, height: r * 0.75), white);
    canvas.drawRRect(RRect.fromRectAndRadius(
        Rect.fromCenter(center: center + Offset(0, r * 0.26), width: r * 0.44, height: r * 0.29),
        Radius.circular(r * 0.08)), white);
    final eyes = Paint()..color = ink;
    for (final sign in [-1, 1]) {
      canvas.drawCircle(center + Offset(sign * r * 0.20, -r * 0.12), r * 0.115, eyes);
    }
  }

  static void _paintedPirate(Canvas canvas, Offset at, double u, double now, {int face = 1}) {
    final t = TileStyle.moving.value ? now : 0.0;
    final shadow = Rect.fromCenter(center: at + Offset(0, u * 0.19), width: u * 0.98, height: u * 0.36);
    canvas.drawOval(shadow, Paint()
      ..shader = const RadialGradient(colors: [Color(0x9C112834), Color(0x00112834)]).createShader(shadow));
    final wake = Rect.fromCenter(center: at + Offset(0, u * 0.24), width: u * 0.95, height: u * 0.26);
    canvas.drawArc(wake, 0.15, pi - 0.3, false, Paint()
      ..color = const Color(0xB0CBE4DE)..style = PaintingStyle.stroke
      ..strokeWidth = u * 0.032..strokeCap = StrokeCap.round);
    PaintedSkin.ship(canvas, at, u * 1.58, const Color(0xFF393B4B), t, face: face);
    final badge = at + Offset(u * 0.34 * face, -u * 0.51);
    _modeMedallion(canvas, badge, u * 0.16, const Color(0xFF292D38));
    _pirateInsignia(canvas, badge, u * 0.18);
  }

  static Offset _robberAnchor(Offset center, double u) =>
      center + Offset(-u * 0.46, u * 0.015);

  /// Two thin, contrasting strokes stay visible on both snow and brick.
  /// The number and its pips are drawn over the tile cue.
  static void _drawOccupiedHex(Canvas canvas, Path tile, Path rim, Offset center, double u) {
    canvas.drawPath(tile, Paint()
      ..shader = RadialGradient(colors: const [Color(0x00191823), Color(0x482B171A)],
          stops: const [0.50, 1]).createShader(Rect.fromCircle(center: center, radius: u)));
    final stroke = Paint()..style = PaintingStyle.stroke..strokeJoin = StrokeJoin.round;
    canvas.drawPath(rim, stroke
      ..color = const Color(0xC8462526)..strokeWidth = u * 0.085);
    canvas.drawPath(rim, stroke
      ..color = const Color(0xE7ECCE9B)..strokeWidth = u * 0.032);
  }

  /// Use the same painted sprite and soft ground shadow at rest and mid-hop.
  static void _paintedRobber(Canvas canvas, Offset at, Offset ground, double u, {double rise = 0}) {
    final shadow = Rect.fromCenter(center: ground + Offset(0, u * 0.19),
        width: u * (0.76 - 0.19 * rise), height: u * (0.27 - 0.08 * rise));
    canvas.drawOval(shadow, Paint()
      ..shader = RadialGradient(colors: [
        const Color(0xFF231727).withValues(alpha: 0.82 - 0.32 * rise),
        const Color(0x00231727),
      ]).createShader(shadow));
    PaintedSkin.robber(canvas, at, u * 1.12);
  }

  static void robberFigure(Canvas canvas, Offset c, double u, {double squash = 1}) {
    final paint = Paint()..color = const Color(0xFF3A3A3A);
    canvas.save();
    canvas.translate(c.dx, c.dy + u * 0.2);
    canvas.scale(1 / squash, squash);
    canvas.translate(-c.dx, -c.dy - u * 0.2);
    final body = Path()
      ..moveTo(c.dx - u * 0.14, c.dy + u * 0.2)
      ..quadraticBezierTo(c.dx - u * 0.12, c.dy - u * 0.05, c.dx - u * 0.05, c.dy - u * 0.1)
      ..lineTo(c.dx + u * 0.05, c.dy - u * 0.1)
      ..quadraticBezierTo(c.dx + u * 0.12, c.dy - u * 0.05, c.dx + u * 0.14, c.dy + u * 0.2)
      ..close();
    canvas.drawShadow(body, Colors.black, u * 0.05, false);
    canvas.drawPath(body, paint);
    canvas.drawCircle(c - Offset(0, u * 0.17), u * 0.09, paint);
    canvas.restore();
  }

  /// Fishing Grounds: a fishing ground off the coast, with its number.
  void _drawFishingGround(Canvas canvas, FishingGround f) {
    final b = game.board;
    final e = b.edges[f.edge];
    final land = b.hexes[e.hexes.firstWhere((h) => b.hexes[h].isLand)];
    final va = b.vertices[e.a], vb = b.vertices[e.b];
    final mid = Offset((va.x + vb.x) / 2, (va.y + vb.y) / 2);
    final out = mid - Offset(land.x, land.y);
    final dir = out / out.distance;
    final c = geo.toScreen(mid.dx + dir.dx * 0.6, mid.dy + dir.dy * 0.6);
    final net = Paint()
      ..color = Colors.white.withValues(alpha: 0.7)
      ..strokeWidth = u * 0.03;
    canvas.drawLine(geo.vertex(e.a), c, net);
    canvas.drawLine(geo.vertex(e.b), c, net);
    final r = u * 0.3;
    if (_usesPaintedRobber) {
      _modeMedallion(canvas, c, r, const Color(0xFF285D59));
    } else {
      canvas.drawCircle(c, r, Paint()..color = const Color(0xFF1F6FB2));
      canvas.drawCircle(
          c,
          r,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = u * 0.03);
    }
    PiecePainter.icon(canvas, Icons.phishing, c - Offset(0, u * 0.1), u * 0.2, Colors.white);
    final red = f.number == 6 || f.number == 8;
    PiecePainter.text(canvas, '${f.number}', c + Offset(0, u * 0.11),
        TextStyle(fontSize: u * 0.2, fontWeight: FontWeight.w900, color: red ? const Color(0xFFFF8A80) : Colors.white));
  }

  void _drawPort(Canvas canvas, Port port) {
    final b = game.board;
    final e = b.edges[port.edge];
    final land = b.hexes[e.hexes.firstWhere((h) => b.hexes[h].isLand)];
    final va = b.vertices[e.a], vb = b.vertices[e.b];
    final mid = Offset((va.x + vb.x) / 2, (va.y + vb.y) / 2);
    final out = mid - Offset(land.x, land.y);
    final dir = out / out.distance;
    final c = geo.toScreen(mid.dx + dir.dx * 0.62, mid.dy + dir.dy * 0.62);

    if (PaintedSkin.on && !ClassicTiles.on) {
      _drawPaintedPort(canvas, port, geo.vertex(e.a), geo.vertex(e.b), c);
      return;
    }

    final dock = Paint()
      ..color = const Color(0xFF8D6E4A)
      ..strokeWidth = u * 0.07
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(geo.vertex(e.a), c, dock);
    canvas.drawLine(geo.vertex(e.b), c, dock);

    final r = u * 0.3;
    final fill = port.resource == null ? Colors.white : Palette.resource(port.resource!);
    canvas.drawCircle(c + Offset(0, u * 0.02), r, Paint()..color = Colors.black26);
    canvas.drawCircle(c, r, Paint()..color = fill);
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..color = const Color(0xFF6D5436)
          ..style = PaintingStyle.stroke
          ..strokeWidth = u * 0.03);
    final ink = Palette.onColor(fill);
    if (port.resource == null) {
      PiecePainter.text(canvas, '3:1', c, TextStyle(fontSize: u * 0.2, fontWeight: FontWeight.w800, color: ink));
    } else {
      if (port.resource == Resource.sheep) {
        PiecePainter.sheep(canvas, c - Offset(0, u * 0.08), u * 0.26, ink);
      } else {
        PiecePainter.icon(canvas, GameIcons.resource(port.resource!), c - Offset(0, u * 0.08), u * 0.24, ink);
      }
      PiecePainter.text(canvas, '2:1', c + Offset(0, u * 0.13),
          TextStyle(fontSize: u * 0.14, fontWeight: FontWeight.w800, color: ink));
    }
  }

  /// Timber reaches from the same two land vertices. An upright harbor sign
  /// sits at the original port center, so both kinds read the same at any
  /// coast orientation. This is visual only; port geometry is unchanged.
  void _drawPaintedPort(Canvas canvas, Port port, Offset a, Offset b, Offset c) {
    void pier(Offset bank) {
      final vec = c - bank;
      final length = vec.distance;
      if (length == 0) return;
      final d = vec / length;
      final n = Offset(-d.dy, d.dx);
      final start = bank + d * (u * 0.065);
      final end = c - d * (u * 0.08);
      final shadow = Offset(u * 0.012, u * 0.045);
      canvas.drawLine(start + shadow, end + shadow, Paint()
        ..color = const Color(0x80402620)
        ..strokeWidth = u * 0.152
        ..strokeCap = StrokeCap.round);
      canvas.drawLine(start, end, Paint()
        ..color = const Color(0xFF624B34)
        ..strokeWidth = u * 0.143
        ..strokeCap = StrokeCap.round);
      canvas.drawLine(start, end, Paint()
        ..color = const Color(0xFFAB8558)
        ..strokeWidth = u * 0.107
        ..strokeCap = StrokeCap.round);
      final joint = Paint()..color = const Color(0x99533A28)..strokeWidth = max(0.35, u * 0.019);
      for (var i = 1; i <= 4; i++) {
        final p = Offset.lerp(start, end, i / 6)!;
        canvas.drawLine(p - n * (u * 0.05), p + n * (u * 0.05), joint);
      }
      canvas.drawLine(start - n * (u * 0.045), end - n * (u * 0.045), Paint()
        ..color = const Color(0xC4DCB380)
        ..strokeWidth = max(0.35, u * 0.021));
      for (final p in [start + d * (u * 0.025), end - d * (u * 0.18)]) {
        canvas.drawCircle(p + n * (u * 0.048), u * 0.035, Paint()..color = const Color(0xFF59432E));
        canvas.drawCircle(p + n * (u * 0.048) - Offset(0, u * 0.014), u * 0.022,
            Paint()..color = const Color(0xFFC5A374));
      }
    }

    pier(a);
    pier(b);
    final resource = port.resource;
    final general = resource == null;
    final r = u * 0.31;
    final rect = Rect.fromCenter(center: c, width: r * 2, height: r * 1.85);
    final sign = Path()
      ..moveTo(rect.left + r * 0.34, rect.top)
      ..lineTo(rect.right - r * 0.34, rect.top)
      ..lineTo(rect.right, rect.top + r * 0.34)
      ..lineTo(rect.right, rect.bottom - r * 0.34)
      ..lineTo(rect.right - r * 0.34, rect.bottom)
      ..lineTo(rect.left + r * 0.34, rect.bottom)
      ..lineTo(rect.left, rect.bottom - r * 0.34)
      ..lineTo(rect.left, rect.top + r * 0.34)
      ..close();
    canvas.drawPath(sign.shift(Offset(0, u * 0.04)), Paint()..color = const Color(0xA11A322F));
    final hue = general ? const Color(0xFF456665) : Palette.resource(resource!);
    final top = Color.lerp(general ? const Color(0xFF426462) : const Color(0xFFF9F3E2), hue, general ? 0.2 : 0.21)!;
    final bottom = Color.lerp(general ? const Color(0xFF294746) : const Color(0xFFE9D8B3), hue, general ? 0.10 : 0.28)!;
    canvas.drawPath(sign, Paint()..shader = ui.Gradient.linear(rect.topLeft, rect.bottomRight, [top, bottom]));
    final relief = Paint()
      ..color = general ? const Color(0xFFAAA484) : const Color(0xFF786149)
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = max(0.45, u * 0.028);
    canvas.drawPath(sign, relief);
    final ink = general ? const Color(0xFFF8EAD1) : const Color(0xFF392E25);
    if (general) {
      PiecePainter.text(canvas, '3:1', c, TextStyle(fontSize: u * 0.24, fontWeight: FontWeight.w900, color: ink));
    } else {
      final iconAt = c - Offset(0, u * 0.088);
      if (resource == Resource.sheep) {
        PiecePainter.sheep(canvas, iconAt, u * 0.24, ink);
      } else {
        PiecePainter.icon(canvas, GameIcons.resource(resource!), iconAt, u * 0.23, ink);
      }
      PiecePainter.text(canvas, '2:1', c + Offset(0, u * 0.126),
          TextStyle(fontSize: u * 0.17, fontWeight: FontWeight.w900, color: ink));
    }
  }

  /// The breathing dot marking a corner where something can be built.
  void _spotDot(Canvas canvas, Offset c, double t, Color color) {
    final r = u * (0.08 + 0.02 * t);
    canvas.drawCircle(c, r, Paint()..color = Colors.white.withValues(alpha: 0.45 + 0.35 * t));
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..color = Palette.darker(color, 0.25).withValues(alpha: 0.85)
          ..style = PaintingStyle.stroke
          ..strokeWidth = u * 0.025);
  }

  /// Where the player could build with what they have, marked the same way
  /// as the spots for the first houses and roads: tap one to build there.
  void _drawHints(Canvas canvas) {
    if (hints.vertices.isEmpty && hints.edges.isEmpty) return;
    final t = pulse.value;
    final color = colors[game.currentPlayer];
    for (final id in hints.edges) {
      final e = game.board.edges[id];
      final a = geo.vertex(e.a), b = geo.vertex(e.b);
      canvas.drawLine(
          Offset.lerp(a, b, 0.3)!,
          Offset.lerp(a, b, 0.7)!,
          Paint()
            ..color = Colors.white.withValues(alpha: 0.65 + 0.3 * t)
            ..strokeWidth = u * 0.08
            ..strokeCap = StrokeCap.round);
    }
    for (final id in hints.vertices) {
      _spotDot(canvas, geo.vertex(id), t, color);
    }
  }

  // Hint rankings depend on game state, not the breathing-dot clock.
  late final List<int> _placementPicks = _rankPlacementPicks();
  List<int> _rankPlacementPicks() {
    final picks = <int>[];
    final spots = targets.vertices;
    if (help && spots.length > 3) {
      final p = game.phase == Phase.setupSettlement || game.phase == Phase.main || game.phase == Phase.specialBuild ? game.currentPlayer : null;
      if (p != null) {
        final scores = {for (final v in spots) v: placementScore(game, p, v)};
        picks.addAll(([...spots]..sort((a, b) => scores[b]!.compareTo(scores[a]!))).take(3));
      }
    }
    return picks;
  }

  void _drawTargets(Canvas canvas) {
    _drawHints(canvas);
    final t = pulse.value;
    final color = colors[game.currentPlayer];

    for (final id in targets.edges) {
      final e = game.board.edges[id];
      final a = geo.vertex(e.a), b = geo.vertex(e.b);
      canvas.drawLine(
          Offset.lerp(a, b, 0.3)!,
          Offset.lerp(a, b, 0.7)!,
          Paint()
            ..color = Colors.white.withValues(alpha: 0.65 + 0.3 * t)
            ..strokeWidth = u * 0.08
            ..strokeCap = StrokeCap.round);
    }

    // Small, softly breathing dots; with placement help, a gold star on
    // the best spot for this player (and smaller ones on the next two).
    final spots = targets.vertices.toList();
    final picks = _placementPicks;
    for (final id in spots) {
      final c = geo.vertex(id);
      final rank = picks.indexOf(id);
      if (rank >= 0) {
        final size = u * (rank == 0 ? 0.24 + 0.03 * t : 0.15 + 0.02 * t);
        if (rank == 0) canvas.drawCircle(c, size * 1.25, Paint()..color = Palette.gold.withValues(alpha: 0.25 + 0.2 * t));
        _drawStar(canvas, c, size, Palette.gold.withValues(alpha: rank == 0 ? 1 : 0.75));
        continue;
      }
      _spotDot(canvas, c, t, color);
    }
    for (final id in targets.hexes) {
      canvas.drawPath(
          geo.hexPath(game.board.hexes[id], 0.88),
          Paint()
            ..color = Colors.white.withValues(alpha: 0.35 + 0.5 * t)
            ..style = PaintingStyle.stroke
            ..strokeWidth = u * 0.06);
    }
  }

  @override
  bool shouldRepaint(_BoardPainter old) => true;
}
