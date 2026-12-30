import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../providers/official_plugin_settings.dart';
import 'daily_note_actions.dart';

enum _DateAction { jump, note }

/// Select a date once, then decide where to go without accidentally
/// creating a Daily Note from a Timeline jump.
class TimelineCalendarButton extends ConsumerStatefulWidget {
  const TimelineCalendarButton({
    super.key,
    required this.onJump,
    this.sidebar = false,
  });

  final ValueChanged<DateTime> onJump;
  final bool sidebar;

  @override
  ConsumerState<TimelineCalendarButton> createState() =>
      _TimelineCalendarButtonState();
}

class _TimelineCalendarButtonState
    extends ConsumerState<TimelineCalendarButton> {
  bool _busy = false;

  Future<void> _chooseDate() async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context)!;
    final hasDailyNotes = ref.read(dailyNotesEnabledProvider);
    final now = DateUtils.dateOnly(DateTime.now());
    setState(() => _busy = true);
    try {
      final date = await showDatePicker(
        context: context,
        helpText: l10n.timelineCalendar,
        initialDate: now,
        firstDate: hasDailyNotes ? DateTime(now.year - 100) : DateTime(2000),
        lastDate: hasDailyNotes ? DateTime(now.year + 10, 12, 31) : now,
      );
      if (!mounted || date == null) return;
      final canJump = !date.isAfter(now);
      if (!hasDailyNotes || !ref.read(dailyNotesEnabledProvider)) {
        if (canJump) widget.onJump(date);
        return;
      }

      final title = MaterialLocalizations.of(context).formatFullDate(date);
      List<Widget> choices(BuildContext modalContext) => [
        if (canJump)
          ListTile(
            leading: const Icon(Icons.timeline),
            title: Text(l10n.timelineCalendarJump),
            onTap: () => Navigator.pop(modalContext, _DateAction.jump),
          ),
        ListTile(
          leading: const Icon(Icons.article_outlined),
          title: Text(l10n.timelineCalendarNote),
          onTap: () => Navigator.pop(modalContext, _DateAction.note),
        ),
      ];

      final action = widget.sidebar
          ? await showDialog<_DateAction>(
              context: context,
              builder: (modalContext) => SimpleDialog(
                title: Text(title),
                children: choices(modalContext),
              ),
            )
          : await showModalBottomSheet<_DateAction>(
              context: context,
              showDragHandle: true,
              builder: (modalContext) => SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ListTile(
                      title: Text(title),
                      titleTextStyle: Theme.of(context).textTheme.titleMedium,
                    ),
                    ...choices(modalContext),
                  ],
                ),
              ),
            );
      if (!mounted) return;
      if (action == _DateAction.jump) {
        widget.onJump(date);
      } else if (action == _DateAction.note &&
          ref.read(dailyNotesEnabledProvider)) {
        await openDailyNote(context, ref, date);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final enabled = ref.watch(dailyNotesEnabledProvider);
    final label = enabled ? l10n.timelineCalendar : l10n.jumpToDate;
    if (!widget.sidebar) {
      return IconButton(
        tooltip: label,
        icon: const Icon(Icons.calendar_month),
        onPressed: _busy ? null : _chooseDate,
      );
    }
    final colors = Theme.of(context).colorScheme;
    return ElevatedButton.icon(
      onPressed: _busy ? null : _chooseDate,
      icon: const Icon(Icons.calendar_month),
      label: Text(label),
      style: ElevatedButton.styleFrom(
        foregroundColor: colors.primary,
        backgroundColor: colors.primaryContainer.withAlpha(50),
        minimumSize: const Size.fromHeight(40),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(color: colors.primary.withAlpha(50)),
        ),
      ),
    );
  }
}
