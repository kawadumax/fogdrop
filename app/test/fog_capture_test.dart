import 'package:shared_preferences/shared_preferences.dart';
import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fogdrop/providers/search_provider.dart';
import 'package:fogdrop/ui/components/drop_context_pane.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/editor/fog_card_reader.dart';
import 'package:fogdrop/editor/stored_body.dart';
import 'package:fogdrop/editor/fog_article.dart';
import 'package:fogdrop/editor/fogdrop_editor.dart';
import 'package:fogdrop/ui/components/inline_composer.dart';
import 'package:fogdrop/ui/components/mobile_composer_sheet.dart';
import 'package:fogdrop/editor/fog_references.dart';
import 'package:fogdrop/editor/fog_markdown_style.dart';
import 'package:fogdrop/editor/fog_task_markers.dart';
import 'package:fogdrop/repositories/fog_api_exception.dart';
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:fogdrop/main_web_demo.dart' show BrowserContext;
import 'package:fogdrop/providers/drop_context_provider.dart';
import 'package:fogdrop/providers/drops_provider.dart';
import 'package:fogdrop/providers/fogs_provider.dart';
import 'package:fogdrop/models/drop_data.dart';
import 'package:fogdrop/models/timeline_item.dart';
import 'package:fogdrop/ui/components/fog_timeline.dart';
import 'package:fogdrop/ui/layouts/home_layout.dart';
import 'package:fogdrop/ui/pages/drop_editor_page.dart';
import 'package:fogdrop/ui/pages/fog_reference_results_page.dart';
import 'package:super_editor/super_editor.dart';

import 'support/markdown_menu.dart';

class _EmptyDrops extends DropsNotifier {
  @override
  List<DropData> build() => [];
}

class _LinkedDrops extends DropsNotifier {
  @override
  List<DropData> build() => [
    DropData(
      id: 'existing-project',
      title: 'Project note',
      content: StoredBody.encode('Project body'),
      tags: [],
      isBookmarked: false,
      createdAt: 1760000000000,
      updatedAt: 1760000000000,
    ),
  ];
}

class _TestTimeline extends FogsNotifier {
  int pendingFailures = 1;
  int saved = 0;

  TimelineItem _post(String id, String text, int order) => TimelineItem(
    itemType: 'fog',
    fogId: id,
    fogContent: text,
    fogTags: [],
    fogImageAttachmentIds: [],
    createdAt: 1760000000000 + order,
  );

  @override
  List<TimelineItem> build() => List.generate(
    100,
    (i) => _post('prior-$i', switch (i) {
      0 => '- [ ] Legacy entry',
      1 => StoredBody.encode('See [[Project note]]'),
      _ => StoredBody.encode('Prior **timeline** entry #$i'),
    }, -i),
  );

  @override
  Future<void> loadMore() async {}

  @override
  Future<void> addFog(
    String content, {
    String? locationJson,
    List<String> tags = const [],
    List<String> imageAttachmentIds = const [],
  }) async {
    if (pendingFailures-- > 0) throw StateError('Simulated offline');
    saved++;
    state = AsyncData([_post('verified', content, 1), ...state.value!]);
  }
}

class _HistoryTimeline extends FogsNotifier {
  int olderRequests = 0;
  var hasOlder = true;
  final response = Completer<void>();

  TimelineItem _historyItem(int i) => TimelineItem(
    itemType: 'fog',
    fogId: 'history-$i',
    fogContent: StoredBody.encode(
      '$i: ' + List.filled(12, 'A timeline entry').join(' '),
    ),
    fogTags: [],
    fogImageAttachmentIds: [],
    createdAt: 1760000000000 - 86400000 * i,
  );

  @override
  List<TimelineItem> build() => List.generate(12, _historyItem);

  @override
  bool get canLoadMore => hasOlder;

  @override
  Future<void> loadMore() async {
    olderRequests++;
    await response.future;
    hasOlder = false;
    state = AsyncData([...state.requireValue, _historyItem(12)]);
  }
}

class _ReferenceTimeline extends FogsNotifier {
  TimelineItem _fog(String id, String text, {List<String> tags = const []}) =>
      TimelineItem(
        itemType: 'fog',
        fogId: id,
        fogContent: StoredBody.encode(text),
        fogTags: tags,
        fogImageAttachmentIds: const [],
        createdAt: 1760000000000,
      );

  bool _older = false;

  @override
  bool get canLoadMore => !_older;

  @override
  List<TimelineItem> build() => [
    _fog('linked', 'Current #旅行 [[Project note]]', tags: ['旅行']),
    _fog('literal', 'Literal `[[Project note]]` and #旅行プラン'),
  ];

  @override
  Future<void> loadMore() async {
    _older = true;
    state = AsyncData([
      ...state.value!,
      _fog('older', 'Earlier #旅行 and [[Project note]]'),
    ]);
  }
}

class _TaskTimeline extends FogsNotifier {
  static const body = 'Header\n\n- [ ] **First**\n- [X] Second #keep\n';
  Completer<void> pending = Completer<void>();
  final requests = <(String, int?)>[];
  int _revision = 41;

  @override
  List<TimelineItem> build() => [_item(StoredBody.encode(body))];

  TimelineItem _item(String content) => TimelineItem(
    itemType: 'fog',
    fogId: 'task',
    fogContent: content,
    fogTags: const ['keep'],
    fogImageAttachmentIds: const [],
    createdAt: 1760000000000,
  );

  @override
  bool get isRemoteTimeline => true;

  @override
  int? fogRevision(String id) => _revision;

  @override
  Future<void> loadMore() async {}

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
    expect(id, 'task');
    expect(tags, const ['keep']);
    requests.add((content, expectedRevision));
    await pending.future;
    _revision++;
    state = AsyncData([_item(content)]);
  }
}

class _OlderTaskTimeline extends _TaskTimeline {
  bool _hasOlder = true;

  @override
  List<TimelineItem> build() => [];

  @override
  bool get canLoadMore => _hasOlder;

  @override
  Future<void> loadMore() async {
    _hasOlder = false;
    state = AsyncData([_item(StoredBody.encode(_TaskTimeline.body))]);
  }
}

/// The text of one block of a Timeline card, as [FogCardReader] draws it.
Finder _cardText(String text) => find.byWidgetPredicate(
  (widget) => widget is RichText && widget.text.toPlainText() == text,
);

/// The middle of the character at [offset] in [text], on screen.
Offset _cardTextAt(WidgetTester tester, Finder text, int offset) {
  final paragraph = tester.renderObject<RenderParagraph>(text);
  final box = paragraph
      .getBoxesForSelection(
        TextSelection(baseOffset: offset, extentOffset: offset + 1),
      )
      .first
      .toRect();
  return paragraph.localToGlobal(box.center);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('keeps the original body and stores a normal Markdown link', () {
    final article = FogArticle.fromUrl(
      'https://example.org/a_(b)?topic=music#source',
      title: '日本語 [見出し] & guitar',
    )!;
    const body = '読んで思ったこと  \n次の行\n';
    final stored = FogArticleMarkdown.join(body, article);
    expect(stored, contains('https://example.org/a_(b)?topic=music#source'));
    final decoded = FogArticleMarkdown.split(stored);
    expect(decoded.body, body);
    expect(decoded.article, article);
  });

  test('standalone cards and URL-only fallbacks survive a reload', () {
    final article = FogArticle.fromUrl('https://example.org/article')!;
    final result = FogArticleMarkdown.split(
      FogArticleMarkdown.join('', article),
    );
    expect(result.body, isEmpty);
    expect(result.article, article);
  });

  test('an ordinary Markdown link stays in the body', () {
    const link = '[link](https://example.org)';
    expect(FogArticleMarkdown.split(link), (body: link, article: null));
  });

  test('share accepts a URL field or URL embedded in shared text', () {
    final direct = Uri.https('fogdrop.example', '/', {
      'fog_share_title': '共有した記事',
      'fog_share_url': 'https://news.example.jp/story',
    });
    expect(FogArticle.fromShare(direct)?.title, '共有した記事');
    final fallback = Uri.https('fogdrop.example', '/', {
      'fog_share_text': '記事を読む https://news.example.jp/another',
    });
    expect(FogArticle.fromShare(fallback)?.url.path, '/another');
  });

  test('non-web links and credential URLs are not attachable', () {
    for (final value in [
      'javascript:void(0)',
      'https://account@news.example.jp/a',
      'https://news.example.jp/a b',
      'file:///local.jpg',
      'https://',
    ]) {
      expect(FogArticle.fromUrl(value), isNull, reason: value);
    }
  });

  for (final mobile in [false, true]) {
    testWidgets('pasting a URL creates an optional card (mobile=$mobile)', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = mobile
          ? const Size(390, 800)
          : const Size(1300, 900);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = _TestTimeline()..pendingFailures = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [fogsProvider.overrideWith(() => store)],
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: mobile
                    ? const MobileComposerSheet()
                    : const InlineComposer(),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      final body = tester
          .widget<FogdropEditor>(find.byType(FogdropEditor))
          .controller;
      const input = 'My thoughts https://example.org/story';
      body.text = input;
      await tester.pump(const Duration(milliseconds: 100));
      final card = find.byKey(const ValueKey('fog-article-card'));
      expect(card, findsOneWidget);
      expect(store.saved, 0);

      await tester.tap(find.byTooltip('Remove article link'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(body.text, input);
      expect(card, findsNothing);
      body.text = 'More thoughts https://example.org/story';
      await tester.pump(const Duration(milliseconds: 600));
      expect(card, findsNothing);
      expect(find.byTooltip('Attach article link'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('a shared article opens as a private draft and posts as a card', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = _TestTimeline()..pendingFailures = 0;
    final article = FogArticle.fromUrl(
      'https://example.org/shared-article',
      title: 'Shared headline',
      description: 'Short source description.',
    )!;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [fogsProvider.overrideWith(() => store)],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) {
                return Column(
                  children: [
                    TextButton(
                      onPressed: () => showModalBottomSheet<void>(
                        context: context,
                        isScrollControlled: true,
                        builder: (_) =>
                            MobileComposerSheet(sharedArticle: article),
                      ),
                      child: const Text('Open shared draft'),
                    ),
                    const Expanded(child: FogTimeline()),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open shared draft'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Shared headline'), findsOneWidget);
    expect(find.text('Short source description.'), findsOneWidget);
    expect(
      tester.widget<FogdropEditor>(find.byType(FogdropEditor)).controller.text,
      'https://example.org/shared-article',
    );
    expect(store.saved, 0);
    await tester.tap(find.byKey(const ValueKey('mobile-fog-submit')));
    await tester.pumpAndSettle();
    expect(store.saved, 1);
    expect(find.byType(MobileComposerSheet), findsNothing);
    expect(find.text('Shared headline'), findsOneWidget);
    expect(find.text('Short source description.'), findsOneWidget);
  });

  testWidgets(
    'Timeline auto-loads history without jumping and marks its beginning',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 800);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final history = _HistoryTimeline();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [fogsProvider.overrideWith(() => history)],
          child: const MaterialApp(
            locale: Locale('ja'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: FogTimeline()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final list = find.descendant(
        of: find.byType(FogTimeline),
        matching: find.byType(ListView),
      );
      final scroll = tester.widget<ListView>(list).controller!;
      final end = find.byKey(const ValueKey('timeline-beginning'));
      expect(scroll.position.pixels, scroll.position.minScrollExtent);
      expect(history.olderRequests, 0);
      expect(end, findsNothing);

      scroll.jumpTo(scroll.position.maxScrollExtent - 100);
      await tester.pump();
      final before = scroll.offset;
      expect(history.olderRequests, 1);
      expect(end, findsNothing);

      history.response.complete();
      await tester.pumpAndSettle();
      expect(scroll.offset, closeTo(before, 1));
      expect(scroll.offset, greaterThan(200));
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(history.olderRequests, 1);
      expect(find.text('ここが、最初のFogです。'), findsOneWidget);
      final oldest = find.byKey(const ValueKey<String?>('history-12'));
      expect(
        tester.getBottomLeft(end).dy,
        lessThan(tester.getTopLeft(oldest).dy),
      );
    },
  );

  test('task toggle preserves exact bytes and skips Markdown literals', () {
    const text =
        'Heading  \r\n\r\n- [ ] **same**  \r\n- [ ] **same**\r\n\r\n'
        '```markdown\r\n- [ ] fake\r\n```\r\n\r\n'
        '~~~\r\n- [x] also fake\r\n~~~\r\n\r\n'
        '    - [x] indented code\r\n\r\n- [X] finished';
    final document = parseFogMarkdown(text);
    final tasks = document.whereType<TaskNode>().toList();
    expect(tasks.map((node) => node.isComplete), [false, false, true]);
    final markers = FogTaskMarkers.match(text, document);
    final second = text.indexOf('- [ ]', text.indexOf('- [ ]') + 1) + 3;
    expect(
      markers.toggle(tasks[1].id, true),
      text.replaceRange(second, second + 1, 'x'),
    );
    final last = text.lastIndexOf('[X]') + 1;
    expect(
      markers.toggle(tasks.last.id, false),
      text.replaceRange(last, last + 1, ' '),
    );
    expect(markers.toggle(tasks[0].id, false), isNull);
  });

  test('ambiguous nested task sources fail closed', () {
    // This pinned parser skips a TaskNode's nested list. Never guess which
    // marker belongs to which checkbox when the source and rendered list differ.
    const source = '- [ ] outer\n  - [ ] nested\n- [x] tail';
    final document = parseFogMarkdown(source);
    final tasks = document.whereType<TaskNode>().toList();
    final markers = FogTaskMarkers.match(source, document);
    expect(tasks, isNotEmpty);
    expect(tasks.every((node) => !markers.canToggle(node.id)), isTrue);
    expect(markers.toggle(tasks.first.id, true), isNull);
  });

  testWidgets(
    'Timeline toggles an exact task with a revision and restores after conflict',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 800);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = _TaskTimeline();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            dropsProvider.overrideWith(_EmptyDrops.new),
            fogsProvider.overrideWith(() => store),
          ],
          child: const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: HomeLayout(),
          ),
        ),
      );
      Future<void> frame() async {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
      }

      await frame();
      final boxes = find.byType(Checkbox);
      List<bool?> values() =>
          tester.widgetList<Checkbox>(boxes).map((box) => box.value).toList();
      expect(values(), [false, true]);

      await tester.tap(boxes.first);
      await frame();
      expect(values(), [true, true]);
      final expected = _TaskTimeline.body.replaceFirst('- [ ]', '- [x]');
      expect(store.requests, [(StoredBody.encode(expected), 41)]);
      await tester.tap(boxes.last);
      expect(store.requests, hasLength(1));

      store.pending.completeError(FogApiException(412, 'stale_revision'));
      await frame();
      expect(values(), [false, true]);
      expect(
        find.text(
          'This Fog changed elsewhere. Refresh the timeline before trying again.',
        ),
        findsOneWidget,
      );

      store.pending = Completer<void>();
      await tester.tap(boxes.first);
      await frame();
      store.pending.complete();
      await frame();
      expect(values(), [true, true]);
      expect(store.requests, List.filled(2, (StoredBody.encode(expected), 41)));
      expect(store.state.value!.single.fogContent, StoredBody.encode(expected));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('ordinary hosted Stream can load date-only history', (
    tester,
  ) async {
    final store = _OlderTaskTimeline();
    final container = ProviderContainer(
      overrides: [
        fogsProvider.overrideWith(() => store),
        dropContextApiProvider.overrideWith(
          (ref) => BrowserContext(ref.watch(fogsProvider).value ?? []),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: DropContextPane(instanceId: 'date-only')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Load older Fogs'), findsNothing);
    final stamp = store
        ._item(StoredBody.encode(_TaskTimeline.body))
        .createdAt
        .toInt();
    container
        .read(searchYearProvider.notifier)
        .update(DateTime.fromMillisecondsSinceEpoch(stamp).year);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Load older Fogs'));
    await tester.pumpAndSettle();
    expect(find.byType(Checkbox), findsNWidgets(2));
    expect(find.text('Load older Fogs'), findsNothing);
  });

  testWidgets('Stream loads older Fogs and saves tasks with their revision', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = _OlderTaskTimeline();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dropsProvider.overrideWith(_EmptyDrops.new),
          fogsProvider.overrideWith(() => store),
          dropContextApiProvider.overrideWith(
            (ref) => BrowserContext(ref.watch(fogsProvider).value ?? []),
          ),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: DropEditorPage(initialTitle: '#keep'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Tab, 'Stream'));
    await tester.pumpAndSettle();
    expect(find.text('Stream'), findsOneWidget);
    final boxes = find.byType(Checkbox);
    expect(boxes, findsNothing);
    await tester.tap(find.text('Load older Fogs'));
    await tester.pumpAndSettle();
    expect(boxes, findsNWidgets(2));
    expect(find.text('Load older Fogs'), findsNothing);
    bool? checked() => tester.widget<Checkbox>(boxes.first).value;

    expect(checked(), isFalse);
    final expected = StoredBody.encode(
      _TaskTimeline.body.replaceFirst('- [ ]', '- [x]'),
    );
    await tester.tap(boxes.first);
    await tester.pumpAndSettle();
    expect(checked(), isTrue);
    expect(store.requests, [(expected, 41)]);

    store.pending.completeError(FogApiException(412, 'stale_revision'));
    await tester.pumpAndSettle();
    expect(checked(), isFalse);
    expect(
      find.text(
        'This Fog changed elsewhere. Refresh the timeline before trying again.',
      ),
      findsOneWidget,
    );

    store.pending = Completer<void>();
    await tester.tap(boxes.first);
    await tester.pumpAndSettle();
    store.pending.complete();
    await tester.pumpAndSettle();
    expect(checked(), isTrue);
    expect(store.requests, [(expected, 41), (expected, 41)]);
    expect(store.state.value!.single.fogContent, expected);

    store.pending = Completer<void>();
    await tester.tap(boxes.first);
    await tester.pumpAndSettle();
    expect(store.requests.last, (StoredBody.encode(_TaskTimeline.body), 42));
    store.pending.complete();
    await tester.pumpAndSettle();
    expect(checked(), isFalse);
    await tester.tap(find.widgetWithText(Tab, 'Note'));
    await tester.pumpAndSettle();
    expect(find.byType(DropEditorPage), findsOneWidget);
    expect(find.byType(SuperEditor), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test(
    'Japanese tags and title links omit code and external link fragments',
    () {
      const text = """
**#旅行-福岡** and #旅行 #旅行, [[ Project note ]].
`#inline [[Ignore]]` and [#external](https://example.com)
https://example.org/#fragment and issue#123
     
```
#code [[Also ignored]]
```
""";
      expect(FogReferences.values(text, FogReferenceKind.tag), {'旅行-福岡', '旅行'});
      expect(FogReferences.values(text, FogReferenceKind.dropLink), {
        'Project note',
      });
    },
  );

  testWidgets('tag tap opens the tag as a Drop; backlinks show only links', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dropsProvider.overrideWith(_LinkedDrops.new),
          fogsProvider.overrideWith(_ReferenceTimeline.new),
          dropContextApiProvider.overrideWith(
            (ref) => BrowserContext(ref.watch(fogsProvider).value ?? []),
          ),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: HomeLayout(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));

    Finder body(String bodyText) => find.byWidgetPredicate(
      (widget) =>
          widget is TextComponent && widget.text.toPlainText() == bodyText,
    );

    final results = find.byType(FogReferenceResultsPage);
    Finder within(Finder finder) =>
        find.descendant(of: results, matching: finder);
    await tester.tap(find.widgetWithText(ActionChip, '#旅行'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump(const Duration(seconds: 1));
    // No Drop is titled 旅行: a new one opens on its Stream (#163).
    final tagDrop = tester.widget<DropEditorPage>(find.byType(DropEditorPage));
    expect(tagDrop.existingDrop, isNull);
    expect(tagDrop.initialTag, '旅行');
    expect(
      tester.widget<TabBar>(find.byType(TabBar).last).controller!.index,
      1,
    );
    expect(find.byType(DropContextPane), findsOneWidget);
    await tester.pageBack();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));

    final linked = find.descendant(
      of: find.byType(FogTimeline),
      matching: _cardText('Current #旅行 [[Project note]]'),
    );
    await tester.tapAt(_cardTextAt(tester, linked, 19));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 440));
    expect(find.byType(DropEditorPage), findsOneWidget);
    await tester.tap(find.byTooltip('Backlinks'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 440));
    expect(within(find.text('Backlinks to Project note')), findsOneWidget);
    expect(within(body('Current #旅行 [[Project note]]')), findsOneWidget);
    expect(within(body('Literal [[Project note]] and #旅行プラン')), findsNothing);
    await tester.tap(find.text('Load older Fogs'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    expect(within(body('Earlier #旅行 and [[Project note]]')), findsOneWidget);
    expect(find.text('Load older Fogs'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final width in [1280.0, 900.0, 390.0]) {
    testWidgets(
      'capture retains draft, retries, and reveals Fog at $width px',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 800);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final store = _TestTimeline();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              dropsProvider.overrideWith(_EmptyDrops.new),
              fogsProvider.overrideWith(() => store),
            ],
            child: const MaterialApp(
              locale: Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: HomeLayout(),
            ),
          ),
        );
        Future<void> frame() async {
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 450));
        }

        await frame();

        final timeline = find.byType(FogTimeline);
        final scroll = tester
            .widget<ListView>(
              find.descendant(of: timeline, matching: find.byType(ListView)),
            )
            .controller!;
        final timelineBounds = tester.getRect(timeline);
        final paragraph = find.descendant(
          of: timeline,
          matching: find.byType(RichText),
        );
        final visibleText = paragraph
            .evaluate()
            .map((e) => e.renderObject)
            .whereType<RenderBox>()
            .map((box) => box.localToGlobal(const Offset(20, 8)))
            .firstWhere(timelineBounds.contains);
        if (width < 600) {
          await tester.dragFrom(visibleText, const Offset(0, 570));
        } else {
          await tester.sendEventToBinding(
            PointerScrollEvent(
              position: visibleText,
              scrollDelta: const Offset(0, -570),
            ),
          );
        }
        await frame();
        expect(scroll.offset, greaterThan(300));
        expect(find.byType(FogCardReader).evaluate().length, lessThan(30));

        final isMobile = width < 600;
        final open = find.byKey(const ValueKey('open-fog-composer'));
        if (isMobile) {
          expect(
            find.descendant(of: open, matching: find.text('Fog')),
            findsOneWidget,
          );
          expect(
            find.descendant(of: open, matching: find.byIcon(Icons.add)),
            findsOneWidget,
          );
          expect(tester.widget<FloatingActionButton>(open).tooltip, 'New Fog');
          await tester.tap(open);
          await frame();
          expect(find.text('Fog').hitTestable(), findsOneWidget);
        } else {
          expect(
            tester
                .getTopLeft(
                  find.byKey(const ValueKey('inline-fog-composer-card')),
                )
                .dy,
            greaterThanOrEqualTo(tester.getBottomLeft(timeline).dy),
          );
        }
        final post = find.byKey(
          ValueKey(isMobile ? 'mobile-fog-submit' : 'inline-fog-submit'),
        );
        expect(tester.widget<ElevatedButton>(post).onPressed, isNull);

        final hint = find.text('Jot something down…');
        final markdown = find.byKey(const ValueKey('editor-markdown-menu'));
        expect(hint, findsOneWidget);
        expect(
          tester.getTopLeft(markdown).dy,
          greaterThan(tester.getTopLeft(hint).dy),
        );
        expect(
          tester.getCenter(markdown).dx,
          lessThan(tester.getCenter(post).dx),
        );
        if (!isMobile) {
          final composer = find.byKey(
            const ValueKey('inline-fog-composer-card'),
          );
          final recent = find.descendant(
            of: find.byKey(const ValueKey<String?>('prior-0')),
            matching: find.byType(Card),
          );
          // The recent post was scrolled off-screen above; compare the lane
          // with a card that is still mounted in the current viewport.
          final visibleCard = recent.evaluate().isNotEmpty
              ? recent
              : find
                    .descendant(of: timeline, matching: find.byType(Card))
                    .first;
          expect(
            tester.getRect(composer).left,
            tester.getRect(visibleCard).left,
          );
          expect(
            tester.getSize(composer).width,
            tester.getSize(visibleCard).width,
          );
        }

        if (isMobile) {
          final tools = find.byKey(const ValueKey('fog-capture-tools-scroll'));
          final strip = tester.state<ScrollableState>(
            find.descendant(of: tools, matching: find.byType(Scrollable)),
          );
          expect(strip.position.maxScrollExtent, greaterThan(0));
          final modeBefore = tester.getRect(markdown);
          final postBefore = tester.getRect(post);
          await tester.drag(tools, const Offset(-100, 0));
          await frame();
          expect(strip.position.pixels, greaterThan(0));
          expect(tester.getRect(markdown), modeBefore);
          expect(tester.getRect(post), postBefore);
          expect(markdown.hitTestable(), findsOneWidget);
        }

        // The draft is edited visually only; plain text goes in by paste.
        expect(
          find.byKey(const ValueKey('markdown-source-field')),
          findsNothing,
        );
        const body = 'Captured after a retry';
        await pasteFogMarkdown(tester, body);
        Finder drafted() => find.byWidgetPredicate(
          (widget) =>
              widget is TextComponent && widget.text.toPlainText() == body,
        );
        expect(drafted(), findsOneWidget);

        if (isMobile) {
          await tester.tap(find.byTooltip('Cancel'));
          await frame();
          expect(find.text('Discard this draft?'), findsOneWidget);
          await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
          await frame();
        }

        await tester.tap(post);
        await frame();
        expect(
          find.text('Not saved. Your draft is still here. Please try again.'),
          findsOneWidget,
        );
        expect(drafted(), findsOneWidget);
        expect(store.saved, 0);
        expect(scroll.offset, greaterThan(300));

        await tester.tap(post);
        await frame();
        expect(store.saved, 1);
        expect(StoredBody.text(store.state.value!.first.fogContent!), body);
        expect(scroll.offset, 0);
        final postedText = find.descendant(
          of: timeline,
          matching: _cardText(body),
        );
        expect(postedText, findsOneWidget);
        // The composer was cleared: the timeline card is the only copy.
        expect(drafted(), findsNothing);
        expect(
          tester.getRect(timeline).contains(tester.getCenter(postedText)),
          isTrue,
        );
        expect(tester.takeException(), isNull);

        if (isMobile) {
          await tester.tap(open);
          await frame();
          expect(tester.widget<ElevatedButton>(post).onPressed, isNull);
        }
      },
    );
  }

  for (final width in [390.0, 1280.0]) {
    testWidgets('Timeline card layout and actions at $width px', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 800);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            dropsProvider.overrideWith(_EmptyDrops.new),
            fogsProvider.overrideWith(_TestTimeline.new),
          ],
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: ThemeData(
              brightness: width < 600 ? Brightness.dark : Brightness.light,
            ),
            home: const HomeLayout(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Finder post(String id) => find.byKey(ValueKey<String?>(id));
      Finder card(String id) =>
          find.descendant(of: post(id), matching: find.byType(Card));
      Finder menu(String id) => find.descendant(
        of: card(id),
        matching: find.byIcon(Icons.more_horiz),
      );

      Finder menuItem(String label) => find.ancestor(
        of: find.text(label),
        matching: find.byWidgetPredicate((widget) => widget is PopupMenuItem),
      );

      final latest = tester.getRect(card('prior-0'));
      final older = tester.getRect(card('prior-1'));
      expect(latest.top, greaterThan(older.bottom));
      expect(latest.width, width < 600 ? width - 24 : 800);
      expect(latest.left, older.left);
      expect(
        find.descendant(
          of: card('prior-1'),
          matching: find.byType(FogCardReader),
        ),
        findsOneWidget,
      );

      expect(
        find.descendant(
          of: card('prior-0'),
          matching: find.byType(FogCardReader),
        ),
        findsOneWidget,
      );

      final legacyTask = find.descendant(
        of: card('prior-0'),
        matching: find.byType(Checkbox),
      );
      expect(tester.widget<Checkbox>(legacyTask).onChanged, isNull);

      await tester.tap(menu('prior-0'));
      await tester.pumpAndSettle();
      final legacyEdit = menuItem('Edit');
      expect(
        tester.widget<PopupMenuItem<dynamic>>(legacyEdit).enabled,
        isFalse,
      );
      await tester.tap(menuItem('Delete'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(card('prior-0'), findsOneWidget);

      await tester.tap(menu('prior-1'));
      await tester.pumpAndSettle();
      await tester.tap(menuItem('Edit'));
      await tester.pump();
      // The editor starts blinking its cursor, so it never settles entirely.
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.text('Save Edit'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'Fog title link opens the existing Drop in the Home shell',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final drops = _LinkedDrops();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            dropsProvider.overrideWith(() => drops),
            fogsProvider.overrideWith(_TestTimeline.new),
          ],
          child: const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: HomeLayout(),
          ),
        ),
      );
      await tester.pump();
      final link = _cardText('See [[Project note]]');
      await tester.tapAt(_cardTextAt(tester, link, 9));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      final route = tester.widget<DropEditorPage>(find.byType(DropEditorPage));
      expect(route.existingDrop?.id, 'existing-project');
      expect(route.initialTitle, 'Project note');
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );
}
