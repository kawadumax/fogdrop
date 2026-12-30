import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/app_motion.dart';
import '../../theme/design_tokens.dart';
import 'drop_glyph.dart';

bool _reduceMotion(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// The loader for screens and lists: a droplet falls, then a ripple spreads
/// on the surface it lands on. Stands in for a [CircularProgressIndicator].
///
/// When the system asks for less motion, it shows a still droplet instead.
class WaterLoader extends StatefulWidget {
  const WaterLoader({
    super.key,
    this.size = AppMotion.loaderSize,
    this.color,
    this.semanticsLabel,
  });

  final double size;

  /// Defaults to the theme's primary color.
  final Color? color;

  final String? semanticsLabel;

  @override
  State<WaterLoader> createState() => _WaterLoaderState();
}

class _WaterLoaderState extends State<WaterLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: AppMotion.loaderCycle,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_reduceMotion(context)) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? Theme.of(context).colorScheme.primary;
    final size = widget.size;
    final Widget body;
    if (_reduceMotion(context)) {
      body = Center(
        key: const ValueKey('water-loader-still'),
        child: DropGlyph(size: size * _stillDropRatio, color: color),
      );
    } else {
      body = AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final frame = _LoaderFrame.at(_controller.value);
          return Stack(
            fit: StackFit.expand,
            children: [
              if (frame.dropY != null)
                CustomPaint(
                  painter: _FallingDropPainter(color: color, y: frame.dropY!),
                ),
              for (final ring in frame.rings)
                Opacity(
                  opacity: ring.opacity,
                  child: CustomPaint(
                    painter: _SurfaceRingPainter(
                      color: color,
                      radius: ring.radius,
                    ),
                  ),
                ),
            ],
          );
        },
      );
    }
    return Semantics(
      label: widget.semanticsLabel,
      child: SizedBox.square(dimension: size, child: body),
    );
  }
}

const _stillDropRatio = 0.5;

// The loader is laid out in fractions of its size, so it scales as a whole.
const _fallPhase = 0.42;
const _surfaceY = 0.78;
const _dropStartY = 0.2;
const _dropHeight = 0.34;
const _ringDelay = 0.18;
const _ringMinRadius = 0.06;
const _ringGrowth = 0.42;
const _ringFlatten = 0.32;
const _ringOpacity = 0.9;

class _Ring {
  const _Ring(this.radius, this.opacity);

  /// Fraction of the loader size.
  final double radius;
  final double opacity;
}

/// Where the droplet and rings are at one moment of the loop.
class _LoaderFrame {
  const _LoaderFrame(this.dropY, this.rings);

  /// The droplet's center as a fraction of the size, or null once it landed.
  final double? dropY;
  final List<_Ring> rings;

  factory _LoaderFrame.at(double t) {
    if (t < _fallPhase) {
      final q = Curves.easeIn.transform(t / _fallPhase);
      final end = _surfaceY - _dropHeight / 2;
      return _LoaderFrame(_dropStartY + (end - _dropStartY) * q, const []);
    }
    final q = (t - _fallPhase) / (1 - _fallPhase);
    return _LoaderFrame(null, [
      for (final delay in const [0.0, _ringDelay])
        if (q >= delay)
          () {
            final local = (q - delay) / (1 - delay);
            return _Ring(
              _ringMinRadius +
                  _ringGrowth * Curves.easeOutCubic.transform(local),
              (1 - local) * _ringOpacity,
            );
          }(),
    ]);
  }
}

class _FallingDropPainter extends CustomPainter {
  const _FallingDropPainter({required this.color, required this.y});

  final Color color;
  final double y;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    // The droplet spans 19 of its 24 grid units, centered on (12, 13).
    final scale = side * _dropHeight / 19;
    canvas.save();
    canvas.translate(size.width / 2 - 12 * scale, side * y - 13 * scale);
    canvas.scale(scale);
    canvas.drawPath(DropGlyphPainter.dropPath(), Paint()..color = color);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FallingDropPainter oldDelegate) =>
      oldDelegate.y != y || oldDelegate.color != color;
}

class _SurfaceRingPainter extends CustomPainter {
  const _SurfaceRingPainter({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    final rx = side * radius;
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(size.width / 2, side * _surfaceY),
        width: rx * 2,
        height: rx * 2 * _ringFlatten,
      ),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.2, side / 24),
    );
  }

  @override
  bool shouldRepaint(_SurfaceRingPainter oldDelegate) =>
      oldDelegate.radius != radius || oldDelegate.color != color;
}

/// Tells the card shell below it whether to play [ArrivalRipple] once.
///
/// The Timeline puts this around the Fog you just posted.
class ArrivalRippleScope extends InheritedWidget {
  const ArrivalRippleScope({
    super.key,
    required this.play,
    required super.child,
  });

  final bool play;

  static bool playOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ArrivalRippleScope>()?.play ??
      false;

  @override
  bool updateShouldNotify(ArrivalRippleScope oldWidget) =>
      oldWidget.play != play;
}

/// A ripple that spreads once across [child] when [play] turns on, as a sign
/// that a just-posted Fog has landed. Put it inside a card that clips
/// (`clipBehavior: Clip.antiAlias`) so the ripple stays within the card's
/// corners, or pass [borderRadius] to clip it here.
///
/// Nothing moves when the system asks for less motion.
class ArrivalRipple extends StatefulWidget {
  const ArrivalRipple({
    super.key,
    required this.play,
    required this.child,
    this.borderRadius,
  });

  final bool play;
  final Widget child;

  /// The corners to clip the ripple to. Leave null when the card around
  /// [child] already clips; the ripple is then clipped to a plain rectangle.
  final BorderRadius? borderRadius;

  @override
  State<ArrivalRipple> createState() => _ArrivalRippleState();
}

class _ArrivalRippleState extends State<ArrivalRipple>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: AppMotion.arrivalRipple,
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _maybeStart();
  }

  @override
  void didUpdateWidget(ArrivalRipple oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.play) _started = false;
    _maybeStart();
  }

  void _maybeStart() {
    if (!widget.play || _started) return;
    _started = true;
    if (_reduceMotion(context)) return;
    _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            child: ClipRRect(
              borderRadius: widget.borderRadius ?? BorderRadius.zero,
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, _) {
                  final t = _controller.value;
                  if (!_controller.isAnimating || t <= 0 || t >= 1) {
                    return const SizedBox.shrink();
                  }
                  final grow = Curves.easeOutCubic.transform(t);
                  return Stack(
                    key: const ValueKey('arrival-ripple'),
                    fit: StackFit.expand,
                    children: [
                      for (final ring in _arrivalRings)
                        Opacity(
                          opacity: (1 - t) * ring.opacity,
                          child: CustomPaint(
                            painter: _ArrivalRingPainter(
                              color: color,
                              grow: grow * ring.scale,
                              width: ring.width,
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ArrivalRing {
  const _ArrivalRing(this.scale, this.opacity, this.width);

  final double scale;
  final double opacity;
  final double width;
}

const _arrivalRings = [_ArrivalRing(1, 0.55, 2), _ArrivalRing(0.6, 0.3, 1.4)];

class _ArrivalRingPainter extends CustomPainter {
  const _ArrivalRingPainter({
    required this.color,
    required this.grow,
    required this.width,
  });

  final Color color;
  final double grow;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    // The ripple starts near the card's top-start corner, where the time is,
    // and grows until it has crossed the whole card.
    const origin = Offset(AppSpace.lg, AppSpace.lg);
    final reach = math.sqrt(
      size.width * size.width + size.height * size.height,
    );
    canvas.drawCircle(
      origin,
      AppSpace.sm + reach * grow,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = width,
    );
  }

  @override
  bool shouldRepaint(_ArrivalRingPainter oldDelegate) =>
      oldDelegate.grow != grow || oldDelegate.color != color;
}
