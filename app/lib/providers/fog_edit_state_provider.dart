import 'package:fogdrop/models/fog.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'fog_edit_state_provider.g.dart';

@riverpod
class FogEditRequest extends _$FogEditRequest {
  @override
  Fog? build() => null;

  int? revision;

  void request(Fog fog, {int? expectedRevision}) {
    revision = expectedRevision;
    state = fog;
  }

  void clear() {
    revision = null;
    state = null;
  }
}
