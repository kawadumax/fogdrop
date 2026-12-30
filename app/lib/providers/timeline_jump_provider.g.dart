// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'timeline_jump_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(TimelineJumpNotifier)
final timelineJumpProvider = TimelineJumpNotifierProvider._();

final class TimelineJumpNotifierProvider
    extends $NotifierProvider<TimelineJumpNotifier, DateTime?> {
  TimelineJumpNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'timelineJumpProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$timelineJumpNotifierHash();

  @$internal
  @override
  TimelineJumpNotifier create() => TimelineJumpNotifier();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(DateTime? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<DateTime?>(value),
    );
  }
}

String _$timelineJumpNotifierHash() =>
    r'934a5dc5658fe70424256dcae45401632ee566ec';

abstract class _$TimelineJumpNotifier extends $Notifier<DateTime?> {
  DateTime? build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<DateTime?, DateTime?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<DateTime?, DateTime?>,
              DateTime?,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
