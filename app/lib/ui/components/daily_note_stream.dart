import 'package:flutter/material.dart';
import 'package:fogdrop/ui/components/water_motion.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../editor/stored_body.dart';
import '../../l10n/app_localizations.dart';
import '../../plugins/daily_note_date.dart';
import '../../providers/fogs_provider.dart';
import '../../providers/mastodon_oauth_provider.dart';
import '../../providers/weather_provider.dart';
import '../../repositories/fog_repository.dart';
import '../../repositories/mastodon_public_repository.dart';
import '../../theme/design_tokens.dart';
import 'card_copy.dart';
import 'daily_note_actions.dart';
import 'drop_context_pane.dart';
import 'fog_task_body.dart';
import 'mastodon_source.dart';
import 'mastodon_stream.dart';
import 'timeline_card.dart';
import 'weather_source.dart';

typedef LoadDailyFogs =
    Future<FogPage<String>> Function({
      required int from,
      required int before,
      String? after,
    });

final dailyNoteFogsProvider = Provider<LoadDailyFogs>(
  (_) =>
      ({required from, required before, after}) =>
          throw UnsupportedError('Daily Note Stream is unavailable'),
);

class DailyNoteStream extends ConsumerStatefulWidget {
  const DailyNoteStream({
    super.key,
    required this.day,
    this.showHeading = true,
  });

  final DateTime day;
  final bool showHeading;

  @override
  ConsumerState<DailyNoteStream> createState() => _DailyNoteStreamState();
}

class _DailyNoteStreamState extends ConsumerState<DailyNoteStream> {
  final _entries = <String, FogTimelineEntry>{};
  final _cursors = <String>{};
  String? _cursor;
  String _keyword = '';
  bool _loading = true;
  bool _completedFirstPage = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  Future<void> _fetch() async {
    try {
      final bounds = localDailyNoteBounds(widget.day);
      final result = bounds.before <= 0
          ? const FogPage<String>([], null)
          : await ref.read(dailyNoteFogsProvider)(
              from: bounds.from.clamp(0, bounds.before),
              before: bounds.before,
              after: _cursor,
            );
      if (!mounted) return;
      if (result.next case final next? when !_cursors.add(next)) {
        throw StateError('Repeated cursor');
      }
      setState(() {
        for (final row in result.entries) {
          if (row.item.fogId case final id?) _entries[id] = row;
        }
        _cursor = result.next;
        _loading = false;
        _failed = false;
        _completedFirstPage = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  void _more() {
    if (_loading) return;
    setState(() => _loading = true);
    _fetch();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final dayKey = dailyNoteDateKey(widget.day);
    // The existing endpoint reads the saved snapshot before fetching a missing
    // day, and the provider respects the official weather plugin's settings.
    final weather = dayKey.compareTo(weatherToday()) <= 0
        ? ref.watch(weatherDayProvider(dayKey)).asData?.value
        : null;
    final live = {
      for (final row in ref.watch(fogsProvider).value ?? [])
        if (row.fogId case final id?) id: row,
    };
    final fogRows = _entries.values
        .where((row) {
          final item = live[row.item.fogId] ?? row.item;
          if (_keyword.startsWith('#')) {
            return item.fogTags.any(
              (tag) => tag.toLowerCase() == _keyword.substring(1),
            );
          }
          return _keyword.isEmpty ||
              StoredBody.text(
                item.fogContent ?? '',
              ).toLowerCase().contains(_keyword);
        })
        .toList(growable: false);
    final mastodon = ref.watch(mastodonStreamCacheProvider);
    final oauthSource = ref.watch(mastodonOAuthDisplaySourceProvider);
    final bounds = localDailyNoteBounds(widget.day);
    final rows = <({int time, FogTimelineEntry? fog, MastodonPost? post})>[
      for (final fog in fogRows)
        (time: fog.item.createdAt.toInt(), fog: fog, post: null),
      for (final post in mastodon?.posts ?? const <MastodonPost>[])
        if (mastodonStreamMatches(
          post,
          _keyword,
          from: bounds.from,
          before: bounds.before,
        ))
          (time: post.createdAt.millisecondsSinceEpoch, fog: null, post: post),
    ];
    if (rows.length != fogRows.length) {
      rows.sort((a, b) {
        final time = b.time.compareTo(a.time);
        if (time != 0) return time;
        return (a.fog?.item.fogId ?? 'mastodon:${a.post!.id}').compareTo(
          b.fog?.item.fogId ?? 'mastodon:${b.post!.id}',
        );
      });
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(
            [if (widget.showHeading) dropStreamTitle, dayKey].join(' · '),
            style: theme.textTheme.labelLarge,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: StreamSearchField(
            onChanged: (text) =>
                setState(() => _keyword = text.trim().toLowerCase()),
          ),
        ),
        Expanded(
          child: CustomScrollView(
            slivers: [
              // Every card sits in the same lane as in a Drop's Stream: the
              // list inset plus the card's own side inset and gap.
              if (weather != null)
                SliverPadding(
                  padding: const EdgeInsetsDirectional.fromSTEB(
                    AppSpace.sm,
                    AppSpace.xs,
                    AppSpace.sm,
                    0,
                  ),
                  sliver: SliverToBoxAdapter(
                    child: WeatherSourceCard(entry: weather),
                  ),
                ),
              if (!_completedFirstPage && _loading && rows.isEmpty)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(child: WaterLoader()),
                )
              else if (rows.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Text(
                      _failed
                          ? l10n.fogReferenceLoadFailed
                          : _keyword.isEmpty
                          ? l10n.dailyNoteEmpty
                          : _cursor != null
                          ? l10n.fogReferenceNoLoadedMatches
                          : l10n.fogReferenceNoMatches,
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: EdgeInsetsDirectional.fromSTEB(
                    AppSpace.sm,
                    weather == null ? AppSpace.xs : 0,
                    AppSpace.sm,
                    AppSpace.xs,
                  ),
                  sliver: SliverList.builder(
                    itemCount: rows.length,
                    itemBuilder: (context, index) {
                      final row = rows[index];
                      if (row.post case final post?) {
                        return MastodonSourceCard(
                          key: ValueKey(('mastodon', post.id)),
                          post: post,
                          handle: mastodon!.account!.handle,
                          useOAuthRefresh: oauthSource != null,
                          archived: post.archived,
                        );
                      }
                      final entry = row.fog!;
                      final fog = live[entry.item.fogId];
                      final item = fog ?? entry.item;
                      final body = item.fogContent ?? '';
                      final time = DateTime.fromMillisecondsSinceEpoch(
                        item.createdAt.toInt(),
                      );
                      final revision = fog == null
                          ? null
                          : ref
                                .read(fogsProvider.notifier)
                                .fogRevision(fog.fogId!);
                      return TimelineCard(
                        key: ValueKey(entry.item.fogId!),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            TimelineCardHeader(
                              time: time,
                              trailing: [
                                CardCopyMenu(text: () => fogCardText(body)),
                              ],
                            ),
                            FogTaskBody(
                              cardReader: true,
                              storedBody: body,
                              fog: fog,
                              expectedRevision: revision,
                              onTapTag: (tag) =>
                                  openTagReference(context, ref, tag),
                              onTapLink: (title) =>
                                  openDropReference(context, ref, title),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
        if (_failed && rows.isNotEmpty)
          Center(child: Text(l10n.fogReferenceLoadFailed)),
        if (_failed || _cursor != null)
          Center(
            child: TextButton(
              onPressed: _loading ? null : _more,
              child: Text(l10n.fogReferenceLoadOlder),
            ),
          ),
      ],
    );
  }
}
