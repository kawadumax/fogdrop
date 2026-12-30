import 'package:fogdrop/editor/stored_body.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fogdrop/models/drop_data.dart';
import 'package:fogdrop/ui/pages/drop_editor_page.dart';
import 'package:intl/intl.dart';

class SidebarDropList extends ConsumerWidget {
  final String title;
  final List<DropData> drops;
  final IconData icon;

  const SidebarDropList({
    super.key,
    required this.title,
    required this.drops,
    required this.icon,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (drops.isEmpty) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
          child: Row(
            children: [
              Icon(icon, size: 16, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Text(
                title,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        ...drops.map((drop) => _SidebarDropItem(drop: drop)),
        const SizedBox(height: 8),
      ],
    );
  }
}

class _SidebarDropItem extends ConsumerWidget {
  final DropData drop;

  const _SidebarDropItem({required this.drop});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final preview = StoredBody.text(drop.content);
    final displayedTitle = drop.title?.isNotEmpty == true
        ? drop.title!
        : (preview.length > 20
              ? '${preview.substring(0, 20)}...'
              : preview.isEmpty
              ? 'Untitled'
              : preview);

    final dateStr = DateFormat(
      'MM/dd',
    ).format(DateTime.fromMillisecondsSinceEpoch(drop.updatedAt.toInt()));

    return InkWell(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => DropEditorPage(existingDrop: drop)),
        );
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                displayedTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              dateStr,
              style: TextStyle(
                fontSize: 11,
                color: theme.colorScheme.onSurfaceVariant.withAlpha(150),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
