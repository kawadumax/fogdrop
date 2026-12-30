import 'package:flutter/material.dart';

import '../../editor/managed_todo.dart';

String managedTodoLabel(BuildContext context, ManagedTodoStatus status) {
  if (Localizations.localeOf(context).languageCode == 'ja') {
    return switch (status) {
      ManagedTodoStatus.todo => '未着手',
      ManagedTodoStatus.doing => '進行中',
      ManagedTodoStatus.done => '完了',
      ManagedTodoStatus.cancelled => '中止',
    };
  }
  return switch (status) {
    ManagedTodoStatus.todo => 'To do',
    ManagedTodoStatus.doing => 'In progress',
    ManagedTodoStatus.done => 'Done',
    ManagedTodoStatus.cancelled => 'Cancelled',
  };
}

class ManagedTodoBadge extends StatelessWidget {
  const ManagedTodoBadge(
    this.status, {
    super.key,
    this.onChange,
    this.showMenuIndicator = false,
  });

  final ManagedTodoStatus status;
  final ValueChanged<ManagedTodoStatus>? onChange;
  final bool showMenuIndicator;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = theme.colorScheme;
    final label = managedTodoLabel(context, status);
    final active = status == ManagedTodoStatus.doing;
    final chip = DecoratedBox(
      decoration: BoxDecoration(
        color: active ? c.primaryContainer : c.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                color: active ? c.onPrimaryContainer : c.onSurfaceVariant,
              ),
            ),
            if (onChange != null || showMenuIndicator)
              Icon(Icons.arrow_drop_down, size: 16, color: c.onSurfaceVariant),
          ],
        ),
      ),
    );
    if (onChange == null) return chip;
    return PopupMenuButton<ManagedTodoStatus>(
      tooltip: label,
      padding: EdgeInsets.zero,
      initialValue: status,
      onSelected: (next) {
        if (next != status) onChange!(next);
      },
      itemBuilder: (context) => [
        for (final next in ManagedTodoStatus.values)
          PopupMenuItem(
            value: next,
            child: Text(managedTodoLabel(context, next)),
          ),
      ],
      child: chip,
    );
  }
}

Future<ManagedTodoStatus?> showManagedTaskMenu(
  BuildContext context,
  ManagedTodoStatus status,
  Offset anchor,
) {
  final box = Overlay.of(context).context.findRenderObject()! as RenderBox;
  final point = box.globalToLocal(anchor);
  return showMenu<ManagedTodoStatus>(
    context: context,
    position: RelativeRect.fromRect(
      point & const Size(1, 1),
      Offset.zero & box.size,
    ),
    initialValue: status,
    items: [
      for (final value in ManagedTodoStatus.values)
        PopupMenuItem(
          value: value,
          child: Text(managedTodoLabel(context, value)),
        ),
    ],
  );
}
