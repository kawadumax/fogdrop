import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/editor/fog_block_shortcuts.dart';
import 'package:super_editor/super_editor.dart';

/// Types [typed] one character at a time at [offset] of the last node.
DocumentNode type(List<DocumentNode> nodes, int offset, String typed) {
  final document = MutableDocument(nodes: nodes);
  final target = nodes.last.id;
  final composer = MutableDocumentComposer(
    initialSelection: DocumentSelection.collapsed(
      position: DocumentPosition(
        nodeId: target,
        nodePosition: TextNodePosition(offset: offset),
      ),
    ),
  );
  final editor = createDefaultDocumentEditor(
    document: document,
    composer: composer,
  )..reactionPipeline.add(const FogBlockShortcutReaction());
  for (final character in typed.split('')) {
    editor.execute([
      InsertTextRequest(
        documentPosition: composer.selection!.extent,
        textToInsert: character,
        attributions: {},
      ),
    ]);
  }
  return document.getNodeById(target)!;
}

Matcher numbered(String text) => isA<ListItemNode>()
    .having((n) => n.type, 'type', ListItemType.ordered)
    .having((n) => n.text.toPlainText(), 'text', text);

void main() {
  group('a numbered item from "1. " (#5)', () {
    test('typed in front of a line keeps its text', () {
      final node = type(
        [ParagraphNode(id: 'p', text: AttributedText('Groceries'))],
        0,
        '1. ',
      );
      expect(node, numbered('Groceries'));
    });

    test('"1) " works the same way', () {
      final node = type(
        [ParagraphNode(id: 'p', text: AttributedText('Groceries'))],
        0,
        '1) ',
      );
      expect(node, numbered('Groceries'));
    });

    test('an empty line still converts', () {
      final node = type(
        [ParagraphNode(id: 'p', text: AttributedText())],
        0,
        '1. ',
      );
      expect(node, numbered(''));
    });

    test('a later number continues the numbered item above', () {
      final node = type(
        [
          ListItemNode.ordered(id: 'a', text: AttributedText('Eggs')),
          ParagraphNode(id: 'p', text: AttributedText('Milk')),
        ],
        0,
        '2. ',
      );
      expect(node, numbered('Milk'));
    });

    test('a later number without a list above stays text', () {
      final node = type(
        [ParagraphNode(id: 'p', text: AttributedText('Milk'))],
        0,
        '2. ',
      );
      expect(node, isA<ParagraphNode>());
      expect((node as TextNode).text.toPlainText(), '2. Milk');
    });

    test('typed inside a bullet stays a bullet', () {
      final node = type(
        [ListItemNode.unordered(id: 'p', text: AttributedText('Eggs'))],
        0,
        '1. ',
      );
      expect(
        node,
        isA<ListItemNode>().having(
          (n) => n.type,
          'type',
          ListItemType.unordered,
        ),
      );
    });

    test('after a line break inside a paragraph stays text', () {
      final node = type(
        [ParagraphNode(id: 'p', text: AttributedText('Note\nGroceries'))],
        5,
        '1. ',
      );
      expect(node, isA<ParagraphNode>());
    });

    test('the checkbox shortcut still wins for "[ ] "', () {
      final node = type(
        [ParagraphNode(id: 'p', text: AttributedText('Groceries'))],
        0,
        '[ ] ',
      );
      expect(node, isA<TaskNode>());
    });
  });
}
