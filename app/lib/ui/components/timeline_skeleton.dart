import 'dart:async';

import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/app_motion.dart';
import '../../theme/design_tokens.dart';
import 'timeline_card.dart';
import 'timeline_card_time.dart';

/// The height of one gray bar standing in for a line of text.
const timelineSkeletonLineHeight = 12.0;

/// The width of the bar standing in for a card's time.
const timelineSkeletonTimeWidth = 56.0;

/// About how tall one skeleton card is with its gap: header, two lines,
/// bottom padding and the gap to the next card. Used to fill the screen.
const timelineSkeletonCardExtent =
    timelineCardHeaderHeight +
    timelineSkeletonLineHeight * 2 +
    AppSpace.sm +
    AppSpace.lg +
    fogTimelineCardGap;

/// Placeholder cards shown while the Timeline loads for the first time.
///
/// - It appears only after [AppMotion.skeletonDelay], so a fast load goes
///   straight to the real cards without a flash.
/// - Every card is the height of a short Fog, so swapping in the real cards
///   moves things as little as possible. The swap itself fades.
/// - It does not move: no shimmer, so nothing repeats while waiting.
/// - It fills the screen from the bottom, like the reversed Timeline.
///
/// Show it only when there is nothing to show yet. A refresh or a load of
/// older cards keeps the cards already on screen instead.
class TimelineSkeleton extends StatefulWidget {
  const TimelineSkeleton({super.key});

  @override
  State<TimelineSkeleton> createState() => _TimelineSkeletonState();
}

class _TimelineSkeletonState extends State<TimelineSkeleton> {
  Timer? _timer;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(AppMotion.skeletonDelay, () {
      if (mounted) setState(() => _visible = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) return const SizedBox.expand();
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: reduceMotion ? Duration.zero : AppMotion.skeletonFade,
      builder: (context, opacity, child) =>
          Opacity(opacity: opacity, child: child),
      child: Semantics(
        label: AppLocalizations.of(context)?.loading,
        child: ExcludeSemantics(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final count =
                  (constraints.maxHeight / timelineSkeletonCardExtent).ceil() +
                  1;
              final bottom = MediaQuery.sizeOf(context).width < 600
                  ? fogTimelinePhoneBottomInset
                  : AppSpace.lg;
              return ListView.builder(
                key: const ValueKey('timeline-skeleton'),
                reverse: true,
                physics: const NeverScrollableScrollPhysics(),
                padding: EdgeInsets.only(top: AppSpace.lg, bottom: bottom),
                itemCount: count,
                itemBuilder: (context, index) => _SkeletonCard(index: index),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Second-line widths, so the cards do not look stamped out.
const _secondLineWidths = [0.62, 0.8, 0.45, 0.7];

class _SkeletonCard extends StatelessWidget {
  const _SkeletonCard({required this.index});

  final int index;

  @override
  Widget build(BuildContext context) {
    return TimelineCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(
            height: timelineCardHeaderHeight,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: _Bar(width: timelineSkeletonTimeWidth),
            ),
          ),
          const _Bar(),
          const SizedBox(height: AppSpace.sm),
          FractionallySizedBox(
            widthFactor: _secondLineWidths[index % _secondLineWidths.length],
            child: const _Bar(),
          ),
        ],
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({this.width = double.infinity});

  final double width;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: timelineSkeletonLineHeight,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: context.appColors.placeholder,
        borderRadius: AppRadius.controlAll,
      ),
    ),
  );
}

/// Opens a Timeline card that arrived after the list was already on screen:
/// its height grows from zero while it fades in, so the cards around it move
/// smoothly instead of jumping.
///
/// [animate] is read once, when the card is first built; later rebuilds keep
/// the card as it is. Nothing moves when the system asks for less motion.
class TimelineAppear extends StatefulWidget {
  const TimelineAppear({super.key, required this.animate, required this.child});

  final bool animate;
  final Widget child;

  @override
  State<TimelineAppear> createState() => _TimelineAppearState();
}

class _TimelineAppearState extends State<TimelineAppear>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: AppMotion.lateCardAppear,
    value: widget.animate ? 0 : 1,
  );
  late final Animation<double> _curve = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller.value < 1 && !_controller.isAnimating) {
      if (MediaQuery.of(context).disableAnimations) {
        _controller.value = 1;
      } else {
        _controller.forward();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizeTransition(
    sizeFactor: _curve,
    child: FadeTransition(opacity: _curve, child: widget.child),
  );
}
