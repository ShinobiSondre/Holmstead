import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'i18n.dart';

/// Lets the player move and zoom a picture (or GIF, which keeps playing)
/// under a circle, the way it will show as their player picture.
/// Returns the chosen square as fractions of the picture's width and
/// height, or null if they backed out.
Future<Rect?> cropPicture(BuildContext context, Uint8List bytes) async {
  Size? size;
  try {
    final codec = await ui.instantiateImageCodec(bytes);
    final f = await codec.getNextFrame();
    size = Size(f.image.width.toDouble(), f.image.height.toDouble());
    f.image.dispose();
    codec.dispose();
  } catch (_) {
    return null;
  }
  if (!context.mounted) return null;
  return Navigator.of(context).push<Rect>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => _Cropper(bytes, size!)));
}

class _Cropper extends StatefulWidget {
  final Uint8List bytes;
  final Size size;
  const _Cropper(this.bytes, this.size);

  @override
  State<_Cropper> createState() => _CropperState();
}

class _CropperState extends State<_Cropper> {
  final _view = TransformationController();
  double _side = 0;
  Size _child = Size.zero;

  @override
  void dispose() {
    _view.dispose();
    super.dispose();
  }

  /// Fits the picture so it just covers the square, centered.
  void _layout(double side) {
    if (side == _side) return;
    final first = _side == 0;
    _side = side;
    final cover = side / min(widget.size.width, widget.size.height);
    _child = Size(widget.size.width * cover, widget.size.height * cover);
    final centered = Matrix4.translationValues(-(_child.width - side) / 2, -(_child.height - side) / 2, 0);
    // Nothing listens yet the first time; after that (the phone turned or
    // unfolded) the change waits for the frame to finish.
    if (first) {
      _view.value = centered;
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _view.value = centered;
      });
    }
  }

  void _done() {
    final m = _view.value;
    final scale = m.getMaxScaleOnAxis();
    final t = m.getTranslation();
    final left = -t.x / scale, top = -t.y / scale, side = _side / scale;
    final w = _child.width, h = _child.height;
    final r = Rect.fromLTWH(left / w, top / h, side / w, side / h);
    Navigator.pop(
        context,
        Rect.fromLTWH(r.left.clamp(0.0, 1.0), r.top.clamp(0.0, 1.0), r.width.clamp(0.01, 1.0), r.height.clamp(0.01, 1.0)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(tr('Move and zoom', 'Flytt og zoom')),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton(onPressed: _done, child: Text(tr('Use', 'Bruk'))),
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(builder: (context, box) {
          final side = min(box.maxWidth, box.maxHeight - 70) - 32;
          _layout(side);
          return Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            SizedBox(
              width: side,
              height: side,
              child: Stack(children: [
                Positioned.fill(
                  child: ClipRect(
                    child: InteractiveViewer(
                      transformationController: _view,
                      constrained: false,
                      minScale: 1,
                      maxScale: 8,
                      boundaryMargin: EdgeInsets.zero,
                      child: SizedBox(
                        width: _child.width,
                        height: _child.height,
                        child: Image.memory(widget.bytes, fit: BoxFit.fill, gaplessPlayback: true, filterQuality: FilterQuality.medium),
                      ),
                    ),
                  ),
                ),
                const Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _CircleMask()))),
              ]),
            ),
            const SizedBox(height: 18),
            Text(tr('Pinch to zoom, drag to move. The circle is what everyone sees.', 'Knip for å zoome, dra for å flytte. Sirkelen er det alle ser.'),
                textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
          ]);
        }),
      ),
    );
  }
}

/// Dims everything outside the circle and outlines it.
class _CircleMask extends CustomPainter {
  const _CircleMask();

  @override
  void paint(Canvas canvas, Size size) {
    final circle = Path()..addOval(Offset.zero & size);
    final outside = Path.combine(PathOperation.difference, Path()..addRect(Offset.zero & size), circle);
    canvas.drawPath(outside, Paint()..color = Colors.black.withValues(alpha: 0.6));
    canvas.drawPath(
        circle,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(_CircleMask oldDelegate) => false;
}
