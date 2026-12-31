import 'package:fogdrop/theme/app_typography.dart'
    show appJapaneseFontFallbacks;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/editor/fogdrop_editor.dart';
import 'package:fogdrop/editor/fog_markdown_reader.dart';
import 'package:fogdrop/editor/fog_markdown_style.dart';
import 'package:super_editor/super_editor.dart';
import 'package:super_editor/super_editor_test.dart';

void main() {
  testWidgets('Fog capture tools insert [[]] with the caret inside', (t) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FogdropEditor(
            controller: controller,
            captureChrome: const FogCaptureChrome(
              hint: 'Jot',
              submit: SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    final link = find.byKey(const ValueKey('fog-insert-link'));
    expect(link, findsOneWidget);
    await t.tap(link);
    await t.pump();
    final editor = t.widget<SuperEditor>(find.byType(SuperEditor));
    final node = editor.editor.document.getNodeAt(0)! as TextNode;
    expect(node.text.toPlainText(), '[[]]');
    final caret =
        editor.editor.composer.selection!.extent.nodePosition
            as TextNodePosition;
    expect(caret.offset, 2);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('Fog capture tools indent bullets and checklist rows (#4)', (
    t,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FogdropEditor(
            controller: controller,
            compact: true,
            captureChrome: const FogCaptureChrome(
              hint: 'Jot',
              submit: SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    final editor = t.widget<SuperEditor>(find.byType(SuperEditor));
    final document = editor.editor.document;
    final rows = <DocumentNode>[
      ListItemNode.unordered(id: 'eggs', text: AttributedText('Eggs')),
      ListItemNode.unordered(id: 'milk', text: AttributedText('Milk')),
      TaskNode(id: 'call', text: AttributedText('Call'), isComplete: false),
      TaskNode(id: 'book', text: AttributedText('Book'), isComplete: false),
    ];
    editor.editor.execute([
      ReplaceNodeRequest(
        existingNodeId: document.first.id,
        newNode: rows.first,
      ),
      for (var i = 1; i < rows.length; i++)
        InsertNodeAfterNodeRequest(
          existingNodeId: rows[i - 1].id,
          newNode: rows[i],
        ),
    ]);
    await t.pump();
    Future<void> tapOn(String id, String tooltip) async {
      editor.editor.execute([
        ChangeSelectionRequest(
          DocumentSelection.collapsed(
            position: DocumentPosition(
              nodeId: id,
              nodePosition: const TextNodePosition(offset: 0),
            ),
          ),
          SelectionChangeType.placeCaret,
          SelectionReason.userInteraction,
        ),
      ]);
      await t.tap(find.byTooltip(tooltip));
      await t.pump();
    }

    await tapOn('milk', 'Indent');
    await tapOn('book', 'Indent');
    expect((document.getNodeById('milk')! as ListItemNode).indent, 1);
    expect((document.getNodeById('book')! as TaskNode).indent, 1);

    await tapOn('book', 'Outdent');
    expect((document.getNodeById('book')! as TaskNode).indent, 0);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'tapping the blank Drop writing area opens the Android IME',
    (t) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                FogdropEditor(
                  controller: controller,
                  dropBody: true,
                  asSliver: true,
                ),
              ],
            ),
          ),
        ),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      final editor = t.widget<SuperEditor>(find.byType(SuperEditor));
      final firstLine = find.byType(TextComponent);
      await t.tapAt(t.getBottomLeft(firstLine) + const Offset(14, 46));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(editor.focusNode!.hasFocus, isTrue);
      expect(editor.editor.composer.selection, isNotNull);
      expect(t.testTextInput.isVisible, isTrue);
      final client = imeClientGetter();
      final before = client.currentTextEditingValue!;
      final caret = before.selection.extentOffset;
      const input = '日本語の最初の一行';
      client.updateEditingValueWithDeltas([
        TextEditingDeltaInsertion(
          oldText: before.text,
          textInserted: input,
          insertionOffset: caret,
          selection: TextSelection.collapsed(offset: caret + input.length),
          composing: TextRange.empty,
        ),
      ]);
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(controller.text.trim(), '日本語の最初の一行');
      await t.pumpWidget(const SizedBox());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets('saved Drop defaults to visual for ordinary lines and lists', (
    t,
  ) async {
    const original = '# 見出し\n\n一行目\n二行目\n\n- 一つ\n- **二つ**';
    final controller = TextEditingController(text: original);
    addTearDown(controller.dispose);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FogdropEditor(controller: controller, dropBody: true),
        ),
      ),
    );
    await t.pump();
    expect(find.byType(SuperEditor), findsOneWidget);
    expect(controller.text, original);
    expect(find.byKey(const ValueKey('markdown-source-field')), findsNothing);
    // Viewing the Markdown reads it out without changing the draft.
    await t.tap(find.byKey(const ValueKey('editor-markdown-menu')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('editor-view-markdown')));
    await t.pumpAndSettle();
    final shown = t.widget<SelectableText>(
      find.byKey(const ValueKey('markdown-view-text')),
    );
    expect(shown.data, contains('**二つ**'));
    await t.tap(find.text('Close'));
    await t.pumpAndSettle();
    expect(controller.text, original);
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FogdropEditor(controller: controller, dropBody: true),
        ),
      ),
    );
    await t.pump();
    expect(find.byType(SuperEditor), findsOneWidget);
    expect(controller.text, original);
  });

  test(
    'Drop visual round trip tolerates terminal whitespace without losing source',
    () {
      for (final value in [
        '本文\n\n',
        '一行目\n二行目\n\n',
        '一行目\r\n二行目\r\n\r\n',
        '本文  \n',
        '本文\n \t\n',
        '- [ ] TODO\n\n',
        '- [x] TODO\n\n\n',
        '[[参照]]\n\n',
      ]) {
        expect(
          editableMarkdown(value, preferDropVisual: true),
          isNotNull,
          reason: value,
        );
      }
      expect(
        editableMarkdown('本文\n\n<!-- 重要 -->\n\n', preferDropVisual: true),
        isNull,
      );
    },
  );

  test('Drop fallback still protects unsupported content', () {
    expect(editableMarkdown('行一\n行二'), isNull);
    expect(
      editableMarkdown(
        '本文 ![画像](https://example.com/image.png)',
        preferDropVisual: true,
      ),
      isNull,
    );
    expect(editableMarkdown('本文\n\n<!--保持-->', preferDropVisual: true), isNull);
    expect(
      editableMarkdown(
        '本文\n\n[参照]: https://example.com',
        preferDropVisual: true,
      ),
      isNull,
    );
  });

  testWidgets(
    'document typography follows the effective app locale in both editors and reader',
    (t) async {
      final controller = TextEditingController(text: '直 骨 辻 葛');
      final theme = ThemeData(fontFamily: 'Inter');
      t.binding.platformDispatcher.localesTestValue = const [
        Locale('ja', 'JP'),
      ];
      addTearDown(t.binding.platformDispatcher.clearLocalesTestValue);
      final language = ValueNotifier<Locale?>(const Locale('en'));
      await t.pumpWidget(
        ValueListenableBuilder(
          valueListenable: language,
          builder: (_, locale, _) => MaterialApp(
            locale: locale,
            supportedLocales: const [Locale('en'), Locale('ja')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            theme: theme,
            home: Scaffold(
              body: Column(
                children: [
                  Expanded(child: FogdropEditor(controller: controller)),
                  Expanded(
                    child: FogdropEditor(controller: controller, compact: true),
                  ),
                  const FogMarkdownReader(markdown: '直 骨 辻 葛'),
                ],
              ),
            ),
          ),
        ),
      );

      const style = TextStyle(
        fontFamily: 'monospace',
        fontFamilyFallback: ['TestOtherFont'],
      );
      Iterable<TextStyle> styles() sync* {
        for (final editor in t.widgetList<SuperEditor>(
          find.byType(SuperEditor),
        )) {
          yield editor.stylesheet.inlineTextStyler({}, style);
        }
        yield t
            .widget<SuperReader>(find.byType(SuperReader))
            .stylesheet
            .inlineTextStyler({}, style);
      }

      void expectJapanese(bool japanese) {
        expect(styles(), hasLength(3));
        for (final styled in styles()) {
          expect(styled.locale, japanese ? const Locale('ja') : null);
          expect(styled.fontFamily, 'monospace');
          expect(
            styled.fontFamilyFallback,
            japanese
                ? [...appJapaneseFontFallbacks, 'TestOtherFont']
                : ['TestOtherFont'],
          );
        }
      }

      await t.pumpAndSettle();
      expectJapanese(false);
      language.value = const Locale('ja');
      await t.pumpAndSettle();
      expectJapanese(true);
      language.value = const Locale('en');
      await t.pumpAndSettle();
      expectJapanese(false);
      language.value = null; // System mode resolves the Japanese OS locale.
      await t.pumpAndSettle();
      expectJapanese(true);
      expect(controller.text, '直 骨 辻 葛');
      await t.pumpWidget(const SizedBox.shrink());
      controller.dispose();
      language.dispose();
    },
  );

  test('regular Japanese Markdown stays visual; lossy notes stay source', () {
    const line = 'ふつうのメモ #記録 [[見出し]]';
    for (final source in ['', line, '$line\n', '# 見出し\n\n**太字**']) {
      expect(editableMarkdown(source), isNotNull, reason: source);
    }
    for (final source in [
      '本文\n\n<!-- 消さない注記 -->',
      '![外部画像](https://example.org/image.png)',
      '[名前][ref]\n\n[ref]: https://example.org',
    ]) {
      expect(editableMarkdown(source), isNull, reason: source);
    }
  });

  testWidgets(
    'selection and viewing Markdown never rewrite unchanged Markdown',
    (t) async {
      const initial = '日本語 #記録 [[見出し]]\n';
      final controller = TextEditingController(text: initial);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(body: FogdropEditor(controller: controller)),
        ),
      );
      await t.pumpAndSettle();
      final doc = SuperEditorInspector.findDocument()!;
      final node = doc.getNodeAt(0)!;
      await t.tapAtDocumentPosition(
        DocumentPosition(nodeId: node.id, nodePosition: node.endPosition),
      );
      await t.pump();
      expect(controller.text, initial);
      await t.tap(find.byKey(const ValueKey('editor-markdown-menu')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      await t.tap(find.byKey(const ValueKey('editor-view-markdown')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(
        t
            .widget<SelectableText>(
              find.byKey(const ValueKey('markdown-view-text')),
            )
            .data,
        initial.trim(),
      );
      await t.tap(find.text('Close'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(controller.text, initial);
      await t.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    },
  );

  testWidgets(
    'visual English/Japanese input, formatting and list commands serialize',
    (t) async {
      final controller = TextEditingController(text: '* 一つ');
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(body: FogdropEditor(controller: controller)),
        ),
      );
      await t.pumpAndSettle();
      final doc = SuperEditorInspector.findDocument()!;
      final node = doc.getNodeAt(0)!;
      await t.tapAtDocumentPosition(
        DocumentPosition(nodeId: node.id, nodePosition: node.endPosition),
      );
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
      expect(doc.nodeCount, 2);
      final client = imeClientGetter();
      final state = client.currentTextEditingValue!;
      final caret = state.selection.extentOffset;
      const text = '追加 #記録 [[最初]]';
      client.updateEditingValueWithDeltas([
        TextEditingDeltaInsertion(
          oldText: state.text,
          textInserted: text,
          insertionOffset: caret,
          selection: TextSelection.collapsed(offset: caret + text.length),
          composing: TextRange.empty,
        ),
      ]);
      await t.pump();
      expect(controller.text, contains('* $text'));
      await t.tap(find.byTooltip('Undo'));
      await t.pump();
      expect(controller.text, isNot(contains(text)));
      await t.tap(find.byTooltip('Redo'));
      await t.pump();
      expect(controller.text, contains(text));

      final last = doc.getNodeAt(1)!;
      final editor = t.widget<SuperEditor>(find.byType(SuperEditor)).editor;
      editor.execute([
        ChangeSelectionRequest(
          DocumentSelection(
            base: DocumentPosition(
              nodeId: last.id,
              nodePosition: last.beginningPosition,
            ),
            extent: DocumentPosition(
              nodeId: last.id,
              nodePosition: const TextNodePosition(offset: 2),
            ),
          ),
          SelectionChangeType.expandSelection,
          SelectionReason.userInteraction,
        ),
      ]);
      await t.pump();
      await t.tap(find.byTooltip('Bold'));
      await t.pump();
      expect(controller.text, contains('**追加** #記録 [[最初]]'));
      await t.tap(find.byTooltip('Indent'));
      await t.pump();
      expect((doc.getNodeAt(1) as ListItemNode).indent, 1);
      await t.tap(find.byTooltip('Outdent'));
      await t.pump();
      expect((doc.getNodeAt(1) as ListItemNode).indent, 0);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(seconds: 2));
      controller.dispose();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets(
    'bounded Super Editor grows with wrapping and Enter, then scrolls in place',
    (t) async {
      final controller = TextEditingController(text: '初めの行');
      final width = ValueNotifier<double>(760);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomLeft,
              child: ValueListenableBuilder(
                valueListenable: width,
                builder: (_, w, _) => ConstrainedBox(
                  constraints: BoxConstraints.tightFor(
                    width: w,
                  ).copyWith(maxHeight: 280),
                  child: FogdropEditor(
                    controller: controller,
                    compact: true,
                    growWithContent: true,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));
      final editor = find.byType(SuperEditor);
      final draft = find.byType(FogdropEditor);
      final instance = t.state(editor);
      final start = t.getSize(editor).height;
      expect(start, inInclusiveRange(48, 70));
      final editorRect = t.getRect(editor);
      final paragraphRect = t.getRect(find.byType(ParagraphComponent));
      expect(paragraphRect.left - editorRect.left, lessThan(20));
      expect(editorRect.right - paragraphRect.right, lessThan(20));
      final document = SuperEditorInspector.findDocument()!;
      final first = document.getNodeAt(0)!;
      await t.tapAtDocumentPosition(
        DocumentPosition(nodeId: first.id, nodePosition: first.endPosition),
      );
      await t.pump();
      final client = imeClientGetter();
      final before = client.currentTextEditingValue!;
      final caret = before.selection.extentOffset;
      final wrappedText = List.filled(15, '折り返します ').join();
      client.updateEditingValueWithDeltas([
        TextEditingDeltaInsertion(
          oldText: before.text,
          textInserted: wrappedText,
          insertionOffset: caret,
          selection: TextSelection.collapsed(
            offset: caret + wrappedText.length,
          ),
          composing: TextRange.empty,
        ),
      ]);
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));
      expect(document.nodeCount, 1);
      expect(controller.text, contains(wrappedText.trimRight()));
      final wider = t.getSize(editor).height;
      expect(wider, greaterThan(start));

      width.value = 330;
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));
      final narrower = t.getSize(editor).height;
      expect(narrower, greaterThan(wider));
      expect(t.state(editor), same(instance));

      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));
      expect(document.nodeCount, 2);
      expect(t.getSize(editor).height, greaterThan(narrower));

      for (var i = 0; i < 20; i++) {
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await t.pump();
      }
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));
      expect(t.getSize(draft).height, closeTo(280, 1));
      final scrollable = find
          .descendant(of: editor, matching: find.byType(Scrollable))
          .last;
      final scrollPosition = t.state<ScrollableState>(scrollable).position;
      expect(scrollPosition.maxScrollExtent, greaterThan(0));
      expect(scrollPosition.pixels, greaterThan(0));
      expect(t.state(editor), same(instance));
      expect(t.takeException(), isNull);

      await t.pumpWidget(const SizedBox.shrink());
      width.dispose();
      controller.dispose();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets(
    'caret follows the theme in focused visual and Markdown editing',
    (t) async {
      final draft = TextEditingController(text: 'Cursor');
      // Markdown the visual editor can't hold opens as source text.
      final raw = TextEditingController(text: '本文\n\n<!-- 注記 -->');
      final mode = ValueNotifier<ThemeMode>(ThemeMode.light);
      final source = ValueNotifier(false);
      await t.pumpWidget(
        ListenableBuilder(
          listenable: Listenable.merge([mode, source]),
          builder: (_, _) => MaterialApp(
            theme: ThemeData.light(),
            darkTheme: ThemeData.dark(),
            themeMode: mode.value,
            themeAnimationDuration: Duration.zero,
            home: Scaffold(
              body: FogdropEditor(
                key: ValueKey(source.value),
                controller: source.value ? raw : draft,
                autofocus: true,
              ),
            ),
          ),
        ),
      );

      await t.pump();
      final editor = find.byType(SuperEditor);
      final editorState = t.state(editor);
      final isAndroid = defaultTargetPlatform == TargetPlatform.android;
      Color visualCaret() => isAndroid
          ? t
                .widget<AndroidHandlesDocumentLayer>(
                  find.byType(AndroidHandlesDocumentLayer),
                )
                .caretColor!
          : t
                .widget<CaretDocumentOverlay>(find.byType(CaretDocumentOverlay))
                .caretStyle
                .color;

      void expectContrast(Color color, BuildContext context) {
        final scheme = Theme.of(context).colorScheme;
        expect(color, scheme.onSurface);
        final a = color.computeLuminance() + 0.05;
        final b = scheme.surface.computeLuminance() + 0.05;
        expect(a > b ? a / b : b / a, greaterThan(4.5));
        expect(a > b, scheme.brightness == Brightness.dark);
      }

      expect(t.widget<SuperEditor>(editor).focusNode!.hasFocus, isTrue);
      expectContrast(visualCaret(), t.element(editor));
      mode.value = ThemeMode.dark;
      await t.pump();
      expectContrast(visualCaret(), t.element(editor));
      expect(t.state(editor), same(editorState));
      expect(t.widget<SuperEditor>(editor).focusNode!.hasFocus, isTrue);
      expect(draft.text, 'Cursor');

      source.value = true;
      await t.pump();
      final field = find.byType(TextField);
      expectContrast(t.widget<TextField>(field).cursorColor!, t.element(field));
      mode.value = ThemeMode.light;
      await t.pump();
      expectContrast(t.widget<TextField>(field).cursorColor!, t.element(field));

      await t.pumpWidget(const SizedBox.shrink());
      mode.dispose();
      source.dispose();
      draft.dispose();
      raw.dispose();
    },
    variant: TargetPlatformVariant({
      TargetPlatform.windows,
      TargetPlatform.android,
    }),
  );

  testWidgets(
    'timeline Markdown formats, keeps rhythm and routes only internal references',
    (t) async {
      final calls = <String>[];
      const source =
          '# 見出し\n\n'
          '普通 **強調** と *斜体* と `**raw** #hidden`\n\n'
          '次の行\n\n\n空白の後\n\n'
          '- 親\n  - 子\n\n'
          '参照 #記録 と [[関連ノート]] と [#external](https://example.invalid)\n\n'
          '![遠隔画像](https://example.invalid/never-fetch.png)';
      final mode = ValueNotifier(ThemeMode.light);
      await t.pumpWidget(
        ValueListenableBuilder(
          valueListenable: mode,
          builder: (_, theme, _) => MaterialApp(
            theme: ThemeData.light(),
            darkTheme: ThemeData.dark(),
            themeMode: theme,
            themeAnimationDuration: Duration.zero,
            home: Scaffold(
              body: ListView(
                children: [
                  FogMarkdownReader(
                    markdown: source,
                    onTapTag: calls.add,
                    onTapLink: calls.add,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await t.pump();
      Finder part(String text) => find.byWidgetPredicate(
        (widget) =>
            widget is TextComponent && widget.text.toPlainText() == text,
      );
      TextComponent text(String content) =>
          t.widget<TextComponent>(part(content));
      final first = text('普通 強調 と 斜体 と **raw** #hidden');
      Set<Attribution> at(String term) => first.text.getAllAttributionsAt(
        first.text.toPlainText().indexOf(term),
      );
      expect(at('強調'), contains(boldAttribution));
      expect(first.textStyleBuilder(at('強調')).fontWeight, FontWeight.bold);
      expect(at('斜体'), contains(italicsAttribution));
      expect(first.textStyleBuilder(at('斜体')).fontStyle, FontStyle.italic);
      expect(at('#hidden'), contains(codeAttribution));
      expect(at('#hidden'), isNot(contains(fogReferenceAttribution)));
      expect(first.textStyleBuilder({}).fontSize, 16.0);
      expect(text('見出し').textStyleBuilder({}).fontSize, greaterThan(16));

      final ordinaryRect = t.getRect(part(first.text.toPlainText()));
      final nextRect = t.getRect(part('次の行'));
      final afterBlank = find.byWidgetPredicate(
        (widget) =>
            widget is TextComponent &&
            widget.text.toPlainText().contains('空白の後'),
      );
      final afterBlankText = t
          .widget<TextComponent>(afterBlank)
          .text
          .toPlainText();
      final caretAfterBlank = t
          .state<TextComponentState>(afterBlank)
          .getRectForPosition(
            TextNodePosition(offset: afterBlankText.indexOf('空白の後')),
          );
      final yAfterBlank = t
          .renderObject<RenderBox>(afterBlank)
          .localToGlobal(caretAfterBlank.topLeft)
          .dy;
      expect(nextRect.top - ordinaryRect.bottom, closeTo(0, 2));
      expect(yAfterBlank - nextRect.bottom, greaterThan(12));
      expect(
        t.getTopLeft(part('子')).dx,
        greaterThan(t.getTopLeft(part('親')).dx),
      );

      const reference = '参照 #記録 と [[関連ノート]] と #external';
      Future<void> tapToken(String token) async {
        final line = part(reference);
        final offset = reference.indexOf(token) + 1;
        final caret = t
            .state<TextComponentState>(line)
            .getRectForPosition(TextNodePosition(offset: offset));
        final box = t.renderObject<RenderBox>(line);
        await t.tapAt(box.localToGlobal(caret.center + const Offset(2, 0)));
        await t.pump(const Duration(milliseconds: 330));
      }

      await tapToken('#記録');
      await tapToken('[[関連ノート]]');
      await tapToken('#external');
      expect(calls, ['記録', '関連ノート']);
      expect(find.byType(Image), findsNothing);
      expect(part('遠隔画像'), findsOneWidget);
      expect(
        t
            .widget<SuperReader>(find.byType(SuperReader))
            .editor
            .document
            .any((n) => n is ImageNode),
        isFalse,
      );

      final before = first.textStyleBuilder({}).color!;
      mode.value = ThemeMode.dark;
      await t.pump();
      final after = text(first.text.toPlainText()).textStyleBuilder({}).color!;
      expect(after.computeLuminance(), greaterThan(before.computeLuminance()));
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
      mode.dispose();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );
}
