import 'package:flutter/material.dart';

/// `[[ ]]`: the button that inserts a link to a Drop. It shows the syntax it
/// inserts, so it reads neither as a web link (the chain, which the app bar
/// uses for backlinks) nor as "new".
///
/// Size and color follow the surrounding [IconTheme] unless given, so it can
/// stand in for an [Icon] in an [IconButton].
class WikiLinkGlyph extends StatelessWidget {
  const WikiLinkGlyph({super.key, this.size, this.color, this.semanticLabel});

  final double? size;
  final Color? color;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final iconTheme = IconTheme.of(context);
    final side = size ?? iconTheme.size ?? 24;
    final paint =
        color ?? iconTheme.color ?? Theme.of(context).iconTheme.color!;
    Widget glyph = SizedBox.square(
      dimension: side,
      child: CustomPaint(painter: WikiLinkGlyphPainter(color: paint)),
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

/// Paints `[[ ]]` on a 24-unit grid scaled to the canvas.
class WikiLinkGlyphPainter extends CustomPainter {
  const WikiLinkGlyphPainter({required this.color});

  final Color color;

  // Grid positions: each bracket's upright and the length of its short
  // arms. The inner pair stands clear of the outer pair's arms.
  static const double _top = 4.5;
  static const double _bottom = 19.5;
  static const double _arm = 2.2;
  static const List<double> _openers = [1.6, 6.2];
  static const List<double> _closers = [17.8, 22.4];
  static const double _stroke = 1.8;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.shortestSide / 24;
    canvas.save();
    canvas.translate(
      (size.width - 24 * scale) / 2,
      (size.height - 24 * scale) / 2,
    );
    canvas.scale(scale);
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke
      ..strokeCap = StrokeCap.square;
    void bracket(double x, double arm) => canvas.drawPath(
      Path()
        ..moveTo(x + arm, _top)
        ..lineTo(x, _top)
        ..lineTo(x, _bottom)
        ..lineTo(x + arm, _bottom),
      pen,
    );
    for (final x in _openers) {
      bracket(x, _arm);
    }
    for (final x in _closers) {
      bracket(x, -_arm);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(WikiLinkGlyphPainter oldDelegate) =>
      oldDelegate.color != color;
}
