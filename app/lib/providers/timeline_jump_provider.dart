import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'timeline_jump_provider.g.dart';

@riverpod
class TimelineJumpNotifier extends _$TimelineJumpNotifier {
  @override
  DateTime? build() {
    return null; // Initially no jump target
  }

  void jumpToDate(DateTime date) {
    state = date;
  }
}
