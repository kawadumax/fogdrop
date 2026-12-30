// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'fogs_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(FogsNotifier)
final fogsProvider = FogsNotifierProvider._();

final class FogsNotifierProvider
    extends $AsyncNotifierProvider<FogsNotifier, List<TimelineItem>> {
  FogsNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'fogsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$fogsNotifierHash();

  @$internal
  @override
  FogsNotifier create() => FogsNotifier();
}

String _$fogsNotifierHash() => r'f134b158c4516d14528aab5410dc295ba85028a9';

abstract class _$FogsNotifier extends $AsyncNotifier<List<TimelineItem>> {
  FutureOr<List<TimelineItem>> build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref =
        this.ref as $Ref<AsyncValue<List<TimelineItem>>, List<TimelineItem>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<List<TimelineItem>>, List<TimelineItem>>,
              AsyncValue<List<TimelineItem>>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
