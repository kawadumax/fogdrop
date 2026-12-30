import 'dart:async';

import 'daily_note_actions.dart';
import 'package:fogdrop/editor/stored_body.dart';
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:fogdrop/providers/native_device_ui_provider.dart';
import 'package:flutter/material.dart';
import 'package:fogdrop/models/timeline_item.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fogdrop/theme/design_tokens.dart';

import 'card_copy.dart';
import '../../editor/fog_card_reader.dart';
import 'fog_task_body.dart';
import 'hosted_fog_images.dart';
import 'timeline_card.dart';

export 'timeline_card.dart' show fogTimelineLaneWidth, fogTimelineSideInset;

class FogCardFromTimeline extends ConsumerStatefulWidget {
  final TimelineItem item;
  final VoidCallback onDelete;
  final VoidCallback onEdit;
  final int? expectedRevision;

  const FogCardFromTimeline({
    super.key,
    required this.item,
    required this.onDelete,
    required this.onEdit,
    this.expectedRevision,
  });

  @override
  ConsumerState<FogCardFromTimeline> createState() =>
      _FogCardFromTimelineState();
}

enum _FogCardAction { copy, edit, delete }

class _FogCardFromTimelineState extends ConsumerState<FogCardFromTimeline> {
  void _showDeleteConfirmation(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Fogを削除'),
        content: const Text('このFogを削除しますか？この操作は取り消せません。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              widget.onDelete();
            },
            style: TextButton.styleFrom(foregroundColor: ctx.appColors.danger),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
  }

  void _openTag(BuildContext context, String tag) =>
      unawaited(openTagReference(context, ref, tag));

  @override
  Widget build(BuildContext context) {
    final pairedDevice = ref.watch(nativeDeviceUiProvider) != null;
    // Copying works everywhere; changing needs the Fog's revision on a
    // paired device.
    final canChange = !pairedDevice || widget.expectedRevision != null;
    final l10n = AppLocalizations.of(context)!;
    final date = DateTime.fromMillisecondsSinceEpoch(
      widget.item.createdAt.toInt(),
    );

    final body = widget.item.fogContent ?? '';
    final hasBody = StoredBody.emptyIfBlank(
      fogCardTextOf(body).plain,
    ).isNotEmpty;

    return TimelineCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TimelineCardHeader(
            time: date,
            trailing: [
              TimelineCardMenuButton<_FogCardAction>(
                tooltip: MaterialLocalizations.of(context).showMenuTooltip,
                onSelected: (action) {
                  switch (action) {
                    case _FogCardAction.copy:
                      copyCardText(context, fogCardText(body));
                    case _FogCardAction.edit:
                      widget.onEdit();
                    case _FogCardAction.delete:
                      _showDeleteConfirmation(context);
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: _FogCardAction.copy,
                    child: Text(l10n.cardCopyText),
                  ),
                  if (canChange) ...[
                    PopupMenuItem(
                      value: _FogCardAction.edit,
                      enabled: StoredBody.editable(
                        widget.item.fogContent ?? '',
                      ),
                      child: Text(l10n.edit),
                    ),
                    PopupMenuItem(
                      value: _FogCardAction.delete,
                      child: Text(
                        l10n.delete,
                        style: TextStyle(color: context.appColors.danger),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
          if (hasBody)
            FogTaskBody(
              cardReader: true,
              storedBody: body,
              fog: widget.item,
              expectedRevision: widget.expectedRevision,
              onTapTag: (tag) => _openTag(context, tag),
              onTapLink: (title) => openDropReference(context, ref, title),
            ),
          if (widget.item.fogTags.isNotEmpty) ...[
            const SizedBox(height: AppSpace.md),
            Wrap(
              spacing: AppSpace.sm,
              runSpacing: AppSpace.xs,
              children: [
                for (final tag in widget.item.fogTags)
                  TimelineTagChip(
                    tag: tag,
                    onPressed: () => _openTag(context, tag),
                  ),
              ],
            ),
          ],
          if (widget.item.fogImageAttachmentIds.any(isHostedFogImagePath)) ...[
            if (hasBody || widget.item.fogTags.isNotEmpty)
              const SizedBox(height: AppSpace.md),
            HostedFogImageGallery(
              paths: [
                for (final id in widget.item.fogImageAttachmentIds)
                  if (isHostedFogImagePath(id)) id,
              ],
            ),
          ],
        ],
      ),
    );
  }
}
