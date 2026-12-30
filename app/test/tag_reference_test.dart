import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/editor/stored_body.dart';
import 'package:fogdrop/models/drop_data.dart';
import 'package:fogdrop/ui/components/daily_note_actions.dart';

DropData _drop(String id, String? title) => DropData(
  id: id,
  title: title,
  content: StoredBody.encode(''),
  tags: const [],
  isBookmarked: false,
  createdAt: 1,
  updatedAt: 1,
);

void main() {
  test('a tag stands for the Drop titled with it (#163)', () {
    final drops = [
      _drop('upper', 'Fogdrop'),
      _drop('hash', '#旅行'),
      _drop('exact', 'fogdrop'),
      _drop('untitled', null),
    ];
    expect(dropForTag(drops, 'fogdrop')?.id, 'exact');
    expect(dropForTag(drops, 'FOGDROP')?.id, 'upper');
    expect(dropForTag(drops, '旅行')?.id, 'hash');
    expect(dropForTag(drops, '#旅行')?.id, 'hash');
    expect(dropForTag(drops, 'other'), isNull);
    expect(dropForTag(drops, '  '), isNull);
  });
}
