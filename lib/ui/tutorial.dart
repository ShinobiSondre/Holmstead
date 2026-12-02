import 'dart:math';

import 'package:flutter/material.dart';

import 'i18n.dart';
import 'golden_valley_ui.dart';
import 'palette.dart';

/// Whether the home screen shows the tour the first time the app opens
/// (tests switch it off).
bool tourOnFirstStart = true;

/// One stop on the tour: the widget to light up (none: a card in the
/// middle), and what to say about it.
class TourStep {
  final GlobalKey? target;
  final IconData icon;
  final String title, body;

  /// Runs before the step shows (to open the right tab, say).
  final VoidCallback? before;
  const TourStep({this.target, required this.icon, required this.title, required this.body, this.before});
}

/// A guided tour: the screen dims, the part being explained stays lit with
/// a pulsing outline, and a card says what it is. Skip ends it any time.
/// Completes when the tour is done or skipped.
Future<void> showTour(BuildContext context, List<TourStep> steps) => Navigator.of(context).push(PageRouteBuilder<void>(
      opaque: false,
      barrierDismissible: false,
      transitionDuration: const Duration(milliseconds: 250),
      reverseTransitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (_, __, ___) => _Tour(steps),
      transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
    ));

class _Tour extends StatefulWidget {
  final List<TourStep> steps;
  const _Tour(this.steps);

  @override
  State<_Tour> createState() => _TourState();
}

class _TourState extends State<_Tour> with SingleTickerProviderStateMixin {
  int _i = 0;
  Rect? _hole;
  bool _moving = false;
  late final _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))..repeat(reverse: true);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _show(0));
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  /// Goes to step [i]: scrolls its part into view, then lights it up.
  Future<void> _show(int i) async {
    if (i >= widget.steps.length) return _close();
    final step = widget.steps[i];
    setState(() {
      _i = i;
      _moving = true;
    });
    step.before?.call();
    await Future<void>.delayed(const Duration(milliseconds: 60));
    final ctx = step.target?.currentContext;
    if (ctx != null && ctx.mounted) {
      await Scrollable.ensureVisible(ctx, alignment: 0.45, duration: const Duration(milliseconds: 320), curve: Curves.easeOut);
    }
    if (!mounted || _i != i) return;
    setState(() {
      _hole = _rectOf(step.target);
      _moving = false;
    });
  }

  Rect? _rectOf(GlobalKey? key) {
    final box = key?.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return (box.localToGlobal(Offset.zero) & box.size).inflate(8);
  }

  void _close() {
    if (mounted) Navigator.of(context).pop();
  }

  Size? _screen;

  @override
  Widget build(BuildContext context) {
    final step = widget.steps[_i];
    // The phone turned or unfolded: find the lit part again once it has moved.
    final now = MediaQuery.sizeOf(context);
    if (_screen != null && _screen != now && !_moving) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _hole = _rectOf(widget.steps[_i].target));
      });
    }
    _screen = now;
    final hole = step.target == null ? null : _hole;
    final screen = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    final cardWidth = min(screen.width - 32, 420.0);
    // The card goes on whichever side of the lit part has more room.
    final below = hole == null || hole.center.dy < screen.height / 2;
    final card = _card(step);
    return PopScope(
      canPop: true,
      child: Material(
        type: MaterialType.transparency,
        child: Stack(children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {}, // The screen underneath waits until the tour is over.
              child: AnimatedBuilder(
                animation: _pulse,
                builder: (_, __) => CustomPaint(painter: _Spotlight(hole, _pulse.value)),
              ),
            ),
          ),
          AnimatedPositioned(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOut,
            left: (screen.width - cardWidth) / 2,
            width: cardWidth,
            top: hole == null ? null : (below ? min(hole.bottom + 14, screen.height - pad.bottom - 260) : null),
            bottom: hole == null ? null : (below ? null : max(screen.height - hole.top + 14, pad.bottom + 16)),
            child: hole == null ? const SizedBox.shrink() : AnimatedOpacity(opacity: _moving ? 0 : 1, duration: const Duration(milliseconds: 150), child: card),
          ),
          if (hole == null) Center(child: SizedBox(width: cardWidth, child: AnimatedOpacity(opacity: _moving && step.target != null ? 0 : 1, duration: const Duration(milliseconds: 150), child: card))),
        ]),
      ),
    );
  }

  Widget _card(TourStep step) {
    final last = _i == widget.steps.length - 1;
    final painted = GoldenValleyUi.enabled(context);
    return Material(
      color: painted ? GoldenValleyUi.parchment : Colors.white,
      elevation: 10,
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 12, 8),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: Palette.oceanBottom.withValues(alpha: 0.12), shape: BoxShape.circle),
              child: Icon(step.icon, color: Palette.oceanBottom, size: 22),
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(step.title, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18))),
          ]),
          const SizedBox(height: 8),
          Text(step.body, style: const TextStyle(fontSize: 15, height: 1.35)),
          const SizedBox(height: 6),
          Row(children: [
            Text('${_i + 1} / ${widget.steps.length}', style: const TextStyle(color: Palette.inkSoft, fontWeight: FontWeight.w700)),
            const Spacer(),
            if (!last) TextButton(onPressed: _close, child: Text(tr('Skip', 'Hopp over'))),
            if (!last && painted) const SizedBox(width: 8),
            if (_i > 0) IconButton(tooltip: tr('Back', 'Tilbake'), onPressed: () => _show(_i - 1), icon: const Icon(Icons.chevron_left)),
            if (_i > 0 && painted) const SizedBox(width: 8),
            FilledButton(
              style: painted ? FilledButton.styleFrom(backgroundColor: Colors.transparent) : null,
              onPressed: () => _show(_i + 1),
              child: Text(last ? tr("Let's play!", 'Sett i gang!') : tr('Next', 'Neste')),
            ),
          ]),
        ]),
      ),
    );
  }
}

/// Dims the screen except [hole], which gets a softly pulsing outline.
class _Spotlight extends CustomPainter {
  final Rect? hole;
  final double pulse;
  _Spotlight(this.hole, this.pulse);

  @override
  void paint(Canvas canvas, Size size) {
    final dim = Paint()..color = Colors.black.withValues(alpha: 0.68);
    final h = hole;
    if (h == null) {
      canvas.drawRect(Offset.zero & size, dim);
      return;
    }
    final r = RRect.fromRectAndRadius(h, const Radius.circular(14));
    canvas.drawPath(Path.combine(PathOperation.difference, Path()..addRect(Offset.zero & size), Path()..addRRect(r)), dim);
    canvas.drawRRect(
        r.inflate(2 + 4 * pulse),
        Paint()
          ..color = Palette.gold.withValues(alpha: 0.9 - 0.5 * pulse)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3);
  }

  @override
  bool shouldRepaint(_Spotlight old) => old.hole != hole || old.pulse != pulse;
}
