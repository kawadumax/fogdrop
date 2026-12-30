import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../providers/drop_activity_provider.dart';
import '../../providers/drops_provider.dart';
import '../../repositories/drop_activity_repository.dart';
import '../../theme/design_tokens.dart';
import '../pages/drop_editor_page.dart';
import 'card_copy.dart';
import 'timeline_card.dart';

class DropActivitySettings extends ConsumerStatefulWidget {
  const DropActivitySettings({super.key});

  @override
  ConsumerState<DropActivitySettings> createState() =>
      _DropActivitySettingsState();
}

class _DropActivitySettingsState extends ConsumerState<DropActivitySettings> {
  bool _saving = false;

  Future<void> _setEnabled(bool enabled) async {
    final repository = ref.read(dropActivityRepositoryProvider);
    if (_saving || repository == null) return;
    final l10n = AppLocalizations.of(context)!;
    setState(() => _saving = true);
    try {
      await repository.configure(enabled);
      if (mounted) ref.invalidate(dropActivityEnabledProvider);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.dropActivitySaveFailed)));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(dropActivityRepositoryProvider) == null)
      return const SizedBox.shrink();
    final status = ref.watch(dropActivityEnabledProvider);
    final enabled = status.asData?.value;
    final l10n = AppLocalizations.of(context)!;
    if (status.hasError) {
      return ListTile(
        leading: const Icon(Icons.history),
        title: Text(l10n.dropActivityTitle),
        subtitle: Text(l10n.dropActivityLoadFailed),
        trailing: IconButton(
          tooltip: MaterialLocalizations.of(
            context,
          ).refreshIndicatorSemanticLabel,
          icon: const Icon(Icons.refresh),
          onPressed: () => ref.invalidate(dropActivityEnabledProvider),
        ),
      );
    }
    return SwitchListTile.adaptive(
      key: const ValueKey('official-plugin-drop-activity'),
      secondary: const Icon(Icons.history),
      title: Text(l10n.dropActivityTitle),
      subtitle: Text(l10n.dropActivityDescription),
      value: enabled ?? false,
      onChanged: _saving || enabled == null ? null : _setEnabled,
    );
  }
}

class DropActivityCard extends ConsumerWidget {
  const DropActivityCard({super.key, required this.entry});

  final DropActivityEntry entry;

  Future<void> _open(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context)!;
    try {
      final drop = await ref
          .read(dropsProvider.notifier)
          .getDropById(entry.dropId);
      if (!context.mounted) return;
      if (drop != null) {
        await Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => DropEditorPage(existingDrop: drop)),
        );
        return;
      }
    } catch (_) {
      // A deleted note or a request failure should never open a blank editor.
    }
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.dropActivityOpenFailed)));
    }
  }

  /// Copies the Drop itself, not the card's line about it.
  Future<void> _copy(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context)!;
    try {
      final drop = await ref
          .read(dropsProvider.notifier)
          .getDropById(entry.dropId);
      if (!context.mounted) return;
      if (drop != null) {
        await copyCardText(context, dropCardText(drop));
        return;
      }
    } catch (_) {
      // A deleted note or a request failure is reported below.
    }
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.dropActivityCopyFailed)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final isDaily = entry.dailyDate != null;
    final label = switch ((isDaily, entry.created)) {
      (true, true) => l10n.dropActivityDailyCreated(entry.dailyDate!),
      (true, false) => l10n.dropActivityDailyUpdated(entry.dailyDate!),
      (false, true) => l10n.dropActivityCreated(entry.title ?? l10n.newDrop),
      (false, false) => l10n.dropActivityUpdated(entry.title ?? l10n.newDrop),
    };
    final colors = context.appColors;
    return TimelineCard(
      onTap: () => _open(context, ref),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TimelineCardHeader(
            time: entry.occurredAt,
            icon: entry.created
                ? Icons.add_circle_outline
                : Icons.edit_document,
            label: entry.created
                ? l10n.timelineDropCreated
                : l10n.timelineDropUpdated,
            trailing: [
              TimelineCardMenuButton<bool>(
                tooltip: MaterialLocalizations.of(context).showMenuTooltip,
                onSelected: (_) => _copy(context, ref),
                itemBuilder: (_) => [
                  PopupMenuItem<bool>(
                    value: true,
                    child: Text(l10n.cardCopyText),
                  ),
                ],
              ),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.body.copyWith(color: colors.text),
                ),
              ),
              Icon(Icons.chevron_right, color: colors.textSecondary),
            ],
          ),
        ],
      ),
    );
  }
}
