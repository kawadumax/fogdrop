import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fogdrop/editor/stored_body.dart';
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:fogdrop/plugins/daily_note_date.dart';
import 'package:fogdrop/plugins/official_plugins.dart';
import 'package:fogdrop/providers/fogs_provider.dart';
import 'package:fogdrop/providers/drops_provider.dart';
import 'package:fogdrop/providers/official_plugin_settings.dart';
import 'package:fogdrop/providers/weather_provider.dart';
import 'package:fogdrop/repositories/fog_repository.dart';
import 'package:fogdrop/repositories/weather_repository.dart';
import 'package:fogdrop/models/timeline_item.dart';
import 'package:fogdrop/models/drop_data.dart';
import 'package:fogdrop/ui/components/daily_note_actions.dart';
import 'package:fogdrop/ui/components/daily_note_stream.dart';
import 'package:fogdrop/ui/components/timeline_calendar_button.dart';
import 'package:fogdrop/ui/components/timeline_card.dart';
import 'package:fogdrop/ui/pages/drop_editor_page.dart';

class _NoFogs extends FogsNotifier {
  @override
  List<TimelineItem> build() => [];
}

class _CalendarDrops extends DropsNotifier {
  final created = <String>[];

  @override
  List<DropData> build() => [];

  @override
  Future<DropData> saveNewDailyNote(
    String localDate,
    String content, {
    String? title,
    List<String> tags = const [],
  }) async {
    created.add(localDate);
    throw StateError('Opening a Daily Note must not create it');
  }
}

Widget _testShell(Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  locale: const Locale('ja'),
  home: Scaffold(body: child),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'date identity validates the civil date and ranges use local midnights',
    () {
      expect(parseDailyNoteDateKey('2027-02-29'), isNull);
      expect(parseDailyNoteDateKey('2028-2-29'), isNull);
      expect(parseDailyNoteDateKey('0000-01-01'), isNull);
      final leapDay = parseDailyNoteDateKey('2028-02-29')!;
      expect(dailyNoteDateKey(leapDay), '2028-02-29');
      expect(dailyNoteDateKey(DateTime(2028, 2, 29, 23, 59)), '2028-02-29');
      final range = localDailyNoteBounds(leapDay);
      expect(range.from, DateTime(2028, 2, 29).millisecondsSinceEpoch);
      expect(range.before, DateTime(2028, 3, 1).millisecondsSinceEpoch);
    },
  );

  testWidgets(
    'opt-in hosted commands only; cancelling date selection makes no open request',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer(
        overrides: [dailyNoteAvailableProvider.overrideWithValue(true)],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: _testShell(const Center(child: DailyNoteActions())),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('今日のノート'), findsNothing);
      await container.read(officialPluginSettingsProvider.future);
      await container
          .read(officialPluginSettingsProvider.notifier)
          .setEnabled(dailyNotesPluginId, true);
      await tester.pumpAndSettle();
      expect(find.byTooltip('今日のノート'), findsOneWidget);
      await tester.tap(find.byTooltip('日付でノートを開く'));
      await tester.pumpAndSettle();
      expect(find.byType(DatePickerDialog), findsOneWidget);
      Navigator.pop(tester.element(find.byType(DatePickerDialog)));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      await container
          .read(officialPluginSettingsProvider.notifier)
          .setEnabled(dailyNotesPluginId, false);
      await tester.pumpAndSettle();
      expect(find.byTooltip('今日のノート'), findsNothing);
    },
  );

  testWidgets('one date picker separates Timeline and Daily Note actions', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    SharedPreferences.setMockInitialValues({});
    final drops = _CalendarDrops();
    final jumps = <DateTime>[];
    final container = ProviderContainer(
      overrides: [
        dailyNoteAvailableProvider.overrideWithValue(true),
        dropsProvider.overrideWith(() => drops),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: _testShell(TimelineCalendarButton(onJump: jumps.add)),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> pick(String tooltip, {bool future = false}) async {
      await tester.tap(find.byTooltip(tooltip));
      await tester.pumpAndSettle();
      final picker = find.byType(DatePickerDialog);
      final labels = MaterialLocalizations.of(tester.element(picker));
      if (future) {
        await tester.tap(find.byTooltip(labels.nextMonthTooltip));
        await tester.pumpAndSettle();
        await tester.tap(find.text('15'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text(labels.okButtonLabel));
      await tester.pumpAndSettle();
    }

    await pick('日付へジャンプ');
    expect(jumps, hasLength(1));
    expect(find.text('デイリーノートを開く・作成'), findsNothing);

    await container.read(officialPluginSettingsProvider.future);
    await container
        .read(officialPluginSettingsProvider.notifier)
        .setEnabled(dailyNotesPluginId, true);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.calendar_month), findsOneWidget);
    await pick('カレンダー');
    expect(find.byType(DropEditorPage), findsNothing);
    expect(find.text('デイリーノートを開く・作成'), findsOneWidget);
    await tester.tap(find.text('この日のタイムラインへ移動'));
    await tester.pumpAndSettle();
    expect(jumps, hasLength(2));
    expect(find.byType(DropEditorPage), findsNothing);

    await pick('カレンダー', future: true);
    expect(find.text('この日のタイムラインへ移動'), findsNothing);
    await tester.tap(find.text('デイリーノートを開く・作成'));
    // The open editor keeps an animation running: wait a fixed time.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final now = DateTime.now();
    // A day without a note opens unsaved beside its Stream; nothing is
    // created until something written is saved (#190).
    final page = tester.widget<DropEditorPage>(find.byType(DropEditorPage));
    expect(page.existingDrop, isNull);
    expect(page.dailyNoteDate, DateTime(now.year, now.month + 1, 15));
    expect(drops.created, isEmpty);
    expect(jumps, hasLength(2));
  });

  testWidgets(
    'Daily Stream sends day bounds and includes untitled Fogs from later pages',
    (tester) async {
      final day = DateTime(2028, 2, 29);
      final range = localDailyNoteBounds(day);
      final requests = <String?>[];
      FogTimelineEntry fog(String id, String text) => FogTimelineEntry(
        TimelineItem(
          itemType: 'fog',
          fogId: id,
          fogContent: StoredBody.encode(text),
          fogTags: const [],
          fogImageAttachmentIds: const [],
          createdAt: range.from,
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            fogsProvider.overrideWith(_NoFogs.new),
            dailyNoteFogsProvider.overrideWithValue(({
              required from,
              required before,
              after,
            }) async {
              expect(from, range.from);
              expect(before, range.before);
              requests.add(after);
              return after == null
                  ? FogPage([fog('new', 'Japan')], 'cursor-a')
                  : FogPage([fog('old', 'Peru')], null);
            }),
          ],
          child: _testShell(DailyNoteStream(day: day)),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(requests, [null]);
      expect(find.text('Stream · 2028-02-29'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Peru');
      await tester.pump();
      await tester.tap(
        find.text(
          AppLocalizations.of(
            tester.element(find.byType(DailyNoteStream)),
          )!.fogReferenceLoadOlder,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(requests, [null, 'cursor-a']);
      expect(find.byKey(const ValueKey('old')), findsOneWidget);
      expect(find.byKey(const ValueKey('new')), findsNothing);
    },
  );
  for (final (enabled, futureDay, unavailable) in [
    (true, false, false),
    (false, false, false),
    (true, true, false),
    (true, false, true),
  ]) {
    testWidgets(
      'Daily Stream weather: enabled=$enabled, future=$futureDay, unavailable=$unavailable',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 640);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final day = futureDay ? DateTime(9999, 1, 1) : DateTime(2025, 4, 12);
        final dayKey = dailyNoteDateKey(day);
        final requested = <String>[];
        const region = {'id': 'fukuoka', 'ja': '福岡市', 'en': 'Fukuoka'};
        http.Response response(Object data) => http.Response(
          jsonEncode(data),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );

        final weather = WeatherRepository(
          origin: Uri.https('fogdrop.invalid'),
          client: MockClient((request) async {
            if (request.url.path.endsWith('/settings')) {
              return response({
                'enabled': enabled,
                'region': 'fukuoka',
                'regions': [region],
              });
            }
            expect(request.url.path, '/api/v1/weather/refresh');
            expect(request.method, 'POST');
            requested.add((jsonDecode(request.body) as Map)['day'] as String);
            if (unavailable) return http.Response('', 502);
            return response({
              'item': {
                'day': dayKey,
                'payload_version': 1,
                'region': region,
                'payload': {
                  'weather_code': 61,
                  'high_c': 21,
                  'low_c': 17,
                  'estimate': true,
                },
              },
            });
          }),
        );
        addTearDown(weather.dispose);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              fogsProvider.overrideWith(_NoFogs.new),
              dailyNoteFogsProvider.overrideWithValue(
                ({required from, required before, after}) async =>
                    const FogPage<String>([], null),
              ),
              weatherRepositoryProvider.overrideWithValue(weather),
            ],
            child: _testShell(DailyNoteStream(day: day, showHeading: false)),
          ),
        );
        await tester.pumpAndSettle();
        final visible = enabled && !futureDay && !unavailable;
        expect(requested, enabled && !futureDay ? [dayKey] : isEmpty);
        expect(find.text(dayKey), findsOneWidget);
        expect(
          find.text('最高 21℃ / 最低 17℃'),
          visible ? findsOneWidget : findsNothing,
        );
        expect(
          find.byKey(const ValueKey('weather-rain-mark')),
          visible ? findsOneWidget : findsNothing,
        );
        expect(
          find.text('Open-Meteo'),
          visible ? findsOneWidget : findsNothing,
        );
        final l10n = AppLocalizations.of(
          tester.element(find.byType(DailyNoteStream)),
        )!;
        expect(find.text(l10n.dailyNoteEmpty), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('Daily Stream cards share one lane and one gap (#196)', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final day = DateTime(2025, 4, 12);
    final dayKey = dailyNoteDateKey(day);
    final range = localDailyNoteBounds(day);
    const region = {'id': 'fukuoka', 'ja': '福岡市', 'en': 'Fukuoka'};
    http.Response response(Object data) => http.Response(
      jsonEncode(data),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
    final weather = WeatherRepository(
      origin: Uri.https('fogdrop.invalid'),
      client: MockClient((request) async {
        if (request.url.path.endsWith('/settings')) {
          return response({
            'enabled': true,
            'region': 'fukuoka',
            'regions': [region],
          });
        }
        return response({
          'item': {
            'day': dayKey,
            'payload_version': 1,
            'region': region,
            'payload': {
              'weather_code': 61,
              'high_c': 21,
              'low_c': 17,
              'estimate': true,
            },
          },
        });
      }),
    );
    addTearDown(weather.dispose);
    FogTimelineEntry fog(String id, int minutes) => FogTimelineEntry(
      TimelineItem(
        itemType: 'fog',
        fogId: id,
        fogContent: StoredBody.encode('Fog $id'),
        fogTags: const [],
        fogImageAttachmentIds: const [],
        createdAt: range.from + minutes * 60000,
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          fogsProvider.overrideWith(_NoFogs.new),
          dailyNoteFogsProvider.overrideWithValue(
            ({required from, required before, after}) async =>
                FogPage<String>([fog('a', 60), fog('b', 30)], null),
          ),
          weatherRepositoryProvider.overrideWithValue(weather),
        ],
        child: _testShell(DailyNoteStream(day: day, showHeading: false)),
      ),
    );
    await tester.pumpAndSettle();

    final cards = find.byKey(const ValueKey('timeline-card'));
    expect(cards, findsNWidgets(3));
    final rects = [for (var i = 0; i < 3; i++) tester.getRect(cards.at(i))]
      ..sort((a, b) => a.top.compareTo(b.top));
    for (final rect in rects) {
      expect(rect.left, rects.first.left);
      expect(rect.right, rects.first.right);
    }
    expect(rects[1].top - rects[0].bottom, fogTimelineCardGap);
    expect(rects[2].top - rects[1].bottom, fogTimelineCardGap);
    expect(find.byKey(const ValueKey('a')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
