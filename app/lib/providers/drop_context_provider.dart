import 'package:flutter_riverpod/flutter_riverpod.dart'
    show FutureProvider, Notifier, NotifierProvider;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:fogdrop/models/search_result.dart';
import 'package:fogdrop/models/timeline_item.dart';
import 'package:fogdrop/providers/fogs_provider.dart';
import 'package:fogdrop/providers/search_provider.dart';

part 'drop_context_provider.g.dart';

/// 検索操作の抽象层。テスト時にモックを注入できるようDI対応。
abstract class DropContextApi {
  Future<List<SearchResult>> search({
    required String query,
    int? year,
    int? month,
    int? dayOfWeek,
    String? locationLike,
  });
}

class DropContextApiImpl implements DropContextApi {
  @override
  Future<List<SearchResult>> search({
    required String query,
    int? year,
    int? month,
    int? dayOfWeek,
    String? locationLike,
  }) async {
    if (query.isEmpty &&
        year == null &&
        month == null &&
        dayOfWeek == null &&
        locationLike == null) {
      return [];
    }
    // Each app entry overrides dropContextApiProvider with its own search.
    throw UnsupportedError('No search is set; override dropContextApiProvider');
  }
}

@riverpod
DropContextApi dropContextApi(Ref ref) => DropContextApiImpl();

/// Dropエディタの特定インスタンスに対する現在のコンテキストクエリを管理するNotifier。
@riverpod
class DropContextQuery extends _$DropContextQuery {
  @override
  String build(String instanceId) => '';

  void update(String query) => state = query;
  void clear() => state = '';
}

/// 現在のコンテキストクエリに基づいてFog検索結果を取得するProvider。
@riverpod
Future<List<SearchResult>> dropContextResults(
  Ref ref,
  String instanceId,
) async {
  final query = ref.watch(dropContextQueryProvider(instanceId));
  final year = ref.watch(searchYearProvider);
  final month = ref.watch(searchMonthProvider);
  final dow = ref.watch(searchDayOfWeekProvider);
  final location = ref.watch(searchLocationProvider);

  final api = ref.watch(dropContextApiProvider);
  return api.search(
    query: query,
    year: year,
    month: month,
    dayOfWeek: dow,
    locationLike: location,
  );
}

/// Fogs for one fixed Stream query (a `#tag` or a Drop title), without the
/// date and place filters. The related view of a Drop's Stream uses it.
/// Drops come from the Drop list instead, so only Fogs are kept here.
final dropStreamFogsProvider = FutureProvider.autoDispose
    .family<List<SearchResult>, String>((ref, query) async {
      if (query.trim().isEmpty) return const [];
      final results = await ref
          .watch(dropContextApiProvider)
          .search(query: query);
      return [
        for (final result in results)
          if (result.resultType == 'fog') result,
      ];
    });

/// Fogs that refer to [name] with `#name` or `[[name]]`, from the Worker's
/// reference index (#181). Unlike [dropStreamFogsProvider], this reaches
/// Fogs the timeline has not loaded.
final dropStreamReferencesProvider = FutureProvider.autoDispose
    .family<List<SearchResult>, String>((ref, name) async {
      if (name.trim().isEmpty) return const [];
      final List<TimelineItem> fogs;
      try {
        fogs = await ref
            .watch(fogsProvider.notifier)
            .referencingFogs(name.trim());
      } on Object {
        // Without the index (offline, or a Worker without it) the Stream
        // still has the loaded Fogs.
        return const [];
      }
      return [
        for (final fog in fogs)
          if (fog.fogId != null)
            SearchResult(
              id: fog.fogId!,
              resultType: 'fog',
              content: fog.fogContent ?? '',
              tags: fog.fogTags,
              createdAt: fog.createdAt,
            ),
      ];
    });

const _streamGroupedKey = 'drop_stream_grouped';

/// Whether a Drop's Stream shows its related items in parts (links, same
/// tags, title) or as one list, newest first (the default). Remembered on
/// this device.
final dropStreamGroupedProvider = NotifierProvider<DropStreamGrouped, bool>(
  DropStreamGrouped.new,
);

class DropStreamGrouped extends Notifier<bool> {
  bool _chosen = false;

  @override
  bool build() {
    _load();
    return false;
  }

  Future<void> _load() async {
    try {
      final saved = (await SharedPreferences.getInstance()).getBool(
        _streamGroupedKey,
      );
      if (saved != null && ref.mounted && !_chosen) state = saved;
    } on Object {
      // No saved choice: keep one list.
    }
  }

  Future<void> set(bool grouped) async {
    _chosen = true;
    state = grouped;
    try {
      await (await SharedPreferences.getInstance()).setBool(
        _streamGroupedKey,
        grouped,
      );
    } on Object {
      // The choice still holds until the app closes.
    }
  }
}
