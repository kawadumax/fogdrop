import 'package:flutter/material.dart';

/// The droplet that stands for a Drop (navigation, the Drop list, small
/// "Drop" marks).
///
/// Use [filled] for the selected or solid form and the outline otherwise,
/// the same way Material pairs a filled icon with its outlined one.
/// Size and color follow the surrounding [IconTheme] unless given, so it
/// can stand in for an [Icon] (for example in a [BottomNavigationBarItem]).
class DropGlyph extends StatelessWidget {
  const DropGlyph({
    super.key,
    this.filled = true,
    this.size,
    this.color,
    this.semanticLabel,
  });

  final bool filled;
  final double? size;
  final Color? color;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final iconTheme = IconTheme.of(context);
    final side = size ?? iconTheme.size ?? 24;
    final paint = color ?? iconTheme.color ?? Theme.of(context).iconTheme.color;
    Widget glyph = SizedBox.square(
      dimension: side,
      child: CustomPaint(
        painter: DropGlyphPainter(color: paint!, filled: filled),
      ),
    );
    final opacity = iconTheme.opacity;
    if (opacity != null && opacity < 1) {
      glyph = Opacity(opacity: opacity, child: glyph);
    }
    return Semantics(
      label: semanticLabel,
      excludeSemantics: semanticLabel == null,
      child: glyph,
    );
  }
}

/// Paints the Drop droplet on a 24-unit grid scaled to the canvas.
class DropGlyphPainter extends CustomPainter {
  const DropGlyphPainter({required this.color, required this.filled});

  final Color color;
  final bool filled;

  /// The droplet outline on a 24-unit grid.
  static Path dropPath() => Path()
    ..moveTo(12, 2.6)
    ..cubicTo(12, 2.6, 5.2, 10.3, 5.2, 14.7)
    ..cubicTo(5.2, 18.6, 8.2, 21.6, 12, 21.6)
    ..cubicTo(15.8, 21.6, 18.8, 18.6, 18.8, 14.7)
    ..cubicTo(18.8, 10.3, 12, 2.6, 12, 2.6)
    ..close();

  // The small highlight curve on the lower left of the droplet. It is left
  // out below this size, where it would only blur the shape.
  static const double _highlightMinSize = 16;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.shortestSide / 24;
    canvas.save();
    canvas.translate(
      (size.width - 24 * scale) / 2,
      (size.height - 24 * scale) / 2,
    );
    canvas.scale(scale);
    final showHighlight = size.shortestSide >= _highlightMinSize;
    if (filled) {
      canvas.saveLayer(const Rect.fromLTWH(0, 0, 24, 24), Paint());
      canvas.drawPath(dropPath(), Paint()..color = color);
      if (showHighlight) {
        // Cut the highlight out so the background shows through it.
        canvas.drawPath(
          Path()
            ..moveTo(8.6, 15.2)
            ..cubicTo(8.7, 17.1, 10.0, 18.5, 11.7, 18.8),
          Paint()
            ..blendMode = BlendMode.clear
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 1.6,
        );
      }
      canvas.restore();
    } else {
      final stroke = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 2;
      canvas.drawPath(dropPath(), stroke);
      if (showHighlight) {
        canvas.drawPath(
          Path()
            ..moveTo(8.9, 15.2)
            ..cubicTo(9.0, 16.9, 10.1, 18.1, 11.6, 18.4),
          stroke..strokeWidth = 1.6,
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(DropGlyphPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.filled != filled;
}
