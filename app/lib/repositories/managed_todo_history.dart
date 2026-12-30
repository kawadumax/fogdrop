import '../editor/managed_todo.dart';
import '../editor/stored_body.dart';
import 'fog_repository.dart';

/// Scan existing history independently of what the Timeline has loaded.
/// Return only Fog snapshots containing tracked tasks; no parallel task table.
Future<List<FogTimelineEntry>> readManagedTodoHistory<Key>(
  FogRepository<Key> repository,
) async {
  final results = <FogTimelineEntry>[];
  final seen = <Key>{};
  final visited = <String>{};
  Key? cursor;
  do {
    final page = await repository.readPage(after: cursor, limit: 100);
    for (final row in page.entries) {
      final body = row.item.fogContent;
      final id = row.item.fogId;
      if (id != null &&
          visited.add(id) &&
          body != null &&
          StoredBody.editable(body) &&
          ManagedTodos.read(StoredBody.text(body)).isNotEmpty) {
        results.add(row);
      }
    }
    cursor = page.next;
    if (cursor != null && (!seen.add(cursor) || seen.length > 300)) {
      throw StateError('Could not finish scanning Fog history');
    }
  } while (cursor != null);
  return results;
}
