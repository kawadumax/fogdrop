// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'search_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(SearchQuery)
final searchQueryProvider = SearchQueryProvider._();

final class SearchQueryProvider extends $NotifierProvider<SearchQuery, String> {
  SearchQueryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'searchQueryProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$searchQueryHash();

  @$internal
  @override
  SearchQuery create() => SearchQuery();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(String value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<String>(value),
    );
  }
}

String _$searchQueryHash() => r'b07ebd22fb9cb0db36c8d833cc6e21f4fcbd9b7b';

abstract class _$SearchQuery extends $Notifier<String> {
  String build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<String, String>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<String, String>,
              String,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}

@ProviderFor(SelectedTag)
final selectedTagProvider = SelectedTagProvider._();

final class SelectedTagProvider
    extends $NotifierProvider<SelectedTag, String?> {
  SelectedTagProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'selectedTagProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$selectedTagHash();

  @$internal
  @override
  SelectedTag create() => SelectedTag();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(String? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<String?>(value),
    );
  }
}

String _$selectedTagHash() => r'70826958c965c4906ed6f099a652fd947299aceb';

abstract class _$SelectedTag extends $Notifier<String?> {
  String? build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<String?, String?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<String?, String?>,
              String?,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}

@ProviderFor(SearchYear)
final searchYearProvider = SearchYearProvider._();

final class SearchYearProvider extends $NotifierProvider<SearchYear, int?> {
  SearchYearProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'searchYearProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$searchYearHash();

  @$internal
  @override
  SearchYear create() => SearchYear();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(int? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<int?>(value),
    );
  }
}

String _$searchYearHash() => r'fbad6f696fcf0ba02b6cc8c88a281d5ceb8758de';

abstract class _$SearchYear extends $Notifier<int?> {
  int? build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<int?, int?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<int?, int?>,
              int?,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}

@ProviderFor(SearchMonth)
final searchMonthProvider = SearchMonthProvider._();

final class SearchMonthProvider extends $NotifierProvider<SearchMonth, int?> {
  SearchMonthProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'searchMonthProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$searchMonthHash();

  @$internal
  @override
  SearchMonth create() => SearchMonth();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(int? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<int?>(value),
    );
  }
}

String _$searchMonthHash() => r'd8ab32f80ae52fde1edd44faee4c831c7a32e145';

abstract class _$SearchMonth extends $Notifier<int?> {
  int? build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<int?, int?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<int?, int?>,
              int?,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}

@ProviderFor(SearchDayOfWeek)
final searchDayOfWeekProvider = SearchDayOfWeekProvider._();

final class SearchDayOfWeekProvider
    extends $NotifierProvider<SearchDayOfWeek, int?> {
  SearchDayOfWeekProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'searchDayOfWeekProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$searchDayOfWeekHash();

  @$internal
  @override
  SearchDayOfWeek create() => SearchDayOfWeek();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(int? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<int?>(value),
    );
  }
}

String _$searchDayOfWeekHash() => r'13fae5cb6aca73ba3e8a1103c76aab6d2669eac6';

abstract class _$SearchDayOfWeek extends $Notifier<int?> {
  int? build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<int?, int?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<int?, int?>,
              int?,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}

@ProviderFor(SearchLocation)
final searchLocationProvider = SearchLocationProvider._();

final class SearchLocationProvider
    extends $NotifierProvider<SearchLocation, String?> {
  SearchLocationProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'searchLocationProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$searchLocationHash();

  @$internal
  @override
  SearchLocation create() => SearchLocation();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(String? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<String?>(value),
    );
  }
}

String _$searchLocationHash() => r'75bc6c5e62b3e47da3e2ded7b20c90d38abfd6d8';

abstract class _$SearchLocation extends $Notifier<String?> {
  String? build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<String?, String?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<String?, String?>,
              String?,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
