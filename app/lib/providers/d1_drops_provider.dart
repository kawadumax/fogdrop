import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../editor/stored_body.dart';
import '../repositories/d1_drop_repository.dart';
import '../repositories/fog_api_exception.dart';
import 'package:fogdrop/models/drop_data.dart';
import 'drops_provider.dart';
import 'drop_activity_provider.dart';

class D1Drops extends DropsNotifier {
  D1Drops({required D1DropRepository repository}) : _repository = repository;

  final D1DropRepository _repository;
  final _items = <String, DropData>{};
  final _removedIds = <String>{};
  // A route holds the revision of the exact immutable object it opened, even
  // if a newer copy replaces that object in the list while the route is open.
  final _snapshotRevisions = Expando<int>('opened drop revisions');
  final _dailyDates = Expando<String>('daily note dates');
  int _epoch = 0;

  @override
  String? dailyDateOf(DropData drop) => _dailyDates[drop];

  void _rememberSnapshot(DropSnapshot snapshot) {
    _snapshotRevisions[snapshot.drop] = snapshot.revision;
    _dailyDates[snapshot.drop] = snapshot.dailyDate;
  }

  @override
  Future<DropData> saveNewDailyNote(
    String localDate,
    String content, {
    String? title,
    List<String> tags = const [],
  }) async {
    // The Worker's daily endpoint makes the dated note (one per day, even
    // from two devices at once) and returns it; the first save then fills
    // it. A note opened but never saved is never sent here.
    final opened = await _repository.openDailyNote(localDate);
    _publish(opened);
    if (StoredBody.emptyIfBlank(
      StoredBody.text(opened.drop.content),
    ).isNotEmpty) {
      // Written on another device since this screen opened: never
      // overwrite it with this draft.
      throw FogApiException(409, 'daily_note_written');
    }
    final saved = await _repository.edit(
      opened.drop.id,
      opened.revision,
      DropWrite(
        content: content,
        title: title ?? opened.drop.title,
        tags: tags,
        isBookmarked: opened.drop.isBookmarked,
      ),
    );
    _publish(saved);
    return saved.drop;
  }

  @override
  bool get isRemote => true;

  @override
  String draftVersion(DropData snapshot) {
    final revision = _snapshotRevisions[snapshot];
    return revision == null
        ? super.draftVersion(snapshot)
        : 'revision:$revision';
  }

  @override
  Future<List<DropData>> build() async {
    ref.onDispose(_repository.dispose);
    final epoch = _epoch;
    final result = await _repository.list();
    if (_dropRefreshIsCurrent(epoch)) _replace(result);
    return _ordered();
  }

  bool _dropRefreshIsCurrent(int epoch) => ref.mounted && epoch == _epoch;

  void _replace(List<DropSnapshot> records) {
    _items.clear();
    for (final record in records) {
      _put(record);
    }
  }

  void _put(DropSnapshot record) {
    final id = record.drop.id;
    final current = _items[id];
    _rememberSnapshot(record);
    if (_removedIds.contains(id) ||
        (current != null && _expected(current) > record.revision)) {
      return;
    }
    _items[id] = record.drop;
  }

  List<DropData> _ordered() => _items.values.toList()
    ..sort((a, b) {
      final order = b.createdAt.compareTo(a.createdAt);
      return order == 0 ? b.id.compareTo(a.id) : order;
    });

  int _expected(DropData snapshot) {
    final revision = _snapshotRevisions[snapshot];
    if (revision == null) throw FogApiException(412, 'missing_snapshot');
    return revision;
  }

  DropData _current(String id) =>
      _items[id] ?? (throw FogApiException(404, 'not_found'));

  void _publish(DropSnapshot result) {
    if (!ref.mounted) return;
    _epoch++;
    _put(result);
    state = AsyncData(_ordered());
    ref.invalidate(dropActivityProvider);
  }

  @override
  Future<void> refreshDrops() async {
    final epoch = ++_epoch;
    try {
      final result = await _repository.list();
      if (_dropRefreshIsCurrent(epoch)) {
        _replace(result);
        state = AsyncData(_ordered());
      }
    } catch (error, stack) {
      if (_dropRefreshIsCurrent(epoch) && !state.hasValue) {
        state = AsyncError(error, stack);
      }
      rethrow;
    }
  }

  @override
  Future<DropData?> getDropById(String id) async {
    final result = await _repository.get(id);
    if (result != null) _rememberSnapshot(result);
    return result?.drop;
  }

  @override
  Future<void> addDrop(
    String content, {
    String? title,
    List<String> tags = const [],
  }) async {
    _publish(
      await _repository.create(
        DropWrite(content: content, title: title, tags: tags),
      ),
    );
  }

  @override
  Future<void> editDropFromSnapshot(
    DropData snapshot,
    String content, {
    String? title,
    List<String> tags = const [],
    int? createdAt,
    List<String>? aliases,
  }) async {
    _publish(
      await _repository.edit(
        snapshot.id,
        _expected(snapshot),
        DropWrite(
          content: content,
          title: title,
          tags: tags,
          isBookmarked: snapshot.isBookmarked,
          aliases: aliases,
        ),
        createdAt: createdAt,
      ),
    );
  }

  @override
  Future<void> editDrop(
    String id,
    String content, {
    String? title,
    List<String> tags = const [],
    int? createdAt,
  }) => editDropFromSnapshot(
    _current(id),
    content,
    title: title,
    tags: tags,
    createdAt: createdAt,
  );

  @override
  Future<DropData?> toggleBookmarkFromSnapshot(DropData snapshot) async {
    final result = await _repository.edit(
      snapshot.id,
      _expected(snapshot),
      DropWrite(
        title: snapshot.title,
        content: snapshot.content,
        tags: snapshot.tags,
        isBookmarked: !snapshot.isBookmarked,
      ),
    );
    _publish(result);
    return result.drop;
  }

  @override
  bool get supportsAliases => true;

  @override
  Future<DropData?> setAliasesFromSnapshot(
    DropData snapshot,
    List<String> aliases,
  ) async {
    final result = await _repository.edit(
      snapshot.id,
      _expected(snapshot),
      DropWrite(
        title: snapshot.title,
        content: snapshot.content,
        tags: snapshot.tags,
        isBookmarked: snapshot.isBookmarked,
        aliases: aliases,
      ),
    );
    _publish(result);
    return result.drop;
  }

  @override
  Future<void> toggleBookmark(String id) async {
    await toggleBookmarkFromSnapshot(_current(id));
  }

  @override
  Future<void> removeDropFromSnapshot(DropData snapshot) async {
    await _repository.remove(snapshot.id, _expected(snapshot));
    if (!ref.mounted) return;
    _epoch++;
    _removedIds.add(snapshot.id);
    _items.remove(snapshot.id);
    state = AsyncData(_ordered());
    ref.invalidate(dropActivityProvider);
  }

  @override
  Future<void> removeDrop(String id) => removeDropFromSnapshot(_current(id));
}
