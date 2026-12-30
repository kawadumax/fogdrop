import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/editor/fog_article.dart';
import 'package:fogdrop/editor/fog_document.dart';
import 'package:fogdrop/editor/fog_document_markdown.dart';
import 'package:fogdrop/editor/fog_draft_controller.dart';
import 'package:fogdrop/editor/fog_references.dart';
import 'package:fogdrop/editor/fogdrop_editor.dart';
import 'package:fogdrop/editor/managed_todo.dart';
import 'package:fogdrop/editor/stored_body.dart';
import 'package:super_editor/super_editor.dart';
import 'package:super_editor/super_editor_test.dart';

import '../support/markdown_menu.dart';

/// The shape reported in #109: tags, a numbered list with inline code that
/// holds parentheses, and a bullet list after a heading-like line.
const issue109 = '''#work #点検

定期点検のチェックのメモ

  1. 共用チャットのマイチャットに、`(担当)` の形で書く。
  1. チェックする
  1.  `（担当）` のカッコを外す。

見るところ

  * 印刷範囲から外れそうであれば下の行に。
  * ボルトはマークが見えるように。
  * ファイル名、現場名が一致しますか
''';

ParagraphNode paragraph(String text, [Attribution? block]) => ParagraphNode(
  id: Editor.createNodeId(),
  text: AttributedText(text),
  metadata: {'blockType': block ?? paragraphAttribution},
);

ListItemNode item(String text, {bool ordered = false, int indent = 0}) =>
    ListItemNode(
      id: Editor.createNodeId(),
      itemType: ordered ? ListItemType.ordered : ListItemType.unordered,
      text: AttributedText(text),
      indent: indent,
    );

String stored(Document document, {FogArticle? article}) =>
    StoredBody.encodeDocument(document, article: article)!;

/// What the app does each time a Fog is opened, edited and saved again.
String reopenAndSave(String body) {
  final draft = FogDraftController();
  final article = draft.load(body);
  final document = copyFogDocument(draft.document!);
  draft.updateFromEditor(document);
  return draft.storedBody(article: article);
}

void main() {
  editorTests();
  shortcutTests();
  buttonTests();
  referenceTests();

  test('the #109 Fog keeps every blank line, marker and backtick', () {
    final converted = FogDocuments.fromMarkdown(issue109)!;
    // A visual edit like the one in the report: two Enters, then a line
    // with typed backticks and a hand-typed list marker.
    final document = MutableDocument(
      nodes: [
        ...converted,
        paragraph(''),
        paragraph(''),
        paragraph('`コードではない` と 1. 番号でもない'),
        paragraph('- これも箇条書きではない'),
      ],
    );
    final first = stored(document);
    var body = first;
    for (var i = 0; i < 5; i++) {
      body = reopenAndSave(body);
      expect(body, first, reason: 'save #${i + 2} changed the Fog');
    }
    final value = StoredBody.document(body)!.document;
    expect(value.nodeCount, document.nodeCount);
    expect(value.whereType<ListItemNode>().map((n) => n.type).toList(), [
      ...List.filled(3, ListItemType.ordered),
      ...List.filled(3, ListItemType.unordered),
    ]);
    final typed = value.getNodeAt(value.nodeCount - 2) as ParagraphNode;
    expect(typed.text.toPlainText(), '`コードではない` と 1. 番号でもない');
    expect(typed.text.spans.markers, isEmpty);
  });

  test('the codec keeps marks, links, statuses and the article', () {
    final rich = AttributedText('bold link code')
      ..addAttribution(boldAttribution, const SpanRange(0, 3))
      ..addAttribution(
        LinkAttribution('https://example.com/a_b'),
        const SpanRange(5, 8),
      )
      ..addAttribution(codeAttribution, const SpanRange(10, 13));
    final document = MutableDocument(
      nodes: [
        paragraph('Title', header2Attribution),
        ParagraphNode(id: '1', text: rich),
        paragraph('quoted\nline', blockquoteAttribution),
        paragraph('let a = `x`;', codeAttribution),
        item('one', ordered: true),
        item('nested', indent: 1),
        TaskNode(id: '2', text: AttributedText('box'), isComplete: true),
        managedTaskNode('3', AttributedText('ship'), ManagedTodoStatus.doing),
        HorizontalRuleNode(id: '4'),
      ],
    );
    final article = FogArticle.fromUrl(
      'https://example.com/post',
      title: 'Post',
      description: 'About it',
    );
    final body = stored(document, article: article);
    final decoded = StoredBody.document(body)!;
    expect(stored(decoded.document, article: decoded.article), body);
    expect(decoded.article!.title, 'Post');
    expect(
      managedNodeStatus(decoded.document.getNodeAt(7)),
      ManagedTodoStatus.doing,
    );
  });

  test('a blank document is stored as an empty body', () {
    final body = StoredBody.encodeDocument(
      MutableDocument(nodes: [paragraph(''), paragraph('  ')]),
    )!;
    expect(StoredBody.isDocument(body), isFalse);
    expect(StoredBody.forServer(body), '');
  });

  test('the server keeps the document marker; Markdown stays bare', () {
    final body = stored(MutableDocument(nodes: [paragraph('hello #tag')]));
    expect(StoredBody.forServer(body), body);
    expect(StoredBody.fromServer(StoredBody.forServer(body)), body);
    expect(
      StoredBody.fromServer('plain **md**'),
      StoredBody.encode('plain **md**'),
    );
    expect(StoredBody.forServer(StoredBody.encode('plain')), 'plain');
    // An external post that only looks like a document stays readable text.
    const fake = 'fogdrop:doc:1\n{"v":1,"nodes":[{"type":"evil"}]}';
    expect(StoredBody.fromServer(fake), StoredBody.encode(fake));
  });

  test('reading surfaces get escaped Markdown that reads back the same', () {
    final document = MutableDocument(
      nodes: [
        paragraph('#tag と [[Drop名]] と `生のバッククォート` *星* & <b>'),
        paragraph(''),
        paragraph(''),
        item('first', ordered: true),
        item('second', ordered: true),
        item('child', indent: 1),
        item('TODO と書いただけ'),
        paragraph('1. not a list\n- not a bullet\n    indented'),
        paragraph('# not a heading'),
      ],
    );
    final markdown = FogDocumentMarkdown.export(document);
    expect(markdown, contains('1. first\n2. second\n   - child'));
    final back = FogDocuments.fromMarkdown(markdown)!;
    String plain(Document d) => [
      for (final n in d)
        if (n is TextNode && n.text.toPlainText().trim().isNotEmpty)
          '${n.runtimeType}:${n is ListItemNode ? n.type : ''}:'
              '${n.text.toPlainText()}:${n.text.spans.markers.length}',
    ].join('\n');
    expect(plain(back), plain(document));
    expect(FogReferences.values(markdown, FogReferenceKind.tag), {'tag'});
    expect(FogReferences.values(markdown, FogReferenceKind.dropLink), {
      'Drop名',
    });
  });

  test('a checkbox toggled on a card changes only that checkbox', () {
    final document = MutableDocument(
      nodes: [
        paragraph('買い物'),
        paragraph(''),
        paragraph(''),
        TaskNode(id: 'a', text: AttributedText('牛乳'), isComplete: false),
        TaskNode(id: 'b', text: AttributedText('`パン`'), isComplete: false),
        managedTaskNode('c', AttributedText('支払い'), ManagedTodoStatus.todo),
      ],
    );
    final body = stored(document);
    final markdown = StoredBody.text(body);
    final toggled = markdown.replaceFirst('- [ ] \\`パン\\`', '- [x] \\`パン\\`');
    expect(toggled, isNot(markdown));
    final next = StoredBody.withMarkdownStatuses(body, toggled)!;
    final nodes = StoredBody.document(next)!.document.toList();
    expect(nodes.length, document.nodeCount);
    expect((nodes[4] as TaskNode).isComplete, isTrue);
    expect((nodes[3] as TaskNode).isComplete, isFalse);
    expect((nodes[4] as TaskNode).text.toPlainText(), '`パン`');

    final todo = ManagedTodos.read(StoredBody.text(next)).single;
    final done = StoredBody.withMarkdownStatuses(
      next,
      todo.changeIn(StoredBody.text(next), ManagedTodoStatus.done),
    )!;
    expect(
      managedNodeStatus(StoredBody.document(done)!.document.getNodeAt(5)),
      ManagedTodoStatus.done,
    );
  });

  test('older Markdown Fogs convert on open, and only on a real edit', () {
    final legacy = StoredBody.encode('- [ ] a\n\nsee [[Note]]');
    final draft = FogDraftController();
    draft.load(legacy);
    expect(draft.document, isNull);
    expect(draft.storedBody(), legacy);
    final converted = FogDocuments.fromMarkdown(draft.text)!;
    draft.updateFromEditor(converted);
    expect(StoredBody.isDocument(draft.storedBody()), isTrue);
    // Typing in the Markdown view makes the Markdown the truth again.
    draft.text = '${draft.text}\nmore';
    expect(draft.document, isNull);
    expect(StoredBody.isDocument(draft.storedBody()), isFalse);
  });

  test('conversion refuses Markdown it would lose part of', () {
    expect(FogDocuments.fromMarkdown('![img](https://x/y.png)'), isNull);
    expect(FogDocuments.fromMarkdown('[a]: https://x'), isNull);
    expect(FogDocuments.fromMarkdown('| a | b |\n|---|---|'), isNull);
    final quotes = FogDocuments.fromMarkdown('"quote" & <b>')!;
    expect((quotes.first as TextNode).text.toPlainText(), '"quote" & <b>');
  });
}

Future<String> editInEditor(
  WidgetTester t,
  String body, {
  String? append,
}) async {
  final draft = FogDraftController();
  addTearDown(draft.dispose);
  final article = draft.load(body);
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(body: FogdropEditor(controller: draft)),
    ),
  );
  await t.pump();
  if (append != null) {
    final editor = t.widget<SuperEditor>(find.byType(SuperEditor)).editor;
    final document = editor.document;
    final node =
        document.toList().lastWhere(
              (n) => n is TextNode && n.text.toPlainText().isNotEmpty,
            )
            as TextNode;
    editor.execute([
      InsertTextRequest(
        documentPosition: DocumentPosition(
          nodeId: node.id,
          nodePosition: TextNodePosition(offset: node.text.length),
        ),
        textToInsert: append,
        attributions: const {},
      ),
    ]);
    await t.pump();
  }
  final saved = draft.storedBody(article: article);
  await t.pumpWidget(const SizedBox());
  return saved;
}

void editorTests() {
  testWidgets('typing in a stored document changes only what was typed', (
    t,
  ) async {
    final original = stored(FogDocuments.fromMarkdown(issue109)!);
    var body = original;
    for (final letter in ['a', 'b', 'c']) {
      body = await editInEditor(t, body, append: letter);
    }
    final before = StoredBody.document(original)!.document.toList();
    final after = StoredBody.document(body)!.document.toList();
    expect(after.length, before.length);
    for (var i = 0; i < before.length - 1; i++) {
      expect(
        (after[i] as TextNode).text.toPlainText(),
        (before[i] as TextNode).text.toPlainText(),
      );
      expect(after[i].runtimeType, before[i].runtimeType);
    }
    expect(
      (after.last as TextNode).text.toPlainText(),
      '${(before.last as TextNode).text.toPlainText()}abc',
    );
    // Opening without typing saves the exact same body.
    expect(await editInEditor(t, body), body);
  });

  testWidgets('an older Markdown Fog opened without edits stays Markdown', (
    t,
  ) async {
    final legacy = StoredBody.encode(issue109);
    expect(await editInEditor(t, legacy), legacy);
    final edited = await editInEditor(t, legacy, append: '!');
    expect(StoredBody.isDocument(edited), isTrue);
    expect(await editInEditor(t, edited), edited);
  });
}

Future<Document> typeInEditor(
  WidgetTester t,
  List<String> keys, {
  int? checkboxes,
}) async {
  final draft = FogDraftController();
  addTearDown(draft.dispose);
  draft.load('');
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(body: FogdropEditor(controller: draft)),
    ),
  );
  await t.pump();
  final editor = t.widget<SuperEditor>(find.byType(SuperEditor)).editor;
  final document = editor.document;
  final composer = editor.composer;
  if (composer.selection == null) {
    editor.execute([
      ChangeSelectionRequest(
        DocumentSelection.collapsed(
          position: DocumentPosition(
            nodeId: document.first.id,
            nodePosition: const TextNodePosition(offset: 0),
          ),
        ),
        SelectionChangeType.placeCaret,
        SelectionReason.userInteraction,
      ),
    ]);
  }
  for (final key in keys) {
    final caret = composer.selection!.extent;
    editor.execute([
      InsertTextRequest(
        documentPosition: caret,
        textToInsert: key,
        attributions: const {},
      ),
      ChangeSelectionRequest(
        DocumentSelection.collapsed(
          position: DocumentPosition(
            nodeId: composer.selection!.extent.nodeId,
            nodePosition: TextNodePosition(
              offset:
                  (composer.selection!.extent.nodePosition as TextNodePosition)
                      .offset +
                  key.length,
            ),
          ),
        ),
        SelectionChangeType.insertContent,
        SelectionReason.userInteraction,
      ),
    ]);
    await t.pump();
  }
  final result = MutableDocument(nodes: document.toList());
  if (checkboxes != null) {
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byType(Checkbox), findsNWidgets(checkboxes));
  }
  await t.pumpWidget(const SizedBox());
  return result;
}

void shortcutTests() {
  testWidgets('typing - [ ] or - [x] makes a checklist item', (t) async {
    for (final (keys, checked) in [
      (['-', ' ', '[', ' ', ']', ' ', '牛', '乳'], false),
      (['-', ' ', '[', 'x', ']', ' ', '牛', '乳'], true),
      (['［', 'ｘ', '］', '　', '牛', '乳'], true),
    ]) {
      final document = await typeInEditor(t, keys);
      final task = document.single;
      expect(task, isA<TaskNode>(), reason: keys.join());
      task as TaskNode;
      expect(task.isComplete, checked);
      expect(task.text.toPlainText(), '牛乳');
    }
  });

  testWidgets('typing - TODO makes a managed TODO', (t) async {
    final document = await typeInEditor(t, [
      '-',
      ' ',
      'TODO',
      ' ',
    ], checkboxes: 1);
    expect((document.single as TextNode).text.toPlainText(), '');
    final named = await typeInEditor(t, ['-', ' ', 'TODO', ' ', '洗', '濯']);
    expect(managedNodeStatus(document.single), ManagedTodoStatus.todo);
    expect(managedNodeStatus(named.single), ManagedTodoStatus.todo);
    expect((named.single as TextNode).text.toPlainText(), '洗濯');
  });

  testWidgets('a [x] typed later in a line stays text', (t) async {
    final document = await typeInEditor(t, ['a', ' ', '[', 'x', ']', ' ']);
    expect(document.single, isA<ParagraphNode>());
    expect((document.single as TextNode).text.toPlainText(), 'a [x] ');
  });
}

void buttonTests() {
  for (final text in ['', '買い物']) {
    testWidgets('the TODO button shows its checkbox at once ("$text")', (
      t,
    ) async {
      final draft = FogDraftController(text: text);
      addTearDown(draft.dispose);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(body: FogdropEditor(controller: draft)),
        ),
      );
      await t.pump();
      await t.tap(find.byType(TextComponent).first);
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(find.byKey(const ValueKey('insert-managed-todo')));
      await t.pump();
      expect(find.byType(Checkbox), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('the checkbox button makes a checklist line ("$text")', (
      t,
    ) async {
      final draft = FogDraftController(text: text);
      addTearDown(draft.dispose);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(body: FogdropEditor(controller: draft)),
        ),
      );
      await t.pump();
      await t.tap(find.byType(TextComponent).first);
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(find.byKey(const ValueKey('insert-checkbox')));
      await t.pump();
      expect(find.byType(Checkbox), findsOneWidget);
      final task = draft.document!.single as TaskNode;
      expect(task.text.toPlainText(), text);
      expect(task.isComplete, isFalse);
      await t.pumpWidget(const SizedBox());
    });
  }

  testWidgets('the Markdown menu pastes blocks and shows the draft', (t) async {
    final draft = FogDraftController();
    draft.load(StoredBody.encode('最初の行\n'));
    addTearDown(draft.dispose);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: FogdropEditor(controller: draft)),
      ),
    );
    await t.pump();
    // There is no Markdown/visual switch any more.
    expect(find.text('Markdown'), findsNothing);
    expect(find.text('Visual editor'), findsNothing);
    final node = SuperEditorInspector.findDocument()!.last;
    await t.tapAtDocumentPosition(
      DocumentPosition(nodeId: node.id, nodePosition: node.endPosition),
    );
    await t.pump(const Duration(milliseconds: 300));
    await pasteFogMarkdown(t, '- [x] 済み #タグ\n- TODO 管理\n> 引用');
    final document = draft.document!;
    expect(document.first, isA<ParagraphNode>());
    expect((document.first as TextNode).text.toPlainText(), '最初の行');
    final pasted = document.toList().sublist(document.nodeCount - 3);
    expect(pasted[0], isA<TaskNode>());
    expect((pasted[0] as TaskNode).isComplete, isTrue);
    expect(managedNodeStatus(pasted[1]), ManagedTodoStatus.todo);
    expect(
      (pasted[2] as ParagraphNode).getMetadataValue('blockType'),
      blockquoteAttribution,
    );
    expect(draft.text, contains('#タグ'));

    await pickMarkdownMenu(t, 'editor-view-markdown');
    final shown = t
        .widget<SelectableText>(
          find.byKey(const ValueKey('markdown-view-text')),
        )
        .data!;
    expect(shown, FogDraftController.markdownFor(document));
    expect(shown, contains('- [x] 済み #タグ'));
    await t.tap(find.text('Close'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('pasted Markdown the editor would change comes in as text', (
    t,
  ) async {
    final draft = FogDraftController();
    addTearDown(draft.dispose);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: FogdropEditor(controller: draft)),
      ),
    );
    await t.pump();
    const odd = '| a | b |\n| - | - |';
    await pasteFogMarkdown(t, odd);
    expect(
      draft.document!.map((n) => (n as TextNode).text.toPlainText()).join('\n'),
      odd,
    );
    await t.pumpWidget(const SizedBox());
  });
}

void referenceTests() {
  // Each case: the note as written, then the tags and WikiLinks it holds.
  const cases = <(String, Set<String>, Set<String>)>[
    (
      '#日本語 #tag-name #snake_case #数字123',
      {'日本語', 'tag-name', 'snake_case', '数字123'},
      {},
    ),
    ('文の途中の#タグ、句読点の前#終わり。', {'タグ', '終わり'}, {}),
    ('issue#123 と https://example.com/#frag は違う', {}, {}),
    ('`#code` と `[[code]]` は数えない #外', {'外'}, {}),
    ('**#太字タグ** と *[[斜体リンク]]*', {'太字タグ'}, {'斜体リンク'}),
    (
      '[[Drop名]] と [[スペース を含む 名前]] と [[A&B<C>]]',
      {},
      {'Drop名', 'スペース を含む 名前', 'A&B<C>'},
    ),
    ('「[[鉤括弧の中]]」、[[連続1]][[連続2]]', {}, {'鉤括弧の中', '連続1', '連続2'}),
    ('- 箇条書きの #タグ と [[リンク]]\n  - 子の #子タグ', {'タグ', '子タグ'}, {'リンク'}),
    ('1. 番号の #番号タグ\n2. [[番号リンク]]', {'番号タグ'}, {'番号リンク'}),
    ('- [ ] チェックの #チェック\n- TODO 管理の [[管理リンク]] #管理', {'チェック', '管理'}, {'管理リンク'}),
    ('> 引用の #引用タグ と [[引用リンク]]', {'引用タグ'}, {'引用リンク'}),
    ('## 見出しの #見出しタグ', {'見出しタグ'}, {}),
    ('[リンク文字 #リンク内](https://example.com) と #外側', {'外側'}, {}),
  ];
  for (final (markdown, tags, links) in cases) {
    test('tags and WikiLinks survive storage: $markdown', () {
      expect(FogReferences.values(markdown, FogReferenceKind.tag), tags);
      expect(FogReferences.values(markdown, FogReferenceKind.dropLink), links);
      final document = FogDocuments.fromMarkdown(markdown);
      expect(document, isNotNull);
      var body = stored(document!);
      for (var i = 0; i < 3; i++) {
        body = reopenAndSave(body);
      }
      final read = StoredBody.text(
        StoredBody.fromServer(StoredBody.forServer(body)),
      );
      expect(FogReferences.values(read, FogReferenceKind.tag), tags);
      expect(FogReferences.values(read, FogReferenceKind.dropLink), links);
      final reopened = StoredBody.document(body)!.document;
      final seen = {
        for (final node in reopened)
          for (final reference in FogReferences.inNode(node))
            (reference.kind, reference.value),
      };
      expect(seen, {
        for (final tag in tags) (FogReferenceKind.tag, tag),
        for (final link in links) (FogReferenceKind.dropLink, link),
      });
    });
  }
}
