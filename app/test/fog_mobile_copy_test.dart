import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/editor/fog_markdown_reader.dart';
import 'package:super_editor/super_editor.dart';

void main() {
  testWidgets(
    'Android long press copies a link or selects only this Fog',
    (tester) async {
      final copied = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied.add((call.arguments as Map)['text'] as String);
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      const link = 'https://example.com/article';
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SelectionArea(
              child: SingleChildScrollView(
                child: Padding(
                  padding: EdgeInsets.all(100),
                  child: Column(
                    children: [
                      FogMarkdownReader(markdown: 'One Fog\n\n$link'),
                      FogMarkdownReader(markdown: 'Another Fog'),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final readers = find.byType(SuperReader);
      final first = tester.widget<SuperReader>(readers.first);
      final another = tester.widget<SuperReader>(readers.last);
      final linkText = find.text(link, findRichText: true);
      expect(linkText, findsOneWidget);
      await tester.longPressAt(
        tester.getTopLeft(linkText) + const Offset(24, 10),
      );
      await tester.pumpAndSettle();
      expect(find.text('Copy'), findsOneWidget);
      expect(find.text('Select all'), findsOneWidget);
      expect(first.editor.composer.selection?.isCollapsed, isFalse);

      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();
      expect(copied.single, 'https');

      await tester.longPressAt(
        tester.getTopLeft(linkText) + const Offset(24, 10),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select all'));
      await tester.pumpAndSettle();
      expect(
        first.editor.composer.selection?.base.nodeId,
        first.editor.document.first.id,
      );
      expect(
        first.editor.composer.selection?.extent.nodeId,
        first.editor.document.last.id,
      );
      expect(another.editor.composer.selection, isNull);

      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();
      expect(copied.last, contains('One Fog'));
      expect(copied.last, contains(link));
      expect(copied.last, isNot(contains('Another Fog')));

      await tester.tapAt(const Offset(24, 440));
      await tester.pumpAndSettle();
      expect(first.editor.composer.selection, isNull);
      expect(find.text('Copy'), findsNothing);

      await tester.longPressAt(
        tester.getTopLeft(linkText) + const Offset(24, 10),
      );
      await tester.pumpAndSettle();
      expect(find.text('Copy'), findsOneWidget);
      final neighbor = find.text('Another Fog', findRichText: true);
      await tester.tapAt(tester.getTopLeft(neighbor) + const Offset(24, 10));
      await tester.pumpAndSettle();
      expect(first.editor.composer.selection, isNull);
      expect(find.text('Copy'), findsNothing);
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );
}
