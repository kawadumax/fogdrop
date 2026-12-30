import 'dart:async';

import 'hosted_fog_images.dart';
import 'package:fogdrop/ui/components/water_motion.dart';
import 'daily_note_actions.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../editor/drop_names.dart';
import '../../providers/drop_context_provider.dart';
import '../../providers/mastodon_oauth_provider.dart';
import '../../providers/drops_provider.dart';
import '../../providers/fogs_provider.dart';
import '../../providers/search_provider.dart';
import 'card_copy.dart';
import 'fog_capture_feedback.dart';
import 'fog_task_body.dart';
import 'mastodon_source.dart';
import 'mastodon_stream.dart';
import '../../repositories/mastodon_public_repository.dart';
import 'package:fogdrop/models/drop_data.dart';
import 'package:fogdrop/models/search_result.dart';
import '../../theme/design_tokens.dart';
import '../../ui/components/advanced_filters_panel.dart';
import '../../ui/pages/drop_editor_page.dart';
import 'drop_stream_related.dart';
import 'timeline_card.dart';

const dropStreamTitle = 'Stream';

// A dated Stream query may have no text. Keep empty-query help and the
// older-Fog affordance based on the same supported date/search criteria.
bool _hasStreamQuery(WidgetRef ref, String text, {required bool hosted}) {
  final year = ref.watch(searchYearProvider);
  final month = ref.watch(searchMonthProvider);
  final day = ref.watch(searchDayOfWeekProvider);
  final place = ref.watch(searchLocationProvider);
  if (hosted && (place?.isNotEmpty ?? false)) return false;
  return text.isNotEmpty ||
      year != null ||
      month != null ||
      day != null ||
      (!hosted && (place?.isNotEmpty ?? false));
}

class StreamSearchField extends StatelessWidget {
  const StreamSearchField({super.key, this.controller, this.onChanged});

  final TextEditingController? controller;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final outline = OutlineInputBorder(
      borderRadius: AppRadius.controlAll,
      borderSide: BorderSide(color: colors.border),
    );
    return TextField(
      controller: controller,
      onChanged: onChanged,
      decoration: InputDecoration(
        hintText: captureStrings(context).dropStreamSearchHint,
        hintStyle: AppText.body.copyWith(color: colors.textSecondary),
        prefixIcon: Icon(
          Icons.search,
          size: timelineCardSourceIconSize,
          color: colors.textSecondary,
        ),
        filled: true,
        fillColor: colors.card,
        border: outline,
        enabledBorder: outline,
        focusedBorder: outline.copyWith(
          borderSide: BorderSide(color: colors.link),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpace.md,
          vertical: AppSpace.sm,
        ),
        isDense: true,
      ),
      style: AppText.body.copyWith(color: colors.text),
    );
  }
}

/// The Stream beside a Drop.
///
/// With an empty search box it shows what is related to the open Drop:
/// Drops that link to it (with the words around each link), Drops and Fogs
/// that share one of its tags, and Fogs that mention its title. Typing in
/// the box searches instead.
class DropContextPane extends ConsumerStatefulWidget {
  final String instanceId;

  /// The open Drop's title. Fogs that contain it and Drops that link to it
  /// with `[[title]]` show in the Stream.
  final String? initialQuery;

  /// The open Drop's tags. Drops and Fogs with any of them show in the Stream.
  final List<String> tags;

  /// The open Drop's other names (#181). Links and references with them
  /// count as with the title.
  final List<String> aliases;

  /// The open Drop, so it does not show as related to itself.
  final String? dropId;
  final bool showHeading;

  const DropContextPane({
    super.key,
    required this.instanceId,
    this.initialQuery,
    this.tags = const [],
    this.aliases = const [],
    this.dropId,
    this.showHeading = true,
  });

  @override
  ConsumerState<DropContextPane> createState() => _DropContextPaneState();
}

class _DropContextPaneState extends ConsumerState<DropContextPane> {
  late TextEditingController _queryController;
  Timer? _debounce;
  bool _showAdvancedFilters = false;
  bool _loadingOlder = false;
  bool _loadOlderFailed = false;

  Future<void> _loadOlder() async {
    if (_loadingOlder) return;
    setState(() {
      _loadingOlder = true;
      _loadOlderFailed = false;
    });
    try {
      await ref.read(fogsProvider.notifier).loadMore();
    } catch (_) {
      if (mounted) setState(() => _loadOlderFailed = true);
    } finally {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _queryController = TextEditingController();
    _queryController.addListener(_onQueryChanged);
  }

  void _onQueryChanged() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      ref
          .read(dropContextQueryProvider(widget.instanceId).notifier)
          .update(_queryController.text.trim());
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _queryController.removeListener(_onQueryChanged);
    _queryController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    final query = ref.watch(dropContextQueryProvider(widget.instanceId));
    ref.watch(fogsProvider);
    final fogs = ref.read(fogsProvider.notifier);
    final searching = _hasStreamQuery(
      ref,
      query,
      hosted: fogs.isRemoteTimeline,
    );
    final related = _relatedTarget(widget);
    final canLoadOlder =
        (searching || related != null) &&
        fogs.isRemoteTimeline &&
        fogs.canLoadMore;
    final l10n = captureStrings(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.lg,
            AppSpace.lg,
            AppSpace.lg,
            AppSpace.xs,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.showHeading) ...[
                Text(
                  dropStreamTitle,
                  style: AppText.caption.copyWith(
                    color: colors.textSecondary,
                    fontWeight: AppWeight.medium,
                  ),
                ),
                const SizedBox(height: AppSpace.sm),
              ],
              StreamSearchField(controller: _queryController),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Flexible(
                    child: TextButton.icon(
                      onPressed: () => setState(
                        () => _showAdvancedFilters = !_showAdvancedFilters,
                      ),
                      icon: Icon(
                        _showAdvancedFilters
                            ? Icons.expand_less
                            : Icons.expand_more,
                        size: timelineCardSourceIconSize,
                      ),
                      label: Text(
                        _showAdvancedFilters
                            ? l10n.dropStreamCloseFilters
                            : l10n.dropStreamAdvancedFilters,
                        style: AppText.caption,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      style: TextButton.styleFrom(
                        foregroundColor: colors.textSecondary,
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                  ),
                  if (!searching && related != null)
                    _StreamLayoutToggle(
                      grouped: ref.watch(dropStreamGroupedProvider),
                      onChanged: ref
                          .read(dropStreamGroupedProvider.notifier)
                          .set,
                    ),
                ],
              ),
            ],
          ),
        ),
        if (_showAdvancedFilters) const AdvancedFiltersPanel(),
        Expanded(
          child: searching || related == null
              ? _ResultsList(instanceId: widget.instanceId)
              : _RelatedList(target: related),
        ),
        if (_loadOlderFailed) Center(child: Text(l10n.fogReferenceLoadFailed)),
        if (canLoadOlder || _loadingOlder)
          Center(
            child: TextButton(
              onPressed: _loadingOlder ? null : _loadOlder,
              child: Text(l10n.fogReferenceLoadOlder),
            ),
          ),
      ],
    );
  }
}

/// Switches the related view between parts and one list, newest first.
/// The icon and tooltip name the view it switches to.
class _StreamLayoutToggle extends StatelessWidget {
  const _StreamLayoutToggle({required this.grouped, required this.onChanged});

  final bool grouped;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = captureStrings(context);
    return IconButton(
      key: const ValueKey('stream-layout-toggle'),
      tooltip: grouped ? l10n.dropStreamTimeline : l10n.dropStreamGrouped,
      onPressed: () => onChanged(!grouped),
      color: context.appColors.textSecondary,
      visualDensity: VisualDensity.compact,
      icon: Icon(
        grouped ? Icons.view_stream_outlined : Icons.view_agenda_outlined,
        size: timelineCardSourceIconSize,
      ),
    );
  }
}

typedef _RelatedTarget = ({
  String title,
  List<String> tags,
  List<String> aliases,
  String? dropId,
});

_RelatedTarget? _relatedTarget(DropContextPane pane) {
  final title = pane.initialQuery?.trim() ?? '';
  final tags = [
    for (final tag in {...pane.tags})
      if (tag.trim().isNotEmpty) tag.trim(),
  ];
  if (title.isEmpty && tags.isEmpty) return null;
  return (
    title: title,
    tags: tags,
    aliases: [
      for (final alias in pane.aliases)
        if (alias.trim().isNotEmpty) alias.trim(),
    ],
    dropId: pane.dropId,
  );
}

void _openDrop(BuildContext context, DropData drop) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DropEditorPage(existingDrop: drop),
      ),
    );

DateTime _at(int time) => DateTime.fromMillisecondsSinceEpoch(time.toInt());

/// Why an item shows in a Drop's Stream. The order is also the order of
/// the parts: an item that matches more than one shows once, in the first.
enum _Reason { link, tag, title }

/// How many items each part shows before "Show more".
const dropStreamSectionPreview = 5;

/// One item related to the open Drop, with every reason it matched.
class _Related {
  _Related.drop(DropData this.drop) : fog = null, post = null;
  _Related.fog(SearchResult this.fog) : drop = null, post = null;
  _Related.post(MastodonPost this.post) : drop = null, fog = null;

  final DropData? drop;
  final SearchResult? fog;
  final MastodonPost? post;
  List<DropLinkExcerpt>? excerpts;
  final tags = <String>[];
  bool title = false;

  bool get link => excerpts != null;

  _Reason get section => link
      ? _Reason.link
      : tags.isNotEmpty
      ? _Reason.tag
      : _Reason.title;

  List<_Reason> get reasons => [
    if (link) _Reason.link,
    if (tags.isNotEmpty) _Reason.tag,
    if (title) _Reason.title,
  ];

  DateTime get time => drop != null
      ? _at(drop!.updatedAt)
      : fog != null
      ? _at(fog!.createdAt)
      : post!.createdAt;

  String get key => drop != null
      ? 'drop:${drop!.id}'
      : fog != null
      ? 'fog:${fog!.id}'
      : 'mastodon:${post!.id}';

  static int newestFirst(_Related a, _Related b) {
    final byTime = b.time.compareTo(a.time);
    return byTime != 0 ? byTime : a.key.compareTo(b.key);
  }

  /// Items with a shared tag first, so a tag someone wrote on purpose is not
  /// mixed with a word that only appears in the text (#163); then newest.
  static int taggedFirst(_Related a, _Related b) {
    final tagged = (b.tags.isNotEmpty ? 1 : 0) - (a.tags.isNotEmpty ? 1 : 0);
    return tagged != 0 ? tagged : newestFirst(a, b);
  }

  /// More shared tags first, then newest.
  static int mostTagsFirst(_Related a, _Related b) {
    final byTags = b.tags.length.compareTo(a.tags.length);
    return byTags != 0 ? byTags : newestFirst(a, b);
  }
}

/// What is related to the open Drop: Drops that link to it, Drops and Fogs
/// that share a tag, and Fogs (and Mastodon posts) that mention its title.
/// Shown in parts, or as one list newest first.
class _RelatedList extends ConsumerStatefulWidget {
  const _RelatedList({required this.target});

  final _RelatedTarget target;

  @override
  ConsumerState<_RelatedList> createState() => _RelatedListState();
}

class _RelatedListState extends ConsumerState<_RelatedList> {
  String? _tagFilter;
  final _expanded = <_Reason>{};

  @override
  Widget build(BuildContext context) {
    final l10n = captureStrings(context);
    final target = widget.target;
    final title = target.title;
    final grouped = ref.watch(dropStreamGroupedProvider);
    final drops = ref.watch(dropsProvider).value ?? const <DropData>[];
    final items = <String, _Related>{};
    _Related entry(_Related item) => items.putIfAbsent(item.key, () => item);

    for (final link in dropBacklinks(
      drops,
      title: title,
      selfId: target.dropId,
      aliases: target.aliases,
    )) {
      entry(_Related.drop(link.drop)).excerpts = link.excerpts;
    }
    for (final drop in drops) {
      if (drop.id == target.dropId ||
          (title.isNotEmpty && dropTitleKey(drop) == dropNameKey(title))) {
        continue;
      }
      final tags = sharedDropTags(drop, target.tags);
      if (tags.isNotEmpty) entry(_Related.drop(drop)).tags.addAll(tags);
    }
    final tagSearches = [
      for (final tag in target.tags) ref.watch(dropStreamFogsProvider('#$tag')),
    ];
    for (final (index, search) in tagSearches.indexed) {
      for (final fog in search.value ?? const <SearchResult>[]) {
        final item = entry(_Related.fog(fog));
        if (!item.tags.contains(target.tags[index])) {
          item.tags.add(target.tags[index]);
        }
      }
    }
    // The reference index finds Fogs the timeline has not loaded (#181):
    // one look-up for the title and each tag, by name.
    final names = <String, String>{
      if (title.isNotEmpty) dropNameKey(title): title,
      for (final alias in target.aliases) dropNameKey(alias): alias,
      for (final tag in target.tags) dropNameKey(tag): tag,
    };
    final referenceSearches = [
      for (final name in names.values)
        (name: name, search: ref.watch(dropStreamReferencesProvider(name))),
    ];
    for (final (:name, :search) in referenceSearches) {
      final tag = target.tags
          .where((tag) => sameDropName(tag, name))
          .firstOrNull;
      for (final fog in search.value ?? const <SearchResult>[]) {
        final item = entry(_Related.fog(fog));
        if (tag != null && fog.tags.any((value) => sameDropName(value, tag))) {
          if (!item.tags.contains(tag)) item.tags.add(tag);
        } else {
          item.title = true;
        }
      }
    }
    final mentionSearch = title.isEmpty
        ? null
        : ref.watch(dropStreamFogsProvider(title));
    for (final fog in mentionSearch?.value ?? const <SearchResult>[]) {
      entry(_Related.fog(fog)).title = true;
    }
    final mastodon = ref.watch(mastodonStreamCacheProvider);
    final oauthSource = ref.watch(mastodonOAuthDisplaySourceProvider);
    // A post that names the Drop by an alias, such as its old name after a
    // rename (#181), belongs here too.
    final postNames = [if (title.isNotEmpty) title, ...target.aliases];
    for (final post in mastodon?.posts ?? const <MastodonPost>[]) {
      if (postNames.any((name) => mastodonStreamMatches(post, name))) {
        entry(_Related.post(post)).title = true;
      }
    }
    // Keep the tag order of the open Drop in each card's chips.
    for (final item in items.values) {
      item.tags.sort(
        (a, b) => target.tags.indexOf(a).compareTo(target.tags.indexOf(b)),
      );
    }

    final loading =
        tagSearches.any((search) => search.isLoading) ||
        referenceSearches.any((reference) => reference.search.isLoading) ||
        (mentionSearch?.isLoading ?? false);
    final failed =
        tagSearches.any((search) => search.hasError) ||
        referenceSearches.any((reference) => reference.search.hasError) ||
        (mentionSearch?.hasError ?? false);
    if (items.isEmpty) {
      if (loading) return const Center(child: WaterLoader());
      final hosted = ref.read(fogsProvider.notifier);
      return _StreamMessage(
        failed
            ? l10n.dropStreamSearchFailed
            : hosted.isRemoteTimeline && hosted.canLoadMore
            ? l10n.dropStreamNoLoadedRelated
            : l10n.dropStreamNoRelated,
      );
    }

    final filter = target.tags.contains(_tagFilter) ? _tagFilter : null;
    Widget card(_Related item) => switch (item) {
      _Related(post: final post?) => MastodonSourceCard(
        key: ValueKey(('mastodon', post.id)),
        post: post,
        handle: mastodon!.account!.handle,
        useOAuthRefresh: oauthSource != null,
        archived: post.archived,
      ),
      _Related(drop: final drop?) => _StreamDropCard(
        key: ValueKey((item.link ? 'backlink' : 'drop', drop.id)),
        drop: drop,
        excerpts: item.excerpts,
        tags: item.tags,
        reasons: item.reasons,
      ),
      _ => _StreamFogCard(
        key: ValueKey((item.fog!.resultType, item.fog!.id)),
        result: item.fog!,
        tags: item.tags,
        reasons: item.reasons,
      ),
    };
    final tagChips = target.tags.isEmpty
        ? null
        : _StreamTagFilter(
            tags: target.tags,
            selected: filter,
            onSelected: (tag) =>
                setState(() => _tagFilter = tag == filter ? null : tag),
          );

    final children = <Widget>[if (loading) const LinearProgressIndicator()];
    if (grouped) {
      for (final reason in _Reason.values) {
        var part =
            [
              for (final item in items.values)
                if (item.section == reason) item,
            ]..sort(
              reason == _Reason.tag
                  ? _Related.mostTagsFirst
                  : _Related.newestFirst,
            );
        if (part.isEmpty) continue;
        children.add(
          _StreamSectionHeading(switch (reason) {
            _Reason.link => l10n.dropStreamBacklinks,
            _Reason.tag => l10n.dropStreamSameTags,
            _Reason.title => l10n.dropStreamMentions(title),
          }),
        );
        if (reason == _Reason.tag) {
          if (tagChips != null) children.add(tagChips);
          if (filter != null) {
            part = [
              for (final item in part)
                if (item.tags.contains(filter)) item,
            ];
          }
        }
        final open = _expanded.contains(reason);
        final shown = open || part.length <= dropStreamSectionPreview
            ? part
            : part.take(dropStreamSectionPreview);
        children.addAll(shown.map(card));
        if (part.length > dropStreamSectionPreview) {
          children.add(
            _StreamMoreButton(
              label: open
                  ? l10n.dropStreamShowLess
                  : l10n.dropStreamShowMore(
                      part.length - dropStreamSectionPreview,
                    ),
              onPressed: () => setState(
                () => open ? _expanded.remove(reason) : _expanded.add(reason),
              ),
            ),
          );
        }
      }
    } else {
      if (tagChips != null) children.add(tagChips);
      children.addAll(
        ([
          for (final item in items.values)
            if (filter == null || item.tags.contains(filter)) item,
        ]..sort(_Related.taggedFirst)).map(card),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.sm,
        vertical: AppSpace.xs,
      ),
      itemCount: children.length,
      itemBuilder: (context, index) => children[index],
    );
  }
}

/// The open Drop's tags above the matches. Choosing one shows only the
/// items with that tag; choosing it again shows all of them.
class _StreamTagFilter extends StatelessWidget {
  const _StreamTagFilter({
    required this.tags,
    required this.selected,
    required this.onSelected,
  });

  final List<String> tags;
  final String? selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        fogTimelineSideInset,
        0,
        fogTimelineSideInset,
        AppSpace.sm,
      ),
      child: Wrap(
        spacing: AppSpace.xs,
        runSpacing: AppSpace.xs,
        children: [
          for (final tag in tags)
            FilterChip(
              key: ValueKey(('stream-tag-filter', tag)),
              label: Text('#$tag'),
              selected: tag == selected,
              onSelected: (_) => onSelected(tag),
              showCheckmark: false,
              backgroundColor: colors.card,
              selectedColor: colors.tagBackground,
              side: BorderSide(
                color: tag == selected ? colors.tagBackground : colors.border,
              ),
              shape: const StadiumBorder(),
              visualDensity: VisualDensity.compact,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              labelStyle: AppText.caption.copyWith(
                color: tag == selected ? colors.tagText : colors.textSecondary,
              ),
            ),
        ],
      ),
    );
  }
}

class _StreamMoreButton extends StatelessWidget {
  const _StreamMoreButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.only(
      start: fogTimelineSideInset,
      bottom: AppSpace.sm,
    ),
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
        child: Text(label, style: AppText.caption),
      ),
    ),
  );
}

/// The small marks in a Stream card's header that say why it shows:
/// a link to the open Drop, a shared tag, or the title in its text.
class _StreamReasonMarks extends StatelessWidget {
  const _StreamReasonMarks(this.reasons);

  final List<_Reason> reasons;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final l10n = captureStrings(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final reason in reasons)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: AppSpace.sm),
            child: Row(
              key: ValueKey(('stream-reason', reason.name)),
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  switch (reason) {
                    _Reason.link => Icons.link,
                    _Reason.tag => Icons.sell_outlined,
                    _Reason.title => Icons.text_fields,
                  },
                  size: timelineCardSourceIconSize,
                  color: colors.textSecondary,
                ),
                const SizedBox(width: AppSpace.xxs),
                Text(
                  switch (reason) {
                    _Reason.link => l10n.dropStreamReasonLink,
                    _Reason.tag => l10n.dropStreamReasonTag,
                    _Reason.title => l10n.dropStreamReasonTitle,
                  },
                  style: AppText.caption.copyWith(color: colors.textSecondary),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// One row of the Stream: a Fog, a Drop or a Mastodon post.
class _StreamRow {
  _StreamRow.fog(SearchResult this.fog)
    : drop = null,
      post = null,
      time = _at(fog.createdAt);
  _StreamRow.drop(DropData this.drop)
    : fog = null,
      post = null,
      time = _at(drop.updatedAt);
  _StreamRow.post(MastodonPost this.post)
    : fog = null,
      drop = null,
      time = post.createdAt;

  final SearchResult? fog;
  final DropData? drop;
  final MastodonPost? post;
  final DateTime time;

  String get _key => fog?.id ?? drop?.id ?? 'mastodon:${post!.id}';

  static int newestFirst(_StreamRow a, _StreamRow b) {
    final byTime = b.time.compareTo(a.time);
    return byTime != 0 ? byTime : a._key.compareTo(b._key);
  }
}

class _StreamSectionHeading extends StatelessWidget {
  const _StreamSectionHeading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(
      fogTimelineSideInset,
      AppSpace.md,
      fogTimelineSideInset,
      AppSpace.sm,
    ),
    child: Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: AppText.caption.copyWith(
        color: context.appColors.textSecondary,
        fontWeight: AppWeight.medium,
      ),
    ),
  );
}

class _StreamMessage extends StatelessWidget {
  const _StreamMessage(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(AppSpace.xl),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: AppText.caption.copyWith(color: context.appColors.textSecondary),
      ),
    ),
  );
}

/// The date and time of a Stream card, so cards from other days read apart.
String _streamDateLabel(BuildContext context, DateTime time) {
  final material = MaterialLocalizations.of(context);
  final clock = material.formatTimeOfDay(
    TimeOfDay.fromDateTime(time),
    alwaysUse24HourFormat: true,
  );
  return '${material.formatShortDate(time)} $clock';
}

class _StreamTagRow extends ConsumerWidget {
  const _StreamTagRow({required this.tags});

  final List<String> tags;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
    padding: const EdgeInsets.only(top: AppSpace.sm),
    child: Wrap(
      spacing: AppSpace.xs,
      runSpacing: AppSpace.xs,
      children: [
        for (final tag in tags)
          TimelineTagChip(
            tag: tag,
            onPressed: () => openTagReference(context, ref, tag),
          ),
      ],
    ),
  );
}

/// A Drop in the Stream: its title, then the words around each link to the
/// open Drop (or the start of its body), then the tags it shares.
class _StreamDropCard extends StatelessWidget {
  const _StreamDropCard({
    super.key,
    required this.drop,
    this.excerpts,
    this.tags = const [],
    this.reasons = const [],
  });

  final DropData drop;

  /// Why the Drop shows, drawn as marks in the header.
  final List<_Reason> reasons;

  /// The text around each link to the open Drop. Null shows the start of
  /// the body instead.
  final List<DropLinkExcerpt>? excerpts;
  final List<String> tags;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final title = drop.title?.trim() ?? '';
    final secondary = AppText.body.copyWith(color: colors.textSecondary);
    final preview = excerpts == null
        ? dropStreamPreview(drop.content, title: title)
        : '';
    return TimelineCard(
      onTap: () => _openDrop(context, drop),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TimelineCardHeader(
            icon: Icons.description_outlined,
            label: _streamDateLabel(context, _at(drop.updatedAt)),
            trailing: [
              if (reasons.isNotEmpty) _StreamReasonMarks(reasons),
              CardCopyMenu(text: () => dropCardText(drop)),
            ],
          ),
          Text(
            title.isEmpty ? 'Untitled Drop' : title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppText.content.copyWith(
              color: title.isEmpty ? colors.textSecondary : colors.text,
              fontWeight: AppWeight.medium,
            ),
          ),
          for (final excerpt in excerpts ?? const <DropLinkExcerpt>[])
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.xs),
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: excerpt.before),
                    TextSpan(
                      text: excerpt.link,
                      style: TextStyle(
                        color: colors.link,
                        fontWeight: AppWeight.medium,
                      ),
                    ),
                    TextSpan(text: excerpt.after),
                  ],
                ),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: secondary,
              ),
            ),
          if (preview.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.xs),
              child: Text(
                preview,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: secondary,
              ),
            ),
          if (tags.isNotEmpty) _StreamTagRow(tags: tags),
        ],
      ),
    );
  }
}

class _ResultsList extends ConsumerWidget {
  final String instanceId;

  const _ResultsList({required this.instanceId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final resultsAsync = ref.watch(dropContextResultsProvider(instanceId));
    final query = ref.watch(dropContextQueryProvider(instanceId));
    final l10n = captureStrings(context);

    final hosted = ref.read(fogsProvider.notifier).isRemoteTimeline;
    if (!_hasStreamQuery(ref, query, hosted: hosted)) {
      return _StreamMessage(l10n.dropStreamSearchPrompt);
    }

    final mastodon = ref.watch(mastodonStreamCacheProvider);
    final oauthSource = ref.watch(mastodonOAuthDisplaySourceProvider);
    final drops = {
      for (final drop in ref.watch(dropsProvider).value ?? const <DropData>[])
        drop.id: drop,
    };
    final year = ref.watch(searchYearProvider);
    final month = ref.watch(searchMonthProvider);
    final weekday = ref.watch(searchDayOfWeekProvider);
    final place = ref.watch(searchLocationProvider);
    final posts = [
      if (place?.isNotEmpty != true)
        for (final post in mastodon?.posts ?? const <MastodonPost>[])
          if (mastodonStreamMatches(
            post,
            query,
            year: year,
            month: month,
            weekday: weekday,
          ))
            post,
    ];
    Widget list(List<SearchResult> results) {
      if (results.isEmpty && posts.isEmpty) {
        final more = hosted && ref.read(fogsProvider.notifier).canLoadMore;
        return _StreamMessage(
          more ? l10n.fogReferenceNoLoadedMatches : l10n.fogReferenceNoMatches,
        );
      }
      final rows = <_StreamRow>[
        for (final result in results)
          if (result.resultType == 'drop' && drops[result.id] != null)
            _StreamRow.drop(drops[result.id]!)
          else
            _StreamRow.fog(result),
        for (final post in posts) _StreamRow.post(post),
      ];
      if (posts.isNotEmpty) rows.sort(_StreamRow.newestFirst);
      return ListView.builder(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.sm,
          vertical: AppSpace.xs,
        ),
        itemCount: rows.length,
        itemBuilder: (context, index) => switch (rows[index]) {
          _StreamRow(post: final post?) => MastodonSourceCard(
            key: ValueKey(('mastodon', post.id)),
            post: post,
            handle: mastodon!.account!.handle,
            useOAuthRefresh: oauthSource != null,
            archived: post.archived,
          ),
          _StreamRow(drop: final drop?) => _StreamDropCard(
            key: ValueKey(('drop', drop.id)),
            drop: drop,
          ),
          final row => _StreamFogCard(
            key: ValueKey((row.fog!.resultType, row.fog!.id)),
            result: row.fog!,
          ),
        },
      );
    }

    return resultsAsync.when(
      loading: () => posts.isEmpty
          ? const Center(child: WaterLoader())
          : Column(
              children: [
                const LinearProgressIndicator(),
                Expanded(child: list(const [])),
              ],
            ),
      error: (e, _) => posts.isEmpty
          ? _StreamMessage(l10n.dropStreamSearchFailed)
          : Column(
              children: [
                Text(l10n.fogReferenceLoadFailed),
                Expanded(child: list(const [])),
              ],
            ),
      data: list,
    );
  }
}

/// A Fog in the Stream, drawn like a Fog on the Timeline, with the date
/// added and the tags it shares with the open Drop.
class _StreamFogCard extends ConsumerWidget {
  final SearchResult result;

  /// The open Drop's tags that this Fog also has.
  final List<String> tags;

  /// Why the Fog shows, drawn as marks in the header.
  final List<_Reason> reasons;

  const _StreamFogCard({
    super.key,
    required this.result,
    this.tags = const [],
    this.reasons = const [],
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.appColors;
    final loaded = ref.watch(fogsProvider).value;
    final fog = loaded
        ?.where(
          (row) => row.fogId == result.id && row.fogContent == result.content,
        )
        .firstOrNull;
    final revision = fog == null
        ? null
        : ref.read(fogsProvider.notifier).fogRevision(result.id);
    final title = result.title?.trim() ?? '';

    return TimelineCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TimelineCardHeader(
            label: _streamDateLabel(context, _at(result.createdAt)),
            trailing: [
              if (reasons.isNotEmpty) _StreamReasonMarks(reasons),
              CardCopyMenu(text: () => fogCardText(result.content)),
            ],
          ),
          if (title.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpace.xs),
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.content.copyWith(
                  color: colors.text,
                  fontWeight: AppWeight.medium,
                ),
              ),
            ),
          FogTaskBody(
            storedBody: result.content,
            fog: fog,
            expectedRevision: revision,
            onTapTag: (tag) => openTagReference(context, ref, tag),
            onTapLink: (title) => openDropReference(context, ref, title),
          ),
          if (fog != null &&
              fog.fogImageAttachmentIds.any(isHostedFogImagePath))
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.sm),
              child: HostedFogImageGallery(paths: fog.fogImageAttachmentIds),
            ),
          if (tags.isNotEmpty) _StreamTagRow(tags: tags),
        ],
      ),
    );
  }
}
