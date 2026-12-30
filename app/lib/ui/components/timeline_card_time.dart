import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

import '../../theme/design_tokens.dart';

/// The height of a Timeline card's first line. It fits the card's menu
/// button (a 48 dp touch target), so every header lines up with or without
/// one.
const timelineCardHeaderHeight = 48.0;

/// The common leading time column in Timeline source cards.
class TimelineCardTime extends StatelessWidget {
  const TimelineCardTime({super.key, required this.date});

  final DateTime date;

  @override
  Widget build(BuildContext context) {
    final time = MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(date),
      alwaysUse24HourFormat: true,
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: timelineCardHeaderHeight),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        widthFactor: 1,
        heightFactor: 1,
        child: Text(
          time,
          style: AppText.caption.copyWith(
            color: context.appColors.textSecondary,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}
