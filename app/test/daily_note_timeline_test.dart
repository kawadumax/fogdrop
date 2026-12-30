import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/editor/stored_body.dart';
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:fogdrop/main_web_demo.dart' show BrowserContext;
import 'package:fogdrop/plugins/daily_note_date.dart';
import 'package:fogdrop/providers/drop_context_provider.dart';
import 'package:fogdrop/providers/d1_drops_provider.dart';
import 'package:fogdrop/providers/drops_provider.dart';
import 'package:fogdrop/providers/fogs_provider.dart';
import 'package:fogdrop/providers/official_plugin_settings.dart';
import 'package:fogdrop/repositories/d1_drop_repository.dart';
import 'package:fogdrop/repositories/fog_api_exception.dart';
import 'package:fogdrop/repositories/fog_repository.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:fogdrop/ui/components/daily_note_stream.dart';
import 'package:fogdrop/models/drop_data.dart';
import 'package:fogdrop/models/timeline_item.dart';
import 'package:fogdrop/ui/components/daily_note_actions.dart';
import 'package:fogdrop/ui/components/daily_note_row.dart';
import 'package:fogdrop/ui/components/fog_timeline.dart';
import 'package:fogdrop/ui/pages/drop_editor_page.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:super_editor/super_editor.dart';

final _today = DateUtils.dateOnly(DateTime.now());
DateTime _daysAgo(int days) =>
    DateTime(_today.year, _today.month, _today.day - days);

DropData _note(String id, int daysAgo, String body) => DropData(
  id: id,
  title: dailyNoteDateKey(_daysAgo(daysAgo)),
  content: StoredBody.encode(body),
  tags: const [],
  isBookmarked: false,
  createdAt: 1,
  updatedAt: 1,
);

/// Daily Notes keyed by Drop id, as the hosted Drop list knows them.
class _Notes extends DropsNotifier {
  _Notes(this.notes);

  final Map<int, DropData> notes;
  final created = <(String, String)>[];

  @override
  List<DropData> build() => notes.values.toList();

  @override
  String? dailyDateOf(DropData drop) {
    for (final MapEntry(:key, :value) in notes.entries) {
      if (identical(value, drop)) return dailyNoteDateKey(_daysAgo(key));
    }
    return null;
  }

  @override
  Future<DropData> saveNewDailyNote(
    String localDate,
    String content, {
    String? title,
    List<String> tags = const [],
  }) async {
    created.add((localDate, content));
    return _note('new', 0, content);
  }
}

TimelineItem _fog(String id, int daysAgo, int hour) => TimelineItem(
  itemType: 'fog',
  fogId: id,
  fogContent: StoredBody.encode('Fog $id'),
  fogTags: const [],
  fogImageAttachmentIds: const [],
  createdAt: _daysAgo(
    daysAgo,
  ).add(Duration(hours: hour)).millisecondsSinceEpoch,
);

/// Today, yesterday and the day before, with older pages still to load.
class _Fogs extends FogsNotifier {
  @override
  List<TimelineItem> build() => [
    _fog('today-b', 0, 0),
    _fog('today-a', 0, 0),
    _fog('yesterday', 1, 9),
    _fog('two-days', 2, 9),
  ];

  @override
  bool get canLoadMore => true;

  @override
  Future<void> loadMore() async {}
}

Future<void> _pumpTimeline(
  WidgetTester tester,
  _Notes notes, {
  bool enabled = true,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 1400);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        dropsProvider.overrideWith(() => notes),
        fogsProvider.overrideWith(_Fogs.new),
        dailyNotesEnabledProvider.overrideWithValue(enabled),
      ],
      child: const MaterialApp(
        locale: Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: FogTimeline()),
      ),
    ),
  );
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 500));
  }
}

double _top(WidgetTester tester, Finder finder) => tester.getTopLeft(finder).dy;

void main() {
  test('a note preview drops list, heading and task marks', () {
    expect(
      dailyNotePreview(
        StoredBody.encode('# Looking back\n\n- [ ] call Mom\n---\n3rd line'),
      ),
      'Looking back\ncall Mom',
    );
    expect(dailyNotePreview(StoredBody.encode('  \n\n ')), isEmpty);
  });

  testWidgets(
    'each day ends with its note: today always, past days only when written',
    (tester) async {
      final notes = _Notes({
        1: _note('yesterday-note', 1, '# Looking back\n\nA calm day\n\nmore'),
        2: _note('blank-note', 2, ''),
        // Older than the loaded Timeline: it shows once that day loads.
        30: _note('old-note', 30, 'Long ago'),
      });
      await _pumpTimeline(tester, notes);

      final write = find.byKey(
        ValueKey('daily-note-write-${dailyNoteDateKey(_today)}'),
      );
      expect(write, findsOneWidget);
      expect(find.text('Write today’s note'), findsOneWidget);
      expect(find.text('2 Fogs today'), findsOneWidget);
      final yesterday = find.byKey(
        ValueKey('daily-note-card-${dailyNoteDateKey(_daysAgo(1))}'),
      );
      expect(yesterday, findsOneWidget);
      expect(find.text('Looking back\nA calm day'), findsOneWidget);
      // A blank note and a day not loaded yet show nothing.
      expect(find.byKey(const ValueKey('daily-note-blank-note')), findsNothing);
      expect(find.textContaining('Long ago'), findsNothing);
      expect(find.byType(DailyNoteRow), findsNWidgets(2));

      // The reversed list: a day's note sits under its Fogs and above the
      // next day's date line.
      expect(
        _top(tester, write),
        greaterThan(_top(tester, find.text('Fog today-b'))),
      );
      expect(
        _top(tester, yesterday),
        greaterThan(_top(tester, find.text('Fog yesterday'))),
      );
      final todayLine = find.byWidgetPredicate(
        (widget) => widget is DateSeparator && widget.date.day == _today.day,
      );
      expect(_top(tester, yesterday), lessThan(_top(tester, todayLine)));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('with Daily Notes off the Timeline shows no note rows', (
    tester,
  ) async {
    await _pumpTimeline(
      tester,
      _Notes({1: _note('yesterday-note', 1, 'A calm day')}),
      enabled: false,
    );
    expect(find.byType(DailyNoteRow), findsNothing);
    expect(find.text('Fog today-a'), findsOneWidget);
  });

  testWidgets(
    'the sidebar note button is tonal and shorter than New Drop (#189)',
    (tester) async {
      for (final brightness in Brightness.values) {
        final theme = ThemeData(brightness: brightness);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [dailyNotesEnabledProvider.overrideWithValue(true)],
            child: MaterialApp(
              theme: theme,
              locale: const Locale('ja'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const Scaffold(
                body: SizedBox(
                  width: 250,
                  child: DailyNoteActions(label: true, showDate: false),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final button = find.byKey(const ValueKey('sidebar-daily-note'));
        expect(tester.getSize(button), const Size(250, 40));
        final material = tester.widget<Material>(
          find.descendant(of: button, matching: find.byType(Material)).first,
        );
        // Filled before any hover or focus, a step weaker than the primary.
        expect(material.color, theme.colorScheme.secondaryContainer);
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  group('saving a new Daily Note on the hosted list', () {
    /// The Worker's daily note for 2026-12-24: [existing] is what another
    /// device wrote in it already ('' for none).
    (D1Drops Function(), List<String>) worker(String existing) {
      final calls = <String>[];
      var body = existing;
      var revision = 1;
      Map<String, Object?> row() => {
        'id': 'daily-id',
        'title': '2026-12-24',
        'body': body,
        'tags': <String>[],
        'is_bookmarked': false,
        'created_at_ms': 1,
        'updated_at_ms': revision,
        'revision': revision,
        'daily_date': '2026-12-24',
      };
      http.Response json(Object data) => http.Response.bytes(
        utf8.encode(jsonEncode(data)),
        200,
        headers: {'content-type': 'application/json'},
      );
      D1Drops build() => D1Drops(
        repository: D1DropRepository(
          origin: Uri.parse('https://notes.example.org'),
          client: MockClient((request) async {
            calls.add('${request.method} ${request.url.path}');
            if (request.method == 'GET') {
              return json({'items': <Object>[], 'next_cursor': null});
            }
            if (request.method == 'PATCH') {
              body =
                  ((jsonDecode(request.body) as Map)['content'] as Map)['body']
                      as String;
              revision++;
            }
            return json(row());
          }),
        ),
      );
      return (build, calls);
    }

    test('makes the dated note, then fills it', () async {
      final (build, calls) = worker('');
      final container = ProviderContainer.test(
        overrides: [dropsProvider.overrideWith(build)],
      );
      await container.read(dropsProvider.future);
      final notifier = container.read(dropsProvider.notifier);
      expect(notifier.dailyNoteFor('2026-12-24'), isNull);
      final saved = await notifier.saveNewDailyNote(
        '2026-12-24',
        StoredBody.encode('よく眠れた'),
      );
      expect(calls, [
        'GET /api/v1/drops',
        'POST /api/v1/drops/daily',
        'PATCH /api/v1/drops/daily-id',
      ]);
      expect(StoredBody.text(saved.content), 'よく眠れた');
      expect(notifier.dailyNoteFor('2026-12-24')?.id, 'daily-id');
    });

    test('never overwrites a note another device wrote', () async {
      final (build, calls) = worker(StoredBody.encode('別の端末で書いた'));
      final container = ProviderContainer.test(
        overrides: [dropsProvider.overrideWith(build)],
      );
      await container.read(dropsProvider.future);
      final notifier = container.read(dropsProvider.notifier);
      await expectLater(
        notifier.saveNewDailyNote('2026-12-24', StoredBody.encode('下書き')),
        throwsA(
          isA<FogApiException>().having(
            (error) => error.code,
            'code',
            'daily_note_written',
          ),
        ),
      );
      expect(calls, ['GET /api/v1/drops', 'POST /api/v1/drops/daily']);
      expect(notifier.dailyNoteFor('2026-12-24')?.id, 'daily-id');
    });
  });

  group('an unsaved Daily Note', () {
    Future<_Notes> open(WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 900);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final notes = _Notes({});
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            dropsProvider.overrideWith(() => notes),
            fogsProvider.overrideWith(_Fogs.new),
            dailyNotesEnabledProvider.overrideWithValue(true),
            dailyNoteFogsProvider.overrideWithValue(
              ({required from, required before, after}) async =>
                  const FogPage<String>([], null),
            ),
            dropContextApiProvider.overrideWith(
              (ref) => BrowserContext(const []),
            ),
          ],
          child: MaterialApp(
            locale: const Locale('ja'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: DropEditorPage(dailyNoteDate: _daysAgo(2)),
          ),
        ),
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      return notes;
    }

    Future<void> save(WidgetTester tester) async {
      await tester.tap(
        find.byWidgetPredicate(
          (widget) =>
              widget.key is ValueKey<String> &&
              (widget.key! as ValueKey<String>).value.startsWith('drop-save-'),
        ),
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    testWidgets('is titled with its date and is not made when saved blank', (
      tester,
    ) async {
      final notes = await open(tester);
      expect(find.text(dailyNoteDateKey(_daysAgo(2))), findsWidgets);
      expect(find.text('デイリーノート'), findsWidgets);
      await save(tester);
      expect(notes.created, isEmpty);
      expect(find.byType(DropEditorPage), findsOneWidget);
    });

    testWidgets('is made on its first save with something written', (
      tester,
    ) async {
      final notes = await open(tester);
      final editor = tester.widget<SuperEditor>(find.byType(SuperEditor));
      final node = editor.editor.document.first;
      editor.editor.execute([
        InsertTextRequest(
          documentPosition: DocumentPosition(
            nodeId: node.id,
            nodePosition: node.beginningPosition,
          ),
          textToInsert: 'よく眠れた',
          attributions: const {},
        ),
      ]);
      await tester.pump();
      await save(tester);
      expect(notes.created, hasLength(1));
      expect(notes.created.single.$1, dailyNoteDateKey(_daysAgo(2)));
      expect(StoredBody.text(notes.created.single.$2), contains('よく眠れた'));
    });
  });
}
