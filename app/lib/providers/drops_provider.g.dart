// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'drops_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(DropsNotifier)
final dropsProvider = DropsNotifierProvider._();

final class DropsNotifierProvider
    extends $AsyncNotifierProvider<DropsNotifier, List<DropData>> {
  DropsNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'dropsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$dropsNotifierHash();

  @$internal
  @override
  DropsNotifier create() => DropsNotifier();
}

String _$dropsNotifierHash() => r'3a883b42499a4eb04e14f4b0d50c9e1b508382e2';

abstract class _$DropsNotifier extends $AsyncNotifier<List<DropData>> {
  FutureOr<List<DropData>> build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<AsyncValue<List<DropData>>, List<DropData>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<List<DropData>>, List<DropData>>,
              AsyncValue<List<DropData>>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
