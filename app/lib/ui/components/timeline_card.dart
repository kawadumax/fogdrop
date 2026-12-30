import 'package:flutter/material.dart';

import '../../theme/design_tokens.dart';
import 'timeline_card_time.dart';
import 'water_motion.dart';

/// The widest a Timeline card grows on large screens.
const fogTimelineLaneWidth = 800.0;

/// The space under the newest card on a phone, so the compose button does
/// not cover it.
const fogTimelinePhoneBottomInset = 96.0;

/// How far beyond the screen the Timeline builds cards ahead of a scroll.
const fogTimelineCacheExtent = 800.0;

/// The page side margin around the Timeline lane.
const fogTimelineSideInset = AppSpace.md;

/// The gap between two Timeline cards. Close to Memos (8px) so more Fogs fit
/// on a screen (#127).
const fogTimelineCardGap = AppSpace.sm;

/// The one box every Timeline card uses: Fogs, weather, Mastodon posts and
/// Drop activity.
///
/// Every card gets the same background ([AppColors.card]), outline
/// ([AppColors.border]), corner ([AppRadius.card]), inside padding
/// ([AppSpace.lg]) and gap to the next card ([fogTimelineCardGap]). Sources are told
/// apart by their [TimelineCardHeader] (icon, name and time in the secondary
/// text color), never by a background tint. Cards brought in from outside
/// (weather, Mastodon) also get a thin band on their leading edge
/// ([external]), so your own Fogs stand apart from them.
///
/// Put a [TimelineCardHeader] first in [child]; it supplies the top spacing.
///
/// A ripple spreads once over the card when an [ArrivalRippleScope] above it
/// says so (the Fog you just posted).
class TimelineCard extends StatelessWidget {
  const TimelineCard({
    super.key,
    required this.child,
    this.onTap,
    this.external = false,
  });

  final Widget child;

  /// Makes the whole card a button (for example, to open a Drop).
  final VoidCallback? onTap;

  /// Whether this card shows something brought in from outside Fogdrop,
  /// such as the weather or a Mastodon post, rather than your own writing.
  final bool external;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final padded = Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        AppSpace.lg,
        0,
        AppSpace.lg,
        AppSpace.lg,
      ),
      child: child,
    );
    final content = !external
        ? padded
        : Stack(
            children: [
              padded,
              PositionedDirectional(
                key: const ValueKey('timeline-card-source-band'),
                start: 0,
                top: 0,
                bottom: 0,
                width: timelineCardSourceBandWidth,
                child: ColoredBox(color: colors.sourceBand),
              ),
            ],
          );
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        fogTimelineSideInset,
        0,
        fogTimelineSideInset,
        fogTimelineCardGap,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: fogTimelineLaneWidth),
          child: SizedBox(
            width: double.infinity,
            child: Card(
              key: const ValueKey('timeline-card'),
              margin: EdgeInsets.zero,
              elevation: 0,
              color: colors.card,
              surfaceTintColor: Colors.transparent,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: AppRadius.cardAll,
                side: BorderSide(color: colors.border),
              ),
              child: ArrivalRipple(
                play: ArrivalRippleScope.playOf(context),
                child: onTap == null
                    ? content
                    : InkWell(onTap: onTap, child: content),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The first line of a Timeline card: the time, then an optional source mark
/// and name, then optional actions on the far side.
///
/// Everything here is caption-sized secondary text, so the body stays the
/// loudest part of the card.
class TimelineCardHeader extends StatelessWidget {
  const TimelineCardHeader({
    super.key,
    this.time,
    this.icon,
    this.iconColor,
    this.label,
    this.trailing = const [],
  });

  final DateTime? time;
  final IconData? icon;

  /// The source mark's color. Defaults to the secondary text color.
  final Color? iconColor;
  final String? label;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: timelineCardHeaderHeight),
      child: Row(
        children: [
          if (time case final time?) TimelineCardTime(date: time),
          if (time != null && (icon != null || label != null))
            const SizedBox(width: AppSpace.sm),
          if (icon case final icon?) ...[
            Icon(
              icon,
              size: timelineCardSourceIconSize,
              color: iconColor ?? colors.textSecondary,
            ),
            const SizedBox(width: AppSpace.xs),
          ],
          Expanded(
            child: label == null
                ? const SizedBox.shrink()
                : Text(
                    label!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.caption.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
          ),
          ...trailing,
        ],
      ),
    );
  }
}

/// The size of a source mark in a card header (Mastodon, a Drop change).
const timelineCardSourceIconSize = 16.0;

/// The band on the leading edge of an [TimelineCard.external] card.
const timelineCardSourceBandWidth = 3.0;

/// The "more" icon of every Timeline card menu. One shape for all sources.
/// The "more" button of a Timeline card.
///
/// A [PopupMenuButton] builds an [IconButton], a [Tooltip] and their button
/// states for every card that scrolls into view, which made a new card's
/// first frame noticeably slower on a phone. This draws only the icon and a
/// tap ripple, and builds the menu when it is opened.
class TimelineCardMenuButton<T> extends StatelessWidget {
  const TimelineCardMenuButton({
    super.key,
    required this.itemBuilder,
    this.onSelected,
    this.tooltip,
  });

  final PopupMenuItemBuilder<T> itemBuilder;
  final PopupMenuItemSelected<T>? onSelected;

  /// What a screen reader says for the button. Defaults to "Show menu".
  final String? tooltip;

  Future<void> _open(BuildContext context) async {
    final button = context.findRenderObject()! as RenderBox;
    final overlay =
        Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
    final position = RelativeRect.fromRect(
      Rect.fromPoints(
        button.localToGlobal(Offset.zero, ancestor: overlay),
        button.localToGlobal(
          button.size.bottomRight(Offset.zero),
          ancestor: overlay,
        ),
      ),
      Offset.zero & overlay.size,
    );
    final items = itemBuilder(context);
    if (items.isEmpty) return;
    final value = await showMenu<T>(
      context: context,
      position: position,
      items: items,
    );
    if (value != null && context.mounted) onSelected?.call(value);
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: tooltip ?? MaterialLocalizations.of(context).showMenuTooltip,
    child: InkResponse(
      onTap: () => _open(context),
      radius: timelineCardHeaderHeight / 2,
      child: const SizedBox.square(
        dimension: timelineCardHeaderHeight,
        child: Center(child: TimelineCardMenuIcon()),
      ),
    ),
  );
}

class TimelineCardMenuIcon extends StatelessWidget {
  const TimelineCardMenuIcon({super.key});

  @override
  Widget build(BuildContext context) =>
      Icon(Icons.more_horiz, color: context.appColors.textSecondary);
}

/// A `#tag` on a Timeline card: caption text on the tag fill, fully rounded.
class TimelineTagChip extends StatelessWidget {
  const TimelineTagChip({super.key, required this.tag, this.onPressed});

  final String tag;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return ActionChip(
      label: Text('#$tag'),
      backgroundColor: colors.tagBackground,
      side: BorderSide.none,
      shape: const StadiumBorder(),
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      labelPadding: const EdgeInsets.symmetric(horizontal: AppSpace.xs),
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.xs),
      labelStyle: AppText.caption.copyWith(color: colors.tagText),
      onPressed: onPressed,
    );
  }
}
