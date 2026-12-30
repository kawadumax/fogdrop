import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:fogdrop/models/timeline_item.dart';
import 'package:fogdrop/theme/design_tokens.dart';
import 'package:fogdrop/ui/components/drop_event_card.dart';

import 'timeline_card.dart';

class GroupedTimelineItem {
  final List<TimelineItem> items;
  GroupedTimelineItem(this.items);
  TimelineItem get first => items.first;
}

class GroupedDropEventCard extends ConsumerStatefulWidget {
  final List<TimelineItem> items;

  const GroupedDropEventCard({super.key, required this.items});

  @override
  ConsumerState<GroupedDropEventCard> createState() =>
      _GroupedDropEventCardState();
}

class _GroupedDropEventCardState extends ConsumerState<GroupedDropEventCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    if (widget.items.length == 1) {
      return DropEventCard(item: widget.items.first);
    }

    final colors = context.appColors;
    final firstItem = widget.items.first;
    final date = DateTime.fromMillisecondsSinceEpoch(
      firstItem.createdAt.toInt(),
    );

    final isCreated = firstItem.eventType == 'created';
    final actionText = isCreated ? '追加' : '更新';
    final icon = isCreated ? Icons.add_circle_outline : Icons.edit_document;

    return TimelineCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TimelineCardHeader(
            time: date,
            icon: icon,
            label: isCreated
                ? AppLocalizations.of(context)!.timelineDropCreated
                : AppLocalizations.of(context)!.timelineDropUpdated,
            trailing: [
              IconButton(
                tooltip: MaterialLocalizations.of(context).expandedIconTapHint,
                onPressed: () => setState(() => _expanded = !_expanded),
                icon: Icon(
                  _expanded ? Icons.expand_less : Icons.expand_more,
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
          Text(
            '「${firstItem.dropTitle ?? "Untitled Drop"}」他 ${widget.items.length - 1}件を$actionTextしました',
            style: AppText.body.copyWith(color: colors.text),
          ),
          if (_expanded) ...[
            const SizedBox(height: AppSpace.sm),
            Divider(height: 1, color: colors.divider),
            for (final item in widget.items)
              DropEventCard(item: item, compact: true),
          ],
        ],
      ),
    );
  }
}
