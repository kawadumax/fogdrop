// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'drop_context_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(dropContextApi)
final dropContextApiProvider = DropContextApiProvider._();

final class DropContextApiProvider
    extends $FunctionalProvider<DropContextApi, DropContextApi, DropContextApi>
    with $Provider<DropContextApi> {
  DropContextApiProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'dropContextApiProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$dropContextApiHash();

  @$internal
  @override
  $ProviderElement<DropContextApi> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  DropContextApi create(Ref ref) {
    return dropContextApi(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(DropContextApi value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<DropContextApi>(value),
    );
  }
}

String _$dropContextApiHash() => r'73cc7330177afab883fe8264c8f700cb0d60701f';

/// Dropエディタの特定インスタンスに対する現在のコンテキストクエリを管理するNotifier。

@ProviderFor(DropContextQuery)
final dropContextQueryProvider = DropContextQueryFamily._();

/// Dropエディタの特定インスタンスに対する現在のコンテキストクエリを管理するNotifier。
final class DropContextQueryProvider
    extends $NotifierProvider<DropContextQuery, String> {
  /// Dropエディタの特定インスタンスに対する現在のコンテキストクエリを管理するNotifier。
  DropContextQueryProvider._({
    required DropContextQueryFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'dropContextQueryProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$dropContextQueryHash();

  @override
  String toString() {
    return r'dropContextQueryProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  DropContextQuery create() => DropContextQuery();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(String value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<String>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is DropContextQueryProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$dropContextQueryHash() => r'6f36981215bf3137d0d5f95e73d99fccadf65c17';

/// Dropエディタの特定インスタンスに対する現在のコンテキストクエリを管理するNotifier。

final class DropContextQueryFamily extends $Family
    with
        $ClassFamilyOverride<DropContextQuery, String, String, String, String> {
  DropContextQueryFamily._()
    : super(
        retry: null,
        name: r'dropContextQueryProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Dropエディタの特定インスタンスに対する現在のコンテキストクエリを管理するNotifier。

  DropContextQueryProvider call(String instanceId) =>
      DropContextQueryProvider._(argument: instanceId, from: this);

  @override
  String toString() => r'dropContextQueryProvider';
}

/// Dropエディタの特定インスタンスに対する現在のコンテキストクエリを管理するNotifier。

abstract class _$DropContextQuery extends $Notifier<String> {
  late final _$args = ref.$arg as String;
  String get instanceId => _$args;

  String build(String instanceId);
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
    element.handleCreate(ref, () => build(_$args));
  }
}

/// 現在のコンテキストクエリに基づいてFog検索結果を取得するProvider。

@ProviderFor(dropContextResults)
final dropContextResultsProvider = DropContextResultsFamily._();

/// 現在のコンテキストクエリに基づいてFog検索結果を取得するProvider。

final class DropContextResultsProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<SearchResult>>,
          List<SearchResult>,
          FutureOr<List<SearchResult>>
        >
    with
        $FutureModifier<List<SearchResult>>,
        $FutureProvider<List<SearchResult>> {
  /// 現在のコンテキストクエリに基づいてFog検索結果を取得するProvider。
  DropContextResultsProvider._({
    required DropContextResultsFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'dropContextResultsProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$dropContextResultsHash();

  @override
  String toString() {
    return r'dropContextResultsProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<List<SearchResult>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<List<SearchResult>> create(Ref ref) {
    final argument = this.argument as String;
    return dropContextResults(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is DropContextResultsProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$dropContextResultsHash() =>
    r'5bcf9b1dbe9b86f6bdaf9f3b4ae22e4aabd927e0';

/// 現在のコンテキストクエリに基づいてFog検索結果を取得するProvider。

final class DropContextResultsFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<List<SearchResult>>, String> {
  DropContextResultsFamily._()
    : super(
        retry: null,
        name: r'dropContextResultsProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// 現在のコンテキストクエリに基づいてFog検索結果を取得するProvider。

  DropContextResultsProvider call(String instanceId) =>
      DropContextResultsProvider._(argument: instanceId, from: this);

  @override
  String toString() => r'dropContextResultsProvider';
}
