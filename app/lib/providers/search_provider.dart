import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'search_provider.g.dart';

@riverpod
class SearchQuery extends _$SearchQuery {
  @override
  String build() => '';

  void update(String query) {
    state = query;
  }

  void clear() {
    state = '';
  }
}

@riverpod
class SelectedTag extends _$SelectedTag {
  @override
  String? build() => null;

  void select(String? tagName) {
    state = tagName;
  }
}

@riverpod
class SearchYear extends _$SearchYear {
  @override
  int? build() => null;
  void update(int? year) => state = year;
}

@riverpod
class SearchMonth extends _$SearchMonth {
  @override
  int? build() => null;
  void update(int? month) => state = month;
}

@riverpod
class SearchDayOfWeek extends _$SearchDayOfWeek {
  @override
  int? build() => null;
  void update(int? dow) => state = dow;
}

@riverpod
class SearchLocation extends _$SearchLocation {
  @override
  String? build() => null;
  void update(String? loc) => state = loc;
}
