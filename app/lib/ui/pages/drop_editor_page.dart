import 'dart:async';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:fogdrop/theme/design_tokens.dart';

import 'package:fogdrop/repositories/drop_draft_store.dart';
import 'package:fogdrop/repositories/fog_api_exception.dart';
import 'package:fogdrop/editor/fog_draft_controller.dart';
import 'package:fogdrop/editor/stored_body.dart';
import 'package:fogdrop/ui/components/drop_aliases_dialog.dart';
import 'package:fogdrop/ui/components/drop_delete_dialog.dart';
import 'package:fogdrop/ui/components/drop_rename_flow.dart';
import 'package:fogdrop/ui/components/drop_sync_feedback.dart';
import 'package:fogdrop/editor/fogdrop_editor.dart';
import 'package:fogdrop/editor/fog_markdown_style.dart';
import 'package:fogdrop/editor/drop_names.dart';
import 'package:fogdrop/editor/fog_references.dart';
import 'package:fogdrop/ui/pages/fog_reference_results_page.dart';
import 'package:flutter/material.dart';
import '../../plugins/daily_note_date.dart';
import '../../providers/official_plugin_settings.dart';
import '../components/daily_note_stream.dart';
import '../components/daily_note_actions.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fogdrop/providers/drops_provider.dart';
import 'package:fogdrop/models/drop_data.dart';
import 'package:fogdrop/ui/layouts/responsive_layout.dart';
import 'package:fogdrop/ui/components/drop_context_pane.dart';
import 'package:fogdrop/ui/components/timeline_card.dart' show TimelineTagChip;
import 'package:fogdrop/l10n/app_localizations.dart';

class DropEditorPage extends ConsumerStatefulWidget {
  final DropData? existingDrop;
  final String? initialTitle;

  /// A new Drop opened from a tapped `#tag` (#163): titled with the tag,
  /// its Stream shows that tag, and on a phone it opens on the Stream tab.
  /// The body starts empty: a Drop's title is its tag (#181).
  final String? initialTag;

  /// Whether a phone opens on the Stream tab. By default a Drop opened
  /// from a tag does; a `[[link]]` opens on the body (#194).
  final bool? startOnStream;

  /// The day of a Daily Note that is not saved yet (#190). Opening it only
  /// shows the day's Stream beside an empty note: the note is created on
  /// its first save with something written, never by opening it.
  final DateTime? dailyNoteDate;

  const DropEditorPage({
    super.key,
    this.existingDrop,
    this.initialTitle,
    this.initialTag,
    this.startOnStream,
    this.dailyNoteDate,
  });

  @override
  ConsumerState<DropEditorPage> createState() => _DropEditorPageState();
}

class _DropEditorPageState extends ConsumerState<DropEditorPage>
    with SingleTickerProviderStateMixin {
  late TextEditingController _titleController;
  late final FogDraftController _body;
  bool get _legacy =>
      widget.existingDrop != null &&
      !StoredBody.editable(widget.existingDrop!.content);
  bool _isSaving = false;
  DropData? _saveBasis;
  DropDraftStore? _draftStore;
  late final String _draftKey;
  late final String _openingTitle;
  late final String _openingBody;
  String? _draftVersion;
  DropDraft? _lastDraft;
  bool _loadingDraft = true;
  bool _draftUnavailable = false;
  bool _draftIsStale = false;
  bool _restoredDraft = false;
  bool _resettingDraft = false;
  int _editorGeneration = 0;

  /// The phone layout's Note / Stream tabs.
  late final TabController _tabs;

  /// The date key of the unsaved Daily Note this screen opened, if any.
  String? get _newDailyKey {
    final day = widget.dailyNoteDate;
    return widget.existingDrop == null && day != null
        ? dailyNoteDateKey(day)
        : null;
  }

  String? get _newTag {
    final tag = widget.initialTag?.trim() ?? '';
    return widget.existingDrop == null && tag.isNotEmpty ? tag : null;
  }

  /// What the Stream beside the Drop matches by tag: the Drop's title,
  /// since a Drop's title is its tag (#181), and the tags in its body.
  List<String> get _streamTags {
    final drop = widget.existingDrop;
    if (drop == null) return [?_newTag];
    // A name a tag can't spell (with spaces, say) is found through
    // `[[name]]` and the mentions instead. Aliases are names too (#181).
    bool asTag(String name) =>
        name.isNotEmpty &&
        FogReferences.values('#$name', FogReferenceKind.tag).contains(name);
    final names = [drop.title?.trim() ?? '', ..._aliases.value];
    return {...names.where(asTag), ...drop.tags}.toList();
  }

  Future<void> _openTag(String tag) async {
    final opened = await openTagReference(
      context,
      ref,
      tag,
      fromDropId: widget.existingDrop?.id,
      fromTitle: _titleController.text,
    );
    // The tag is this Drop's own: its Stream already shows the tag.
    if (!opened && mounted) _tabs.animateTo(1);
  }

  /// Whether Save would write anything new: the save button is muted while
  /// it is false. It stays pressable either way.
  final ValueNotifier<bool> _changed = ValueNotifier(false);

  /// The stored Drop's other names (#181), shown under the title.
  late final ValueNotifier<List<String>> _aliases = ValueNotifier(
    widget.existingDrop?.aliases ?? const [],
  );

  void _updateChanged() {
    _changed.value =
        _draftIsStale ||
        _createdAtOverride != null ||
        (widget.existingDrop == null &&
            _newDailyKey == null &&
            _titleController.text.trim().isNotEmpty) ||
        _titleController.text != _openingTitle ||
        (!_legacy && _body.storedBody() != _openingBody);
  }

  @override
  void initState() {
    super.initState();
    _saveBasis = widget.existingDrop;
    _titleController = TextEditingController(
      text: widget.existingDrop == null
          ? widget.initialTitle ?? _newDailyKey ?? ''
          : widget.existingDrop!.title ?? '',
    );

    final content = widget.existingDrop?.content ?? '';
    _body = FogDraftController();
    if (widget.existingDrop != null) _body.load(content, articles: false);
    _tabs = TabController(
      length: 2,
      vsync: this,
      initialIndex: (widget.startOnStream ?? _newTag != null) ? 1 : 0,
    );
    _openingTitle = _titleController.text;
    // Drafts keep the stored form, so a document stays a document.
    _openingBody = _body.storedBody();
    final notifier = ref.read(dropsProvider.notifier);
    _draftKey = DropDraftStore.key(
      remote: notifier.isRemote,
      dropId: widget.existingDrop?.id,
      initialTitle:
          widget.initialTitle ??
          (_newDailyKey == null ? null : 'date:$_newDailyKey'),
    );
    if (widget.existingDrop case final drop?) {
      _draftVersion = notifier.draftVersion(drop);
    }
    unawaited(_loadDraft());
  }

  Future<void> _loadDraft() async {
    try {
      final store = await DropDraftStore.open();
      if (!mounted) return;
      _draftStore = store;
      final draft = store.read(_draftKey);
      if (draft != null) {
        _lastDraft = draft;
        _restoredDraft = true;
        _draftIsStale = draft.baseVersion != _draftVersion;
        _draftVersion = draft.baseVersion;
        _titleController.text = draft.title;
        if (!_legacy) _body.load(_draftBody(draft.body), articles: false);
        _createdAtOverride = draft.createdAt;
      }
    } catch (_) {
      _draftUnavailable = true;
    } finally {
      if (mounted) {
        _titleController.addListener(_rememberDraft);
        _body.addListener(_rememberDraft);
        _updateChanged();
        setState(() => _loadingDraft = false);
      }
    }
  }

  // Drafts saved before Drops were stored as documents hold bare Markdown.
  static String _draftBody(String body) =>
      StoredBody.editable(body) ? body : StoredBody.encode(body);

  void _rememberDraft() {
    if (_resettingDraft) return;
    _updateChanged();
    final draft = (
      title: _titleController.text,
      body: _body.storedBody(),
      baseVersion: _draftVersion,
      createdAt: _createdAtOverride,
    );
    if (draft == _lastDraft) return;
    final hasEdits =
        _draftIsStale ||
        draft.title != _openingTitle ||
        draft.body != _openingBody ||
        draft.createdAt != null;
    final store = _draftStore;
    if (store == null || (!hasEdits && _lastDraft == null)) return;
    _lastDraft = hasEdits ? draft : null;
    // Issue the write immediately, so closing/reloading the web tab does not
    // have to wait for a debounce. Selection-only changes are deduplicated.
    unawaited(
      (hasEdits ? store.write(_draftKey, draft) : store.clear(_draftKey)).then(
        (_) {
          if (mounted && _draftUnavailable) {
            setState(() => _draftUnavailable = false);
          }
        },
        onError: (Object error) {
          if (mounted && !_draftUnavailable) {
            setState(() => _draftUnavailable = true);
          }
        },
      ),
    );
  }

  Future<void> _discardDraft() async {
    if (_isSaving) return;
    final l10n = AppLocalizations.of(context)!;
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.dropDraftDiscard),
        content: Text(l10n.dropDraftDiscardBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.dropDraftDiscard),
          ),
        ],
      ),
    );
    if (!mounted || discard != true) return;
    setState(() => _isSaving = true);
    try {
      await _draftStore?.clear(_draftKey);
      if (!mounted) return;
      _resettingDraft = true;
      _titleController.text = _openingTitle;
      _body.load(_openingBody, articles: false);
      _createdAtOverride = null;
      _draftVersion = _saveBasis == null
          ? null
          : ref.read(dropsProvider.notifier).draftVersion(_saveBasis!);
      _lastDraft = null;
      _draftIsStale = false;
      _restoredDraft = false;
      _editorGeneration++;
      _draftUnavailable = false;
      _resettingDraft = false;
      _updateChanged();
    } catch (_) {
      _draftUnavailable = true;
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<bool> _confirmStaleDraft() async {
    final l10n = AppLocalizations.of(context)!;
    final saved = _saveBasis!;
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(l10n.dropDraftConflictTitle),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l10n.dropDraftConflictBody),
                  const SizedBox(height: 12),
                  SelectableText(
                    [?saved.title, StoredBody.text(saved.content)].join('\n\n'),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(l10n.dropDraftSaveAnyway),
              ),
            ],
          ),
        ) ??
        false;
  }

  @override
  void dispose() {
    _tabs.dispose();
    _titleController.dispose();
    _body.dispose();
    _changed.dispose();
    _aliases.dispose();
    super.dispose();
  }

  int? _createdAtOverride;

  Future<void> _showEditTimeDialog(BuildContext context, DropData drop) async {
    final date = DateTime.fromMillisecondsSinceEpoch(
      _createdAtOverride ?? drop.createdAt.toInt(),
    );
    DateTime selectedDate = date;
    TimeOfDay selectedTime = TimeOfDay.fromDateTime(date);

    final l10n = AppLocalizations.of(context)!;

    await showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setStateDialog) {
            return AlertDialog(
              title: Text(l10n.changeTime),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.access_time, size: 20),
                      const SizedBox(width: 8),
                      TextButton(
                        onPressed: () async {
                          final newDate = await showDatePicker(
                            context: context,
                            initialDate: selectedDate,
                            firstDate: DateTime(2000),
                            lastDate: DateTime(2100),
                          );
                          if (newDate != null && context.mounted) {
                            final newTime = await showTimePicker(
                              context: context,
                              initialTime: selectedTime,
                            );
                            if (newTime != null) {
                              setStateDialog(() {
                                selectedDate = newDate;
                                selectedTime = newTime;
                              });
                            }
                          }
                        },
                        child: Text(
                          '${selectedDate.year}/${selectedDate.month}/${selectedDate.day} ${selectedTime.hour}:${selectedTime.minute.toString().padLeft(2, '0')}',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(l10n.cancel),
                ),
                TextButton(
                  onPressed: () {
                    final finalDate = DateTime(
                      selectedDate.year,
                      selectedDate.month,
                      selectedDate.day,
                      selectedTime.hour,
                      selectedTime.minute,
                    );
                    setState(() {
                      _createdAtOverride = finalDate.millisecondsSinceEpoch;
                    });
                    _rememberDraft();
                    Navigator.pop(ctx);
                  },
                  child: Text(l10n.confirm),
                ),
              ],
            );
          },
        );
      },
    );
  }

  List<DropData> _otherDropsWithTitle(String title) => [
    for (final drop
        in ref.read(dropsProvider).asData?.value ?? const <DropData>[])
      if (drop.id != widget.existingDrop?.id && dropHasName(drop, title)) drop,
  ];

  void _showDuplicateTitle(String title) {
    final l10n = AppLocalizations.of(context)!;
    final matches = _otherDropsWithTitle(title);
    final existing = matches.length == 1 ? matches.single : null;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(l10n.duplicateDropTitle),
        action: existing == null
            ? null
            : SnackBarAction(
                label: l10n.openExistingDrop,
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => DropEditorPage(existingDrop: existing),
                    ),
                  );
                },
              ),
      ),
    );
  }

  Future<void> _handleSave() async {
    if (_isSaving || _loadingDraft) return;
    // A stored Drop with nothing new has nothing to save (#187).
    if (widget.existingDrop != null && !_changed.value) return;
    final title = _titleController.text.trim();
    final content = _legacy ? widget.existingDrop!.content : _body.storedBody();
    final dailyKey = _newDailyKey;
    // An unsaved Daily Note saved blank stays unsaved: a note is made only
    // once something is written in it (#190).
    if (dailyKey != null &&
        StoredBody.emptyIfBlank(_body.text).isEmpty &&
        _titleController.text == _openingTitle) {
      return;
    }

    if (widget.existingDrop == null && dailyKey == null && title.isEmpty) {
      final l10n = AppLocalizations.of(context)!;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.titleRequired)));
      return;
    }

    // A Drop's title is its name (#181): case and a leading `#` do not
    // make a new one, and another Drop's alias is taken too. A name this
    // Drop already has is always allowed.
    if (title.isNotEmpty &&
        !(_saveBasis != null && dropHasName(_saveBasis!, title)) &&
        _otherDropsWithTitle(title).isNotEmpty) {
      _showDuplicateTitle(title);
      return;
    }
    if (_draftIsStale && !await _confirmStaleDraft()) return;
    if (!mounted || _isSaving) return;
    setState(() => _isSaving = true);
    final pending = _lastDraft;

    // A new title renames the Drop (#181): references to the old name are
    // rewritten if the person says so, and the old name stays as an alias
    // for those that aren't.
    final basis = _saveBasis;
    DropRenamePlan? rename;
    var rewrite = false;
    List<String>? aliases;
    if (basis != null && isDropRename(ref, basis, title)) {
      final plan = await planDropRename(ref, basis, title);
      if (!mounted) return;
      if (plan.count > 0) {
        final choice = await askDropRename(context, plan);
        if (!mounted) return;
        if (choice == null) {
          setState(() => _isSaving = false);
          return;
        }
        rewrite = choice == DropRenameChoice.rewrite;
      }
      rename = plan;
      aliases = renamedAliases(
        basis,
        title,
        keepOld: rewrite ? !plan.complete : plan.count > 0 || !plan.complete,
      );
    }

    final tags = _legacy
        ? widget.existingDrop!.tags
        : StoredBody.tags(_body.text);
    final notifier = ref.read(dropsProvider.notifier);

    try {
      if (widget.existingDrop != null) {
        await notifier.editDropFromSnapshot(
          _saveBasis!,
          content,
          title: title.isEmpty ? null : title,
          tags: tags,
          createdAt: _createdAtOverride,
          aliases: aliases,
        );
      } else if (dailyKey != null) {
        await notifier.saveNewDailyNote(
          dailyKey,
          content,
          title: title.isEmpty ? null : title,
          tags: tags,
        );
      } else {
        await notifier.addDrop(
          content,
          title: title.isEmpty ? null : title,
          tags: tags,
        );
      }
      // Never remove the recovery copy on a failed server write.
      if (pending != null && pending == _lastDraft) {
        try {
          await _draftStore?.clear(_draftKey);
          _lastDraft = null;
        } catch (_) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  AppLocalizations.of(context)!.dropDraftCleanupFailed,
                ),
              ),
            );
          }
        }
      }
      if (rename != null && mounted) {
        final messenger = ScaffoldMessenger.of(context);
        final l10n = AppLocalizations.of(context)!;
        final message = (await _finishRename(rename, rewrite: rewrite))(l10n);
        if (message.isNotEmpty) {
          messenger.showSnackBar(SnackBar(content: Text(message)));
        }
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        if (e is FogApiException && e.code == 'duplicate_drop_title') {
          _showDuplicateTitle(title);
        } else if (e is FogApiException &&
            e.code == 'daily_note_written' &&
            dailyKey != null) {
          _showDailyNoteWritten(dailyKey);
        } else {
          showDropSyncError(context, e);
        }
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
      }
    }
  }

  /// After the renamed Drop is saved: rewrites the references if asked,
  /// and keeps the old name as an alias for any that failed (#181).
  /// Returns what to tell the person.
  Future<String Function(AppLocalizations)> _finishRename(
    DropRenamePlan plan, {
    required bool rewrite,
  }) async {
    final drops = ref.read(dropsProvider.notifier);
    var failed = 0;
    if (rewrite) {
      failed = await rewriteDropReferences(ref, plan);
      final saved = storedDrop(ref, _saveBasis!.id);
      if (failed > 0 && saved != null && !dropHasName(saved, plan.oldName)) {
        try {
          await drops.setAliasesFromSnapshot(saved, [
            ...?saved.aliases,
            plan.oldName,
          ]);
        } on Object {
          // The rename itself is saved; the alias can be added by hand.
        }
      }
    }
    final saved = storedDrop(ref, _saveBasis!.id);
    final keptOld = saved != null && dropHasName(saved, plan.oldName);
    final rewritten = rewrite ? plan.count - failed : 0;
    return (l10n) => [
      if (rewritten > 0) l10n.dropRenameRewritten(rewritten),
      if (failed > 0) l10n.dropRenameSomeFailed(failed),
      if (keptOld) l10n.dropRenameAliasKept(plan.oldName),
    ].join(' ');
  }

  /// Another device wrote this day's note while this screen had it unsaved.
  /// The draft stays here; the written note opens on request.
  void _showDailyNoteWritten(String dailyKey) {
    final l10n = AppLocalizations.of(context)!;
    final written = ref.read(dropsProvider.notifier).dailyNoteFor(dailyKey);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(l10n.dailyNoteWrittenElsewhere),
        action: written == null
            ? null
            : SnackBarAction(
                label: l10n.dailyNoteOpenWritten,
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => DropEditorPage(existingDrop: written),
                    ),
                  );
                },
              ),
      ),
    );
  }

  /// Edits the stored Drop's aliases in a dialog and saves them at once,
  /// like the bookmark: the note's unsaved text stays as it is (#181).
  Future<void> _editAliases() async {
    final basis = _saveBasis;
    if (_isSaving || _loadingDraft || basis == null) return;
    final aliases = await showDialog<List<String>>(
      context: context,
      builder: (_) =>
          DropAliasesDialog(title: basis.title ?? '', aliases: _aliases.value),
    );
    if (aliases == null || !mounted || _isSaving) return;
    setState(() => _isSaving = true);
    try {
      final saved = await ref
          .read(dropsProvider.notifier)
          .setAliasesFromSnapshot(basis, aliases);
      if (mounted && saved != null) {
        _saveBasis = saved;
        _aliases.value = saved.aliases ?? const [];
        _draftVersion = ref.read(dropsProvider.notifier).draftVersion(saved);
        _rememberDraft();
      }
    } catch (error) {
      if (mounted) {
        if (error is FogApiException && error.code == 'reserved_drop_name') {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(AppLocalizations.of(context)!.reservedDropName),
            ),
          );
        } else if (error is FogApiException &&
            (error.code == 'duplicate_drop_title' ||
                error.code == 'invalid_aliases')) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(AppLocalizations.of(context)!.dropAliasTaken),
            ),
          );
        } else {
          showDropSyncError(context, error);
        }
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _changeBookmark() async {
    final basis = _saveBasis;
    if (_isSaving || _loadingDraft || _draftIsStale || basis == null) return;
    setState(() => _isSaving = true);
    try {
      final saved = await ref
          .read(dropsProvider.notifier)
          .toggleBookmarkFromSnapshot(basis);
      if (mounted && saved != null) {
        _saveBasis = saved;
        _draftVersion = ref.read(dropsProvider.notifier).draftVersion(saved);
        _rememberDraft();
      }
    } catch (error) {
      if (mounted) showDropSyncError(context, error);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  /// Deletes the Drop this screen opened, after the same confirmation as
  /// the Drop list, then leaves the screen. Only a saved Drop has the menu.
  Future<void> _handleDelete() async {
    final basis = _saveBasis;
    if (_isSaving || _loadingDraft || basis == null) return;
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await confirmDropDelete(
      context,
      message: l10n.deleteDropConfirmContent,
    );
    if (!confirmed || !mounted || _isSaving) return;
    setState(() => _isSaving = true);
    try {
      await ref.read(dropsProvider.notifier).removeDropFromSnapshot(basis);
    } catch (error) {
      if (mounted) {
        setState(() => _isSaving = false);
        showDropSyncError(context, error);
      }
      return;
    }
    // The recovery copy belongs to a Drop that is gone now.
    _resettingDraft = true;
    try {
      await _draftStore?.clear(_draftKey);
    } catch (_) {
      // A leftover copy only shows up if this Drop is opened again.
    }
    if (mounted) Navigator.pop(context, true);
  }

  DateTime? _dailyDate() {
    final snapshot = widget.existingDrop;
    if (snapshot == null) {
      final day = widget.dailyNoteDate;
      return day == null ? null : DateTime(day.year, day.month, day.day);
    }
    final day = ref.read(dropsProvider.notifier).dailyDateOf(snapshot);
    return day == null ? null : parseDailyNoteDateKey(day);
  }

  /// The Stream beside the Drop on a phone, behind the Stream tab.
  Widget _mobileStream(DateTime? dailyDate) => dailyDate != null
      ? DailyNoteStream(day: dailyDate, showHeading: false)
      : DropContextPane(
          instanceId: 'drop-stream-${identityHashCode(this)}',
          initialQuery: widget.existingDrop?.title ?? widget.initialTitle,
          tags: _streamTags,
          aliases: _aliases.value,
          dropId: widget.existingDrop?.id,
          showHeading: false,
        );

  @override
  Widget build(BuildContext context) {
    final dropsAsync = ref.watch(dropsProvider);
    final dailyDate = ref.watch(dailyNotesEnabledProvider)
        ? _dailyDate()
        : null;
    final l10n = AppLocalizations.of(context)!;
    final drop = widget.existingDrop != null
        ? (dropsAsync.value
                  ?.where((d) => d.id == widget.existingDrop!.id)
                  .firstOrNull ??
              widget.existingDrop)
        : null;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.existingDrop != null
              ? l10n.editDrop
              : _newDailyKey != null
              ? l10n.dailyNoteRowTitle
              : l10n.newDrop,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        actions: [
          if (dailyDate != null || (drop?.title?.trim().isNotEmpty ?? false))
            IconButton(
              icon: const Icon(Icons.link),
              tooltip: l10n.fogBacklinks,
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => FogReferenceResultsPage(
                    value: dailyDate != null
                        ? 'date:${dailyNoteDateKey(dailyDate)}'
                        : drop!.title!.trim(),
                  ),
                ),
              ),
            ),
          if (drop != null)
            IconButton(
              icon: const Icon(Icons.access_time),
              tooltip: '時間・場所を変更',
              onPressed: _isSaving || _loadingDraft
                  ? null
                  : () {
                      _showEditTimeDialog(context, drop);
                    },
            ),
          if (drop != null)
            IconButton(
              icon: Icon(
                drop.isBookmarked ? Icons.bookmark : Icons.bookmark_outline,
              ),
              color: drop.isBookmarked
                  ? Theme.of(context).colorScheme.primary
                  : null,
              tooltip: drop.isBookmarked
                  ? l10n.removeBookmark
                  : l10n.addBookmark,
              onPressed: _isSaving || _loadingDraft || _draftIsStale
                  ? null
                  : _changeBookmark,
            ),
          IconButton(
            icon: const Icon(Icons.text_snippet_outlined),
            tooltip: 'Markdownでエクスポート',
            onPressed: () {
              final title = _titleController.text.trim();
              final md = title.isEmpty
                  ? _body.text
                  : '# $title\n\n${_body.text}';
              showDialog(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('Markdown Export'),
                  content: SingleChildScrollView(
                    child: SelectableText(md, style: AppText.code),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Close'),
                    ),
                  ],
                ),
              );
            },
          ),
          if (drop != null)
            PopupMenuButton<String>(
              key: const ValueKey('drop-editor-menu'),
              enabled: !_isSaving && !_loadingDraft,
              onSelected: (value) {
                if (value == 'delete') _handleDelete();
                if (value == 'aliases') _editAliases();
              },
              itemBuilder: (context) => [
                if (ref.read(dropsProvider.notifier).supportsAliases)
                  PopupMenuItem(
                    key: const ValueKey('drop-editor-aliases'),
                    value: 'aliases',
                    child: Text(l10n.dropAliases),
                  ),
                PopupMenuItem(
                  key: const ValueKey('drop-editor-delete'),
                  value: 'delete',
                  child: Text(
                    l10n.delete,
                    style: TextStyle(color: context.appColors.danger),
                  ),
                ),
              ],
            ),
        ],
      ),
      body: _loadingDraft
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                if (_draftUnavailable || _restoredDraft)
                  Material(
                    color: Theme.of(context).colorScheme.surfaceContainerHigh,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 8,
                        horizontal: 16,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              _draftUnavailable
                                  ? l10n.dropDraftUnavailable
                                  : _draftIsStale
                                  ? l10n.dropDraftStale
                                  : l10n.dropDraftRestored,
                            ),
                          ),
                          if (_restoredDraft)
                            IconButton(
                              onPressed: _isSaving ? null : _discardDraft,
                              icon: const Icon(Icons.delete_outline),
                              tooltip: l10n.dropDraftDiscard,
                            ),
                        ],
                      ),
                    ),
                  ),
                Expanded(
                  child: ResponsiveLayout(
                    key: ValueKey(_editorGeneration),
                    mobileBody: _MobileTabs(
                      controller: _tabs,
                      // A sideways swipe would fight the editor's own
                      // selection drags while the keyboard is up.
                      swipe: MediaQuery.viewInsetsOf(context).bottom == 0,
                      header: _DropHeader(
                        titleController: _titleController,
                        body: _body,
                        readOnly: _legacy,
                        editable: !_isSaving,
                        tags: widget.existingDrop?.tags ?? [],
                        aliases: _aliases,
                        onTapTag: _openTag,
                      ),
                      note: _EditorPane(
                        titleController: _titleController,
                        body: _body,
                        readOnly: _legacy,
                        tags: widget.existingDrop?.tags ?? [],
                        onSave: _isSaving ? null : _handleSave,
                        changed: _changed,
                        saved: widget.existingDrop != null,
                        onTapTag: _openTag,
                        showHeader: false,
                      ),
                      stream: _mobileStream(dailyDate),
                    ),
                    tabletBody: _TwoPaneLayout(
                      dailyDate: dailyDate,
                      titleController: _titleController,
                      body: _body,
                      readOnly: _legacy,
                      tags: widget.existingDrop?.tags ?? [],
                      streamTags: _streamTags,
                      aliases: _aliases,
                      onTapTag: _openTag,
                      onSave: _isSaving ? null : _handleSave,
                      changed: _changed,
                      saved: widget.existingDrop != null,
                      initialQuery:
                          widget.existingDrop?.title ?? widget.initialTitle,
                      dropId: widget.existingDrop?.id,
                    ),
                    desktopBody: _TwoPaneLayout(
                      dailyDate: dailyDate,
                      titleController: _titleController,
                      body: _body,
                      readOnly: _legacy,
                      tags: widget.existingDrop?.tags ?? [],
                      streamTags: _streamTags,
                      aliases: _aliases,
                      onTapTag: _openTag,
                      onSave: _isSaving ? null : _handleSave,
                      changed: _changed,
                      saved: widget.existingDrop != null,
                      initialQuery:
                          widget.existingDrop?.title ?? widget.initialTitle,
                      dropId: widget.existingDrop?.id,
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

class _TwoPaneLayout extends StatelessWidget {
  final TextEditingController titleController;
  final TextEditingController body;
  final bool readOnly;
  final VoidCallback? onSave;
  final String? initialQuery;
  final DateTime? dailyDate;
  final List<String> tags;
  final List<String> streamTags;
  final ValueListenable<List<String>> aliases;
  final ValueChanged<String> onTapTag;
  final String? dropId;
  final ValueListenable<bool> changed;
  final bool saved;

  const _TwoPaneLayout({
    required this.titleController,
    required this.body,
    required this.readOnly,
    required this.tags,
    required this.streamTags,
    required this.aliases,
    required this.onTapTag,
    required this.changed,
    required this.saved,
    this.onSave,
    this.initialQuery,
    this.dailyDate,
    this.dropId,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          flex: 3,
          child: _EditorPane(
            titleController: titleController,
            body: body,
            readOnly: readOnly,
            tags: tags,
            aliases: aliases,
            onSave: onSave,
            changed: changed,
            saved: saved,
            onTapTag: onTapTag,
          ),
        ),
        const VerticalDivider(width: 1, thickness: 1),
        Expanded(
          flex: 2,
          child: dailyDate != null
              ? DailyNoteStream(day: dailyDate!)
              : DropContextPane(
                  instanceId: 'block-editor',
                  initialQuery: initialQuery,
                  tags: streamTags,
                  aliases: aliases.value,
                  dropId: dropId,
                ),
        ),
      ],
    );
  }
}

/// How far the note sits from the pane's sides.
double _dropBodyInset(bool mobile) => mobile ? 16.0 : 20.0;

class _EditorPane extends ConsumerWidget {
  final TextEditingController titleController;
  final TextEditingController body;
  final bool readOnly;
  final VoidCallback? onSave;
  final List<String> tags;
  final ValueListenable<List<String>>? aliases;
  final ValueListenable<bool> changed;

  /// Whether the Drop is already stored, so Save writes changes to it.
  final bool saved;

  /// A tag badge under the title was tapped.
  final ValueChanged<String> onTapTag;

  /// Whether the title and tags lead the note. On a phone they sit above
  /// the Note / Stream tabs instead, shared by both (#163).
  final bool showHeader;

  const _EditorPane({
    required this.titleController,
    required this.body,
    required this.readOnly,
    required this.tags,
    required this.changed,
    required this.saved,
    required this.onTapTag,
    this.aliases,
    this.onSave,
    this.showHeader = true,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mobile = MediaQuery.sizeOf(context).width < dropMobileBreakpoint;
    final bodyInset = _dropBodyInset(mobile);

    final textInset = bodyInset + dropBodyContentPadding.left;
    final appColors = context.appColors;

    return FogdropEditor(
      dailyNoteActions: ref.watch(dailyNotesEnabledProvider)
          ? DailyNoteEditorActions(pickDate: () => pickDailyNoteDate(context))
          : null,
      controller: body,
      dropBody: true,
      asSliver: true,
      onOpenLink: (title) => openDropReference(context, ref, title),
      readOnly: readOnly,
      enabled: onSave != null,
      dropDock: (document, actions) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: CustomScrollView(
              key: const PageStorageKey('drop-note-scroll'),
              primary: false,
              slivers: [
                if (showHeader) ...[
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      textInset,
                      AppSpace.md,
                      textInset,
                      AppSpace.xs,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: _DropHeader(
                        titleController: titleController,
                        body: body,
                        readOnly: readOnly,
                        editable: onSave != null,
                        tags: tags,
                        aliases: aliases,
                        onTapTag: onTapTag,
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        textInset,
                        AppSpace.xs,
                        textInset,
                        0,
                      ),
                      child: Divider(height: 1, color: appColors.divider),
                    ),
                  ),
                ] else
                  const SliverToBoxAdapter(
                    child: SizedBox(height: AppSpace.sm),
                  ),
                // No frame: the whole pane is the note, as on mobile.
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: bodyInset),
                  sliver: document,
                ),
              ],
            ),
          ),
          // The editor footer belongs to the app layout, not to the IME. The
          // surrounding Scaffold resizes it alongside the note viewport.
          Material(
            key: const ValueKey('drop-editor-dock'),
            color: appColors.page,
            child: SafeArea(
              top: false,
              minimum: const EdgeInsets.fromLTRB(
                AppSpace.sm,
                0,
                AppSpace.sm,
                AppSpace.xs,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Divider(height: 1, color: appColors.divider),
                  const SizedBox(height: AppSpace.xxs),
                  Row(
                    children: [
                      Expanded(child: actions),
                      const SizedBox(width: AppSpace.xs),
                      ValueListenableBuilder<bool>(
                        valueListenable: changed,
                        builder: (context, changed, _) => _SaveButton(
                          onPressed: onSave,
                          changed: changed,
                          saved: saved,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The Drop's title and the tags written in its body. A badge opens the
/// tag's Drop (#163); a tag in the body is only for editing.
class _DropHeader extends StatelessWidget {
  final TextEditingController titleController;
  final TextEditingController body;
  final bool readOnly;
  final bool editable;
  final List<String> tags;
  final ValueChanged<String> onTapTag;

  /// The Drop's other names (#181), shown small under the title when it
  /// has any. They are edited from the menu.
  final ValueListenable<List<String>>? aliases;

  const _DropHeader({
    required this.titleController,
    required this.body,
    required this.readOnly,
    required this.editable,
    required this.tags,
    required this.onTapTag,
    this.aliases,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final mobile = MediaQuery.sizeOf(context).width < dropMobileBreakpoint;
    final locale = Localizations.maybeLocaleOf(context);
    final appColors = context.appColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: titleController,
          readOnly: !editable,
          style: appDocumentLocaleStyle(
            // The Drop's own heading keeps its size and
            // weight from #13 (no token fits yet).
            TextStyle(fontSize: mobile ? 28 : 32, fontWeight: FontWeight.bold),
            locale,
          ),
          decoration: InputDecoration(
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
            hintText: l10n.dropTitlePlaceholder,
            border: InputBorder.none,
            hintStyle: appDocumentLocaleStyle(
              TextStyle(color: appColors.textDisabled),
              locale,
            ),
          ),
        ),
        if (aliases != null)
          ValueListenableBuilder(
            valueListenable: aliases!,
            builder: (context, names, _) => names.isEmpty
                ? const SizedBox.shrink()
                // No label, so it doesn't read as tags (#181); a screen
                // reader still hears what the names are.
                : Text(
                    l10n.dropAliasesLine(names.join(l10n.dropAliasSeparator)),
                    key: const ValueKey('drop-editor-alias-line'),
                    semanticsLabel: l10n.dropAliasesSpoken(
                      names.join(l10n.dropAliasSeparator),
                    ),
                    style: AppText.caption.copyWith(
                      color: appColors.textSecondary,
                    ),
                  ),
          ),
        // Tags written so far, saved or not. A badge opens the
        // tag's Drop (#163); a tag in the body is only for
        // editing.
        ListenableBuilder(
          listenable: body,
          builder: (context, _) {
            final current = readOnly ? tags : StoredBody.tags(body.text);
            if (current.isEmpty) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(top: AppSpace.xs),
              child: Wrap(
                spacing: AppSpace.xs,
                runSpacing: AppSpace.xs,
                children: [
                  for (final tag in current)
                    TimelineTagChip(tag: tag, onPressed: () => onTapTag(tag)),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

/// Says what Save would do (#187). A new Drop reads "Save". A stored Drop
/// reads "Saved" and cannot be pressed until something changes, then
/// "Save changes". Strong while there is something new to save, muted
/// (tonal) otherwise. A spinner replaces the label while saving.
class _SaveButton extends StatelessWidget {
  const _SaveButton({
    required this.onPressed,
    required this.changed,
    required this.saved,
  });

  /// Null while a save is running.
  final VoidCallback? onPressed;
  final bool changed;
  final bool saved;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final style = FilledButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
      textStyle: AppText.body.copyWith(fontWeight: AppWeight.medium),
    );
    if (saved && !changed && onPressed != null) {
      return FilledButton.tonal(
        key: const ValueKey('drop-save-saved'),
        onPressed: null,
        style: style,
        child: Text(l10n.dropSaved),
      );
    }
    final child = onPressed == null
        ? SizedBox.square(
            dimension: AppSpace.lg,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: changed
                  ? Theme.of(context).colorScheme.onPrimary
                  : Theme.of(context).colorScheme.onSecondaryContainer,
            ),
          )
        : Text(saved ? l10n.saveDropChanges : l10n.saveDrop);
    return changed
        ? FilledButton(
            key: const ValueKey('drop-save-changed'),
            onPressed: onPressed,
            style: style,
            child: child,
          )
        : FilledButton.tonal(
            key: const ValueKey('drop-save-unchanged'),
            onPressed: onPressed,
            style: style,
            child: child,
          );
  }
}

/// The phone layout: the title and tags on top, as the topic, and under
/// them the note (long text) and its Stream (short Fogs) as two tabs,
/// switched by the tab bar or a sideways swipe (#163). Both tabs stay
/// alive, so switching keeps the editor, its scroll and the Stream as they
/// were. The header stays put while either tab scrolls.
class _MobileTabs extends StatelessWidget {
  final TabController controller;
  final bool swipe;
  final Widget header;
  final Widget note;
  final Widget stream;

  const _MobileTabs({
    required this.controller,
    required this.swipe,
    required this.header,
    required this.note,
    required this.stream,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final inset = _dropBodyInset(true) + dropBodyContentPadding.left;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(inset, AppSpace.md, inset, 0),
          child: header,
        ),
        TabBar(
          controller: controller,
          tabs: [
            Tab(text: l10n.dropTabNote),
            const Tab(text: dropStreamTitle),
          ],
        ),
        Expanded(
          child: TabBarView(
            controller: controller,
            physics: swipe ? null : const NeverScrollableScrollPhysics(),
            children: [
              _KeepAlive(child: note),
              _KeepAlive(child: stream),
            ],
          ),
        ),
      ],
    );
  }
}

class _KeepAlive extends StatefulWidget {
  final Widget child;

  const _KeepAlive({required this.child});

  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
