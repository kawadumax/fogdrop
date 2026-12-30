import 'package:flutter/material.dart';
import 'package:fogdrop/ui/components/drop_glyph.dart';
import 'package:fogdrop/ui/components/water_motion.dart';
import '../../editor/drop_names.dart';
import '../components/daily_note_actions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fogdrop/editor/stored_body.dart';
import 'package:fogdrop/editor/fog_excerpt.dart';
import 'package:fogdrop/theme/design_tokens.dart';
import 'package:fogdrop/providers/drops_provider.dart';
import 'package:fogdrop/models/drop_data.dart';
import 'package:fogdrop/ui/components/drop_sync_feedback.dart';
import 'package:fogdrop/ui/components/drop_delete_dialog.dart';
import 'package:fogdrop/ui/components/timeline_card.dart'
    show fogTimelineCardGap;
import 'package:fogdrop/ui/pages/drop_editor_page.dart';
import 'package:intl/intl.dart';
import 'package:fogdrop/l10n/app_localizations.dart';

class AllDropsPage extends ConsumerStatefulWidget {
  const AllDropsPage({super.key, this.autofocusSearch = false});

  final bool autofocusSearch;

  @override
  ConsumerState<AllDropsPage> createState() => _AllDropsPageState();
}

class _AllDropsPageState extends ConsumerState<AllDropsPage> {
  final Set<String> _selectedIds = {};
  final FocusNode _searchFocus = FocusNode();
  String _searchQuery = '';
  bool _showBookmarkedOnly = false;
  _DropOrder _sortOrder = _DropOrder.created;
  bool _selecting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ref.read(dropsProvider.notifier).isRemote) _refresh();
    });
  }

  @override
  void dispose() {
    _searchFocus.dispose();
    super.dispose();
  }

  Future<void> _createWithTitle(String title) async {
    _searchFocus.unfocus();
    final result = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => DropEditorPage(initialTitle: title)),
    );
    if (result == true &&
        mounted &&
        ref.read(dropsProvider.notifier).isRemote) {
      await _refresh();
    }
  }

  Future<void> _refresh() async {
    try {
      await ref.read(dropsProvider.notifier).refreshDrops();
    } catch (error) {
      if (mounted) showDropSyncError(context, error);
    }
  }

  Future<bool> _removeSnapshot(DropData snapshot) async {
    try {
      await ref.read(dropsProvider.notifier).removeDropFromSnapshot(snapshot);
      return true;
    } catch (error) {
      if (mounted) showDropSyncError(context, error);
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final dropsAsync = ref.watch(dropsProvider);
    final isRemote = ref.read(dropsProvider.notifier).isRemote;
    final l10n = AppLocalizations.of(context)!;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          l10n.allDrops,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        actions: [
          const DailyNoteActions(),
          if (isRemote)
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: l10n.refreshDrops,
              onPressed: _refresh,
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _searchFocus.requestFocus,
        tooltip: l10n.newDrop,
        child: const Icon(Icons.add),
      ),
      body: dropsAsync.when(
        loading: () => const Center(child: WaterLoader()),
        error: (_, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Text(l10n.dropSyncFailed, textAlign: TextAlign.center),
          ),
        ),
        data: (drops) => _library(drops),
      ),
    );
  }

  Widget _library(List<DropData> drops) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final l10n = AppLocalizations.of(context)!;
    final title = _searchQuery.trim();
    final query = title.toLowerCase();
    final exactMatches = title.isEmpty
        ? const <DropData>[]
        : drops.where((drop) => dropHasName(drop, title)).toList();
    final exact = exactMatches.length == 1 ? exactMatches.single : null;
    final visible = drops.where((drop) {
      if (_showBookmarkedOnly && !drop.isBookmarked) return false;
      if (query.isEmpty) return true;
      return (drop.title?.toLowerCase().contains(query) ?? false) ||
          StoredBody.text(drop.content).toLowerCase().contains(query);
    }).toList();
    visible.sort(
      (a, b) => switch (_sortOrder) {
        _DropOrder.created => b.createdAt.compareTo(a.createdAt),
        _DropOrder.updated => b.updatedAt.compareTo(a.updatedAt),
        _DropOrder.title => (a.title ?? '').compareTo(b.title ?? ''),
      },
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final gutter = constraints.maxWidth < 480 ? 12.0 : 24.0;
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: Column(
              key: const ValueKey('drop-library'),
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: const ValueKey('drop-search-or-create'),
                          focusNode: _searchFocus,
                          autofocus: widget.autofocusSearch,
                          decoration: InputDecoration(
                            hintText: l10n.dropSearchOrCreate,
                            prefixIcon: const Icon(Icons.search, size: 20),
                            filled: true,
                            fillColor: colors.surfaceContainerLow,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide.none,
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              vertical: 10,
                            ),
                          ),
                          onChanged: (value) =>
                              setState(() => _searchQuery = value),
                        ),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        key: const ValueKey('drop-filter-bookmark'),
                        tooltip: l10n.bookmarkedDrops,
                        isSelected: _showBookmarkedOnly,
                        selectedIcon: Icon(
                          Icons.bookmark,
                          color: colors.primary,
                        ),
                        icon: const Icon(Icons.bookmark_border),
                        onPressed: () => setState(
                          () => _showBookmarkedOnly = !_showBookmarkedOnly,
                        ),
                      ),
                      PopupMenuButton<_DropOrder>(
                        tooltip: l10n.dropListSort,
                        icon: const Icon(Icons.sort),
                        onSelected: (value) =>
                            setState(() => _sortOrder = value),
                        itemBuilder: (_) => [
                          for (final order in _DropOrder.values)
                            CheckedPopupMenuItem(
                              key: ValueKey('drop-sort-${order.name}'),
                              value: order,
                              checked: _sortOrder == order,
                              child: Text(switch (order) {
                                _DropOrder.created => l10n.createdNewest,
                                _DropOrder.updated => l10n.updatedNewest,
                                _DropOrder.title => l10n.titleAZ,
                              }),
                            ),
                        ],
                      ),
                      IconButton(
                        key: const ValueKey('drop-select-mode'),
                        tooltip: _selecting ? l10n.cancel : l10n.dropListSelect,
                        icon: Icon(_selecting ? Icons.close : Icons.checklist),
                        onPressed: () => setState(() {
                          _selecting = !_selecting;
                          if (!_selecting) _selectedIds.clear();
                        }),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(gutter + 4, 0, gutter + 4, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _selecting
                              ? l10n.dropListSelectedCount(_selectedIds.length)
                              : l10n.dropListCount(visible.length),
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                      if (_selecting)
                        TextButton.icon(
                          onPressed: _selectedIds.isEmpty
                              ? null
                              : () => _deleteSelection(drops),
                          icon: Icon(
                            Icons.delete_outline,
                            color: _selectedIds.isEmpty ? null : colors.error,
                          ),
                          label: Text(l10n.delete),
                        ),
                    ],
                  ),
                ),
                if (!_selecting &&
                    title.isNotEmpty &&
                    (exact != null || exactMatches.isEmpty))
                  Padding(
                    padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 8),
                    child: SizedBox(
                      width: double.infinity,
                      child: TextButton.icon(
                        key: ValueKey(
                          exact == null
                              ? 'drop-create-from-search'
                              : 'drop-open-exact-match',
                        ),
                        onPressed: exact == null
                            ? () => _createWithTitle(title)
                            : () {
                                _searchFocus.unfocus();
                                _open(exact);
                              },
                        icon: exact == null
                            ? const Icon(Icons.add)
                            : const DropGlyph(filled: false),
                        label: Text(
                          exact == null
                              ? l10n.createDropWithTitle(title)
                              : l10n.openExistingDrop,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ),
                Expanded(
                  child: visible.isEmpty
                      ? Center(
                          child: SingleChildScrollView(
                            padding: EdgeInsets.all(gutter + 8),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (drops.isEmpty)
                                  DropGlyph(
                                    filled: false,
                                    size: 36,
                                    color: colors.onSurfaceVariant,
                                  )
                                else
                                  Icon(
                                    Icons.search_off,
                                    size: 36,
                                    color: colors.onSurfaceVariant,
                                  ),
                                const SizedBox(height: 12),
                                Text(
                                  drops.isEmpty
                                      ? l10n.dropListEmpty
                                      : l10n.dropListNoResults,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 96),
                          itemCount: visible.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: fogTimelineCardGap),
                          itemBuilder: (_, index) {
                            final drop = visible[index];
                            return _DropListCard(
                              key: ValueKey('drop-card-${drop.id}'),
                              drop: drop,
                              selecting: _selecting,
                              selected: _selectedIds.contains(drop.id),
                              showUpdated: _sortOrder == _DropOrder.updated,
                              onTap: () => _selecting
                                  ? _toggleSelection(drop.id)
                                  : _open(drop),
                              onLongPress: _selecting
                                  ? null
                                  : () => _toggleSelection(drop.id),
                              onEdit: () => _open(drop),
                              onDelete: () => _confirmDelete([drop]),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _toggleSelection(String id) => setState(() {
    _selecting = true;
    if (!_selectedIds.add(id)) _selectedIds.remove(id);
  });

  Future<void> _open(DropData drop) => Navigator.push<void>(
    context,
    MaterialPageRoute(builder: (_) => DropEditorPage(existingDrop: drop)),
  );

  Future<void> _deleteSelection(List<DropData> all) => _confirmDelete(
    all.where((drop) => _selectedIds.contains(drop.id)).toList(),
  );

  Future<void> _confirmDelete(List<DropData> selected) async {
    if (selected.isEmpty) return;
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await confirmDropDelete(
      context,
      // One Drop reads as it does on its own screen (#193).
      message: selected.length == 1
          ? l10n.deleteDropConfirmContent
          : l10n.deleteConfirmContent(selected.length),
    );
    if (!confirmed || !mounted) return;
    for (final snapshot in selected) {
      final deleted = await _removeSnapshot(snapshot);
      if (!mounted) return;
      if (deleted) setState(() => _selectedIds.remove(snapshot.id));
    }
  }
}

enum _DropOrder { created, updated, title }

class _DropListCard extends StatelessWidget {
  const _DropListCard({
    super.key,
    required this.drop,
    required this.selecting,
    required this.selected,
    required this.showUpdated,
    required this.onTap,
    required this.onLongPress,
    required this.onEdit,
    required this.onDelete,
  });

  final DropData drop;
  final bool selecting;
  final bool selected;
  final bool showUpdated;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final VoidCallback onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final title = drop.title?.trim() ?? '';
    final appColors = context.appColors;
    // The same box and text as a Timeline card (#102): card fill, outline,
    // corner and inside padding come from the tokens.
    final excerptStyle = AppText.body.copyWith(color: appColors.textSecondary);
    final titleStyle = AppText.content.copyWith(
      fontWeight: AppWeight.medium,
      color: appColors.text,
    );
    // Read-only excerpt from the stored document, with no Markdown syntax
    // shown (#126). Bodies that aren't a readable document keep the old text.
    final InlineSpan titleSpan;
    final List<InlineSpan> excerptSpans;
    final String displayTitle;
    final excerptLines = FogExcerpt.lines(drop.content);
    if (excerptLines != null) {
      var rest = excerptLines;
      final first = rest.firstOrNull;
      if (title.isNotEmpty) {
        displayTitle = title;
        titleSpan = TextSpan(text: title);
        if (first != null && first.plainText.trim() == title) {
          rest = rest.skip(1).toList();
        }
      } else if (first != null) {
        displayTitle = first.plainText.trim();
        titleSpan = FogExcerpt.span(
          first,
          style: titleStyle,
          colors: appColors,
        );
        rest = rest.skip(1).toList();
      } else {
        displayTitle = l10n.untitled;
        titleSpan = TextSpan(text: displayTitle);
      }
      excerptSpans = [
        for (final (i, line) in rest.indexed) ...[
          if (i > 0) TextSpan(text: ' ', style: excerptStyle),
          FogExcerpt.span(line, style: excerptStyle, colors: appColors),
        ],
      ];
    } else {
      final lines = StoredBody.text(drop.content)
          .split('\n')
          .map((line) => line.trim().replaceFirst(RegExp(r'^#{1,6} +'), ''))
          .where((line) => line.isNotEmpty)
          .take(FogExcerpt.maxLines)
          .toList();
      displayTitle = title.isNotEmpty
          ? title
          : lines.firstOrNull ?? l10n.untitled;
      titleSpan = TextSpan(text: displayTitle);
      final excerpt =
          (lines.firstOrNull == displayTitle ? lines.skip(1) : lines).join(' ');
      excerptSpans = [if (excerpt.isNotEmpty) TextSpan(text: excerpt)];
    }
    final created = DateTime.fromMillisecondsSinceEpoch(drop.createdAt.toInt());
    final updated = DateTime.fromMillisecondsSinceEpoch(drop.updatedAt.toInt());
    final dateFormat = DateFormat.yMMMd(l10n.localeName);
    final fullFormat = DateFormat.yMMMd(l10n.localeName).add_jm();
    final date = showUpdated ? updated : created;
    final shape = RoundedRectangleBorder(
      borderRadius: AppRadius.cardAll,
      side: BorderSide(color: selected ? appColors.link : appColors.border),
    );

    return Material(
      color: selected ? appColors.tagBackground : appColors.card,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (selecting)
            Checkbox(
              value: selected,
              onChanged: (_) => onTap(),
              semanticLabel: displayTitle,
            ),
          Expanded(
            child: InkWell(
              onTap: onTap,
              onLongPress: onLongPress,
              child: Padding(
                padding: EdgeInsetsDirectional.fromSTEB(
                  selecting ? 0 : AppSpace.lg,
                  AppSpace.md,
                  0,
                  AppSpace.md,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (drop.isBookmarked)
                          Padding(
                            padding: const EdgeInsetsDirectional.only(
                              end: AppSpace.xs,
                            ),
                            child: Icon(
                              Icons.bookmark,
                              size: AppText.caption.fontSize,
                              color: appColors.link,
                              semanticLabel: l10n.bookmarkedDrops,
                            ),
                          ),
                        Expanded(
                          child: Text.rich(
                            titleSpan,
                            style: titleStyle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    if (excerptSpans.isNotEmpty) ...[
                      const SizedBox(height: AppSpace.xs),
                      Text.rich(
                        TextSpan(children: excerptSpans),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: excerptStyle,
                      ),
                    ],
                    const SizedBox(height: AppSpace.sm),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: AppSpace.sm,
                      runSpacing: AppSpace.xs,
                      children: [
                        Tooltip(
                          message:
                              '${l10n.created}: ${fullFormat.format(created)}\n${l10n.updated}: ${fullFormat.format(updated)}',
                          child: Text(
                            dateFormat.format(date),
                            style: AppText.caption.copyWith(
                              color: appColors.textSecondary,
                            ),
                          ),
                        ),
                        for (final tag in drop.tags.take(2))
                          _DropListTag(
                            label: tag.startsWith('#') ? tag : '#$tag',
                          ),
                        if (drop.tags.length > 2)
                          _DropListTag(label: '+${drop.tags.length - 2}'),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (!selecting)
            PopupMenuButton<String>(
              onSelected: (value) =>
                  value == 'edit' ? onEdit() : onDelete?.call(),
              itemBuilder: (_) => [
                PopupMenuItem(value: 'edit', child: Text(l10n.edit)),
                if (onDelete != null)
                  PopupMenuItem(
                    value: 'delete',
                    child: Text(
                      l10n.delete,
                      style: TextStyle(color: appColors.danger),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _DropListTag extends StatelessWidget {
  const _DropListTag({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    // Drawn like a Timeline tag chip: caption text on the tag fill.
    final colors = context.appColors;
    return Container(
      constraints: const BoxConstraints(maxWidth: 144),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.sm,
        vertical: AppSpace.xxs,
      ),
      decoration: ShapeDecoration(
        color: colors.tagBackground,
        shape: AppRadius.pill,
      ),
      child: Text(
        label,
        overflow: TextOverflow.ellipsis,
        maxLines: 1,
        style: AppText.caption.copyWith(color: colors.tagText),
      ),
    );
  }
}
