import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../editor/drop_names.dart';
import '../../l10n/app_localizations.dart';
import '../../plugins/daily_note_date.dart';
import '../../providers/drops_provider.dart';
import '../../providers/official_plugin_settings.dart';
import 'package:fogdrop/models/drop_data.dart';
import '../../theme/design_tokens.dart';
import '../pages/drop_editor_page.dart';

/// Opens the Daily Note for [date]. A day without a saved note opens as an
/// unsaved note beside that day's Stream: opening never creates a note, and
/// one left blank is never made (#190). The first save creates it.
Future<void> openDailyNote(
  BuildContext context,
  WidgetRef ref,
  DateTime date,
) async {
  final key = dailyNoteDateKey(date);
  try {
    await ref.read(dropsProvider.future);
  } catch (_) {
    // Without the list, open it unsaved: its first save still finds a note
    // another device made for the day instead of making a second one.
  }
  if (!context.mounted) return;
  final saved = ref.read(dropsProvider.notifier).dailyNoteFor(key);
  await Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => saved != null
          ? DropEditorPage(existingDrop: saved)
          : DropEditorPage(
              dailyNoteDate: DateTime(date.year, date.month, date.day),
            ),
    ),
  );
}

Future<DateTime?> pickDailyNoteDate(BuildContext context) {
  final now = DateTime.now();
  return showDatePicker(
    context: context,
    initialDate: now,
    firstDate: DateTime(now.year - 100),
    lastDate: DateTime(now.year + 10, 12, 31),
  );
}

class DailyNoteActions extends ConsumerStatefulWidget {
  const DailyNoteActions({super.key, this.label = false, this.showDate = true});

  /// The desktop sidebar's labelled "Today's note" button, alone.
  final bool label;
  final bool showDate;

  @override
  ConsumerState<DailyNoteActions> createState() => _DailyNoteActionsState();
}

class _DailyNoteActionsState extends ConsumerState<DailyNoteActions> {
  bool _busy = false;

  Future<void> _open({required bool chooseDate}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final date = chooseDate
          ? await pickDailyNoteDate(context)
          : DateTime.now();
      if (date == null || !mounted || !ref.read(dailyNotesEnabledProvider)) {
        return;
      }
      await openDailyNote(context, ref, date);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(dailyNotesEnabledProvider)) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context)!;
    if (widget.label) {
      // The desktop sidebar's second create button (#189): a step weaker
      // than "New Drop" above it (tonal fill, a little shorter), the same
      // width and corners, so it reads as a button before hover or focus.
      return Padding(
        padding: const EdgeInsets.only(bottom: AppSpace.sm),
        child: FilledButton.tonalIcon(
          key: const ValueKey('sidebar-daily-note'),
          onPressed: _busy ? null : () => _open(chooseDate: false),
          label: Text(l10n.dailyNoteToday),
          icon: const Icon(Icons.today_outlined),
          style: FilledButton.styleFrom(
            // Exactly this tall on every platform: desktop's compact
            // density would otherwise take 8 off, and a phone's tap
            // target would pad it back up.
            visualDensity: VisualDensity.standard,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            minimumSize: const Size.fromHeight(
              AppSidebar.secondaryActionHeight,
            ),
            shape: const RoundedRectangleBorder(
              borderRadius: AppRadius.sidebarActionAll,
            ),
          ),
        ),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: l10n.dailyNoteToday,
          icon: const Icon(Icons.today_outlined),
          onPressed: _busy ? null : () => _open(chooseDate: false),
        ),
        if (widget.showDate)
          IconButton(
            tooltip: l10n.dailyNoteChooseDate,
            icon: const Icon(Icons.event_note_outlined),
            onPressed: _busy ? null : () => _open(chooseDate: true),
          ),
      ],
    );
  }
}

Future<void> openDropReference(
  BuildContext context,
  WidgetRef ref,
  String title,
) async {
  final date = title.startsWith('date:')
      ? parseDailyNoteDateKey(title.substring(5))
      : null;
  if (date != null) {
    if (ref.read(dailyNotesEnabledProvider)) {
      await openDailyNote(context, ref, date);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.dailyNoteLinkDisabled),
        ),
      );
    }
    return;
  }
  // `[[name]]` and `#name` stand for the same Drop (#181). A link to a Drop
  // not written yet still opens on its body, unlike a tag (#194); its
  // Stream matches the name as a tag does.
  final existing = dropNamed(ref.read(dropsProvider).value ?? const [], title);
  await Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => existing != null
          ? DropEditorPage(initialTitle: title, existingDrop: existing)
          : DropEditorPage(
              initialTitle: title.trim(),
              initialTag: title.trim(),
              startOnStream: false,
            ),
    ),
  );
}

/// The Drop that `#tag` stands for: the one titled with the tag, by the
/// shared name rule (#181).
DropData? dropForTag(Iterable<DropData> drops, String tag) =>
    dropNamed(drops, tag);

/// Opens what a tapped `#tag` stands for (#163): the Drop titled with it, or
/// a new Drop titled with it that opens on its Stream.
///
/// Returns false, opening nothing, when that Drop is the one already open:
/// [fromDropId] is its id, [fromTitle] the title it has on screen.
Future<bool> openTagReference(
  BuildContext context,
  WidgetRef ref,
  String tag, {
  String? fromDropId,
  String? fromTitle,
}) async {
  final name = tag.trim();
  if (name.isEmpty) return false;
  final existing = dropForTag(ref.read(dropsProvider).value ?? const [], name);
  if (existing != null && existing.id == fromDropId) return false;
  if (fromTitle != null && sameDropName(fromTitle, name)) return false;
  await Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => existing != null
          ? DropEditorPage(existingDrop: existing)
          : DropEditorPage(initialTitle: name, initialTag: name),
    ),
  );
  return true;
}
