// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'fog_edit_state_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(FogEditRequest)
final fogEditRequestProvider = FogEditRequestProvider._();

final class FogEditRequestProvider
    extends $NotifierProvider<FogEditRequest, Fog?> {
  FogEditRequestProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'fogEditRequestProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$fogEditRequestHash();

  @$internal
  @override
  FogEditRequest create() => FogEditRequest();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Fog? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Fog?>(value),
    );
  }
}

String _$fogEditRequestHash() => r'6c24d7eb7698484d7cb9ec0cb943f32712707cd8';

abstract class _$FogEditRequest extends $Notifier<Fog?> {
  Fog? build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<Fog?, Fog?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Fog?, Fog?>,
              Fog?,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
