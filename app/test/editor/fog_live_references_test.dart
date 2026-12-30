import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/editor/fog_document.dart';
import 'package:fogdrop/editor/fog_draft_controller.dart';
import 'package:fogdrop/editor/fog_live_references.dart';
import 'package:fogdrop/editor/fog_markdown_style.dart';
import 'package:fogdrop/editor/fogdrop_editor.dart';
import 'package:fogdrop/editor/managed_todo.dart';
import 'package:fogdrop/editor/stored_body.dart';
import 'package:super_editor/super_editor.dart';

List<String> marked(TextNode node) {
  final plain = node.text.toPlainText();
  return [
    for (final span in node.text.getAttributionSpans({
      fogLiveReferenceAttribution,
    }))
      plain.substring(span.start, span.end + 1),
  ]..sort();
}

void main() {
  test('ranges match the tags the note saves (#163)', () {
    const text = '#work と #点検 、[[Plan]] は C#、#foo-bar と #한국어 と `#code`';
    final node = ParagraphNode(
      id: 'p',
      text: AttributedText(
        text,
        AttributedSpans(
          attributions: [
            SpanMarker(
              attribution: codeAttribution,
              offset: text.indexOf('`#code`'),
              markerType: SpanMarkerType.start,
            ),
            SpanMarker(
              attribution: codeAttribution,
              offset: text.length - 1,
              markerType: SpanMarkerType.end,
            ),
          ],
        ),
      ),
      metadata: {'blockType': paragraphAttribution},
    );
    expect(
      [for (final (s, e) in liveReferenceRanges(node)) text.substring(s, e)],
      ['#work', '#点検', '[[Plan]]', '#foo-bar', '#한국어'],
    );
    expect(StoredBody.tags('#work と #点検 、[[Plan]] は C#、#foo-bar と #한국어'), [
      'work',
      '点検',
      'foo-bar',
      '한국어',
    ]);
  });

  test('marks on open are never stored or exported', () {
    final document = MutableDocument(
      nodes: [
        ParagraphNode(
          id: 'p',
          text: AttributedText('#work memo [[Plan]]'),
          metadata: {'blockType': paragraphAttribution},
        ),
      ],
    );
    final before = FogDocumentCodec.encode(document);
    final markdown = serializeManagedDocument(document);
    markLiveReferences(document);
    expect(marked(document.first as TextNode), ['#work', '[[Plan]]']);
    expect(FogDocumentCodec.encode(document), before);
    expect(serializeManagedDocument(document), markdown);
  });

  testWidgets('a tag is marked as it is typed and unmarked when broken', (
    t,
  ) async {
    final draft = FogDraftController();
    addTearDown(draft.dispose);
    final article = draft.load(StoredBody.encode('memo'));
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: FogdropEditor(controller: draft)),
      ),
    );
    await t.pump();
    final editor = t.widget<SuperEditor>(find.byType(SuperEditor)).editor;
    final node = editor.document.first as TextNode;

    void type(String text, int offset) => editor.execute([
      InsertTextRequest(
        documentPosition: DocumentPosition(
          nodeId: node.id,
          nodePosition: TextNodePosition(offset: offset),
        ),
        textToInsert: text,
        attributions: const {},
      ),
    ]);

    type(' #wo', 4);
    await t.pump();
    expect(marked(editor.document.first as TextNode), ['#wo']);
    type('rk next', 8);
    await t.pump();
    expect(marked(editor.document.first as TextNode), ['#work']);

    editor.execute([
      DeleteContentRequest(
        documentRange: DocumentRange(
          start: DocumentPosition(
            nodeId: node.id,
            nodePosition: const TextNodePosition(offset: 5),
          ),
          end: DocumentPosition(
            nodeId: node.id,
            nodePosition: const TextNodePosition(offset: 6),
          ),
        ),
      ),
    ]);
    await t.pump();
    expect(marked(editor.document.first as TextNode), isEmpty);

    final saved = draft.storedBody(article: article);
    expect(saved, isNot(contains('fogdrop-live-reference')));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'Android composing text gets a fill and a readable line',
    (t) async {
      for (final theme in [ThemeData.light(), ThemeData.dark()]) {
        for (final dropBody in [true, false]) {
          final draft = FogDraftController();
          draft.load(StoredBody.encode('どうですか'));
          await t.pumpWidget(
            MaterialApp(
              theme: theme,
              home: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(2)),
                child: Scaffold(
                  body: FogdropEditor(controller: draft, dropBody: dropBody),
                ),
              ),
            ),
          );
          await t.pump();
          final editor = t.widget<SuperEditor>(find.byType(SuperEditor)).editor;
          final node = editor.document.first as TextNode;
          DocumentPosition at(int offset) => DocumentPosition(
            nodeId: node.id,
            nodePosition: TextNodePosition(offset: offset),
          );
          editor.execute([
            ChangeComposingRegionRequest(
              DocumentRange(start: at(0), end: at(5)),
            ),
          ]);
          await t.pump();

          final styles = [
            for (final component in t.widgetList<TextComponent>(
              find.byType(TextComponent),
            ))
              for (final underline in component.underlines) underline.style,
          ];
          final style = styles.whereType<FogComposingStyle>().single;
          expect(style.line, theme.colorScheme.onSurface);
          expect(style.fill, theme.colorScheme.secondaryContainer);
          expect(style.lineExtent, greaterThan(2 * 16));
          await t.pumpWidget(const SizedBox());
          draft.dispose();
        }
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
