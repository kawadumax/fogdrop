import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:fogdrop/models/drop_data.dart';

part 'drops_provider.g.dart';

@Riverpod(keepAlive: true)
class DropsNotifier extends _$DropsNotifier {
  @override
  FutureOr<List<DropData>> build() async {
    return _fetchDrops();
  }

  bool get isRemote => false;

  String? dailyDateOf(DropData drop) => null;

  /// The saved Daily Note for [localDate] among the loaded Drops, if any.
  /// Looking needs no request and never creates a note (#190).
  DropData? dailyNoteFor(String localDate) {
    for (final drop in state.value ?? const <DropData>[]) {
      if (dailyDateOf(drop) == localDate) return drop;
    }
    return null;
  }

  /// Saves the first content of the Daily Note for [localDate]: the note is
  /// created only now, on save, never when it is opened (#190). Fails with
  /// a 409 `daily_note_written` when another device already wrote that
  /// day's note, leaving it as it is.
  Future<DropData> saveNewDailyNote(
    String localDate,
    String content, {
    String? title,
    List<String> tags = const [],
  }) => Future.error(UnsupportedError('Hosted Daily Notes are not available'));

  String draftVersion(DropData snapshot) => 'updated:${snapshot.updatedAt}';

  Future<void> refreshDrops() async => ref.invalidateSelf();

  /// [aliases] replaces the Drop's aliases where [supportsAliases]; null
  /// keeps them.
  Future<void> editDropFromSnapshot(
    DropData snapshot,
    String content, {
    String? title,
    List<String> tags = const [],
    int? createdAt,
    List<String>? aliases,
  }) => editDrop(
    snapshot.id,
    content,
    title: title,
    tags: tags,
    createdAt: createdAt,
  );

  Future<void> removeDropFromSnapshot(DropData snapshot) =>
      removeDrop(snapshot.id);

  Future<DropData?> toggleBookmarkFromSnapshot(DropData snapshot) async {
    await toggleBookmark(snapshot.id);
    return null;
  }

  /// Whether this store keeps aliases (#181). Only the hosted one does.
  bool get supportsAliases => false;

  /// Replaces the aliases of the Drop [snapshot] shows, keeping the rest of
  /// it as stored. Returns the saved Drop.
  Future<DropData?> setAliasesFromSnapshot(
    DropData snapshot,
    List<String> aliases,
  ) async => throw UnsupportedError('Aliases need the hosted Drops');

  /// This base has no store of its own: each app entry overrides
  /// [dropsProvider] with the hosted (Worker + D1) or the browser demo store.
  Future<List<DropData>> _fetchDrops() async => _noStore();

  Future<void> addDrop(
    String content, {
    String? title,
    List<String> tags = const [],
  }) async => _noStore();

  Future<void> removeDrop(String id) async => _noStore();

  Future<void> editDrop(
    String id,
    String content, {
    String? title,
    List<String> tags = const [],
    int? createdAt,
  }) async => _noStore();

  Future<void> toggleBookmark(String id) async => _noStore();

  Future<DropData?> getDropById(String id) async => _noStore();
}

Never _noStore() =>
    throw UnsupportedError('No Drop store is set; override dropsProvider');
