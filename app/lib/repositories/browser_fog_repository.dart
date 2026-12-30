import 'package:fogdrop/models/timeline_item.dart';
import 'fog_repository.dart';
import 'web_demo_store.dart';

/// Standalone Web demo only. Production Fog uses [FogRepository] backed by
/// the Worker; both Web entry points keep Drops in browser-local storage.
class BrowserFogRepository implements FogRepository<int> {
  BrowserFogRepository(this._store);
  final WebDemoStore _store;

  List<FogTimelineEntry> readAll() => _store
      .read(WebDemoStore.fogs)
      .map(
        (row) => FogTimelineEntry(
          TimelineItem(
            itemType: 'fog',
            fogId: row['id'] as String,
            fogContent: row['body'] as String,
            fogTags: (row['tags'] as List).cast<String>(),
            fogImageAttachmentIds: const [],
            createdAt: row['created'] as int,
          ),
        ),
      )
      .toList();

  @override
  Future<FogPage<int>> readPage({int? after, int? limit}) async =>
      FogPage(readAll(), null);

  @override
  Future<FogTimelineEntry?> create(FogWrite draft) async {
    await _store.write(WebDemoStore.fogs, [
      {
        'id': _store.newId(),
        'body': draft.content,
        'tags': draft.tags,
        'created': DateTime.now().millisecondsSinceEpoch,
      },
      ..._store.read(WebDemoStore.fogs),
    ]);
    return null;
  }

  @override
  Future<FogTimelineEntry?> update(
    String id,
    FogWrite draft, {
    int? expectedRevision,
  }) async {
    await _store.update(WebDemoStore.fogs, id, {
      'body': draft.content,
      'tags': draft.tags,
    });
    return null;
  }

  @override
  Future<void> delete(String id, {int? expectedRevision}) =>
      _store.remove(WebDemoStore.fogs, id);

  @override
  void dispose() {}
}
