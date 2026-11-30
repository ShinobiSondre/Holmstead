import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'board_view.dart';
import 'detailed_pieces.dart';
import 'i18n.dart';

/// Switching to another online game: instead of flashing through the home
/// and join screens, the game you leave shrinks away into the sea, your
/// longship sails across, and the next game comes up when it's ready.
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
  /// The old game shrinking away (0 → 1).
  late final _leave = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..forward();

  /// The boat sailing, round and round until the next game is ready.
  late final _sail = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600))..repeat();

  /// Zooming in on the new game and fading away (0 → 1).
  late final _land = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));

  final _started = DateTime.now();
  bool _landing = false;

  void land() {
    if (_landing || !mounted) return;
    _landing = true;
    // Let the boat cross at least once, so it never just blinks.
    final wait = const Duration(milliseconds: 2200) - DateTime.now().difference(_started);
    Future.delayed(wait.isNegative ? Duration.zero : wait, () {
      if (!mounted) return;
      _land.forward().whenComplete(widget.onDone);
    });
  }

  @override
  void dispose() {
    _leave.dispose();
    _sail.dispose();
    _land.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([_leave, _sail, _land]),
      builder: (context, _) {
        final leave = Curves.easeInOutCubic.transform(_leave.value);
        final land = Curves.easeInCubic.transform(_land.value);
        return IgnorePointer(
          ignoring: _land.value > 0.6,
          child: Opacity(
            opacity: 1 - land,
            child: Transform.scale(
              // Diving in towards the new island as it appears.
              scale: 1 + land * 1.4,
              child: Stack(fit: StackFit.expand, children: [
                const OceanBackdrop(),
                // The game being left, shrinking into the distance.
                if (widget.from != null && leave < 1)
                  Center(
                    child: Opacity(
                      opacity: 1 - leave,
                      child: Transform.scale(
                        scale: 1 - 0.75 * leave,
                        child: RawImage(image: widget.from, fit: BoxFit.contain),
                      ),
                    ),
                  ),
                CustomPaint(painter: _BoatPainter(_sail.value, widget.color, leave)),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 80,
                  child: Opacity(
                    opacity: leave,
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.4), borderRadius: BorderRadius.circular(20)),
                        child: Text(tr('Sailing to ${widget.to}…', 'Seiler til ${widget.to}…'),
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16)),
                      ),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        );
      },
    );
  }
}

/// The player's longship crossing the sea with its wake.
class _BoatPainter extends CustomPainter {
  final double t, appear;
  final Color color;
  _BoatPainter(this.t, this.color, this.appear);

  @override
  void paint(Canvas canvas, Size size) {
    if (appear <= 0) return;
    final x = -size.width * 0.25 + t * size.width * 1.5;
    final y = size.height * 0.48 + sin(t * pi * 4) * 6;
    final u = min(size.width, size.height) * 0.42;
    // The wake: white streaks fading behind the boat.
    for (var i = 1; i <= 10; i++) {
      final wx = x - i * u * 0.11;
      final a = (1 - i / 11) * 0.5 * appear;
      canvas.drawLine(Offset(wx, y + u * 0.09 + i * 1.5), Offset(wx - u * 0.07, y + u * 0.09 + i * 2.5),
          Paint()
            ..color = Colors.white.withValues(alpha: a)
            ..strokeWidth = 3
            ..strokeCap = StrokeCap.round);
      canvas.drawLine(Offset(wx, y + u * 0.09 - i * 1.5), Offset(wx - u * 0.07, y + u * 0.09 - i * 2.5),
          Paint()
            ..color = Colors.white.withValues(alpha: a * 0.7)
            ..strokeWidth = 2
            ..strokeCap = StrokeCap.round);
    }
    canvas.save();
    canvas.translate(x, y);
    canvas.rotate(sin(t * pi * 2) * 0.04);
    final now = DateTime.now().millisecondsSinceEpoch / 1000.0;
    DetailedPieces.ship(canvas, Offset.zero, u, color, now, face: 1);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BoatPainter old) => true;
}
