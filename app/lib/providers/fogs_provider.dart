import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:fogdrop/repositories/fog_repository.dart';
import '../repositories/managed_todo_history.dart';
import '../repositories/fog_api_exception.dart';
import 'package:fogdrop/models/timeline_item.dart';

part 'fogs_provider.g.dart';

@riverpod
class FogsNotifier extends _$FogsNotifier {
  FogsNotifier({FogRepository<int> repository = const NoFogRepository()})
    : _repository = repository;

  final FogRepository<int> _repository;
  static const int _pageSize = 20;
  int _currentOffset = 0;
  int? _nextOffset;
  bool _loadingOlder = false;

  @override
  FutureOr<List<TimelineItem>> build() async {
    _currentOffset = 0;
    _nextOffset = null;
    return _fetchFogs(offset: _currentOffset, limit: _pageSize);
  }

  Future<List<TimelineItem>> _fetchFogs({
    required int offset,
    required int limit,
  }) async {
    final page = await _repository.readPage(after: offset, limit: limit);
    _nextOffset = page.next;
    return page.entries.map((entry) => entry.item).toList();
  }

  bool get isRemoteTimeline => false;

  /// Fogs that refer to [name] with `#name` or `[[name]]`, beyond the loaded
  /// timeline (#181). Only the hosted timeline has the Worker's reference
  /// index; elsewhere there are none to add.
  Future<List<TimelineItem>> referencingFogs(String name) async => const [];

  /// The Fogs to rewrite when a Drop is renamed from [name] (#181), with
  /// their revisions. [complete] is false when some may be missing: the
  /// index has Fogs still to read, or there were too many to fetch.
  Future<({List<FogTimelineEntry> fogs, bool complete})> fogsToRename(
    String name,
  ) async => (fogs: const <FogTimelineEntry>[], complete: false);

  /// Writes [content] over the Fog [entry] shows, if it is unchanged since.
  Future<void> rewriteFog(FogTimelineEntry entry, String content) async =>
      throw UnsupportedError('Renaming needs the hosted Fogs');

  bool get canLoadMore => _nextOffset != null;

  int? fogRevision(String id) => null;

  Future<List<FogTimelineEntry>> managedTodoHistory() =>
      readManagedTodoHistory(_repository);

  Future<void> editManagedTodoFog(
    FogTimelineEntry snapshot,
    String content,
  ) async {
    final original = snapshot.item;
    final current = (await managedTodoHistory())
        .where((entry) => entry.item.fogId == original.fogId)
        .firstOrNull;
    if (current == null || current.item.fogContent != original.fogContent) {
      throw FogApiException(412, 'stale_revision');
    }
    await _repository.update(
      original.fogId!,
      FogWrite(
        content,
        locationJson: current.item.fogLocationJson,
        tags: current.item.fogTags,
        imageAttachmentIds: current.item.fogImageAttachmentIds,
        createdAt: current.item.createdAt,
      ),
    );
    if (ref.mounted) await refreshTimeline();
  }

  Future<void> refreshTimeline() async => ref.invalidateSelf();

  Future<void> loadMore() async {
    final offset = _nextOffset;
    final before = state;
    if (offset == null ||
        _loadingOlder ||
        before.isLoading ||
        !before.hasValue) {
      return;
    }
    _loadingOlder = true;
    try {
      final page = await _repository.readPage(after: offset, limit: _pageSize);
      if (!ref.mounted || !identical(state, before)) return;
      _nextOffset = page.next;
      if (page.entries.isNotEmpty) _currentOffset = offset;
      // Leave the existing reversed list mounted while fetching older cards.
      state = AsyncData([
        ...before.requireValue,
        ...page.entries.map((entry) => entry.item),
      ]);
    } finally {
      _loadingOlder = false;
    }
  }

  Future<void> addFog(
    String content, {
    String? locationJson,
    List<String> tags = const [],
    List<String> imageAttachmentIds = const [],
  }) async {
    // Retain previous state to avoid full clear on optimistic insert if preferred,
    // but a total refresh is safer for ensuring chronological order consistency.
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() async {
      await _repository.create(
        FogWrite(
          content,
          locationJson: locationJson,
          tags: tags,
          imageAttachmentIds: imageAttachmentIds,
        ),
      );
      // Reset pagination when adding a new item
      _currentOffset = 0;
      _nextOffset = null;
      return _fetchFogs(offset: 0, limit: _pageSize);
    });
    if (state.hasError) {
      Error.throwWithStackTrace(state.error!, state.stackTrace!);
    }
  }

  Future<void> removeFog(String id, {int? expectedRevision}) async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() async {
      await _repository.delete(id, expectedRevision: expectedRevision);
      // For simplicity, reset on removal to keep consistent order or just re-fetch up to current offset
      final limitToFetch = _currentOffset + _pageSize;
      return _fetchFogs(offset: 0, limit: limitToFetch);
    });
  }

  Future<void> editFog(
    String id,
    String content, {
    String? locationJson,
    List<String> tags = const [],
    List<String>? imageAttachmentIds,
    int? createdAt,
    int? expectedRevision,
  }) async {
    final currentFogs = state.value ?? [];
    final existingFog = currentFogs.firstWhere(
      (e) => e.fogId == id,
      orElse: () => throw Exception('Fog not found'),
    );
    state = await AsyncValue.guard(() async {
      await _repository.update(
        id,
        FogWrite(
          content,
          locationJson: locationJson,
          tags: tags,
          imageAttachmentIds:
              imageAttachmentIds ?? existingFog.fogImageAttachmentIds,
          createdAt: createdAt ?? existingFog.createdAt,
        ),
        expectedRevision: expectedRevision,
      );
      // Re-fetch up to the currently loaded length to maintain view
      final limitToFetch = _currentOffset + _pageSize;
      return _fetchFogs(offset: 0, limit: limitToFetch);
    });
    if (state.hasError) {
      Error.throwWithStackTrace(state.error!, state.stackTrace!);
    }
  }
}
