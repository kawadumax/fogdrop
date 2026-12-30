import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../editor/stored_body.dart';
import '../../l10n/app_localizations.dart';
import '../../plugins/daily_note_date.dart';
import 'package:fogdrop/models/drop_data.dart';
import '../../theme/design_tokens.dart';
import 'daily_note_actions.dart';
import 'timeline_card.dart';
import 'timeline_card_time.dart';

/// How many lines of a past day's note its Timeline row shows.
const dailyNoteRowPreviewLines = 2;

/// A day's Daily Note in the Timeline (#190): the last item of that day,
/// just above the next day's date line. Today always has one, to write the
/// note; a past day has one only when its note has something written.
class DailyNoteEntry {
  DailyNoteEntry({required DateTime day, this.note, this.fogCount = 0})
    : day = DateTime(day.year, day.month, day.day);

  /// The day, at local midnight.
  final DateTime day;

  /// The saved note, or null when the day has none yet (today only).
  final DropData? note;

  /// How many Fogs the Timeline has loaded for the day (shown for today).
  final int fogCount;

  String get dateKey => dailyNoteDateKey(day);

  /// Where it sorts among the day's items: after all of them.
  DateTime get at => DateTime(
    day.year,
    day.month,
    day.day + 1,
  ).subtract(const Duration(milliseconds: 1));
}

/// The first lines of a note's text, without list, heading and task marks,
/// for a short preview.
String dailyNotePreview(String storedBody) {
  final lines = <String>[];
  for (final raw in StoredBody.text(storedBody).split('\n')) {
    final line = raw
        .trim()
        .replaceFirst(RegExp(r'^#{1,6}\s+'), '')
        .replaceFirst(RegExp(r'^>\s?'), '')
        .replaceFirst(RegExp(r'^(?:[-*+]|\d+[.)])\s+'), '')
        .replaceFirst(RegExp(r'^\[[ xX]\]\s+'), '')
        .replaceFirst(RegExp(r'^(?:TODO|DOING|DONE|CANCELLED)\s+'), '')
        .trim();
    if (line.isEmpty || RegExp(r'^(?:-{3,}|\*{3,}|_{3,})$').hasMatch(line)) {
      continue;
    }
    lines.add(line);
    if (lines.length == dailyNoteRowPreviewLines) break;
  }
  return lines.join('\n');
}

class DailyNoteRow extends ConsumerWidget {
  const DailyNoteRow({super.key, required this.entry, required this.today});

  final DailyNoteEntry entry;

  /// Whether [entry] is today's row.
  final bool today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.appColors;
    void open() => openDailyNote(context, ref, entry.day);
    final note = entry.note;
    final preview = note == null ? '' : dailyNotePreview(note.content);
    if (preview.isEmpty) {
      // Nothing written yet: one quiet line to start today's note.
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
            child: Material(
              type: MaterialType.transparency,
              shape: RoundedRectangleBorder(
                borderRadius: AppRadius.cardAll,
                side: BorderSide(color: colors.border),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: ValueKey('daily-note-write-${entry.dateKey}'),
                onTap: open,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: timelineCardHeaderHeight,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpace.lg,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.edit_note,
                          size: timelineCardSourceIconSize,
                          color: colors.link,
                        ),
                        const SizedBox(width: AppSpace.xs),
                        Expanded(
                          child: Text(
                            l10n.dailyNoteWriteToday,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.body.copyWith(color: colors.link),
                          ),
                        ),
                        if (today) ...[
                          const SizedBox(width: AppSpace.sm),
                          Text(
                            l10n.dailyNoteTodayFogCount(entry.fogCount),
                            style: AppText.caption.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    return TimelineCard(
      key: ValueKey('daily-note-card-${entry.dateKey}'),
      onTap: open,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TimelineCardHeader(
            icon: Icons.event_note_outlined,
            label: l10n.dailyNoteRowTitle,
          ),
          Text(
            preview,
            maxLines: dailyNoteRowPreviewLines,
            overflow: TextOverflow.ellipsis,
            style: AppText.body.copyWith(color: colors.text),
          ),
        ],
      ),
    );
  }
}
