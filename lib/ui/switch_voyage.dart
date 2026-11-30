import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'board_view.dart';
import 'i18n.dart';

/// Switching to another online game: instead of flashing through the home
/// and join screens, the game you leave dissolves from the middle outward
/// into a shimmering sea, and the next game rises in its place when it's
/// ready.
///
/// It lies over everything (in the app's top overlay), so it stays while
/// the screens change underneath.
class SwitchVoyage {
  static OverlayEntry? _entry;
  static final _state = GlobalKey<_VoyageState>();
  static Timer? _giveUp;

  static bool get active => _entry != null;

  /// Starts the voyage over [context]'s app, from a picture of the game
  /// being left ([from], may be null), to the game called [to].
  static void start(BuildContext context, {ui.Image? from, required String to, required Color color}) {
    final overlay = Navigator.of(context, rootNavigator: true).overlay;
    if (overlay == null) return;
    _remove();
    _entry = OverlayEntry(builder: (_) => _Voyage(key: _state, from: from, to: to, color: color, onDone: _remove));
    overlay.insert(_entry!);
    // If the other game never comes up (no connection), don't stay at sea.
    _giveUp = Timer(const Duration(seconds: 15), arrived);
  }

  /// The next game is on screen: land (once the boat has had its moment).
  static void arrived() => _state.currentState?.land();

  static void _remove() {
    _giveUp?.cancel();
    _giveUp = null;
    _entry?.remove();
    _entry = null;
  }
}

class _Voyage extends StatefulWidget {
  final ui.Image? from;
  final String to;
  final Color color;
  final VoidCallback onDone;
  const _Voyage({super.key, required this.from, required this.to, required this.color, required this.onDone});

  @override
  State<_Voyage> createState() => _VoyageState();
}

class _VoyageState extends State<_Voyage> with TickerProviderStateMixin {
  /// The old game dissolving from the middle out (0 → 1).
  late final _leave = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..forward();

  /// The shimmer while waiting for the next game.
  late final _shimmer = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))..repeat();

  /// The next game rising from the middle out (0 → 1).
  late final _land = AnimationController(vsync: this, duration: const Duration(milliseconds: 1000));

  final _started = DateTime.now();
  bool _landing = false;

  void land() {
    if (_landing || !mounted) return;
    _landing = true;
    // Let the old map finish dissolving first.
    final wait = const Duration(milliseconds: 1200) - DateTime.now().difference(_started);
    Future.delayed(wait.isNegative ? Duration.zero : wait, () {
      if (!mounted) return;
      _land.forward().whenComplete(widget.onDone);
    });
  }

  @override
  void dispose() {
    _leave.dispose();
    _shimmer.dispose();
    _land.dispose();
    super.dispose();
  }

  /// A mask that is clear inside a circle of [k] (0 → 1 of the screen)
  /// with a soft edge, and solid outside it.
  Shader _hole(Rect bounds, double k) {
    final edge = 0.18;
    final r = k * (1 + edge);
    return RadialGradient(
      radius: 0.8,
      colors: const [Colors.transparent, Colors.transparent, Colors.white, Colors.white],
      stops: [0, (r - edge).clamp(0.0, 1.0), r.clamp(0.0, 1.0), 1],
    ).createShader(bounds);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([_leave, _shimmer, _land]),
      builder: (context, _) {
        final leave = Curves.easeInOutCubic.transform(_leave.value);
        final land = Curves.easeInOutCubic.transform(_land.value);
        Widget layer = Stack(fit: StackFit.expand, children: [
          const OceanBackdrop(),
          // The game being left, dissolving from the middle outward.
          if (widget.from != null && leave < 1)
            ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (b) => _hole(b, leave),
              child: RawImage(image: widget.from, fit: BoxFit.cover),
            ),
          CustomPaint(painter: _Shimmer(_shimmer.value, leave, land)),
          Positioned(
            left: 0,
            right: 0,
            bottom: 80,
            child: Opacity(
              opacity: (leave * (1 - land)).clamp(0.0, 1.0),
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.4), borderRadius: BorderRadius.circular(20)),
                  child: Text(tr('Going to ${widget.to}…', 'Går til ${widget.to}…'),
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16)),
                ),
              ),
            ),
          ),
        ]);
        // The next game rises from the middle outward: the sea opens up
        // over it in a growing circle.
        if (land > 0) {
          layer = ShaderMask(blendMode: BlendMode.dstIn, shaderCallback: (b) => _hole(b, land), child: layer);
        }
        return IgnorePointer(ignoring: land > 0.5, child: layer);
      },
    );
  }
}

/// Sparkles drifting where the map dissolves and where the next one rises.
class _Shimmer extends CustomPainter {
  final double t, leave, land;
  _Shimmer(this.t, this.leave, this.land);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final reach = size.longestSide * 0.62;
    // Strongest at the edge that's moving; softly everywhere while waiting.
    final edge = land > 0 ? land : leave;
    final strength = land > 0 ? sin(land * pi) : (leave < 1 ? sin(leave * pi) : 0.35);
    for (var i = 0; i < 70; i++) {
      final a = i * 2.39996 + t * 0.6;
      final ring = land > 0 || leave < 1 ? edge * reach * (0.85 + (i % 7) * 0.04) : reach * ((i * 0.137) % 1);
      final p = c + Offset(cos(a) * ring, sin(a) * ring);
      final twinkle = 0.5 + 0.5 * sin(t * pi * 2 * 2 + i);
      final r = 1.5 + (i % 3) * 1.2;
      canvas.drawCircle(p, r * 2.5, Paint()..color = Colors.white.withValues(alpha: 0.12 * strength * twinkle));
      canvas.drawCircle(p, r, Paint()..color = Colors.white.withValues(alpha: 0.8 * strength * twinkle));
    }
  }

  @override
  bool shouldRepaint(_Shimmer old) => true;
}
