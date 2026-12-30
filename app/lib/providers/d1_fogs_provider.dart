import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' show PlatformDispatcher;

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../repositories/d1_fog_repository.dart';
import '../repositories/fog_api_exception.dart';
import '../repositories/fog_repository.dart';
import '../repositories/managed_todo_history.dart';
import 'package:fogdrop/models/timeline_item.dart';
import 'fogs_provider.dart';

/// How many Fogs the first page asks for: what fits on the screen plus a few
/// more, so the first cards arrive sooner. Older ones load as the list
/// scrolls.
int firstTimelinePageSize() {
  const shortestCard = 80.0;
  const extra = 4;
  const min = 10;
  const max = 30;
  final views = PlatformDispatcher.instance.views;
  if (views.isEmpty) return max;
  final view = views.first;
  final height = view.physicalSize.height / view.devicePixelRatio;
  if (!height.isFinite || height <= 0) return max;
  return ((height / shortestCard).ceil() + extra).clamp(min, max);
}

/// Presentation state and paging for the hosted timeline, not HTTP or storage.
class D1Fogs extends FogsNotifier {
  D1Fogs({
    required FogRepository<String> repository,
    this.indexReferences = false,
  }) : _repository = repository;

  final FogRepository<String> _repository;

  /// Whether to send the Worker the names of Fogs it has none for yet, after
  /// the first page (#181). The app turns it on; tests leave it off.
  final bool indexReferences;
  final _rows = <String, FogTimelineEntry>{};
  // Only the most recent image submission, bounded by the upload size limit.
  // This is not persisted; subsequent loads use the authenticated image URL.
  final _justPostedImages = <String, Uint8List>{};
  int _epoch = 0;
  bool _loadingMore = false;
  String? _cursor;

  @override
  bool get isRemoteTimeline => true;

  @override
  bool get canLoadMore => _cursor != null;

  @override
  int? fogRevision(String id) => _rows[id]?.revision;

  Uint8List? justPostedImage(String path) => _justPostedImages[path];

  @override
  Future<List<TimelineItem>> build() async {
    ref.keepAlive(); // Preserve unknown-outcome POST IDs across navigation.
    ref.onDispose(_repository.dispose);
    final epoch = _epoch;
    final page = await _repository.readPage(limit: firstTimelinePageSize());
    if (ref.mounted && epoch == _epoch) _replace(page.entries, page.next);
    if (indexReferences) unawaited(_indexUnread());
    return _items();
  }

  bool _indexing = false;

  /// Sends the names of Fogs the Worker has none for (#181): Fogs written
  /// before the reference index, by an older app, or by a posting tool. It
  /// runs quietly after the first page; a failure waits for the next start.
  Future<void> _indexUnread() async {
    final repository = _repository;
    if (repository is! D1FogRepository || _indexing) return;
    _indexing = true;
    try {
      for (var round = 0; round < 40 && ref.mounted; round++) {
        final unread = await repository.readUnindexed();
        var sent = 0;
        for (final entry in unread) {
          try {
            await repository.sendReferences(entry);
            sent++;
          } on FogApiException catch (e) {
            // Edited meanwhile: the next round reads the new text.
            if (e.status != 412) rethrow;
          }
        }
        if (sent == 0) return;
      }
    } on Object {
      // Offline or signed out: the next start tries again.
    } finally {
      _indexing = false;
    }
  }

  @override
  Future<List<TimelineItem>> referencingFogs(String name) async {
    final repository = _repository;
    if (repository is! D1FogRepository) return const [];
    final items = <TimelineItem>[];
    String? cursor;
    // At most 300, newest first, which is plenty for one Stream.
    for (var page = 0; page < 3; page++) {
      final next = await repository.readReferencing(name, after: cursor);
      items.addAll(next.entries.map((entry) => entry.item));
      cursor = next.next;
      if (cursor == null) break;
    }
    return items;
  }

  @override
  Future<({List<FogTimelineEntry> fogs, bool complete})> fogsToRename(
    String name,
  ) async {
    final repository = _repository;
    if (repository is! D1FogRepository) {
      return (fogs: const <FogTimelineEntry>[], complete: false);
    }
    final fogs = <FogTimelineEntry>[];
    String? cursor;
    for (var page = 0; page < 10; page++) {
      final next = await repository.readReferencing(name, after: cursor);
      fogs.addAll(next.entries);
      cursor = next.next;
      if (cursor == null) break;
    }
    final unread = await repository.readUnindexed(limit: 1);
    return (fogs: fogs, complete: cursor == null && unread.isEmpty);
  }

  @override
  Future<void> rewriteFog(FogTimelineEntry entry, String content) async {
    final id = entry.item.fogId!;
    final row = await _repository.update(
      id,
      FogWrite(content),
      expectedRevision: entry.revision,
    );
    if (!ref.mounted || !_rows.containsKey(id)) return;
    if (row == null) return refreshTimeline();
    _epoch++;
    _rows[id] = row;
    state = AsyncData(_items());
  }

  List<TimelineItem> _items() {
    final sorted = _rows.values.toList()
      ..sort(
        (a, b) => b.item.createdAt.compareTo(a.item.createdAt) != 0
            ? b.item.createdAt.compareTo(a.item.createdAt)
            : b.item.fogId!.compareTo(a.item.fogId!),
      );
    return sorted.map((row) => row.item).toList();
  }

  void _replace(List<FogTimelineEntry> rows, String? cursor) {
    _rows
      ..clear()
      ..addEntries(rows.map((row) => MapEntry(row.item.fogId!, row)));
    _cursor = cursor;
  }

  @override
  Future<List<FogTimelineEntry>> managedTodoHistory() =>
      readManagedTodoHistory(_repository);

  @override
  Future<void> editManagedTodoFog(FogTimelineEntry snapshot, String content) {
    if (snapshot.revision == null) {
      return Future.error(FogApiException(412, 'missing_snapshot'));
    }
    return editFog(
      snapshot.item.fogId!,
      content,
      expectedRevision: snapshot.revision,
    );
  }

  @override
  Future<void> refreshTimeline() async {
    final epoch = ++_epoch;
    try {
      final page = await _repository.readPage(limit: firstTimelinePageSize());
      if (ref.mounted && epoch == _epoch) {
        _justPostedImages.clear();
        _replace(page.entries, page.next);
        state = AsyncData(_items());
      }
    } on Exception catch (e, stack) {
      if (ref.mounted && epoch == _epoch && !state.hasValue) {
        state = AsyncError(e, stack);
      }
      rethrow;
    }
  }

  @override
  Future<void> loadMore() async {
    final cursor = _cursor;
    if (cursor == null || _loadingMore) return;
    _loadingMore = true;
    final epoch = _epoch;
    try {
      final page = await _repository.readPage(after: cursor);
      if (ref.mounted && epoch == _epoch) {
        for (final row in page.entries) {
          _rows.putIfAbsent(row.item.fogId!, () => row);
        }
        _cursor = page.next;
        state = AsyncData(_items());
      }
    } finally {
      _loadingMore = false;
    }
  }

  @override
  Future<void> addFog(
    String content, {
    String? locationJson,
    List<String> tags = const [],
    List<String> imageAttachmentIds = const [],
  }) async {
    await _create(
      FogWrite(
        content,
        locationJson: locationJson,
        tags: tags,
        imageAttachmentIds: imageAttachmentIds,
      ),
    );
  }

  Future<void> addFogWithImages(
    String content, {
    required List<Uint8List> images,
    List<String> tags = const [],
  }) => _create(FogWrite(content, tags: tags, newImages: images));

  Future<void> _create(FogWrite draft) async {
    final row = await _repository.create(draft);
    if (!ref.mounted) return;
    if (row == null) {
      await refreshTimeline();
      return;
    }
    _epoch++;
    if (draft.newImages.isNotEmpty) {
      final byDigest = {
        for (final image in draft.newImages)
          sha256.convert(image).toString(): image,
      };
      _justPostedImages
        ..clear()
        ..addEntries([
          for (final path in row.item.fogImageAttachmentIds)
            if (byDigest[path.split('/').last] case final bytes?)
              MapEntry(path, bytes),
        ]);
    }
    _rows[row.item.fogId!] = row;
    state = AsyncData(_items());
  }

  @override
  Future<void> editFog(
    String id,
    String content, {
    String? locationJson,
    List<String> tags = const [],
    List<String>? imageAttachmentIds,
    int? createdAt,
    int? expectedRevision,
  }) async {
    final revision = expectedRevision ?? fogRevision(id);
    if (revision == null) throw FogApiException(404, 'not_found');
    final row = await _repository.update(
      id,
      FogWrite(content),
      expectedRevision: revision,
    );
    if (!ref.mounted) return;
    if (row == null) {
      await refreshTimeline();
      return;
    }
    _epoch++;
    _rows[id] = row;
    state = AsyncData(_items());
  }

  @override
  Future<void> removeFog(String id, {int? expectedRevision}) async {
    final revision = expectedRevision ?? fogRevision(id);
    if (revision == null) throw FogApiException(404, 'not_found');
    await _repository.delete(id, expectedRevision: revision);
    if (ref.mounted) {
      _epoch++;
      final removed = _rows.remove(id);
      for (final path
          in removed?.item.fogImageAttachmentIds ?? const <String>[]) {
        _justPostedImages.remove(path);
      }
      state = AsyncData(_items());
    }
  }
}
