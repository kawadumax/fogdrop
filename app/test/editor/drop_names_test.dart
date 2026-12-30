import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/editor/drop_names.dart';
import 'package:fogdrop/editor/stored_body.dart';
import 'package:fogdrop/repositories/d1_drop_repository.dart';
import 'package:fogdrop/models/drop_data.dart';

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
  test('names follow the same cases as the Worker (#181)', () {
    final cases =
        jsonDecode(
              File(
                '../server/worker/src/drop_name_cases.json',
              ).readAsStringSync(),
            )
            as List;
    expect(cases, isNotEmpty);
    for (final entry in cases.cast<Map<String, dynamic>>()) {
      expect(
        dropNameKey(entry['name'] as String),
        entry['key'],
        reason: entry['name'] as String,
      );
    }
  });

  test('width is not folded', () {
    expect(sameDropName('ABC', 'ＡＢＣ'), isFalse);
    expect(sameDropName('ﾃｽﾄ', 'テスト'), isFalse);
    expect(sameDropName('#Beans', ' beans '), isTrue);
  });

  test('a name finds its Drop, an exact title first', () {
    final drops = [
      _drop('upper', 'Beans'),
      _drop('exact', 'beans'),
      _drop('wide', 'Ｂｅａｎｓ'),
      _drop('untitled', null),
    ];
    expect(dropNamed(drops, 'beans')?.id, 'exact');
    expect(dropNamed(drops, 'Beans')?.id, 'upper');
    expect(dropNamed(drops, '#BEANS')?.id, 'upper');
    expect(dropNamed(drops, 'ｂｅａｎｓ')?.id, 'wide');
    expect(dropNamed(drops, 'tea'), isNull);
    expect(dropNamed(drops, '#'), isNull);
  });

  test('a Drop keeps the name key the Worker sent with it', () {
    Map<String, dynamic> row(String title, [String? key]) => {
      'id': 'a',
      'title': title,
      'body': '',
      'tags': <String>[],
      'is_bookmarked': false,
      'created_at_ms': 1,
      'updated_at_ms': 1,
      'revision': 1,
      'name_key': ?key,
    };
    final sent = DropSnapshot.fromJson(row(' Beans ', 'beans')).drop;
    expect(sent.nameKey, 'beans');
    expect(dropTitleKey(sent), 'beans');
    // A Drop from an older Worker, or from elsewhere, derives the same key.
    final derived = DropSnapshot.fromJson(row(' #Beans ')).drop;
    expect(derived.nameKey, isNull);
    expect(dropTitleKey(derived), 'beans');
    expect(dropNamed([sent], 'BEANS')?.id, 'a');
  });
}
