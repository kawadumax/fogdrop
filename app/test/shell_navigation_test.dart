import 'package:fogdrop/ui/components/daily_note_stream.dart';
import 'package:fogdrop/providers/mastodon_oauth_provider.dart';
import 'package:fogdrop/repositories/mastodon_oauth_repository.dart';
import 'package:fogdrop/ui/components/mastodon_oauth_settings.dart';
import 'package:fogdrop/repositories/mastodon_public_repository.dart';
import 'package:fogdrop/theme/app_typography.dart'
    show appBundlesJapaneseFont, appJapaneseFontFallbacks;
import 'package:fogdrop/editor/stored_body.dart';
import 'package:fogdrop/editor/fogdrop_editor.dart';
import 'package:fogdrop/editor/fog_markdown_reader.dart';
import 'package:fogdrop/editor/fog_markdown_style.dart';
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:fogdrop/providers/drop_context_provider.dart';
import 'package:fogdrop/providers/locale_provider.dart';
import 'package:fogdrop/providers/theme_provider.dart';
import 'package:fogdrop/theme/app_palette.dart';
import 'package:fogdrop/providers/official_plugin_settings.dart';
import 'package:fogdrop/models/search_result.dart';
import 'package:super_editor/super_editor.dart';
import 'package:super_editor/super_editor_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fogdrop/main.dart';
import 'package:fogdrop/providers/drops_provider.dart';
import 'package:fogdrop/providers/fogs_provider.dart';
import 'package:fogdrop/models/drop_data.dart';
import 'package:fogdrop/models/timeline_item.dart';
import 'package:fogdrop/ui/components/drop_context_pane.dart';
import 'package:fogdrop/ui/components/fog_timeline.dart';
import 'package:fogdrop/ui/components/fog_card_from_timeline.dart';
import 'package:fogdrop/ui/components/managed_todo_badge.dart';
import 'package:fogdrop/ui/pages/drop_editor_page.dart';
import 'package:fogdrop/ui/pages/all_drops_page.dart';
import 'package:fogdrop/ui/pages/settings_page.dart';

import 'timeline_card_time_test.dart' as timeline_card_time_tests;
import 'drop_library_test.dart' as drop_library_tests;

class _SharedMastodonArchive extends MastodonOAuthRepository {
  _SharedMastodonArchive() : super(Uri.parse('https://fogdrop.example.org'));

  bool archiveExists = false;
  final calls = <String>[];
  final account = MastodonAccount.parse('@owner@mastodon.social')!;

  @override
  Future<MastodonOAuthStatus> status() async {
    calls.add('status');
    return MastodonOAuthStatus(
      available: true,
      origin: Uri.parse('https://mastodon.social'),
      archiveAccount: archiveExists ? account : null,
    );
  }

  @override
  Future<MastodonArchivePage> archive(
    MastodonAccount account, {
    bool refresh = false,
    String? before,
  }) async {
    expect(refresh, isFalse);
    expect(account.handle, this.account.handle);
    calls.add('archive');
    return MastodonArchivePage([
      MastodonPost(
        id: '123',
        createdAt: DateTime.utc(2026, 12, 6),
        text: 'Saved Mastodon note',
        archived: true,
        followersOnly: true,
      ),
    ], null);
  }

  @override
  Future<List<MastodonPost>> posts(MastodonAccount account) async =>
      throw StateError('Unlinked browser must not fetch Mastodon posts');
}

class DemoDrops extends DropsNotifier {
  @override
  List<DropData> build() => [];
}

class DemoTimeline extends FogsNotifier {
  @override
  List<TimelineItem> build() => [
    TimelineItem(
      itemType: 'fog',
      fogId: 'test',
      fogContent: 'ダミーの朝',
      fogTags: [],
      fogImageAttachmentIds: [],
      createdAt: 1,
    ),
  ];
}

class _HostedDemoTimeline extends DemoTimeline {
  int refreshCount = 0;

  @override
  Future<void> refreshTimeline() async {
    refreshCount++;
  }

  @override
  bool get isRemoteTimeline => true;
}

class _NoContext implements DropContextApi {
  @override
  Future<List<SearchResult>> search({
    required String query,
    int? year,
    int? month,
    int? dayOfWeek,
    String? locationLike,
  }) async => [];
}

class _StreamFixture implements DropContextApi {
  final contents = [
    StoredBody.encode('**Stream bold**\n\n- [ ] Read-only task'),
    '{"blocks":[{"type":"heading","headingLevel":2,"content":"旧Stream見出し"},'
        '{"type":"listItem","content":"旧チェック","checkState":"done"}]}',
  ];

  @override
  Future<List<SearchResult>> search({
    required String query,
    int? year,
    int? month,
    int? dayOfWeek,
    String? locationLike,
  }) async => query.isEmpty
      ? []
      : [
          for (final (index, body) in contents.indexed)
            SearchResult(
              id: 'stream-$index',
              resultType: 'fog',
              content: body,
              tags: [],
              createdAt: 1760000000000,
            ),
        ];
}

void main() {
  group('Drop library', drop_library_tests.main);

  testWidgets('unlinked browser can discover a shared archive on refresh', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1500, 800);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    SharedPreferences.setMockInitialValues({'language_code': 'ja'});
    final repository = _SharedMastodonArchive();
    addTearDown(repository.dispose);
    final container = ProviderContainer(
      overrides: [
        mastodonOAuthRepositoryProvider.overrideWithValue(repository),
        dropsProvider.overrideWith(DemoDrops.new),
        fogsProvider.overrideWith(_HostedDemoTimeline.new),
      ],
    );
    addTearDown(container.dispose);
    await t.pumpWidget(
      UncontrolledProviderScope(container: container, child: const MyApp()),
    );
    await t.pump();
    await t.pump(const Duration(milliseconds: 550));
    expect(repository.calls, ['status']);
    expect(find.text('Saved Mastodon note'), findsNothing);

    repository.archiveExists = true;
    final refresh = find.descendant(
      of: find.byKey(const ValueKey('timeline-refresh')),
      matching: find.byType(IconButton),
    );
    expect(t.widget<IconButton>(refresh).onPressed, isNotNull);
    await t.tap(refresh);
    await t.pump();
    await t.pump(const Duration(milliseconds: 550));
    expect(repository.calls, ['status', 'status', 'archive']);
    expect(
      container.read(mastodonOAuthProvider).requireValue.settings.account,
      isNull,
    );
    expect(find.text('Saved Mastodon note'), findsOneWidget);

    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('ja'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: MastodonOAuthSettings()),
        ),
      ),
    );
    await t.pumpAndSettle();
    final saved = find.text('保存済みの投稿を表示中');
    final connect = find.text('Mastodonと連携');
    expect(saved, findsOneWidget);
    expect(connect, findsOneWidget);
    expect(t.getTopLeft(saved).dy, lessThan(t.getTopLeft(connect).dy));
    expect(t.takeException(), isNull);
  });
  testWidgets('Daily Note Stream shows an unlinked shared Mastodon archive', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final repository = _SharedMastodonArchive()..archiveExists = true;
    addTearDown(repository.dispose);
    final container = ProviderContainer(
      overrides: [
        mastodonOAuthRepositoryProvider.overrideWithValue(repository),
        fogsProvider.overrideWith(DemoTimeline.new),
      ],
    );
    addTearDown(container.dispose);
    final localDate = DateTime.utc(2026, 12, 6).toLocal();
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: DailyNoteStream(day: localDate)),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Saved Mastodon note'), findsOneWidget);
    expect(repository.calls, ['status', 'archive']);
    await t.enterText(find.byType(TextField), 'unrelated');
    await t.pumpAndSettle();
    expect(find.text('Saved Mastodon note'), findsNothing);
    expect(repository.calls, ['status', 'archive']);
  });
  test(
    'Japanese UI keeps primary navigation in English and names Stream once',
    () async {
      final copy = await AppLocalizations.delegate.load(const Locale('ja'));
      expect(
        [copy.timeline, copy.dropsTab, copy.settingsTab],
        ['Timeline', 'Drop', 'Settings'],
      );
      expect(copy.dropStreamSearchHint, 'Stream内を検索');
      expect(copy.editorAddTask, 'タスクを追加');
      expect(copy.editorBold, '太字');
    },
  );

  test('Coffee has accessible foreground pairs without changing Standard', () {
    for (final brightness in Brightness.values) {
      final coffee = AppPalette.coffee.colors(brightness);
      expect(coffee.brightness, brightness);
      expect(
        coffee.primary,
        isNot(AppPalette.standard.colors(brightness).primary),
      );
      double contrast(Color a, Color b) {
        final first = a.computeLuminance();
        final second = b.computeLuminance();
        return first > second
            ? (first + 0.05) / (second + 0.05)
            : (second + 0.05) / (first + 0.05);
      }

      expect(contrast(coffee.primary, coffee.onPrimary), greaterThan(4.5));
      for (final surface in [coffee.surface, coffee.surfaceContainerHighest]) {
        expect(contrast(surface, coffee.onSurface), greaterThan(4.5));
        expect(contrast(surface, coffee.onSurfaceVariant), greaterThan(4.5));
      }
    }
    const blue = Color(0xFF007AFF);
    expect(
      AppPalette.standard.colors(Brightness.light),
      ColorScheme.fromSeed(seedColor: blue, primary: blue),
    );
    expect(
      AppPalette.standard.colors(Brightness.dark),
      ColorScheme.fromSeed(seedColor: blue, brightness: Brightness.dark),
    );
  });

  testWidgets('Coffee is independent of display mode and persists', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 800);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    SharedPreferences.setMockInitialValues({
      'theme_mode': 'light',
      'theme_palette': 'unknown-palette',
    });
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          dropsProvider.overrideWith(DemoDrops.new),
          fogsProvider.overrideWith(_HostedDemoTimeline.new),
        ],
        child: const MyApp(),
      ),
    );
    // The Settings shell can contain independent loading animations. Wait
    // only for the route and theme animations this test cares about.
    Future<void> frame() async {
      await t.pump();
      await t.pump(const Duration(milliseconds: 550));
    }

    await frame();
    final l10n = AppLocalizations.of(t.element(find.byType(FogTimeline)))!;
    await t.tap(
      find.descendant(
        of: find.byType(BottomNavigationBar),
        matching: find.text(l10n.settingsTab),
      ),
    );
    await frame();
    final settings = find.byType(SettingsPage);
    final tile = find.byKey(const ValueKey('fog-palette-selector'));
    final container = ProviderScope.containerOf(t.element(settings));
    ColorScheme scheme() => Theme.of(t.element(settings)).colorScheme;

    expect(container.read(themeModeProvider), ThemeMode.light);
    expect(container.read(appPaletteProvider), AppPalette.standard);
    expect(
      scheme().primary,
      AppPalette.standard.colors(Brightness.light).primary,
    );
    await t.tap(tile);
    await frame();
    await t.tap(find.byKey(const ValueKey('fog-palette-coffee')));
    await frame();
    expect(
      scheme().primary,
      AppPalette.coffee.colors(Brightness.light).primary,
    );
    expect(container.read(themeModeProvider), ThemeMode.light);

    await t.tap(find.text(l10n.appearanceModeDark));
    await frame();
    expect(scheme().brightness, Brightness.dark);
    expect(scheme().surface, AppPalette.coffee.colors(Brightness.dark).surface);
    expect(container.read(appPaletteProvider), AppPalette.coffee);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('theme_palette'), 'coffee');
    expect(prefs.getString('theme_mode'), 'dark');
    final restarted = ProviderContainer();
    addTearDown(restarted.dispose);
    await restarted.read(appPaletteProvider.notifier).load();
    await restarted.read(themeModeProvider.notifier).load();
    expect(restarted.read(appPaletteProvider), AppPalette.coffee);
    expect(restarted.read(themeModeProvider), ThemeMode.dark);

    await t.tap(tile);
    await frame();
    await t.tap(find.byKey(const ValueKey('fog-palette-standard')));
    await frame();
    expect(prefs.getString('theme_palette'), 'standard');
    expect(container.read(themeModeProvider), ThemeMode.dark);
    expect(
      scheme().primary,
      AppPalette.standard.colors(Brightness.dark).primary,
    );
    expect(t.takeException(), isNull);
  });

  for (final brightness in Brightness.values) {
    for (final width in [390.0, 1280.0]) {
      testWidgets(
        'Drop task highlight spans the title and badge at $width in $brightness',
        (tester) async {
          SharedPreferences.setMockInitialValues({});
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = Size(width, 800);
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.view.resetPhysicalSize);
          final colors = ColorScheme.fromSeed(
            seedColor: Colors.blue,
            brightness: brightness,
          );
          const body = '- DOING Wide task title';
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                dropsProvider.overrideWith(DemoDrops.new),
                dropContextApiProvider.overrideWithValue(_NoContext()),
              ],
              child: MaterialApp(
                theme: ThemeData(colorScheme: colors),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: DropEditorPage(
                  existingDrop: DropData(
                    id: 'task-contrast',
                    title: 'Task contrast',
                    content: StoredBody.encode(body),
                    tags: const [],
                    createdAt: 1,
                    updatedAt: 1,
                    isBookmarked: false,
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
          final badge = find.byType(ManagedTodoBadge);
          final title = find.byWidgetPredicate(
            (widget) =>
                widget is TextComponent &&
                widget.text.toPlainText() == 'Wide task title',
          );
          expect(badge, findsOneWidget);
          expect(title, findsOneWidget);
          final wide = width >= dropMobileBreakpoint;
          final rowColor = colors.surfaceContainerLow;
          final highlight = find.ancestor(
            of: badge,
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is DecoratedBox &&
                  widget.decoration is BoxDecoration &&
                  (widget.decoration as BoxDecoration).color == rowColor,
            ),
          );
          expect(highlight, findsOneWidget);
          final row = tester.getRect(highlight);
          final badgeBounds = tester.getRect(badge);
          final titleBounds = tester.getRect(title);
          expect(row.contains(badgeBounds.center), isTrue);
          expect(row.contains(titleBounds.center), isTrue);
          expect(row.left, lessThan(titleBounds.left));
          expect(row.right, greaterThan(badgeBounds.right));
          if (wide) {
            // No frame around a wide Drop body: the page is the note.
            expect(find.byType(DecoratedSliver), findsNothing);
            expect(row.width, greaterThan(550));
          }
          final composer = tester.widget<FogdropEditor>(
            find.byType(FogdropEditor),
          );
          expect(composer.controller.text, body);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  group('Timeline timestamp alignment', timeline_card_time_tests.main);
  testWidgets(
    'normal Drop title is blank, reference and Daily Note titles are preserved',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      Future<String> titleOf(DropEditorPage page) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [dropsProvider.overrideWith(DemoDrops.new)],
            child: MaterialApp(
              key: ObjectKey(page),
              locale: const Locale('ja'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: page,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final l10n = AppLocalizations.of(
          tester.element(find.byType(DropEditorPage)),
        )!;
        final title = find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.decoration?.hintText == l10n.dropTitlePlaceholder,
        );
        return tester.widget<TextField>(title).controller!.text;
      }

      expect(await titleOf(const DropEditorPage()), isEmpty);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(DropEditorPage)),
      )!;
      await tester.tap(find.widgetWithText(FilledButton, l10n.saveDrop));
      await tester.pump();
      expect(find.text(l10n.titleRequired), findsOneWidget);
      expect(find.byType(DropEditorPage), findsOneWidget);
      expect(
        await titleOf(const DropEditorPage(initialTitle: 'Reference title')),
        'Reference title',
      );
      expect(
        await titleOf(
          DropEditorPage(
            existingDrop: DropData(
              id: 'daily-2026-12-06',
              title: '2026-12-06',
              content: StoredBody.encode(''),
              tags: const [],
              createdAt: 1,
              updatedAt: 1,
              isBookmarked: false,
            ),
          ),
        ),
        '2026-12-06',
      );
    },
  );

  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets(
    'official weekday plugin can be disabled, survives restart and can be re-enabled',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 740);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);

      Widget shell(ProviderContainer session) => UncontrolledProviderScope(
        container: session,
        child: MaterialApp(
          locale: const Locale('ja'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: DateSeparator(date: DateTime(2026, 12, 6)),
              floatingActionButton: FloatingActionButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const SettingsPage()),
                ),
                child: const Icon(Icons.settings),
              ),
            ),
          ),
        ),
      );
      final separator = find.byType(DateSeparator);
      final label = find.descendant(
        of: separator,
        matching: find.textContaining('日'),
      );
      const key = ValueKey('official-plugin-timeline-weekday');
      final toggle = find.byKey(key);

      Future<void> openSettings() async {
        await t.tap(find.byIcon(Icons.settings));
        await t.pumpAndSettle();
        await t.scrollUntilVisible(
          toggle,
          100,
          scrollable: find.byType(Scrollable).last,
        );
        await t.pumpAndSettle();
      }

      ProviderContainer session() => ProviderContainer.test(overrides: []);
      final first = session();
      await t.pumpWidget(shell(first));
      await t.pumpAndSettle();
      expect(label, findsOneWidget);
      final date = find.descendant(
        of: separator,
        matching: find.textContaining('2026/12/6'),
      );
      final divider = find.descendant(
        of: separator,
        matching: find.byType(Divider),
      );
      expect(divider, findsNWidgets(2));
      expect(t.getSize(divider.first).width, t.getSize(divider.last).width);
      // The date and its weekday are one centered line of text.
      expect(t.getCenter(date).dx, closeTo(t.getCenter(separator).dx, 0.1));
      expect(t.widget<Text>(date).textSpan!.toPlainText(), '2026/12/6\u2002日');
      await openSettings();
      expect(t.widget<SwitchListTile>(toggle).value, isTrue);
      await t.tap(toggle);
      await t.pumpAndSettle();
      expect(t.widget<SwitchListTile>(toggle).value, isFalse);
      Navigator.of(t.element(find.byType(SettingsPage))).pop();
      await t.pumpAndSettle();
      expect(label, findsNothing);
      expect(find.text('2026/12/6'), findsOneWidget);

      // New provider session re-reads the stored preference, not the old state.
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
      final second = session();
      await t.pumpWidget(shell(second));
      await t.pumpAndSettle();
      expect(label, findsNothing);
      expect(second.read(timelineDayPluginsProvider), isEmpty);

      await openSettings();
      expect(t.widget<SwitchListTile>(toggle).value, isFalse);
      await t.tap(toggle);
      await t.pumpAndSettle();
      Navigator.of(t.element(find.byType(SettingsPage))).pop();
      await t.pumpAndSettle();
      expect(label, findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'Drop opens visually with terminal newlines; only unsafe content falls back',
    (t) async {
      Widget page(String body) => ProviderScope(
        overrides: [
          dropsProvider.overrideWith(DemoDrops.new),
          dropContextApiProvider.overrideWithValue(_NoContext()),
        ],
        child: MaterialApp(
          locale: const Locale('ja'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: DropEditorPage(
            key: ValueKey(body),
            existingDrop: DropData(
              id: 'reopen',
              title: 'メモ',
              content: StoredBody.encode(body),
              tags: [],
              createdAt: 1,
              updatedAt: 1,
              isBookmarked: false,
            ),
          ),
        ),
      );
      const modeKey = ValueKey('drop-editor-mode');
      final raw = find.byKey(const ValueKey('markdown-source-field'));
      const initial = '一行目\n二行目\n\n';
      await t.pumpWidget(page(initial));
      await t.pump(const Duration(milliseconds: 500));
      expect(find.byType(SuperEditor), findsOneWidget);
      expect(find.byKey(modeKey), findsNothing);
      expect(raw, findsNothing);
      expect(
        t.widget<FogdropEditor>(find.byType(FogdropEditor)).controller.text,
        initial,
      );

      const unsafe = '本文\n\n<!-- 保持する -->\n';
      await t.pumpWidget(page(unsafe));
      await t.pump(const Duration(milliseconds: 500));
      expect(find.byType(SuperEditor), findsNothing);
      expect(t.widget<TextField>(raw).controller!.text, unsafe);
      await t.enterText(raw, '直した本文\n\n');
      await t.tap(find.byKey(modeKey));
      await t.pump();
      expect(find.byType(SuperEditor), findsOneWidget);
      expect(find.byKey(modeKey), findsNothing);
    },
  );

  testWidgets(
    'Drop task boxes align to the first line even when text wraps',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 740);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      const short = '短いタスク';
      final long = List.filled(10, '長いタスクが折り返す').join(' ');
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            dropsProvider.overrideWith(DemoDrops.new),
            dropContextApiProvider.overrideWithValue(_NoContext()),
          ],
          child: MaterialApp(
            locale: const Locale('ja'),
            theme: ThemeData.dark(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: DropEditorPage(
              existingDrop: DropData(
                id: 'alignment',
                title: '確認',
                content: StoredBody.encode('- [ ] $short\n- [ ] $long'),
                tags: [],
                createdAt: 1,
                updatedAt: 1,
                isBookmarked: false,
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final checkboxes = find.byType(Checkbox);
      expect(checkboxes, findsNWidgets(2));
      for (final (index, note) in [short, long].indexed) {
        final component = find.byWidgetPredicate(
          (w) => w is TextComponent && w.text.toPlainText() == note,
        );
        final state = t.state<TextComponentState>(component);
        Rect caret(int offset) => state
            .getRectForPosition(TextNodePosition(offset: offset))
            .shift(t.getTopLeft(component));
        expect(
          t.getCenter(checkboxes.at(index)).dy,
          closeTo(caret(0).center.dy, 2),
        );
        if (index == 1)
          expect(caret(note.length).top, greaterThan(caret(0).bottom));
      }
      await t.tap(checkboxes.first);
      await t.pump();
      final editor = t.widget<SuperEditor>(find.byType(SuperEditor));
      expect(
        (editor.editor.document.getNodeAt(0)! as TaskNode).isComplete,
        isTrue,
      );
      expect(
        (editor.editor.document.getNodeAt(1)! as TaskNode).isComplete,
        isFalse,
      );
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    '320px Drop dock keeps bullets in view and lights Save after an edit',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 720);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            dropsProvider.overrideWith(DemoDrops.new),
            dropContextApiProvider.overrideWithValue(_NoContext()),
          ],
          child: MaterialApp(
            locale: const Locale('ja'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const DropEditorPage(),
          ),
        ),
      );
      await t.pumpAndSettle();
      // Nothing written yet: Save is muted but still a button.
      expect(find.byKey(const ValueKey('drop-save-unchanged')), findsOneWidget);
      expect(find.byKey(const ValueKey('drop-save-changed')), findsNothing);

      // On a phone the formatting group folds into "…"; bullets stay out.
      final bullets = find.byKey(const ValueKey('drop-insert-bullets'));
      expect(bullets.hitTestable(), findsOneWidget);
      final todo = find.byKey(const ValueKey('drop-insert-todo'));
      expect(t.getRect(bullets).left, lessThan(t.getRect(todo).left));
      await t.tap(bullets);
      await t.pump();
      final visual = t.widget<SuperEditor>(find.byType(SuperEditor));
      expect(visual.editor.document.getNodeAt(0), isA<ListItemNode>());

      await t.enterText(find.byType(TextField).first, '買い物');
      await t.pump();
      expect(find.byKey(const ValueKey('drop-save-changed')), findsOneWidget);
      await t.enterText(find.byType(TextField).first, '');
      await t.pump();
      expect(find.byKey(const ValueKey('drop-save-unchanged')), findsOneWidget);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    '320px Android Drop dock inserts TODO and wiki links above keyboard',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 720);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetViewInsets);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            dropsProvider.overrideWith(DemoDrops.new),
            dropContextApiProvider.overrideWithValue(_NoContext()),
          ],
          child: MaterialApp(
            locale: const Locale('ja'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const DropEditorPage(),
          ),
        ),
      );
      await t.pumpAndSettle();
      final todo = find.byKey(const ValueKey('drop-insert-todo'));
      final link = find.byKey(const ValueKey('drop-insert-link'));
      final dock = find.byKey(const ValueKey('drop-editor-dock'));
      final mode = find.byKey(const ValueKey('drop-editor-mode'));
      final visual = t.widget<SuperEditor>(find.byType(SuperEditor));
      expect(t.getRect(todo).width, greaterThanOrEqualTo(44));
      await t.tap(todo);
      await t.pump();
      expect(visual.focusNode!.hasFocus, isTrue);
      expect(t.testTextInput.isVisible, isTrue);
      final task = visual.editor.document.getNodeAt(0)!;
      expect(task, isA<TaskNode>());
      expect((task as TaskNode).isComplete, isFalse);

      t.view.viewInsets = const FakeViewPadding(bottom: 280);
      await t.pump(const Duration(milliseconds: 350));
      expect(t.getBottomLeft(dock).dy, lessThanOrEqualTo(440));
      expect(todo.hitTestable(), findsOneWidget);
      expect(link.hitTestable(), findsOneWidget);
      await t.tap(link);
      await t.pump();
      final edited = visual.editor.document.getNodeAt(0)! as TaskNode;
      expect(edited.text.toPlainText(), '[[]]');
      final position =
          visual.editor.composer.selection!.extent.nodePosition
              as TextNodePosition;
      expect(position.offset, 2);

      final client = imeClientGetter();
      final before = client.currentTextEditingValue!;
      const typed = '買い物';
      final caret = before.selection.extentOffset;
      client.updateEditingValueWithDeltas([
        TextEditingDeltaInsertion(
          oldText: before.text,
          textInserted: typed,
          insertionOffset: caret,
          selection: TextSelection.collapsed(offset: caret + typed.length),
          composing: TextRange.empty,
        ),
      ]);
      await t.pump();
      final draft = t.widget<FogdropEditor>(find.byType(FogdropEditor));
      expect(draft.controller.text.trim(), '- [ ] [[買い物]]');
      expect(mode, findsNothing);
      expect(find.byKey(const ValueKey('markdown-source-field')), findsNothing);
      expect(t.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'Drop link wraps a same-line selection without replacing content',
    (t) async {
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            dropsProvider.overrideWith(DemoDrops.new),
            dropContextApiProvider.overrideWithValue(_NoContext()),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: DropEditorPage(
              existingDrop: DropData(
                id: 'note',
                title: 'Note',
                content: StoredBody.encode('before target after'),
                tags: [],
                createdAt: 1,
                updatedAt: 1,
                isBookmarked: false,
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final visual = t.widget<SuperEditor>(find.byType(SuperEditor));
      final node = visual.editor.document.getNodeAt(0)!;
      DocumentPosition position(int offset) => DocumentPosition(
        nodeId: node.id,
        nodePosition: TextNodePosition(offset: offset),
      );
      visual.editor.execute([
        ChangeSelectionRequest(
          DocumentSelection(base: position(13), extent: position(7)),
          SelectionChangeType.expandSelection,
          SelectionReason.userInteraction,
        ),
      ]);
      await t.pump();
      await t.tap(find.byKey(const ValueKey('drop-insert-link')));
      await t.pump();
      final edited = visual.editor.document.getNodeAt(0)! as TextNode;
      expect(edited.text.toPlainText(), 'before [[target]] after');
    },
  );

  testWidgets(
    'Drop Stream reads Markdown and legacy bodies using SuperReader',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1280, 800);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      final fixture = _StreamFixture();
      final before = List<String>.of(fixture.contents);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            dropsProvider.overrideWith(DemoDrops.new),
            dropContextApiProvider.overrideWithValue(fixture),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: DropContextPane(
                instanceId: 'stream-test',
                initialQuery: 'Stream',
              ),
            ),
          ),
        ),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 350));
      await t.pump();
      expect(t.takeException(), isNull);
      expect(find.byType(SuperReader), findsNWidgets(2));
      final readers = t.widgetList<FogMarkdownReader>(
        find.byType(FogMarkdownReader),
      );
      expect(readers.every((reader) => reader.onTaskToggle == null), isTrue);
      final bold = find.byWidgetPredicate(
        (w) => w is TextComponent && w.text.toPlainText() == 'Stream bold',
      );
      expect(
        t
            .widget<TextComponent>(bold)
            .text
            .hasAttributionAt(0, attribution: boldAttribution),
        isTrue,
      );
      expect(
        find.byWidgetPredicate(
          (w) => w is TextComponent && w.text.toPlainText() == '旧Stream見出し',
        ),
        findsOneWidget,
      );
      expect(readers.last.markdown, '## 旧Stream見出し\n- [x] 旧チェック');
      expect(StoredBody.text(before.last), '## 旧Stream見出し\n- DONE 旧チェック');
      expect(fixture.contents, before);
      expect(t.takeException(), isNull);
    },
  );

  for (final width in [390.0, 900.0, 1280.0]) {
    testWidgets('Drop body uses a balanced pane and compact rhythm at $width', (
      t,
    ) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 900);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      final paragraph = 'First ${List.filled(38, 'wrapped').join(' ')}';
      final source = '$paragraph\n\nSecond paragraph';
      final drop = DropData(
        id: 'measure',
        title: '道南の記録',
        content: StoredBody.encode(source),
        tags: [],
        createdAt: 1760000000000,
        updatedAt: 1760000000000,
        isBookmarked: false,
      );
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            dropsProvider.overrideWith(DemoDrops.new),
            dropContextApiProvider.overrideWithValue(_NoContext()),
          ],
          child: MaterialApp(
            locale: const Locale('ja'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: DropEditorPage(existingDrop: drop),
          ),
        ),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 350));
      Finder text(String body) => find.byWidgetPredicate(
        (w) => w is TextComponent && w.text.toPlainText() == body,
      );
      Rect caret(Finder f, int offset) => t
          .state<TextComponentState>(f)
          .getRectForPosition(TextNodePosition(offset: offset))
          .shift(t.getTopLeft(f));
      expect(find.byType(SuperEditor), findsOneWidget);
      final first = text(paragraph);
      final second = text('Second paragraph');
      final body = t.getRect(first);
      final top = caret(first, 0).top;
      final nextTop = [
        for (int i = 1; i < paragraph.length; i++) caret(first, i).top,
      ].firstWhere((y) => y > top + 1);
      final bottom = caret(first, paragraph.length).bottom;
      final later = caret(second, 0).top;
      final stream = find.byType(DropContextPane);
      final laneRight = stream.evaluate().isEmpty
          ? width
          : t.getTopLeft(stream).dx - 1;
      final outer = width < 600 ? 16.0 : 20.0;
      final inset = outer + 12;
      expect(body.left, closeTo(inset, 0.01));
      expect(laneRight - body.right, closeTo(inset, 0.01));
      expect(body.width, closeTo(laneRight - 2 * inset, 0.01));
      expect(nextTop - top, inInclusiveRange(20, 24));
      expect(later - bottom, inInclusiveRange(0, 8));
      expect(stream.evaluate().isEmpty, width < 600);

      final titleHint = AppLocalizations.of(
        t.element(find.byType(DropEditorPage)),
      )!.dropTitlePlaceholder;
      final title = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == titleHint,
      );
      expect(t.getTopLeft(title).dx, inset);
      expect(find.text('Drop'), findsNothing);
      if (width < 600) {
        // On a phone the title and tags sit above the Note / Stream tabs.
        final tabs = t.getRect(find.byType(TabBar));
        expect(t.getBottomLeft(title).dy, lessThanOrEqualTo(tabs.top));
        expect(body.top - tabs.bottom, inInclusiveRange(8, 24));
      } else {
        expect(body.top - t.getBottomLeft(title).dy, inInclusiveRange(12, 24));
      }
      final titleField = t.widget<TextField>(title);
      expect(titleField.controller!.text, '道南の記録');
      expect(titleField.style!.locale, const Locale('ja'));
      expect(titleField.style!.fontFamilyFallback, appJapaneseFontFallbacks);
      expect(titleField.style!.fontSize, width < 600 ? 28 : 32);
      expect(titleField.style!.fontWeight, FontWeight.bold);
      expect(
        titleField.decoration!.hintStyle!.fontFamilyFallback,
        appJapaneseFontFallbacks,
      );
      expect(find.byKey(const ValueKey('drop-editor-mode')), findsNothing);
      expect(t.takeException(), isNull);
    });
  }

  for (final width in [390.0, 1280.0]) {
    testWidgets(
      'Drop note scrolls together with fixed Save and Stream at $width',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = Size(width, 720);
        addTearDown(t.view.resetDevicePixelRatio);
        addTearDown(t.view.resetPhysicalSize);
        final source = List.generate(
          70,
          // A Drop's tags come from its body (#119).
          (i) => i == 0 ? 'Note paragraph 1 #notes' : 'Note paragraph ${i + 1}',
        ).join('\n\n');
        final drop = DropData(
          id: 'long-note',
          title: 'Long note title',
          content: StoredBody.encode(source),
          tags: ['notes'],
          createdAt: 1760000000000,
          updatedAt: 1760000000000,
          isBookmarked: false,
        );
        await t.pumpWidget(
          ProviderScope(
            overrides: [
              dropsProvider.overrideWith(DemoDrops.new),
              dropContextApiProvider.overrideWithValue(_NoContext()),
            ],
            child: MaterialApp(
              locale: const Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: DropEditorPage(existingDrop: drop),
            ),
          ),
        );
        await t.pumpAndSettle();
        final note = find.byKey(const PageStorageKey('drop-note-scroll'));
        final l10n = AppLocalizations.of(t.element(note))!;
        final title = find.byWidgetPredicate(
          (w) =>
              w is TextField &&
              w.decoration?.hintText == l10n.dropTitlePlaceholder,
          skipOffstage: false,
        );
        final titleField = t.widget<TextField>(title);
        expect(titleField.style!.fontFamilyFallback, isNull);
        expect(titleField.style!.locale, isNull);
        final tag = find.text('#notes', skipOffstage: false);
        final stream = find.byType(DropContextPane);
        final save = find.widgetWithText(FilledButton, l10n.dropSaved);
        final scroll = t
            .state<ScrollableState>(
              find
                  .descendant(of: note, matching: find.byType(Scrollable))
                  .first,
            )
            .position;
        final viewport = t.getRect(note);
        final titleBefore = t.getTopLeft(title).dy;
        final tagBefore = t.getTopLeft(tag).dy;
        final saveBefore = t.getRect(save);
        final todo = find.byKey(const ValueKey('drop-insert-todo'));
        final link = find.byKey(const ValueKey('drop-insert-link'));
        final actionsBefore = [t.getRect(todo), t.getRect(link)];
        final streamBefore = width > 600 ? t.getRect(stream) : null;
        final bodyPoint = Offset(viewport.left + 80, viewport.top + 415);
        expect(scroll.maxScrollExtent, greaterThan(500));
        expect(find.byType(SuperEditor), findsOneWidget);

        await t.dragFrom(bodyPoint, const Offset(0, -320));
        await t.pumpAndSettle();
        expect(scroll.pixels, greaterThan(200));
        if (width < 600) {
          // On a phone the title and tags stay above the tabs (#163).
          expect(t.getTopLeft(title).dy, titleBefore);
          expect(t.getTopLeft(tag).dy, tagBefore);
        } else {
          expect(
            t.getTopLeft(title).dy,
            closeTo(titleBefore - scroll.pixels, 1),
          );
          expect(t.getTopLeft(tag).dy, closeTo(tagBefore - scroll.pixels, 1));
          expect(t.getBottomLeft(title).dy, lessThan(viewport.top));
        }
        expect(t.getRect(save), saveBefore);
        expect([t.getRect(todo), t.getRect(link)], actionsBefore);
        if (streamBefore != null) expect(t.getRect(stream), streamBefore);

        expect(
          find.byKey(const ValueKey('markdown-source-field')),
          findsNothing,
        );
        expect(t.takeException(), isNull);
      },
    );
  }

  for (final width in [390.0, 1500.0]) {
    testWidgets('Drop list and settings navigation at $width px', (t) async {
      final desktop = width >= 1100;
      final hosted = _HostedDemoTimeline();
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 800);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      SharedPreferences.setMockInitialValues({
        if (desktop) 'language_code': 'ja',
      });
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            dropsProvider.overrideWith(DemoDrops.new),
            fogsProvider.overrideWith(() => hosted),
          ],
          child: const MyApp(),
        ),
      );
      Future<void> frame() async {
        await t.pump();
        await t.pump(const Duration(milliseconds: 550));
      }

      await frame();
      final timeline = find.byType(FogTimeline);
      final timelineElement = t.element(timeline);
      final l10n = AppLocalizations.of(timelineElement)!;
      final side = find.byKey(const ValueKey('desktop-sidebar'));
      final drops = find.byType(AllDropsPage);
      final settings = find.byType(SettingsPage);
      Finder nav(String label) => desktop
          ? find.descendant(
              of: side,
              matching: find.widgetWithText(ListTile, label),
            )
          : find.descendant(
              of: find.byType(BottomNavigationBar),
              matching: find.text(label),
            );

      final refreshButton = find.byKey(const ValueKey('timeline-refresh'));
      final calendar = find.byKey(const ValueKey('timeline-calendar'));
      final searchButton = find.byKey(const ValueKey('timeline-search'));
      expect(refreshButton, findsOneWidget);
      expect(t.getCenter(refreshButton).dy, t.getCenter(calendar).dy);
      expect(t.getCenter(refreshButton).dy, t.getCenter(searchButton).dy);
      expect(
        t.getCenter(refreshButton).dy,
        lessThan(t.getTopLeft(timeline).dy),
      );
      await t.tap(refreshButton);
      await frame();
      expect(hosted.refreshCount, 1);

      if (desktop) {
        expect(l10n.localeName, 'ja');
        expect(nav('Tasks'), findsOneWidget);
        expect(nav('タスク'), findsNothing);

        final composerBar = find.byKey(
          const ValueKey('inline-fog-composer-card'),
        );
        final insertTask = find.descendant(
          of: composerBar,
          matching: find.byKey(const ValueKey('insert-managed-todo')),
        );
        final markdown = find.descendant(
          of: composerBar,
          matching: find.byKey(const ValueKey('editor-markdown-menu')),
        );
        final insertCheckbox = find.descendant(
          of: composerBar,
          matching: find.byKey(const ValueKey('insert-checkbox')),
        );
        final bullets = find.descendant(
          of: composerBar,
          matching: find.byTooltip(l10n.editorBullets),
        );
        expect(t.widget<IconButton>(insertTask).tooltip, 'タスクを追加');
        expect(t.getCenter(bullets).dx, lessThan(t.getCenter(insertTask).dx));
        expect(t.widget<IconButton>(insertCheckbox).tooltip, 'チェックボックスを追加');
        expect(
          t.getCenter(insertCheckbox).dx,
          lessThan(t.getCenter(insertTask).dx),
        );
        expect(t.getCenter(insertTask).dx, lessThan(t.getCenter(markdown).dx));
        final fogCard = find.descendant(
          of: find.byType(FogCardFromTimeline),
          matching: find.byType(Card),
        );
        final card = t.getRect(fogCard);
        final composer = t.getRect(
          find.byKey(const ValueKey('inline-fog-composer-card')),
        );
        final toolbarSearch = t.getRect(searchButton);
        expect(card.width, 800);
        expect(composer.left, closeTo(card.left, 0.1));
        expect(composer.right, closeTo(card.right, 0.1));
        expect(toolbarSearch.right, closeTo(card.right, 0.1));
        expect(
          card.left - t.getRect(side).right - 1,
          closeTo(width - card.right, 0.1),
        );
      } else {
        final boundary = find.byKey(const ValueKey('mobile-nav-boundary'));
        final bar = find.byType(BottomNavigationBar);
        final decoration =
            t.widget<DecoratedBox>(boundary).decoration as BoxDecoration;
        expect((decoration.border! as Border).top.width, 1);
        expect(
          (decoration.border! as Border).top.color,
          isNot(decoration.color),
        );
        expect(
          t.getTopLeft(bar).dy,
          closeTo(t.getTopLeft(boundary).dy + 1, 0.1),
        );
        expect(
          t.getBottomLeft(timeline).dy,
          closeTo(t.getTopLeft(boundary).dy, 0.1),
        );
      }

      await t.tap(nav(l10n.dropsTab));
      await frame();
      expect(drops, findsOneWidget);
      if (!desktop) {
        expect(side, findsNothing);
        expect(t.getSize(drops).width, width);
        await t.pageBack();
        await frame();
        await t.tap(nav(l10n.settingsTab));
        await frame();
        expect(settings, findsOneWidget);
        expect(t.getSize(settings).width, width);
        await t.pageBack();
        await frame();
        expect(timeline, findsOneWidget);
        expect(t.takeException(), isNull);
        return;
      }

      final sideRect = t.getRect(side);
      expect(t.widget<ListTile>(nav(l10n.dropsTab)).selected, isTrue);
      final dropsRect = t.getRect(drops);
      expect(dropsRect.width, lessThanOrEqualTo(880));
      expect(
        dropsRect.left - sideRect.right - 1,
        closeTo(width - dropsRect.right, 0.1),
      );
      final search = find.descendant(
        of: drops,
        matching: find.byType(TextField),
      );
      await t.enterText(search, 'Retain this search');

      await t.tap(nav(l10n.settingsTab));
      await frame();
      expect(settings, findsOneWidget);
      final settingsRect = t.getRect(settings);
      expect(settingsRect.width, lessThanOrEqualTo(760));
      expect(
        settingsRect.left - sideRect.right - 1,
        closeTo(width - settingsRect.right, 0.1),
      );
      expect(t.getRect(side), sideRect);
      expect(t.widget<ListTile>(nav(l10n.settingsTab)).selected, isTrue);
      expect(find.byType(BackButton), findsNothing);

      await t.tap(nav(l10n.dropsTab));
      await frame();
      final editable = find.descendant(
        of: search,
        matching: find.byType(EditableText),
      );
      expect(
        t.widget<EditableText>(editable).controller.text,
        'Retain this search',
      );
      await t.tap(nav(l10n.timeline));
      await frame();
      expect(identical(t.element(timeline), timelineElement), isTrue);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('MyApp desktop navigation, timeline, Drop and Context', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1280, 800);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    SharedPreferences.setMockInitialValues({});
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          dropsProvider.overrideWith(DemoDrops.new),
          fogsProvider.overrideWith(DemoTimeline.new),
        ],
        child: const MyApp(),
      ),
    );
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(find.byType(FogTimeline), findsOneWidget);
    await t.tap(find.widgetWithIcon(ElevatedButton, Icons.add));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    final dropNameField = find.byKey(const ValueKey('drop-search-or-create'));
    await t.enterText(dropNameField, 'New Drop for this test');
    await t.pump();
    await t.tap(find.byKey(const ValueKey('drop-create-from-search')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(find.byType(DropEditorPage), findsOneWidget);
    expect(find.byType(DropContextPane), findsOneWidget);
    await t.pageBack();
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(find.byType(AllDropsPage), findsOneWidget);
    await t.pageBack();
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(find.byType(FogTimeline), findsOneWidget);
  });
  testWidgets(
    'the app resolves Japanese typography in Stream and Material UI',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1280, 800);
      t.binding.platformDispatcher.localesTestValue = const [
        Locale('en', 'US'),
      ];
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.binding.platformDispatcher.clearLocalesTestValue);
      SharedPreferences.setMockInitialValues({'language_code': 'ja'});
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            dropsProvider.overrideWith(DemoDrops.new),
            dropContextApiProvider.overrideWithValue(_NoContext()),
            fogsProvider.overrideWith(DemoTimeline.new),
          ],
          child: const MyApp(),
        ),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      final newDrop = find.widgetWithIcon(ElevatedButton, Icons.add);
      await t.tap(newDrop);
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      final dropNameField = find.byKey(const ValueKey('drop-search-or-create'));
      await t.enterText(dropNameField, 'New Drop for this test');
      await t.pump();
      await t.tap(find.byKey(const ValueKey('drop-create-from-search')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));

      final contextPane = find.byType(DropContextPane);
      final contextElement = t.element(contextPane);
      final search = find.descendant(
        of: contextPane,
        matching: find.byType(EditableText),
      );

      TextStyle renderedText(String value) => t
          .widget<RichText>(
            find.descendant(
              of: contextPane,
              matching: find.byWidgetPredicate(
                (widget) =>
                    widget is RichText && widget.text.toPlainText() == value,
              ),
            ),
          )
          .text
          .style!;

      void assertTypography(bool japanese) {
        final theme = Theme.of(contextElement);
        expect(
          Localizations.localeOf(contextElement).languageCode == 'ja',
          japanese,
        );
        for (final style in [
          theme.textTheme.titleLarge!,
          theme.textTheme.bodyMedium!,
          theme.textTheme.labelLarge!,
          theme.primaryTextTheme.labelLarge!,
          renderedText('Stream'),
          renderedText(
            AppLocalizations.of(contextElement)!.dropStreamAdvancedFilters,
          ),
          renderedText(
            AppLocalizations.of(contextElement)!.dropStreamSearchHint,
          ),
          t.widget<EditableText>(search).style,
        ]) {
          // Android and iOS use the OS Japanese face; others bundle Noto.
          expect(
            style.fontFamilyFallback?.contains(appJapaneseFontFamily) ?? false,
            japanese && appBundlesJapaneseFont,
            reason: style.toString(),
          );
          // No font that the app does not have is named.
          expect(style.fontFamily, isNot('Inter'));
        }
      }

      assertTypography(true);
      final provider = ProviderScope.containerOf(
        contextElement,
      ).read(localeProvider.notifier);
      await t.runAsync(() => provider.setLocale(const Locale('en')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(t.element(contextPane), same(contextElement));
      assertTypography(false);
      await t.runAsync(() => provider.setLocale(null));
      t.binding.platformDispatcher.localesTestValue = const [
        Locale('ja', 'JP'),
      ];
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      assertTypography(true);
    },
    variant: TargetPlatformVariant({
      TargetPlatform.windows,
      TargetPlatform.android,
    }),
  );
}
