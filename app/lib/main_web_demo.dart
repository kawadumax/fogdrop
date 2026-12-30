import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'ui/components/backup_export_tile.dart';
import 'editor/drop_names.dart';
import 'editor/stored_body.dart';
import 'providers/drop_context_provider.dart';
import 'ui/components/daily_note_stream.dart';
import 'repositories/d1_fog_repository.dart';
import 'providers/drops_provider.dart';
import 'providers/fogs_provider.dart';
import 'providers/official_plugin_settings.dart';
import 'providers/weather_provider.dart';
import 'providers/drop_activity_provider.dart';
import 'providers/ingest_provider.dart';
import 'providers/article_preview_provider.dart';
import 'repositories/article_preview_repository.dart';
import 'repositories/drop_activity_repository.dart';
import 'repositories/ingest_repository.dart';
import 'repositories/weather_repository.dart';
import 'repositories/browser_fog_repository.dart';
import 'repositories/fog_repository.dart';
import 'repositories/web_demo_store.dart';
import 'package:fogdrop/models/drop_data.dart';
import 'package:fogdrop/models/search_result.dart';
import 'package:fogdrop/models/timeline_item.dart';

Future<void> main() =>
    runWebShell((store) => BrowserFogs(BrowserFogRepository(store)));

Future<void> runWebShell(
  FogsNotifier Function(WebDemoStore) fogs, {
  DropsNotifier Function(WebDemoStore)? drops,
  WeatherRepository Function()? weather,
  DropActivityRepository Function()? dropActivity,
  IngestRepository Function()? ingest,
  ArticlePreviewRepository Function()? articlePreview,
  D1FogRepository Function()? dailyFogs,
  bool backupAvailable = false,
}) async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final store = WebDemoStore(prefs);
  runApp(
    ProviderScope(
      overrides: [
        backupAvailableProvider.overrideWithValue(backupAvailable),
        if (dailyFogs != null) ...[
          dailyNoteAvailableProvider.overrideWithValue(true),
          dailyNoteFogsProvider.overrideWith((ref) {
            final repository = dailyFogs();
            ref.onDispose(repository.dispose);
            return repository.readDailyPage;
          }),
        ],
        if (dropActivity != null)
          dropActivityRepositoryProvider.overrideWith((ref) {
            final repository = dropActivity();
            ref.onDispose(repository.dispose);
            return repository;
          }),
        if (articlePreview != null)
          articlePreviewProvider.overrideWith((ref) {
            final repository = articlePreview();
            ref.onDispose(repository.dispose);
            return repository;
          }),
        if (ingest != null)
          ingestRepositoryProvider.overrideWith((ref) {
            final repository = ingest();
            ref.onDispose(repository.dispose);
            return repository;
          }),
        if (weather != null)
          weatherRepositoryProvider.overrideWith((ref) {
            final repository = weather();
            ref.onDispose(repository.dispose);
            return repository;
          }),
        fogsProvider.overrideWith(() => fogs(store)),
        dropsProvider.overrideWith(
          () => drops?.call(store) ?? BrowserDrops(store),
        ),
        dropContextApiProvider.overrideWith(
          (ref) => BrowserContext(
            ref.watch(fogsProvider).value ?? [],
            ref.watch(dropsProvider).value ?? [],
          ),
        ),
      ],
      child: const MyApp(),
    ),
  );
}

class BrowserFogs extends FogsNotifier {
  BrowserFogs(this._repository);
  final BrowserFogRepository _repository;

  @override
  List<TimelineItem> build() =>
      _repository.readAll().map((entry) => entry.item).toList();

  @override
  bool get canLoadMore => false; // All browser records are already loaded.

  @override
  Future<void> loadMore() async {}

  @override
  Future<void> removeFog(String id, {int? expectedRevision}) async {
    await _repository.delete(id, expectedRevision: expectedRevision);
    state = AsyncData(build());
  }

  @override
  Future<void> addFog(
    String content, {
    String? locationJson,
    List<String> tags = const [],
    List<String> imageAttachmentIds = const [],
  }) async {
    await _repository.create(FogWrite(content, tags: tags));
    state = AsyncData(build());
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
    await _repository.update(
      id,
      FogWrite(content, tags: tags),
      expectedRevision: expectedRevision,
    );
    state = AsyncData(build());
  }
}

class BrowserDrops extends DropsNotifier {
  BrowserDrops(this.store);
  final WebDemoStore store;
  @override
  List<DropData> build() => store
      .read(WebDemoStore.drops)
      .map(
        (row) => DropData(
          id: row['id'] as String,
          title: row['title'] as String?,
          content: row['body'] as String,
          tags: (row['tags'] as List).cast<String>(),
          isBookmarked: row['bookmarked'] as bool? ?? false,
          createdAt: row['created'] as int,
          updatedAt: row['updated'] as int,
        ),
      )
      .toList();
  @override
  Future<void> removeDrop(String id) async {
    await store.remove(WebDemoStore.drops, id);
    state = AsyncData(build());
  }

  @override
  Future<void> addDrop(
    String content, {
    String? title,
    List<String> tags = const [],
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await store.write(WebDemoStore.drops, [
      {
        'id': store.newId(),
        'title': title,
        'body': content,
        'tags': tags,
        'created': now,
        'updated': now,
      },
      ...store.read(WebDemoStore.drops),
    ]);
    state = AsyncData(build());
  }

  @override
  Future<void> editDrop(
    String id,
    String content, {
    String? title,
    List<String> tags = const [],
    int? createdAt,
  }) async {
    await store.update(WebDemoStore.drops, id, {
      'title': title,
      'body': content,
      'tags': tags,
      'updated': DateTime.now().millisecondsSinceEpoch,
      if (createdAt != null) 'created': createdAt,
    });
    state = AsyncData(build());
  }

  @override
  Future<void> toggleBookmark(String id) async {
    final current = build().firstWhere((drop) => drop.id == id);
    await store.update(WebDemoStore.drops, id, {
      'bookmarked': !current.isBookmarked,
    });
    state = AsyncData(build());
  }

  @override
  Future<DropData?> getDropById(String id) async =>
      build().where((drop) => drop.id == id).firstOrNull;
}

class BrowserContext implements DropContextApi {
  BrowserContext(this.fogs, [this.drops = const []]);
  final List<TimelineItem> fogs;

  /// The Drop list. The Worker sends every Drop with its body, so Stream
  /// search can find Drops without asking the Worker again.
  final List<DropData> drops;
  @override
  Future<List<SearchResult>> search({
    required String query,
    int? year,
    int? month,
    int? dayOfWeek,
    String? locationLike,
  }) async {
    if ((locationLike?.isNotEmpty ?? false) ||
        (query.isEmpty && year == null && month == null && dayOfWeek == null))
      return [];
    bool onDate(int at) {
      final date = DateTime.fromMillisecondsSinceEpoch(at.toInt());
      return (year == null || date.year == year) &&
          (month == null || date.month == month) &&
          (dayOfWeek == null || date.weekday % 7 == dayOfWeek);
    }

    // A tag names a Drop, so tags match by the shared name rule (#181).
    final tag = query.startsWith('#') ? dropNameKey(query) : null;
    bool tagged(Iterable<String> tags) =>
        tags.any((value) => dropNameKey(value) == tag);
    final term = query.toLowerCase();
    return [
      for (final fog in fogs)
        if (onDate(fog.createdAt) &&
            (tag != null
                ? tagged(fog.fogTags)
                : StoredBody.text(
                    fog.fogContent!,
                  ).toLowerCase().contains(term)))
          SearchResult(
            id: fog.fogId!,
            resultType: 'fog',
            content: fog.fogContent!,
            tags: fog.fogTags,
            createdAt: fog.createdAt,
          ),
      for (final drop in drops)
        if (onDate(drop.createdAt) &&
            (tag != null
                ? tagged(drop.tags)
                : (drop.title ?? '').toLowerCase().contains(term) ||
                      StoredBody.text(
                        drop.content,
                      ).toLowerCase().contains(term)))
          SearchResult(
            id: drop.id,
            resultType: 'drop',
            title: drop.title,
            content: drop.content,
            tags: drop.tags,
            createdAt: drop.createdAt,
          ),
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }
}
