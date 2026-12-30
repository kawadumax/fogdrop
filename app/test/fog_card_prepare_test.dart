import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/editor/fog_card_reader.dart';
import 'package:fogdrop/editor/stored_body.dart';

void main() {
  testWidgets('a card body is parsed while idle, before it is built', (
    tester,
  ) async {
    final stored = StoredBody.encode('- [ ] 牛乳を買う\n- [x] 洗濯 #家事 [[買い物]]');
    expect(fogCardPrepared(stored), isFalse);
    prepareFogCardInIdle(stored);
    expect(fogCardPrepared(stored), isFalse, reason: 'waits for idle time');
    // Scheduler tasks run from the event loop between frames.
    await tester.pump(const Duration(milliseconds: 1));
    expect(fogCardPrepared(stored), isTrue);

    // The card then shows the same text it would have parsed itself.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FogCardReader(markdown: fogCardTextOf(stored).body),
        ),
      ),
    );
    expect(find.textContaining('牛乳を買う'), findsOneWidget);
    expect(find.textContaining('洗濯'), findsOneWidget);
  });

  test('stored bodies decode to the same card text as before', () {
    for (final markdown in ['本文 #tag', '', '# 見出し\n\n**太字**']) {
      final stored = StoredBody.encode(markdown);
      final text = fogCardTextOf(stored);
      expect(text.plain, StoredBody.markdownForReading(stored));
      expect(identical(fogCardTextOf(stored), text), isTrue);
    }
  });
}
