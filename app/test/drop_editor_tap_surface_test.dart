import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/editor/stored_body.dart';
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:fogdrop/main_web_demo.dart' show BrowserContext;
import 'package:fogdrop/providers/drop_context_provider.dart';
import 'package:fogdrop/providers/drops_provider.dart';
import 'package:fogdrop/ui/components/drop_context_pane.dart';
import 'package:fogdrop/models/drop_data.dart';
import 'package:fogdrop/ui/pages/drop_editor_page.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:super_editor/super_editor.dart';

class _LocalDrops extends DropsNotifier {
  @override
  List<DropData> build() => [];
}

final _tail = find.byKey(const ValueKey('drop-body-trailing-tap-zone'));

Future<void> _open(
  WidgetTester tester,
  String? body, {
  bool readOnly = false,
  double width = 390,
  String title = 'Editing fixture',
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 800);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        dropsProvider.overrideWith(_LocalDrops.new),
        dropContextApiProvider.overrideWith((ref) => BrowserContext(const [])),
      ],
      child: MaterialApp(
        locale: const Locale('ja'),
        theme: ThemeData(platform: TargetPlatform.android),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: DropEditorPage(
          existingDrop: body == null
              ? null
              : DropData(
                  id: 'body-surface-fixture',
                  title: title,
                  content: readOnly ? body : StoredBody.encode(body),
                  tags: const [],
                  isBookmarked: false,
                  createdAt: 1,
                  updatedAt: 1,
                ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'ordinary new Drop opens Android input from the blank writing surface',
    (tester) async {
      await _open(tester, null);
      expect(_tail.hitTestable(), findsOneWidget);
      final tail = tester.getRect(_tail);
      final dock = tester.getRect(
        find.byKey(const ValueKey('drop-editor-dock')),
      );
      expect(tail.height, greaterThan(300));
      expect(tail.bottom, closeTo(dock.top, 1));
      expect(
        tester.widget<TextField>(find.byType(TextField).first).style!.fontSize,
        28,
      );
      final editor = tester.widget<SuperEditor>(find.byType(SuperEditor));
      await tester.tapAt(tail.bottomCenter - const Offset(0, 12));
      await tester.pump(const Duration(milliseconds: 300));
      expect(editor.focusNode!.hasFocus, isTrue);
      expect(editor.editor.composer.selection, isNotNull);
      expect(tester.testTextInput.isVisible, isTrue);
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );

  testWidgets(
    'tapping below a saved Drop places the caret at the actual body end',
    (tester) async {
      await _open(tester, '最初の行\n\n最後の行');
      final editor = tester.widget<SuperEditor>(find.byType(SuperEditor));
      final document = editor.editor.document;
      final first = document.getNodeAt(0)!;
      final last = document.getNodeAt(document.nodeCount - 1)!;
      expect(first.id, isNot(last.id));

      // In-text taps keep their own selection; only the trailing hit target
      // deliberately moves a previously selected caret to the document end.
      await tester.tapAt(
        tester.getTopLeft(find.byType(TextComponent).first) +
            const Offset(18, 10),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(editor.editor.composer.selection?.extent.nodeId, first.id);
      final tail = tester.getRect(_tail);
      expect(tail.height, greaterThan(300));
      await tester.tapAt(tail.bottomCenter - const Offset(0, 12));
      await tester.pump(const Duration(milliseconds: 300));
      final selection = editor.editor.composer.selection!;
      expect(selection.isCollapsed, isTrue);
      expect(
        selection.extent,
        DocumentPosition(nodeId: last.id, nodePosition: last.endPosition),
      );
      expect(editor.focusNode!.hasFocus, isTrue);
      expect(tester.testTextInput.isVisible, isTrue);
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );

  testWidgets(
    'dragging from the trailing writing surface scrolls the note without opening input',
    (tester) async {
      await _open(
        tester,
        List.generate(60, (i) => 'Paragraph $i').join('\n\n'),
      );
      final editor = tester.widget<SuperEditor>(find.byType(SuperEditor));
      final note = find.byKey(const PageStorageKey('drop-note-scroll'));
      final position = tester
          .state<ScrollableState>(
            find.descendant(of: note, matching: find.byType(Scrollable)).first,
          )
          .position;
      position.jumpTo(position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(_tail.hitTestable(), findsOneWidget);
      final before = position.pixels;
      final dock = find.byKey(const ValueKey('drop-editor-dock'));
      final dockBefore = tester.getRect(dock);

      await tester.drag(_tail, const Offset(0, 130));
      await tester.pumpAndSettle();
      expect(position.pixels, lessThan(before - 40));
      expect(tester.getRect(dock), dockBefore);
      expect(editor.focusNode!.hasFocus, isFalse);
      expect(tester.testTextInput.isVisible, isFalse);
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );

  testWidgets('desktop Drop body fills the pane below the last line', (
    tester,
  ) async {
    await _open(tester, 'Desktop body', width: 1280);
    expect(tester.getSize(_tail).height, greaterThan(200));
    expect(
      tester.widget<TextField>(find.byType(TextField).first).style!.fontSize,
      32,
    );
  });

  testWidgets('read-only Drop offers no trailing tap to start editing', (
    tester,
  ) async {
    await _open(tester, 'An old read-only body', readOnly: true);
    expect(find.byType(SuperEditor), findsNothing);
    expect(_tail, findsNothing);
  });

  testWidgets('tag badges follow the body and open the tag as a Drop', (
    tester,
  ) async {
    await _open(tester, '#work memo and #点検');
    expect(find.text('Drop'), findsNothing);
    expect(find.text('#work'), findsOneWidget);
    expect(find.text('#点検'), findsOneWidget);
    await tester.tap(find.text('#work'));
    await tester.pumpAndSettle();
    // No Drop is titled work yet: a new one opens on its Stream (#163).
    expect(find.byType(DropEditorPage, skipOffstage: false), findsNWidgets(2));
    final opened = tester.widget<DropEditorPage>(find.byType(DropEditorPage));
    expect(opened.existingDrop, isNull);
    expect(opened.initialTitle, 'work');
    expect(opened.initialTag, 'work');
    // The title is the tag (#181): the new body does not repeat it.
    expect(find.text('#work'), findsNothing);
    final tabs = tester.widget<TabBar>(find.byType(TabBar).last);
    expect(tabs.controller!.index, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('phone Drop switches between its note and Stream tabs', (
    tester,
  ) async {
    await _open(tester, 'Tabbed body');
    final tabs = tester.widget<TabBar>(find.byType(TabBar)).controller!;
    expect(tabs.index, 0);
    expect(find.byTooltip('Stream'), findsNothing);
    // The title and tags are the topic above both tabs.
    final title = find.byType(TextField).first;
    expect(
      tester.getRect(title).bottom,
      lessThanOrEqualTo(tester.getRect(find.byType(TabBar)).top),
    );
    await tester.tap(find.widgetWithText(Tab, 'Stream'));
    await tester.pumpAndSettle();
    expect(tabs.index, 1);
    expect(title.hitTestable(), findsOneWidget);
    expect(find.text('Editing fixture'), findsOneWidget);
    await tester.tap(find.widgetWithText(Tab, '本文'));
    await tester.pumpAndSettle();
    expect(tabs.index, 0);
    // The editor was kept, not rebuilt from scratch.
    expect(find.byType(SuperEditor), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a Drop\'s Stream gathers its title as a tag (#181)', (
    tester,
  ) async {
    await _open(tester, 'Body with #extra', width: 900, title: 'Trolley');
    final pane = tester.widget<DropContextPane>(find.byType(DropContextPane));
    expect(pane.tags, ['Trolley']);
    expect(pane.initialQuery, 'Trolley');
  });

  testWidgets('a title a tag cannot spell stays out of the Stream tags', (
    tester,
  ) async {
    await _open(tester, 'Plain body', width: 900, title: 'Trolley problem');
    final pane = tester.widget<DropContextPane>(find.byType(DropContextPane));
    expect(pane.tags, isEmpty);
  });
}
