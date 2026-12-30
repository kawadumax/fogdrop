import 'dart:async';
import 'dart:math' as math;

import 'package:fogdrop/ui/components/mobile_composer_sheet.dart';
import '../../providers/mastodon_oauth_provider.dart';
import '../../providers/mastodon_source_provider.dart';
import '../../repositories/mastodon_public_repository.dart';
import 'mastodon_source.dart';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:fogdrop/editor/fog_card_reader.dart';
import 'package:fogdrop/ui/components/fog_capture_feedback.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fogdrop/providers/fogs_provider.dart';
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:fogdrop/providers/weather_provider.dart';
import 'package:fogdrop/providers/drop_activity_provider.dart';
import 'package:fogdrop/repositories/drop_activity_repository.dart';
import 'package:fogdrop/ui/components/drop_activity_source.dart';
import 'package:fogdrop/repositories/weather_repository.dart';
import 'package:fogdrop/ui/components/weather_source.dart';
import 'package:fogdrop/providers/official_plugin_settings.dart';
import 'package:fogdrop/providers/timeline_jump_provider.dart';
import 'package:fogdrop/providers/fog_edit_state_provider.dart';
import 'package:fogdrop/models/fog.dart';
import 'package:fogdrop/models/timeline_item.dart';
import 'package:fogdrop/plugins/daily_note_date.dart';
import 'package:fogdrop/providers/drops_provider.dart';
import 'package:fogdrop/models/drop_data.dart';
import 'package:fogdrop/ui/components/daily_note_row.dart';
import 'package:fogdrop/ui/components/grouped_drop_event_card.dart';
import 'package:fogdrop/ui/components/fog_card_from_timeline.dart';
import 'package:fogdrop/ui/components/water_motion.dart';
import 'package:fogdrop/ui/components/timeline_card.dart';
import 'package:fogdrop/ui/components/timeline_skeleton.dart';
import 'package:fogdrop/theme/app_motion.dart';

// Helper for pull up to refresh
class PullUpToRefresh extends StatefulWidget {
  final Future<void> Function() onRefresh;
  final Widget child;

  const PullUpToRefresh({
    super.key,
    required this.onRefresh,
    required this.child,
  });

  @override
  State<PullUpToRefresh> createState() => _PullUpToRefreshState();
}

class _PullUpToRefreshState extends State<PullUpToRefresh> {
  bool _isRefreshing = false;
  double _overscrollAccum = 0;
  static const double _threshold = 80.0;

  void _triggerRefresh() async {
    if (_isRefreshing) return;
    setState(() {
      _overscrollAccum = 0;
      _isRefreshing = true;
    });
    try {
      HapticFeedback.mediumImpact();
    } catch (_) {}

    await widget.onRefresh();

    if (mounted) {
      setState(() {
        _isRefreshing = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final progress = (_overscrollAccum / _threshold).clamp(0.0, 1.0);
    final showIndicator = _isRefreshing || _overscrollAccum > 0;

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.metrics.axisDirection != AxisDirection.up) {
          return false;
        }
        if (notification is ScrollUpdateNotification && !_isRefreshing) {
          final pixels = notification.metrics.pixels;
          if (pixels < 0) {
            final newAccum = pixels.abs();
            if ((newAccum - _overscrollAccum).abs() > 0.5) {
              setState(() {
                _overscrollAccum = newAccum;
              });
              if (newAccum >= _threshold) {
                _triggerRefresh();
              }
            }
          } else if (_overscrollAccum > 0) {
            setState(() {
              _overscrollAccum = 0;
            });
          }
        }
        return false;
      },
      child: Stack(
        children: [
          widget.child,
          if (showIndicator)
            Positioned(
              bottom: 32,
              left: 0,
              right: 0,
              child: Center(
                child: Card(
                  elevation: 4,
                  shape: const CircleBorder(),
                  child: Padding(
                    padding: const EdgeInsets.all(8.0),
                    child: _isRefreshing
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Transform.rotate(
                            angle: progress * math.pi,
                            child: const Icon(Icons.arrow_downward, size: 20),
                          ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// Helper for date separator
class DateSeparator extends ConsumerWidget {
  final DateTime date;
  const DateSeparator({super.key, required this.date});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // You could format this nicely, e.g. "Feb 22, 2026" or "Today"
    final formattedDate = '${date.year}/${date.month}/${date.day}';
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).toString();
    final labels = <(String, String)>[];
    for (final plugin in ref.watch(timelineDayPluginsProvider)) {
      try {
        final label = plugin.timelineDayLabel!(date, locale)?.trim();
        if (label != null && label.isNotEmpty) labels.add((plugin.id, label));
      } on Exception {
        // Optional labels must not prevent reading the timeline.
      }
      if (labels.length == 2) break;
    }
    final labelStyle = theme.textTheme.labelMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: fogTimelineSideInset,
        vertical: 12,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: fogTimelineLaneWidth),
          child: LayoutBuilder(
            builder: (context, constraints) => Row(
              children: [
                Expanded(
                  child: Divider(color: theme.colorScheme.outlineVariant),
                ),
                // Measure the label group first so both rules get equal space.
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: constraints.maxWidth * 0.8,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    // One paragraph, not a Text for the date and each label:
                    // on a phone every paragraph's first layout costs about a
                    // millisecond, and this line appears with a new day.
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(text: formattedDate),
                          for (final (_, label) in labels)
                            TextSpan(text: '\u2002$label'),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: labelStyle,
                    ),
                  ),
                ),
                Expanded(
                  child: Divider(color: theme.colorScheme.outlineVariant),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> _refreshMastodon(
  BuildContext context,
  WidgetRef ref, {
  bool force = false,
}) async {
  final current = ref.read(mastodonOAuthProvider).value?.settings;
  if (force || current?.account != null || current?.archiveAccount != null) {
    // A fresh tab may be unlinked yet have an archive created on another device.
    await ref.read(mastodonOAuthProvider.notifier).refresh(force: force);
    if (!context.mounted) return;
    final updated = ref.read(mastodonOAuthProvider).value?.settings;
    if (updated?.account != null || updated?.archiveAccount != null) return;
  }
  if (!context.mounted || ref.read(mastodonWorkerConnectionProvider)) return;
  await ref.read(mastodonSourceProvider.notifier).refresh(force: force);
}

Future<void> _refreshTimeline(BuildContext context, WidgetRef ref) async {
  try {
    await ref.read(fogsProvider.notifier).refreshTimeline();
    if (!context.mounted) return;
    await _refreshMastodon(context, ref, force: true);
    if (!context.mounted) return;
    if (ref.read(weatherSettingsProvider).asData?.value?.enabled == true) {
      ref.invalidate(weatherMonthProvider);
      ref.invalidate(weatherDayProvider);
    }
    if (ref.read(dropActivityRepositoryProvider) != null) {
      final enabled = ref.read(dropActivityEnabledProvider);
      if (enabled.value == true) {
        // Keeps the shown cards and holds the spinner until the list is in.
        await ref.read(dropActivityProvider.notifier).refresh();
      } else if (enabled.hasError) {
        ref.invalidate(dropActivityEnabledProvider);
      }
    }
  } on Exception catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(error.toString())));
  }
}

/// Manual access to the same refresh as the newest-edge pull gesture.
class TimelineRefreshButton extends ConsumerStatefulWidget {
  const TimelineRefreshButton({super.key});

  @override
  ConsumerState<TimelineRefreshButton> createState() =>
      _TimelineRefreshButtonState();
}

class _TimelineRefreshButtonState extends ConsumerState<TimelineRefreshButton> {
  bool _refreshing = false;

  Future<void> _run() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    try {
      await _refreshTimeline(context, ref);
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final timeline = ref.watch(fogsProvider.notifier);
    if (!timeline.isRemoteTimeline) return const SizedBox.shrink();
    final loading = ref.watch(fogsProvider.select((value) => value.isLoading));
    final label = switch (Localizations.localeOf(context).languageCode) {
      'ja' => 'タイムラインを更新',
      'zh' => '刷新时间线',
      _ => 'Refresh timeline',
    };
    return IconButton(
      tooltip: label,
      onPressed: _refreshing || loading ? null : _run,
      icon: _refreshing
          ? const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.refresh),
    );
  }
}

class FogTimeline extends ConsumerStatefulWidget {
  const FogTimeline({super.key});

  @override
  ConsumerState<FogTimeline> createState() => _FogTimelineState();
}

class _FogTimelineState extends ConsumerState<FogTimeline> {
  late final ScrollController _scrollController = ScrollController(
    onAttach: (position) =>
        position.isScrollingNotifier.addListener(_scrollingChanged),
    onDetach: (position) =>
        position.isScrollingNotifier.removeListener(_scrollingChanged),
  );

  bool _isScrolling() =>
      _scrollController.hasClients &&
      _scrollController.position.isScrollingNotifier.value;

  /// Card bodies are prepared once scrolling stops (see prepareFogCardInIdle).
  void _scrollingChanged() {
    if (!_isScrolling()) SchedulerBinding.instance.ensureVisualUpdate();
  }

  /// Contexts of the items the list has built right now, by index. The lazy
  /// list builds only the items near the screen, so this stays small.
  final Map<int, BuildContext> _builtItems = {};

  /// The items last handed to the list, newest first.
  List<Object> _shownItems = const [];

  /// A newer date jump stops an older one that is still loading or moving.
  int _jumpSerial = 0;

  /// The Fog that was just posted from this device; its card plays the
  /// arrival ripple once.
  String? _arrivedFogId;

  /// The first Timeline waits until every source has arrived, or until
  /// [AppMotion.sourcesSettleTimeout], so it appears in one piece.
  bool _settled = false;
  bool _settleTimedOut = false;
  Timer? _settleTimer;

  /// Cards from other sources already shown, and when the late ones arrived.
  final Set<String> _knownCards = {};
  final Map<String, DateTime> _lateArrivals = {};
  bool _cardsPrimed = false;
  late final _mastodonLifecycle = AppLifecycleListener(
    onResume: () => unawaited(_refreshMastodon(context, ref)),
  );

  @override
  void initState() {
    super.initState();
    _mastodonLifecycle;
    _scrollController.addListener(_onScroll);
    fogCardPrepareBusy = _isScrolling;
    _settleTimer = Timer(AppMotion.sourcesSettleTimeout, () {
      if (mounted) setState(() => _settleTimedOut = true);
    });
  }

  @override
  void dispose() {
    _settleTimer?.cancel();
    _scrollController.removeListener(_onScroll);
    if (fogCardPrepareBusy == _isScrolling) fogCardPrepareBusy = null;
    _mastodonLifecycle.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _showTimelineError(Object error) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(error.toString())));
  }

  void _onScroll() {
    final timeline = ref.read(fogsProvider.notifier);
    if (timeline.canLoadMore && _scrollController.position.extentAfter <= 200) {
      timeline.loadMore().catchError(_showTimelineError);
    }
  }

  static DateTime _day(DateTime time) =>
      DateTime(time.year, time.month, time.day);

  /// Index of the day's date separator: the oldest item of that day, which the
  /// reversed list shows at the top of the day.
  int? _separatorIndex(List<Object> items, DateTime day) {
    for (var i = 0; i < items.length; i++) {
      if (_day(_itemDate(items[i])) != day) continue;
      while (i + 1 < items.length && _day(_itemDate(items[i + 1])) == day) {
        i++;
      }
      return i;
    }
    return null;
  }

  Future<void> _jumpToDate(DateTime date) async {
    final serial = ++_jumpSerial;
    bool stale() => !mounted || serial != _jumpSerial;
    final target = _day(date);
    final binding = WidgetsBinding.instance;

    // Load older pages until the whole target day is in the list.
    var idleWaits = 0;
    while (true) {
      if (_shownItems.isEmpty) return;
      final fogs = ref.read(fogsProvider).value ?? const <TimelineItem>[];
      final timeline = ref.read(fogsProvider.notifier);
      if (fogs.isEmpty ||
          _day(_itemDate(fogs.last)).isBefore(target) ||
          !timeline.canLoadMore) {
        break;
      }
      final count = fogs.length;
      try {
        await timeline.loadMore();
      } on Object catch (error) {
        if (!stale()) _showTimelineError(error);
        return;
      }
      if (stale()) return;
      binding.ensureVisualUpdate();
      await binding.endOfFrame;
      if (stale()) return;
      if ((ref.read(fogsProvider).value?.length ?? 0) == count) {
        // Another load was already under way; wait for it to land.
        if (++idleWaits > 50) break;
        await Future<void>.delayed(const Duration(milliseconds: 100));
        if (stale()) return;
      } else {
        idleWaits = 0;
      }
    }

    // The newest day on or before the chosen date, else the oldest day.
    final items = _shownItems;
    final landing = items
        .map((item) => _day(_itemDate(item)))
        .firstWhere(
          (day) => !day.isAfter(target),
          orElse: () => _day(_itemDate(items.last)),
        );
    if (!mounted) return;
    if (landing != target) {
      final l10n = AppLocalizations.of(context)!;
      final label = MaterialLocalizations.of(context).formatMediumDate(target);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.timelineJumpNoItems(label))));
    }
    await _revealDay(landing, serial);
  }

  /// Whether [item] is laid out in the list now, not kept alive off screen.
  static bool _placedInList(BuildContext item) {
    if (!item.mounted) return false;
    RenderObject? child = item.findRenderObject();
    while (child != null && child.parent is! RenderSliverMultiBoxAdaptor) {
      child = child.parent;
    }
    final data = child?.parentData;
    return data is SliverMultiBoxAdaptorParentData && !data.keptAlive;
  }

  /// Scrolls until the day's separator is built, then puts it at the top.
  Future<void> _revealDay(DateTime day, int serial) async {
    final binding = WidgetsBinding.instance;
    for (var step = 0; step < 40; step++) {
      if (!mounted || serial != _jumpSerial) return;
      if (!_scrollController.hasClients) return;
      final index = _separatorIndex(_shownItems, day);
      if (index == null) return;
      // Cards kept alive off screen are still built but not laid out, so
      // only the ones the list placed this frame can show the way.
      final placed = {
        for (final MapEntry(:key, :value) in _builtItems.entries)
          if (_placedInList(value)) key: value,
      };
      final built = placed[index];
      if (built != null) {
        await Scrollable.ensureVisible(
          built,
          // The list is reversed: 1.0 puts the separator at the top.
          alignment: 1,
          duration: MediaQuery.of(context).disableAnimations
              ? Duration.zero
              : const Duration(milliseconds: 300),
          curve: Curves.easeInOut,
        );
        return;
      }
      final position = _scrollController.position;
      final count = math.max(_shownItems.length, 1);
      // The lazy list only estimates its length; refine as it measures more.
      final perItem =
          (position.maxScrollExtent + position.viewportDimension) / count;
      var next = index * perItem;
      if (placed.isNotEmpty) {
        final shown = placed.keys;
        final first = shown.reduce(math.min);
        final last = shown.reduce(math.max);
        final from = index < first ? first : last;
        final move = (index - from) * perItem;
        final least = position.viewportDimension / 2;
        next =
            position.pixels + (move.abs() < least ? least * move.sign : move);
      }
      position.jumpTo(
        next.clamp(position.minScrollExtent, position.maxScrollExtent),
      );
      binding.ensureVisualUpdate();
      await binding.endOfFrame;
    }
  }

  DateTime _itemDate(Object entry) => switch (entry) {
    WeatherEntry(:final day) => day,
    DailyNoteEntry(:final at) => at,
    MastodonPost(:final createdAt) => createdAt,
    DropActivityEntry(:final occurredAt) => occurredAt,
    GroupedTimelineItem(:final first) => DateTime.fromMillisecondsSinceEpoch(
      first.createdAt.toInt(),
    ),
    TimelineItem(:final createdAt) => DateTime.fromMillisecondsSinceEpoch(
      createdAt.toInt(),
    ),
    _ => throw StateError('Unexpected Timeline item type'),
  };

  /// Whether a source the user turned on is still on its first load.
  bool _sourcesPending() {
    bool loading(AsyncValue<Object?> value) =>
        value.isLoading && !value.hasValue && !value.hasError;

    // Mastodon, through the Worker or from this device.
    if (ref.watch(mastodonOAuthRepositoryProvider) != null) {
      if (loading(ref.watch(mastodonOAuthProvider))) return true;
    } else {
      final local = ref.watch(mastodonSourceProvider);
      if (loading(local)) return true;
      final data = local.asData?.value;
      if (data != null &&
          data.enabled &&
          data.refreshing &&
          data.posts.isEmpty) {
        return true;
      }
    }

    // Drop activity.
    if (ref.watch(dropActivityRepositoryProvider) != null) {
      final enabled = ref.watch(dropActivityEnabledProvider);
      if (loading(enabled)) return true;
      if (enabled.asData?.value == true &&
          loading(ref.watch(dropActivityProvider))) {
        return true;
      }
    }

    // Weather for the last few months.
    if (ref.watch(weatherRepositoryProvider) != null) {
      final settings = ref.watch(weatherSettingsProvider);
      if (loading(settings)) return true;
      if (settings.asData?.value?.enabled == true) {
        final now = DateTime.now();
        for (var i = 0; i < 3; i++) {
          final month = weatherMonth(DateTime(now.year, now.month - i));
          if (loading(ref.watch(weatherMonthProvider(month)))) return true;
        }
      }
    }
    return false;
  }

  /// A stable name for a card that comes from a source other than Fogs.
  /// A stable identity for one Timeline item, the same across rebuilds.
  Object _itemKey(Object item) =>
      _sourceCardKey(item) ??
      switch (item) {
        GroupedTimelineItem(:final items) =>
          'drop-events-${items.first.dropEventId ?? items.first.createdAt}',
        TimelineItem(:final fogId?) => 'fog-$fogId',
        TimelineItem(:final dropEventId?) => 'drop-event-$dropEventId',
        _ => item,
      };

  String? _sourceCardKey(Object item) => switch (item) {
    WeatherEntry(:final day) => 'weather-${weatherDateKey(day)}',
    MastodonPost(:final id) => 'mastodon-$id',
    DropActivityEntry(:final id) => 'drop-activity-$id',
    DailyNoteEntry(:final dateKey) => 'daily-note-$dateKey',
    _ => null,
  };

  /// Remembers the source cards on screen. Those that show up after the first
  /// settled Timeline are noted as late, so they open up instead of jumping.
  void _noteSourceCards(List<Object> items) {
    final now = DateTime.now();
    for (final item in items) {
      final key = _sourceCardKey(item);
      if (key != null && _knownCards.add(key) && _cardsPrimed) {
        _lateArrivals[key] = now;
      }
    }
    _cardsPrimed = true;
  }

  bool _arrivedLate(String key) {
    final arrived = _lateArrivals[key];
    return arrived != null &&
        DateTime.now().difference(arrived) < AppMotion.lateCardAppear * 2;
  }

  /// Each Drop's preview, worked out once: snapshots never change.
  final _notePreviews = Expando<String>('daily note previews');

  String _notePreview(DropData note) =>
      _notePreviews[note] ??= dailyNotePreview(note.content);

  /// Puts each day's Daily Note row at the end of its day (#190): today's
  /// always, a past day's only when its note has something written and the
  /// loaded Timeline reaches that day. [items] is newest first.
  void _insertDailyNotes(List<Object> items, {required bool historyEnded}) {
    if (!ref.watch(dailyNotesEnabledProvider)) return;
    final drops = ref.watch(dropsProvider).value ?? const <DropData>[];
    final notifier = ref.read(dropsProvider.notifier);
    final today = _day(DateTime.now());
    final oldest = items.isEmpty ? today : _day(_itemDate(items.last));
    final notes = <DateTime, DropData>{};
    for (final drop in drops) {
      final key = notifier.dailyDateOf(drop);
      final date = key == null ? null : parseDailyNoteDateKey(key);
      if (date == null) continue;
      final day = DateTime(date.year, date.month, date.day);
      if (day.isAfter(today) || (!historyEnded && day.isBefore(oldest))) {
        continue;
      }
      if (day != today && _notePreview(drop).isEmpty) continue;
      notes[day] = drop;
    }
    var todayFogs = 0;
    for (final item in items) {
      final date = _itemDate(item);
      if (date.isBefore(today)) break;
      if (item is TimelineItem && item.itemType == 'fog') todayFogs++;
    }
    final entries = [
      DailyNoteEntry(day: today, note: notes[today], fogCount: todayFogs),
      for (final MapEntry(:key, :value) in notes.entries)
        if (key != today) DailyNoteEntry(day: key, note: value),
    ];
    for (final entry in entries) {
      final nextDay = DateTime(
        entry.day.year,
        entry.day.month,
        entry.day.day + 1,
      );
      var i = 0;
      while (i < items.length && !_itemDate(items[i]).isBefore(nextDay)) {
        i++;
      }
      items.insert(i, entry);
    }
  }

  List<WeatherEntry> _weatherEntries(List<TimelineItem> fogs) {
    if (ref.watch(weatherRepositoryProvider) == null ||
        ref.watch(weatherSettingsProvider).asData?.value?.enabled != true)
      return const [];
    final now = DateTime.now();
    final months = <String>{
      for (var i = 0; i < 3; i++)
        weatherMonth(DateTime(now.year, now.month - i)),
      for (final item in fogs) weatherMonth(_itemDate(item)),
    };
    final saved = [
      for (final month in months)
        ...?ref.watch(weatherMonthProvider(month)).value,
    ];
    final todayKey = weatherToday();
    if (!saved.any((item) => weatherDateKey(item.day) == todayKey)) {
      final todayMonth = ref.watch(
        weatherMonthProvider(todayKey.substring(0, 7)),
      );
      if (todayMonth.hasValue) {
        final onDemand = ref.watch(weatherDayProvider(todayKey)).value;
        if (onDemand != null) saved.add(onDemand);
      }
    }
    return saved;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(latestFogRevealProvider, (_, _) {
      // The newest Fog comes first in the provider's list.
      final newest = ref
          .read(fogsProvider)
          .value
          ?.where((item) => item.itemType == 'fog' && item.fogId != null)
          .firstOrNull;
      if (newest != null && newest.fogId != _arrivedFogId) {
        setState(() => _arrivedFogId = newest.fogId);
      }
      final binding = WidgetsBinding.instance;
      void reveal() {
        if (!mounted || !_scrollController.hasClients) return;
        final position = _scrollController.position;
        if (position.pixels != position.minScrollExtent) {
          // The reversed timeline keeps its newest item at the bottom.
          position.jumpTo(position.minScrollExtent);
        }
      }

      binding.addPostFrameCallback((_) {
        reveal();
        // A reverse lazy list can correct its offset once it lays out the
        // newly inserted card. Keep that first measured layout at the bottom.
        binding.addPostFrameCallback((_) => reveal());
        binding.ensureVisualUpdate();
      });
    });
    // Listen to date jump requests
    ref.listen<DateTime?>(timelineJumpProvider, (previous, next) {
      if (next != null) unawaited(_jumpToDate(next));
    });

    final fogsAsyncValue = ref.watch(fogsProvider);
    final mastodon = ref.watch(mastodonDisplayTimelineProvider);

    final timeline = ref.read(fogsProvider.notifier);
    final activity =
        // `.value` keeps the shown list while a reload is under way.
        ref.watch(dropActivityEnabledProvider).value == true
        ? ref.watch(dropActivityProvider).value
        : null;
    if (!_settled &&
        fogsAsyncValue.hasValue &&
        (_settleTimedOut || !_sourcesPending())) {
      _settled = true;
      _settleTimer?.cancel();
    }
    final firstLoadFailed = fogsAsyncValue.hasError && !fogsAsyncValue.hasValue;
    var showsData = false;
    final body = !_settled && !firstLoadFailed
        // Same key as the loading branch, so the skeleton keeps its timing.
        ? const TimelineSkeleton(key: ValueKey('timeline-loading'))
        : fogsAsyncValue.when(
            data: (fogs) {
              showsData = true;
              final weather = _weatherEntries(fogs);
              if (fogs.isEmpty &&
                  weather.isEmpty &&
                  (mastodon?.posts.isEmpty ?? true) &&
                  (activity?.entries.isEmpty ?? true)) {
                // Nothing to show yet: whatever arrives next is late.
                _cardsPrimed = true;
                return Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.edit_note,
                        size: 64,
                        color: Theme.of(
                          context,
                        ).colorScheme.onSurface.withAlpha(80),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'No fogs yet.',
                        style: TextStyle(
                          color: Theme.of(
                            context,
                          ).colorScheme.onSurface.withAlpha(140),
                          fontSize: 16,
                        ),
                      ),
                      Text(
                        'Tap the button to create your first fog.',
                        style: TextStyle(
                          color: Theme.of(
                            context,
                          ).colorScheme.onSurface.withAlpha(140),
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                );
              }
              return PullUpToRefresh(
                onRefresh: () => _refreshTimeline(context, ref),
                child: Builder(
                  builder: (context) {
                    final displayItems = <Object>[];
                    for (final item in fogs) {
                      // Parse card bodies while idle, not as they scroll in.
                      if (item.fogContent case final content?) {
                        prepareFogCardInIdle(content);
                      }
                      if (displayItems.isEmpty) {
                        if (item.itemType == 'drop_event') {
                          displayItems.add(GroupedTimelineItem([item]));
                        } else {
                          displayItems.add(item);
                        }
                        continue;
                      }
                      final last = displayItems.last;
                      if (item.itemType == 'drop_event' &&
                          last is GroupedTimelineItem &&
                          last.first.eventType == item.eventType) {
                        final timeDiff =
                            (last.first.createdAt.toInt() -
                                    item.createdAt.toInt())
                                .abs();
                        if (timeDiff <= 60 * 60 * 1000) {
                          // 1 hour
                          last.items.add(item);
                          continue;
                        }
                      }
                      if (item.itemType == 'drop_event') {
                        displayItems.add(GroupedTimelineItem([item]));
                      } else {
                        displayItems.add(item);
                      }
                    }

                    if (activity != null ||
                        (mastodon?.posts.isNotEmpty ?? false)) {
                      displayItems.addAll(activity?.entries ?? const []);
                      displayItems.addAll(mastodon?.posts ?? const []);
                      // Preserve legacy Fog order when timestamps tie.
                      final indexed = displayItems.indexed.toList()
                        ..sort((a, b) {
                          final order = _itemDate(
                            b.$2,
                          ).compareTo(_itemDate(a.$2));
                          return order == 0 ? a.$1.compareTo(b.$1) : order;
                        });
                      displayItems
                        ..clear()
                        ..addAll(indexed.map((e) => e.$2));
                    }

                    for (final entry in weather) {
                      // Place daily context after the header but before the first Fog.
                      // The list is newest-first internally and reversed on screen.
                      var i = 0;
                      while (i < displayItems.length &&
                          !_itemDate(displayItems[i]).isBefore(entry.day)) {
                        i++;
                      }
                      displayItems.insert(i, entry);
                    }

                    final historyEnded =
                        fogs.isNotEmpty &&
                        !timeline.canLoadMore &&
                        !fogsAsyncValue.isLoading;
                    _insertDailyNotes(displayItems, historyEnded: historyEnded);

                    _noteSourceCards(displayItems);
                    _shownItems = displayItems;

                    // Selection stays inside one card (see appear below).
                    final indexByKey = <Object, int>{
                      for (var i = 0; i < displayItems.length; i++)
                        _itemKey(displayItems[i]): i,
                    };
                    return ListView.builder(
                      reverse: true,
                      controller: _scrollController,
                      // Build cards a little before they scroll in, so the
                      // work is done while the list is still moving slowly.
                      cacheExtent: fogTimelineCacheExtent,
                      // Cards are kept once built (see _BuiltItem); keys let
                      // them follow their item when a new Fog shifts indices.
                      findChildIndexCallback: (key) => key is ValueKey<Object>
                          ? indexByKey[key.value]
                          : null,
                      physics: const BouncingScrollPhysics(
                        parent: AlwaysScrollableScrollPhysics(),
                      ),
                      padding: EdgeInsets.only(
                        top: 16,
                        bottom: MediaQuery.sizeOf(context).width < 600
                            ? fogTimelinePhoneBottomInset
                            : 16,
                      ),
                      itemCount:
                          displayItems.length +
                          ((activity?.next != null ||
                                  historyEnded ||
                                  fogsAsyncValue.isLoading)
                              ? 1
                              : 0),
                      itemBuilder: (context, index) {
                        if (index == displayItems.length) {
                          if (activity?.next != null) {
                            return Center(
                              child: TextButton(
                                onPressed: () => ref
                                    .read(dropActivityProvider.notifier)
                                    .loadOlder()
                                    .catchError(_showTimelineError),
                                child: Text(
                                  AppLocalizations.of(
                                    context,
                                  )!.dropActivityLoadOlder,
                                ),
                              ),
                            );
                          }
                          if (historyEnded) return const _TimelineBeginning();
                          return const Padding(
                            padding: EdgeInsets.all(16.0),
                            child: Center(
                              child: WaterLoader(
                                size: AppMotion.loaderSizeSmall,
                              ),
                            ),
                          );
                        }

                        final current = displayItems[index];
                        final sourceKey = _sourceCardKey(current);
                        Widget appear(Widget child) {
                          // Each card is its own selection. One selection
                          // around the whole scrolling list failed as soon
                          // as a long press drifted a little (#161).
                          final card = FogCardSelectionArea(child: child);
                          return _BuiltItem(
                            key: ValueKey<Object>(_itemKey(current)),
                            index: index,
                            items: _builtItems,
                            child: sourceKey == null
                                ? card
                                : TimelineAppear(
                                    key: ValueKey('appear-$sourceKey'),
                                    animate: _arrivedLate(sourceKey),
                                    child: card,
                                  ),
                          );
                        }

                        final date = _itemDate(current);
                        bool showDateSeparator = false;
                        if (index == displayItems.length - 1) {
                          showDateSeparator = true;
                        } else {
                          final nextDate = _itemDate(displayItems[index + 1]);
                          if (date.year != nextDate.year ||
                              date.month != nextDate.month ||
                              date.day != nextDate.day) {
                            showDateSeparator = true;
                          }
                        }

                        Widget cardWidget;
                        if (current is WeatherEntry) {
                          cardWidget = WeatherSourceCard(
                            key: ValueKey(
                              'weather-${current.day.toIso8601String()}',
                            ),
                            entry: current,
                          );
                        } else if (current is MastodonPost) {
                          cardWidget = MastodonSourceCard(
                            key: ValueKey('mastodon-${current.id}'),
                            post: current,
                            useTimelineHeader: true,
                            handle: mastodon!.account!.handle,
                            useOAuthRefresh:
                                ref
                                        .watch(mastodonOAuthProvider)
                                        .value
                                        ?.settings
                                        .account !=
                                    null ||
                                ref
                                        .watch(mastodonOAuthProvider)
                                        .value
                                        ?.settings
                                        .archiveAccount !=
                                    null,
                            archived:
                                ref
                                    .watch(mastodonOAuthProvider)
                                    .value
                                    ?.settings
                                    .archiveAccount !=
                                null,
                          );
                        } else if (current is DailyNoteEntry) {
                          cardWidget = DailyNoteRow(
                            entry: current,
                            today: current.day == _day(DateTime.now()),
                          );
                        } else if (current is DropActivityEntry) {
                          cardWidget = DropActivityCard(
                            key: ValueKey('drop-activity-${current.id}'),
                            entry: current,
                          );
                        } else if (current is GroupedTimelineItem) {
                          cardWidget = GroupedDropEventCard(
                            items: current.items,
                          );
                        } else if (current is TimelineItem &&
                            current.itemType == 'fog' &&
                            current.fogId != null) {
                          final item = current;
                          final revision = timeline.fogRevision(item.fogId!);
                          cardWidget = ArrivalRippleScope(
                            play: item.fogId == _arrivedFogId,
                            child: FogCardFromTimeline(
                              key: ValueKey(item.fogId),
                              item: item,
                              expectedRevision: revision,
                              onDelete: () async {
                                try {
                                  await timeline.removeFog(
                                    item.fogId!,
                                    expectedRevision: revision,
                                  );
                                } on Exception catch (error) {
                                  _showTimelineError(error);
                                }
                              },
                              onEdit: () {
                                final fogToEdit = Fog(
                                  id: item.fogId!,
                                  content: item.fogContent ?? '',
                                  locationJson: item.fogLocationJson,
                                  tags: item.fogTags,
                                  createdAt: item.createdAt,
                                  imageAttachmentIds:
                                      item.fogImageAttachmentIds,
                                );
                                if (MediaQuery.sizeOf(context).width < 600) {
                                  showModalBottomSheet(
                                    context: context,
                                    isScrollControlled: true,
                                    isDismissible: false,
                                    enableDrag: false,
                                    builder: (_) => MobileComposerSheet(
                                      fog: fogToEdit,
                                      expectedRevision: revision,
                                    ),
                                  );
                                  return;
                                }
                                ref
                                    .read(fogEditRequestProvider.notifier)
                                    .request(
                                      fogToEdit,
                                      expectedRevision: revision,
                                    );
                              },
                            ),
                          );
                        } else {
                          cardWidget = const SizedBox.shrink();
                        }

                        if (showDateSeparator) {
                          return appear(
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                DateSeparator(date: date),
                                if (current is! WeatherEntry &&
                                    weather.every(
                                      (entry) =>
                                          weatherDateKey(entry.day) !=
                                          weatherDateKey(date),
                                    ))
                                  // A missing day's weather is fetched on demand.
                                  AnimatedSize(
                                    duration:
                                        MediaQuery.of(context).disableAnimations
                                        ? Duration.zero
                                        : AppMotion.lateCardAppear,
                                    child: MissingWeatherCard(day: date),
                                  ),
                                cardWidget,
                              ],
                            ),
                          );
                        }
                        return appear(cardWidget);
                      },
                    );
                  },
                ),
              );
            },
            // Only the first load lands here: a refresh keeps the cards on screen.
            loading: () =>
                const TimelineSkeleton(key: ValueKey('timeline-loading')),
            error: (error, stack) => Center(
              key: const ValueKey('timeline-error'),
              child: Text(
                'Error loading timeline: $error',
                style: const TextStyle(color: Colors.red),
              ),
            ),
          );
    return AnimatedSwitcher(
      duration: MediaQuery.of(context).disableAnimations
          ? Duration.zero
          : AppMotion.skeletonFade,
      layoutBuilder: (current, previous) =>
          Stack(fit: StackFit.expand, children: [...previous, ?current]),
      child: showsData
          ? KeyedSubtree(key: const ValueKey('timeline-data'), child: body)
          : body,
    );
  }
}

/// Keeps [items] pointing at the list item built for [index] while it is built.
class _BuiltItem extends StatefulWidget {
  const _BuiltItem({
    super.key,
    required this.index,
    required this.items,
    required this.child,
  });

  final int index;
  final Map<int, BuildContext> items;
  final Widget child;

  @override
  State<_BuiltItem> createState() => _BuiltItemState();
}

class _BuiltItemState extends State<_BuiltItem>
    with AutomaticKeepAliveClientMixin {
  /// A card scrolled off screen is kept, so scrolling back does not build it
  /// again. Timeline cards are mostly text, so this costs little memory.
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    widget.items[widget.index] = context;
  }

  @override
  void didUpdateWidget(_BuiltItem old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index || old.items != widget.items) {
      _forget(old.items, old.index);
      widget.items[widget.index] = context;
    }
  }

  @override
  void dispose() {
    _forget(widget.items, widget.index);
    super.dispose();
  }

  void _forget(Map<int, BuildContext> items, int index) {
    if (identical(items[index], context)) items.remove(index);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

/// The last child of the reversed list, physically above the oldest card.
class _TimelineBeginning extends StatelessWidget {
  const _TimelineBeginning();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Text(
        AppLocalizations.of(context)!.timelineBeginning,
        key: const ValueKey('timeline-beginning'),
        textAlign: TextAlign.center,
        style: theme.textTheme.labelMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
