import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fogdrop/editor/fog_markdown_reader.dart';
import 'package:fogdrop/editor/fog_markdown_style.dart';
import 'package:fogdrop/editor/fog_task_component.dart';
import 'package:fogdrop/editor/fogdrop_editor.dart';
import 'package:fogdrop/editor/managed_todo.dart';
import 'package:fogdrop/editor/stored_body.dart';
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:fogdrop/providers/drops_provider.dart';
import 'package:fogdrop/providers/fogs_provider.dart';
import 'package:fogdrop/repositories/fog_repository.dart';
import 'package:fogdrop/repositories/managed_todo_history.dart';
import 'package:fogdrop/models/timeline_item.dart';
import 'package:fogdrop/models/drop_data.dart';
import 'package:fogdrop/theme/design_tokens.dart';
import 'package:fogdrop/ui/pages/managed_todos_page.dart';
import 'package:fogdrop/ui/components/managed_todo_badge.dart';
import 'package:super_editor/super_editor.dart';
import 'package:super_editor/super_editor_test.dart';

TimelineItem fog(String id, String body) => TimelineItem(
  itemType: 'fog',
  fogId: id,
  fogContent: StoredBody.encode(body),
  fogTags: [],
  fogImageAttachmentIds: [],
  createdAt: 1,
);

class TestTimeline extends FogsNotifier {
  FogTimelineEntry row = FogTimelineEntry(
    fog('older', '- TODO Old Fog'),
    revision: 2,
  );
  @override
  List<TimelineItem> build() => [];
  @override
  Future<List<FogTimelineEntry>> managedTodoHistory() async => [row];
  @override
  Future<void> editManagedTodoFog(
    FogTimelineEntry snapshot,
    String content,
  ) async {
    expect(snapshot.revision, 2);
    row = FogTimelineEntry(fog('older', StoredBody.text(content)), revision: 3);
  }
}

class TestDrops extends DropsNotifier {
  @override
  List<DropData> build() => [
    DropData(
      id: 'drop',
      title: 'Plan',
      content: StoredBody.encode('- DOING Drop item'),
      tags: [],
      createdAt: 2,
      updatedAt: 2,
      isBookmarked: false,
    ),
  ];
}

class PageRepository implements FogRepository<String> {
  final requested = <String?>[];
  @override
  Future<FogPage<String>> readPage({String? after, int? limit}) async {
    requested.add(after);
    return after == null
        ? FogPage([FogTimelineEntry(fog('recent', '- [ ] Check'))], 'older')
        : FogPage([
            FogTimelineEntry(fog('older', '- TODO Found'), revision: 3),
          ], null);
  }

  @override
  Future<FogTimelineEntry?> create(FogWrite draft) =>
      throw UnimplementedError();
  @override
  Future<FogTimelineEntry?> update(
    String id,
    FogWrite draft, {
    int? expectedRevision,
  }) => throw UnimplementedError();
  @override
  Future<void> delete(String id, {int? expectedRevision}) =>
      throw UnimplementedError();
  @override
  void dispose() {}
}

Widget shell(Widget child) => MaterialApp(
  locale: const Locale('en'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: child,
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'tracked rows are exact Markdown offsets and examples are not tasks',
    () {
      const source =
          '- [ ] Quick\r\n- TODO **Write** #project\r\n\r\n'
          '```md\r\n- DOING Example\r\n```\r\n\r\n- CANCELLED Old';
      final rows = ManagedTodos.read(source);
      expect(rows.map((r) => r.status), [
        ManagedTodoStatus.todo,
        ManagedTodoStatus.cancelled,
      ]);
      expect(rows.first.label, 'Write #project');
      expect(
        rows.first.changeIn(source, ManagedTodoStatus.doing),
        source.replaceFirst('TODO **Write**', 'DOING **Write**'),
      );
      expect(
        ManagedTodos.read('TODO prose\n\n- TBD nothing\n\n    - TODO literal'),
        isEmpty,
      );
    },
  );

  test(
    'history does not stop at the first page or include checklists',
    () async {
      final repo = PageRepository();
      final rows = await readManagedTodoHistory(repo);
      expect(repo.requested, [null, 'older']);
      expect(rows.single.item.fogId, 'older');
      expect(rows.single.revision, 3);
    },
  );

  testWidgets(
    'read mode changes a status without touching other Markdown',
    (tester) async {
      // One menu, not two, on every platform.
      String? result;
      await tester.pumpWidget(
        shell(
          Scaffold(
            body: Center(
              child: SizedBox(
                width: 350,
                child: FogMarkdownReader(
                  markdown: '- TODO Task\n- [ ] small check',
                  onTaskToggle: (value) => result = value,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ManagedTodoBadge), findsOneWidget);
      await tester.tap(find.byType(ManagedTodoBadge), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.text('In progress'), findsOneWidget);
      await tester.tap(find.text('In progress'));
      await tester.pumpAndSettle();
      expect(result, '- DOING Task\n- [ ] small check');
    },
    variant: TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
      TargetPlatform.macOS,
      TargetPlatform.windows,
    }),
  );

  testWidgets(
    'a card task row keeps its checkbox and badge in the middle of its row',
    (tester) async {
      await tester.pumpWidget(
        shell(
          Scaffold(
            body: Center(
              child: SizedBox(
                width: 350,
                child: FogMarkdownReader(
                  markdown: '- TODO 洗濯物をたたむ',
                  onTaskToggle: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final badge = find.byType(ManagedTodoBadge);
      final colors = Theme.of(tester.element(badge)).colorScheme;
      final row = tester.getRect(
        find.ancestor(
          of: badge,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is DecoratedBox &&
                widget.decoration is BoxDecoration &&
                (widget.decoration as BoxDecoration).color ==
                    colors.surfaceContainerHigh,
          ),
        ),
      );
      for (final part in [badge, find.byType(Checkbox)]) {
        final rect = tester.getRect(part);
        expect(
          (rect.center.dy - row.center.dy).abs(),
          lessThanOrEqualTo(0.25),
          reason: '$part',
        );
      }
    },
  );

  testWidgets(
    'read mode draws a task with its checkbox, badge and row',
    (tester) async {
      String? result;
      var calls = 0;
      await tester.pumpWidget(
        shell(
          Scaffold(
            body: Center(
              child: SizedBox(
                width: 350,
                child: FogMarkdownReader(
                  markdown: '- TODO Task\n- [ ] small check',
                  onTaskToggle: (value) {
                    result = value;
                    calls++;
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final badge = find.byType(ManagedTodoBadge);
      expect(badge, findsOneWidget);
      expect(find.byType(Checkbox), findsNWidgets(2));
      final colors = Theme.of(tester.element(badge)).colorScheme;
      expect(
        find.ancestor(
          of: badge,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is DecoratedBox &&
                widget.decoration is BoxDecoration &&
                (widget.decoration as BoxDecoration).color ==
                    colors.surfaceContainerHigh,
          ),
        ),
        findsOneWidget,
      );
      expect(find.text('TODO Task'), findsNothing);
      await tester.tap(find.byType(Checkbox).first, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(result, '- DONE Task\n- [ ] small check');
      expect(calls, 1);
    },
    variant: TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
      TargetPlatform.macOS,
      TargetPlatform.windows,
    }),
  );

  testWidgets('a read-only card shows the task without active controls', (
    tester,
  ) async {
    await tester.pumpWidget(
      shell(
        const Scaffold(
          body: SizedBox(
            width: 350,
            child: FogMarkdownReader(markdown: '- TODO Task'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ManagedTodoBadge), findsOneWidget);
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).onChanged, isNull);
    expect(find.byIcon(Icons.arrow_drop_down), findsNothing);
  });

  testWidgets(
    'whole-app list includes old Fog and Drop and can reveal done items',
    (tester) async {
      final timeline = TestTimeline();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            fogsProvider.overrideWith(() => timeline),
            dropsProvider.overrideWith(TestDrops.new),
          ],
          child: shell(const ManagedTodosPage()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Old Fog'), findsOneWidget);
      expect(find.text('Drop item'), findsOneWidget);
      await tester.tap(find.byTooltip('To do'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done').last);
      await tester.pumpAndSettle();
      expect(find.text('Old Fog'), findsNothing);
      expect(StoredBody.text(timeline.row.item.fogContent!), '- DONE Old Fog');
      await tester.tap(find.text('Include done and cancelled'));
      await tester.pumpAndSettle();
      expect(find.text('Old Fog'), findsOneWidget);
      await tester.tap(find.text('Old Fog'));
      await tester.pumpAndSettle();
      expect(find.byType(FogMarkdownReader), findsOneWidget);
    },
  );

  test('mixed notes reopen visually without consuming normal checkboxes', () {
    const source =
        '本文のはじめ\n\n'
        '- [ ] 買い物\n'
        '- TODO **見積もり**\n'
        '- DOING もう一つ\n'
        '- [x] 終了済み\n\n'
        '本文の終わり\n';
    final doc = editableMarkdown(source, preferDropVisual: true);
    final parsed = parseFogMarkdown(source);
    final mapped = ManagedTodos.inDocument(source, parsed);
    final normalized = serializeManagedDocument(
      visualManagedTasks(parsed, mapped),
    );
    expect(
      doc,
      isNotNull,
      reason:
          'source: $source; normalized: $normalized; types: ${parsed.map((n) => (n.runtimeType, n is TextNode ? n.text.toPlainText() : null)).toList()}; mapped: ${mapped.length}',
    );
    expect(doc!.whereType<TaskNode>(), hasLength(2));
    expect(doc.where((n) => managedNodeStatus(n) != null), hasLength(2));
    final saved = serializeManagedDocument(doc);
    expect(ManagedTodos.read(saved).map((x) => x.label), ['見積もり', 'もう一つ']);
    final reopened = editableMarkdown(saved, preferDropVisual: true);
    expect(reopened, isNotNull);
    expect(reopened!.whereType<TaskNode>(), hasLength(2));
    expect(reopened.where((n) => managedNodeStatus(n) != null), hasLength(2));
    expect(
      editableMarkdown(
        '- TODO',
        preferDropVisual: true,
      )!.where((n) => managedNodeStatus(n) != null),
      hasLength(1),
    );
  });

  test(
    'previous preview body with a checkbox and indented stars reopens visually',
    () {
      const previous =
          '明日の予定\n\n#work\n\n'
          '- [x] 支払い完了\n  * TODO メールを書く\n  * メモ';
      final visual = editableMarkdown(previous, preferDropVisual: true);
      expect(visual, isNotNull);
      expect(visual!.whereType<TaskNode>(), hasLength(1));
      final repaired = parseFogMarkdown(managedMarkdownForParsing(previous));
      final mapped = ManagedTodos.inDocument(previous, repaired);
      final v = visualManagedTasks(repaired, mapped);
      final output = serializeManagedDocument(v);
      final second = parseFogMarkdown(output);
      final w = visualManagedTasks(
        second,
        ManagedTodos.inDocument(output, second),
      );
      String inspectDoc(Document d) => d
          .toList()
          .map(
            (n) => (
              n.runtimeType,
              n is TextNode ? n.text.toPlainText() : null,
              managedNodeStatus(n),
              n is ListItemNode ? n.indent : null,
            ),
          )
          .toList()
          .toString();
      expect(
        visual.where((node) => managedNodeStatus(node) != null),
        hasLength(1),
        reason:
            'mapped: ${mapped.length}; out: ${serializeManagedDocument(visualManagedTasks(repaired, mapped))}; source: $previous; before: ${inspectDoc(v)}; after: ${inspectDoc(w)}',
      );
      final todo = ManagedTodos.read(previous).single;
      expect(
        todo.changeIn(previous, ManagedTodoStatus.doing),
        previous.replaceFirst('TODO', 'DOING'),
      );
    },
  );

  testWidgets(
    'a saved task has an editable badge and body-only caret positions',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final controller = TextEditingController(
        text: '説明\n\n- TODO 見積もり\n- [ ] ふつうのチェック',
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        shell(
          Scaffold(body: FogdropEditor(controller: controller, dropBody: true)),
        ),
      );
      await tester.pumpAndSettle();
      final badge = find.byType(ManagedTodoBadge);
      expect(badge, findsOneWidget);
      final checkboxes = find.byType(Checkbox);
      expect(checkboxes, findsNWidgets(2));
      // Each sits in the middle of its own column, as on a Timeline card: a
      // TODO row's is fogCheckboxColumnWidth wide, a `- [ ]` row's
      // AppList.column.
      expect(
        tester.getRect(checkboxes.first).center.dx -
            tester.getRect(checkboxes.last).center.dx,
        closeTo((fogCheckboxColumnWidth - AppList.column) / 2, .01),
      );
      await tester.tap(badge, warnIfMissed: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('In progress'), findsOneWidget);
      await tester.tap(find.text('In progress'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(controller.text, contains('- DOING 見積もり'));
      expect(controller.text, contains('- [ ] ふつうのチェック'));
      await tester.tap(checkboxes.first, warnIfMissed: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(controller.text, contains('- DONE 見積もり'));
      expect(controller.text, contains('- [ ] ふつうのチェック'));
    },
  );

  testWidgets('promotion uses the ordinary editor undo history', (
    tester,
  ) async {
    final controller = TextEditingController(text: '- [x] Keep text');
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      shell(Scaffold(body: FogdropEditor(controller: controller))),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Add task'));
    await tester.pump(const Duration(milliseconds: 350));
    final editor = tester.widget<SuperEditor>(find.byType(SuperEditor));
    expect(
      (editor.editor.composer.selection!.extent.nodePosition
              as TextNodePosition)
          .offset,
      0,
    );
    expect(
      ManagedTodos.read(controller.text).single.status,
      ManagedTodoStatus.done,
    );
    expect(controller.text, contains('Keep text'));
    await tester.tap(find.byTooltip('Undo'));
    await tester.pump(const Duration(milliseconds: 350));
    expect(controller.text, '- [x] Keep text');
    await tester.tap(find.byTooltip('Add task'));
    await tester.pump(const Duration(milliseconds: 300));
    final client = imeClientGetter();
    final value = client.currentTextEditingValue!;
    final offset = value.selection.extentOffset;
    client.updateEditingValueWithDeltas([
      TextEditingDeltaInsertion(
        oldText: value.text,
        textInserted: '日本語',
        insertionOffset: offset,
        selection: TextSelection.collapsed(offset: offset + 3),
        composing: TextRange.empty,
      ),
    ]);
    await tester.pump(const Duration(milliseconds: 300));
    expect(controller.text, '- DONE 日本語Keep text');
  });
}
