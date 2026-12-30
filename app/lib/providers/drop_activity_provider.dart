import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../repositories/drop_activity_repository.dart';

final dropActivityRepositoryProvider = Provider<DropActivityRepository?>(
  (_) => null,
);

final dropActivityEnabledProvider = FutureProvider.autoDispose<bool>((
  ref,
) async {
  final repository = ref.watch(dropActivityRepositoryProvider);
  return repository != null && await repository.enabled();
}, retry: (_, _) => null);

final dropActivityProvider =
    AsyncNotifierProvider.autoDispose<DropActivityFeed, DropActivityPage>(
      DropActivityFeed.new,
      retry: (_, _) => null,
    );

class DropActivityFeed extends AsyncNotifier<DropActivityPage> {
  Object? _generation;
  Object? _loading;

  @override
  Future<DropActivityPage> build() async {
    _generation = Object();
    _loading = null;
    final repository = ref.watch(dropActivityRepositoryProvider);
    final enabled = await ref.watch(dropActivityEnabledProvider.future);
    return repository != null && enabled
        ? await repository.list()
        : (entries: const <DropActivityEntry>[], next: null);
  }

  /// Re-reads the newest page while the current list stays on screen.
  ///
  /// Entries already shown keep their place; new ones are added and changed
  /// ones are replaced. Older pages that were loaded stay loaded.
  Future<void> refresh() async {
    final repository = ref.read(dropActivityRepositoryProvider);
    if (repository == null) return;
    if (!state.hasValue) {
      // Nothing to keep on screen: start over if the first read failed.
      if (state.hasError) ref.invalidateSelf();
      return;
    }
    final generation = _generation;
    final first = await repository.list();
    if (!ref.mounted || generation != _generation) return;
    final current = state.requireValue;
    final last = first.entries.isEmpty ? null : first.entries.last;
    // Entries past the first page that an earlier "load older" brought in.
    final older = first.next == null || last == null
        ? const <DropActivityEntry>[]
        : [
            for (final entry in current.entries)
              if (_isOlder(entry, last)) entry,
          ];
    state = AsyncData((
      entries: {
        for (final item in [...first.entries, ...older]) item.id: item,
      }.values.toList(growable: false),
      next: older.isEmpty ? first.next : current.next,
    ));
  }

  /// Same order as the Worker: newest `occurredAt` first, then `id` descending.
  static bool _isOlder(DropActivityEntry entry, DropActivityEntry than) {
    final time = entry.occurredAt.compareTo(than.occurredAt);
    return time < 0 || (time == 0 && entry.id.compareTo(than.id) < 0);
  }

  Future<void> loadOlder() async {
    final page = state.asData?.value;
    final cursor = page?.next;
    final repository = ref.read(dropActivityRepositoryProvider);
    if (repository == null ||
        page == null ||
        cursor == null ||
        _loading != null)
      return;
    final request = _loading = Object();
    final generation = _generation;
    try {
      final older = await repository.list(cursor: cursor);
      if (!ref.mounted || generation != _generation) return;
      if (older.next == cursor)
        throw StateError('Repeated Drop activity cursor');
      // A refresh may have replaced the list meanwhile; add to what is shown.
      final current = state.value ?? page;
      state = AsyncData((
        entries: {
          for (final item in [...current.entries, ...older.entries])
            item.id: item,
        }.values.toList(growable: false),
        next: older.next,
      ));
    } finally {
      if (ref.mounted && _loading == request) _loading = null;
    }
  }
}
