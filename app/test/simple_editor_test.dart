import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/editor/stored_body.dart';
import 'package:fogdrop/providers/fogs_provider.dart';
import 'package:fogdrop/ui/components/mobile_composer_sheet.dart';
import 'package:fogdrop/ui/components/inline_composer.dart';
import 'package:fogdrop/models/fog.dart';
import 'package:fogdrop/models/timeline_item.dart';
import 'package:super_editor/super_editor.dart';

import 'support/markdown_menu.dart';

class MemoryFogs extends FogsNotifier {
  String? stored;
  int posts = 0;
  String? editedId;
  List<String> savedTags = [];
  @override
  List<TimelineItem> build() => [];
  @override
  Future<void> addFog(
    String content, {
    String? locationJson,
    List<String> tags = const [],
    List<String> imageAttachmentIds = const [],
  }) async {
    posts++;
    stored = content;
    savedTags = tags;
  }

  @override
  Future<void> editFog(
    String id,
    String content, {
    String? locationJson,
    List<String> tags = const [],
    List<String>? imageAttachmentIds,
    int? createdAt,
    int? expectedRevision,
  }) async {
    editedId = id;
    stored = content;
    savedTags = tags;
  }
}

void main() {
  {
    testWidgets(
      'Ctrl+Enter posts once outside IME composition',
      (tester) async {
        final store = MemoryFogs();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [fogsProvider.overrideWith(() => store)],
            child: MaterialApp(
              home: Consumer(
                builder: (_, ref, _) {
                  ref.watch(fogsProvider);
                  return const Scaffold(body: InlineComposer());
                },
              ),
            ),
          ),
        );
        Future<void> frame() async {
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 450));
        }

        Future<void> shortcut() async {
          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
          await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
          await frame();
        }

        await frame();
        // Ordinary drafts are only edited visually; paste puts text in.
        const draft = '日本語で投稿';
        await pasteFogMarkdown(tester, draft);
        {
          final editor = find.byType(SuperEditor);
          expect(editor, findsOneWidget);
          await tester.tapAt(tester.getTopLeft(editor) + const Offset(22, 21));
          await frame();
          final e = tester.widget<SuperEditor>(editor).editor;
          final doc = e.context.find<MutableDocument>(Editor.documentKey);
          final node = doc.first;
          e.execute([
            ChangeComposingRegionRequest(
              DocumentRange(
                start: DocumentPosition(
                  nodeId: node.id,
                  nodePosition: const TextNodePosition(offset: 0),
                ),
                end: DocumentPosition(
                  nodeId: node.id,
                  nodePosition: const TextNodePosition(offset: 2),
                ),
              ),
            ),
          ]);
          await shortcut();
          expect(store.stored, isNull);
          e.execute([ChangeComposingRegionRequest(null)]);
        }
        await shortcut();
        expect(store.stored, isNotNull);
        expect(store.posts, 1);
        expect(StoredBody.text(store.stored!).trimRight(), draft);
        expect(tester.takeException(), isNull);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );
  }

  test('Markdown round trip and legacy heading', () {
    for (final text in ['', '{"blocks":[]}', '日本語\n  ', StoredBody.prefix]) {
      expect(StoredBody.text(StoredBody.encode(text)), text);
    }
    const old =
        '{"blocks":[{"type":"heading","headingLevel":2,"content":"旧本文"}]}';
    expect(StoredBody.editable(old), isFalse);
    expect(StoredBody.text(old), '## 旧本文');
  });
  testWidgets(
    'desktop post reopens on dark 360px Android sheet and saves edit',
    (tester) async {
      final store = MemoryFogs();
      final override = fogsProvider.overrideWith(() => store);
      Widget page(Widget child) => ProviderScope(
        overrides: [override],
        child: MaterialApp(
          theme: ThemeData.dark().copyWith(platform: TargetPlatform.android),
          home: Consumer(
            builder: (_, ref, _) {
              ref.watch(fogsProvider);
              return Scaffold(body: child);
            },
          ),
        ),
      );
      await tester.pumpWidget(page(const InlineComposer()));
      await tester.pump(const Duration(milliseconds: 500));
      // Text shaped like the oldest block format stays text.
      const body = '{"blocks":[]}\n日本語 #記録';
      await pasteFogMarkdown(tester, body);
      await tester.tap(find.text('Post'));
      await tester.pump(const Duration(milliseconds: 500));
      String visible(String stored) => StoredBody.document(stored)!.document
          .map((node) => (node as TextNode).text.toPlainText())
          .join('\n');
      expect(StoredBody.isDocument(store.stored!), isTrue);
      expect(visible(store.stored!), body);
      expect(store.savedTags, contains('記録'));
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 720);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final fog = Fog(
        id: 'dummy',
        content: store.stored!,
        tags: store.savedTags,
        createdAt: 1,
        imageAttachmentIds: [],
      );
      await tester.pumpWidget(page(MobileComposerSheet(fog: fog)));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(const ValueKey('fog-capture-mode')), findsNothing);
      final menu = find.byKey(const ValueKey('editor-markdown-menu'));
      expect(menu.hitTestable(), findsOneWidget);
      expect(find.byType(SuperEditor), findsOneWidget);
      await pasteFogMarkdown(tester, '変更 #追記');
      await tester.tap(find.byKey(const ValueKey('mobile-fog-submit')));
      await tester.pump(const Duration(milliseconds: 500));
      expect(store.editedId, fog.id);
      expect(store.savedTags, containsAll(['記録', '追記']));
      expect(visible(store.stored!), '$body\n変更 #追記');
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('mobile rich composer has a bounded visible editor in a sheet', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 820);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final fog = Fog(
      id: 'sample',
      content: StoredBody.encode('普通の日本語 #タグ [[リンク]]'),
      tags: const ['タグ'],
      createdAt: 1,
      imageAttachmentIds: const [],
    );
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => MobileComposerSheet(fog: fog),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final editor = find.byKey(const ValueKey('fogdrop-visual-editor'));
    expect(editor, findsOneWidget);
    expect(tester.getSize(editor).height, greaterThanOrEqualTo(48));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'mobile sheet stays wide and keeps save above Android keyboard',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 820);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetViewInsets);
      final draft = List.generate(28, (i) => '日本語の確認行 $i').join('\n\n');
      final stored = Fog(
        id: 'long-fog',
        content: StoredBody.encode(draft),
        tags: const [],
        imageAttachmentIds: const [],
        createdAt: 1,
      );
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => MobileComposerSheet(fog: stored),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));

      final editor = find.byKey(const ValueKey('fogdrop-visual-editor'));
      final submit = find.byKey(const ValueKey('mobile-fog-submit'));
      final state = tester.state(editor);
      final withoutKeyboard = tester.getRect(editor);
      expect(withoutKeyboard.left, lessThanOrEqualTo(10));
      expect(withoutKeyboard.right, greaterThanOrEqualTo(380));
      expect(withoutKeyboard.height, inInclusiveRange(340, 410));
      expect(tester.getBottomLeft(submit).dy, greaterThan(720));

      tester.view.viewInsets = const FakeViewPadding(bottom: 430);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      final withKeyboard = tester.getSize(editor).height;
      expect(withKeyboard, greaterThan(100));
      expect(withKeyboard, lessThan(withoutKeyboard.height));
      expect(tester.getBottomLeft(submit).dy, lessThanOrEqualTo(390));
      expect(tester.state(editor), same(state));
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
