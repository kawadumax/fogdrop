import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/editor/fog_references.dart';
import 'package:fogdrop/editor/stored_body.dart';

void main() {
  test('a Drop keeps only the tags written in its body (#119)', () {
    expect(StoredBody.tags('今日は #work と #点検 #work'), ['work', '点検']);
    // A tag removed from the body is gone, not carried over.
    expect(StoredBody.tags('今日は #点検 だけ'), ['点検']);
    expect(StoredBody.tags('タグなし'), isEmpty);
  });

  test('a Drop reads tags by the same rule as a Fog (#163)', () {
    const cases = [
      '#foo-bar と #한국어 と #café',
      'C# と issue#12 と https://example.com/#frag',
      'コード `#code` と [#link](https://example.com) は #tag だけ',
      '```\n#fenced\n```\n\n#after',
      '- [ ] #todo の中\n\n> #quote',
    ];
    for (final body in cases) {
      expect(
        StoredBody.tags(body),
        FogReferences.values(body, FogReferenceKind.tag).toList(),
        reason: body,
      );
    }
    expect(StoredBody.tags(cases[0]), ['foo-bar', '한국어', 'café']);
    expect(StoredBody.tags(cases[1]), isEmpty);
    expect(StoredBody.tags(cases[2]), ['tag']);
    expect(StoredBody.tags(cases[3]), ['after']);
  });

  test('a long Drop keeps its tags', () {
    final body = '#first\n\n${'あ' * 40001}\n\n#last と C#';
    expect(StoredBody.tags(body), ['first', 'last']);
  });
}
