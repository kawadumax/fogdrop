import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:fogdrop/models/timeline_item.dart';
import 'package:fogdrop/theme/design_tokens.dart';
import 'package:fogdrop/ui/pages/drop_editor_page.dart';
import 'package:fogdrop/providers/drops_provider.dart';

import 'timeline_card.dart';

class DropEventCard extends ConsumerWidget {
  final TimelineItem item;

  /// Drawn as a row inside a [GroupedDropEventCard] instead of its own card.
  final bool compact;

  const DropEventCard({super.key, required this.item, this.compact = false});

  void _open(BuildContext context, WidgetRef ref) {
    if (item.dropId == null) return;
    final drops = ref.read(dropsProvider).value;
    if (drops == null) return;
    try {
      final drop = drops.firstWhere((d) => d.id == item.dropId);
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => DropEditorPage(existingDrop: drop),
        ),
      );
    } catch (e) {
      // Drop not found
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.appColors;
    final date = DateTime.fromMillisecondsSinceEpoch(item.createdAt.toInt());

    final isCreated = item.eventType == 'created';
    final icon = isCreated ? Icons.add_circle_outline : Icons.edit_document;
    final title = item.dropTitle;
    final preview = item.dropContentPreview;

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title != null && title.isNotEmpty)
          Text(
            title,
            style: AppText.content.copyWith(
              color: colors.text,
              fontWeight: AppWeight.medium,
            ),
          )
        else
          Text(
            'Untitled Drop',
            style: AppText.content.copyWith(
              color: colors.textSecondary,
              fontStyle: FontStyle.italic,
            ),
          ),
        if (preview != null && preview.isNotEmpty) ...[
          const SizedBox(height: AppSpace.xs),
          Text(
            preview.replaceAll('\n', ' '), // Flatten for preview
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppText.body.copyWith(color: colors.textSecondary),
          ),
        ],
      ],
    );

    if (compact) {
      return InkWell(
        onTap: () => _open(context, ref),
        borderRadius: AppRadius.cardAll,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                icon,
                size: timelineCardSourceIconSize,
                color: colors.textSecondary,
              ),
              const SizedBox(width: AppSpace.sm),
              Expanded(child: body),
            ],
          ),
        ),
      );
    }

    return TimelineCard(
      onTap: () => _open(context, ref),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TimelineCardHeader(
            time: date,
            icon: icon,
            label: isCreated
                ? AppLocalizations.of(context)!.timelineDropCreated
                : AppLocalizations.of(context)!.timelineDropUpdated,
          ),
          body,
        ],
      ),
    );
  }
}
