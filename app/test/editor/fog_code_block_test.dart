import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/editor/fog_code_block.dart';
import 'package:fogdrop/editor/fog_markdown_reader.dart';
import 'package:fogdrop/editor/fog_markdown_style.dart';
import 'package:fogdrop/theme/app_palette.dart';
import 'package:fogdrop/theme/design_tokens.dart';
import 'package:super_editor/super_editor.dart';

/// Finds the first text span (at any depth) whose text contains [needle].
TextStyle? _styleOf(WidgetTester tester, String needle) {
  TextStyle? found;
  void visit(InlineSpan span, TextStyle? inherited) {
    if (found != null || span is! TextSpan) return;
    final style = inherited?.merge(span.style) ?? span.style;
    if ((span.text ?? '').contains(needle)) {
      found = style;
      return;
    }
    for (final child in span.children ?? const <InlineSpan>[]) {
      visit(child, style);
    }
  }

  for (final paragraph
      in tester.allRenderObjects.whereType<RenderParagraph>()) {
    visit(paragraph.text, null);
    if (found != null) break;
  }
  return found;
}

Widget _app(Widget child, {Brightness brightness = Brightness.light}) =>
    MaterialApp(
      theme: buildAppTheme(AppPalette.standard, brightness),
      home: Scaffold(body: SingleChildScrollView(child: child)),
    );

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('a fenced code block in a Fog renders as a code box '
        '($brightness)', (tester) async {
      await tester.pumpWidget(
        _app(
          const FogMarkdownReader(
            markdown: 'Before\n\n```\nlet answer = 42;\n```\n\nAfter',
          ),
          brightness: brightness,
        ),
      );
      await tester.pumpAndSettle();

      final box = find.byKey(const ValueKey('fog-code-block'));
      expect(box, findsOneWidget);
      expect(find.byType(FogCodeBlock), findsOneWidget);

      final theme = Theme.of(tester.element(box));
      final decoration =
          tester.widget<DecoratedBox>(box).decoration as BoxDecoration;
      expect(decoration.color, AppColors.of(theme).codeBackground);
      expect(decoration.borderRadius, AppRadius.controlAll);

      // The code is inside the box, in the bundled monospace face.
      expect(
        find.descendant(
          of: find.byType(FogCodeBlock),
          matching: find.textContaining('let answer', findRichText: true),
        ),
        findsOneWidget,
      );
      final code = _styleOf(tester, 'let answer');
      expect(code?.fontFamily, AppText.monoFamily);
      expect(code?.fontSize, AppText.code.fontSize);
      // No empty last line from the newline before the closing fence.
      final codeText = tester.renderObject<RenderParagraph>(
        find.descendant(
          of: find.byType(FogCodeBlock),
          matching: find.byWidgetPredicate((widget) => widget is RichText),
        ),
      );
      expect(codeText.text.toPlainText(), 'let answer = 42;');
      // The box carries the fill, so the text itself has none.
      expect(code?.backgroundColor, isNull);

      // Ordinary paragraphs stay outside the box and keep the body face.
      expect(
        find.descendant(
          of: find.byType(FogCodeBlock),
          matching: find.textContaining('Before', findRichText: true),
        ),
        findsNothing,
      );
      expect(_styleOf(tester, 'Before')?.fontFamily, isNot(AppText.monoFamily));
    });
  }

  testWidgets('inline code in a Fog uses the monospace face and code fill', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(const FogMarkdownReader(markdown: 'Run `fogdrop sync` now')),
    );
    await tester.pumpAndSettle();

    final theme = Theme.of(tester.element(find.byType(FogMarkdownReader)));
    final code = _styleOf(tester, 'fogdrop sync');
    expect(code?.fontFamily, AppText.monoFamily);
    expect(code?.backgroundColor, AppColors.of(theme).codeBackground);
    expect(_styleOf(tester, 'Run')?.backgroundColor, isNull);
    expect(find.byKey(const ValueKey('fog-code-block')), findsNothing);
  });

  testWidgets(
    'a code block stays editable inside the box',
    (tester) async {
      final document = MutableDocument(
        nodes: [
          ParagraphNode(id: 'intro', text: AttributedText('Notes')),
          ParagraphNode(
            id: 'code',
            text: AttributedText('fn main() {}'),
            metadata: const {NodeMetadata.blockType: codeAttribution},
          ),
        ],
      );
      final composer = MutableDocumentComposer();
      final editor = createDefaultDocumentEditor(
        document: document,
        composer: composer,
      );
      addTearDown(composer.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(AppPalette.standard, Brightness.light),
          home: Scaffold(
            body: SuperEditor(
              editor: editor,
              stylesheet: defaultStylesheet.copyWith(
                addRulesAfter: [fogCodeBlockStyleRule],
              ),
              componentBuilders: const [
                FogCodeBlockComponentBuilder(),
                ...defaultComponentBuilders,
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('fog-code-block')), findsOneWidget);
      expect(_styleOf(tester, 'fn main')?.fontFamily, AppText.monoFamily);

      // A tap on the code reaches the editor through the box, so the caret
      // lands in the code block. (super_editor's test robot looks only one
      // wrapper deep, so this taps the text directly.)
      await tester.tapAt(
        tester.getCenter(find.textContaining('fn main', findRichText: true)),
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(composer.selection?.extent.nodeId, 'code');
      await tester.pumpWidget(const SizedBox());
    },
    variant: TargetPlatformVariant.desktop(),
  );
}
