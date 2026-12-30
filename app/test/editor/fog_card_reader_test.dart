import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/editor/fog_card_reader.dart';
import 'package:fogdrop/editor/fog_markdown_reader.dart';
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:fogdrop/theme/app_palette.dart';
import 'package:fogdrop/theme/design_tokens.dart';
import 'package:fogdrop/ui/components/managed_todo_badge.dart';

Widget _app(Widget child) => MaterialApp(
  theme: buildAppTheme(AppPalette.standard, Brightness.light),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  locale: const Locale('ja'),
  home: Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 360, child: child),
    ),
  ),
);

RenderParagraph _paragraph(WidgetTester tester, String text) =>
    tester.renderObject<RenderParagraph>(
      find.byWidgetPredicate(
        (widget) => widget is RichText && widget.text.toPlainText() == text,
      ),
    );

/// The middle of the character at [offset] of the block showing [text].
Offset _at(WidgetTester tester, String text, int offset) {
  final paragraph = _paragraph(tester, text);
  final box = paragraph
      .getBoxesForSelection(
        TextSelection(baseOffset: offset, extentOffset: offset + 1),
      )
      .first
      .toRect();
  return paragraph.localToGlobal(box.center);
}

void main() {
  testWidgets('bullets, numbers and tasks start their text at one column', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        const FogCardReader(
          markdown: '段落\n\n- 箇条書き\n  - 入れ子\n\n1. 一つ目\n2. 二つ目\n\n- [ ] タスク',
        ),
      ),
    );
    final left = tester.getTopLeft(find.byType(FogCardReader)).dx;
    double start(String text) =>
        _paragraph(tester, text).localToGlobal(Offset.zero).dx - left;

    expect(start('段落'), 0);
    expect(start('箇条書き'), AppList.column);
    expect(start('入れ子'), AppList.column * 2);
    expect(start('一つ目'), AppList.column);
    expect(start('タスク'), AppList.column);
    expect(find.text('1.'), findsOneWidget);
    expect(find.text('2.'), findsOneWidget);

    // The bullet sits on the middle of the letters of its line, like a
    // task checkbox.
    final dots = find.byKey(const ValueKey('fog-list-bullet'));
    expect(dots, findsNWidgets(2));
    final dot = tester.getRect(dots.first);
    expect(dot.size, const Size.square(AppList.bullet));
    final line = _paragraph(tester, '箇条書き');
    final top = line.localToGlobal(Offset.zero).dy;
    final baseline =
        top + line.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    final letters = baseline - 16 * 0.32;
    expect((dot.center.dy - letters).abs(), lessThanOrEqualTo(2.5));
  });

  testWidgets('tags, Drop links and web links open from a card', (
    tester,
  ) async {
    final tags = <String>[];
    final links = <String>[];
    await tester.pumpWidget(
      _app(
        FogCardReader(
          markdown: 'see [[Note 1]] #tag1 https://example.com/a',
          onTapTag: tags.add,
          onTapLink: links.add,
        ),
      ),
    );
    const text = 'see [[Note 1]] #tag1 https://example.com/a';
    await tester.tapAt(_at(tester, text, 8));
    await tester.tapAt(_at(tester, text, 17));
    expect(links, ['Note 1']);
    expect(tags, ['tag1']);

    final spans = <TextSpan>[];
    _paragraph(tester, text).text.visitChildren((span) {
      if (span is TextSpan && span.text != null) spans.add(span);
      return true;
    });
    final web = spans.singleWhere(
      (span) => span.text == 'https://example.com/a',
    );
    expect(web.recognizer, isA<TapGestureRecognizer>());
    expect(web.style?.decoration, TextDecoration.underline);
    final plain = spans.singleWhere((span) => span.text == 'see ');
    expect(plain.recognizer, isNull);
  });

  testWidgets('ticking a task reports the changed Markdown', (tester) async {
    final changed = <String>[];
    await tester.pumpWidget(
      _app(
        FogCardReader(markdown: '- [ ] 牛乳\n- [x] 卵', onTaskToggle: changed.add),
      ),
    );
    await tester.tap(find.byType(Checkbox).first);
    expect(changed, ['- [x] 牛乳\n- [x] 卵']);

    // A finished task is struck through.
    final done = <TextSpan>[];
    _paragraph(tester, '卵').text.visitChildren((span) {
      if (span is TextSpan && span.text == '卵') done.add(span);
      return true;
    });
    expect(
      done.single.style?.decoration?.contains(TextDecoration.lineThrough),
      isTrue,
    );
  });

  testWidgets('a card that cannot be written shows tasks without controls', (
    tester,
  ) async {
    await tester.pumpWidget(_app(const FogCardReader(markdown: '- [ ] 牛乳')));
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).onChanged, isNull);
  });

  testWidgets('managed tasks keep their row, checkbox and badge', (
    tester,
  ) async {
    final changed = <String>[];
    await tester.pumpWidget(
      _app(
        FogCardReader(markdown: '- TODO 洗濯物を取り込む', onTaskToggle: changed.add),
      ),
    );
    expect(find.byType(ManagedTodoBadge), findsOneWidget);
    expect(find.text('洗濯物を取り込む', findRichText: true), findsOneWidget);
    await tester.tap(find.byType(Checkbox));
    expect(changed, ['- DONE 洗濯物を取り込む']);
  });

  testWidgets('code blocks and image alt text draw in the code box', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        const FogCardReader(
          markdown:
              '```\nfinal x = 1;\n```\n\n![写真](https://example.com/p.png)',
        ),
      ),
    );
    final boxes = find.byKey(const ValueKey('fog-code-block'));
    expect(boxes, findsNWidgets(2));
    for (final text in ['final x = 1;', '写真']) {
      expect(
        find.descendant(
          of: boxes,
          matching: find.text(text, findRichText: true),
        ),
        findsOneWidget,
      );
    }
    // A posted image address is never fetched in a card.
    expect(find.byType(Image), findsNothing);
  });

  testWidgets(
    'a long press selects text and a tap elsewhere ends it',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              padding: const EdgeInsets.only(top: 200),
              children: const [
                Card(child: FogCardReader(markdown: 'first card text')),
                Card(child: FogCardReader(markdown: 'second card text')),
              ],
            ),
          ),
        ),
      );
      final gesture = await tester.startGesture(
        _at(tester, 'first card text', 2),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Copy'), findsOneWidget);

      await tester.tapAt(const Offset(5, 5));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Copy'), findsNothing);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets('cards build far fewer widgets than a reader per card', (
    tester,
  ) async {
    const body = '## 見出し\n\n- [ ] タスク\n- 箇条書き\n\n#タグ [[リンク]]';
    int count(Widget reader) {
      var n = 0;
      void visit(Element element) {
        n++;
        element.visitChildren(visit);
      }

      tester.element(find.byWidget(reader)).visitChildren(visit);
      return n;
    }

    const light = FogCardReader(markdown: body);
    await tester.pumpWidget(_app(light));
    final lightCount = count(light);
    final full = FogMarkdownReader(markdown: body, onTaskToggle: (_) {});
    await tester.pumpWidget(_app(full));
    expect(lightCount * 2, lessThan(count(full)));
  });
}
