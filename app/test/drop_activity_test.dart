import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:fogdrop/providers/drops_provider.dart';
import 'package:fogdrop/models/drop_data.dart';
import 'package:fogdrop/ui/pages/drop_editor_page.dart';
import 'package:fogdrop/providers/drop_activity_provider.dart';
import 'package:fogdrop/providers/fogs_provider.dart';
import 'package:fogdrop/repositories/drop_activity_repository.dart';
import 'package:fogdrop/models/timeline_item.dart';
import 'package:fogdrop/ui/components/drop_activity_source.dart';
import 'package:fogdrop/ui/components/fog_timeline.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoFogs extends FogsNotifier {
  @override
  List<TimelineItem> build() => const [];

  @override
  Future<void> refreshTimeline() async {}
}

class _Drops extends DropsNotifier {
  final fetched = <String>[];
  final record = const DropData(
    id: 'note-id',
    title: 'Fetched note',
    content: '',
    tags: [],
    createdAt: 1,
    updatedAt: 1,
    isBookmarked: false,
  );

  @override
  List<DropData> build() => [];

  @override
  Future<DropData?> getDropById(String id) async {
    fetched.add(id);
    return id == record.id ? record : null;
  }
}

void main() {
  testWidgets(
    'hosted opt-in adds activity even without Fog and loads older entries',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 720);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      final drops = _Drops();
      var enabled = false;
      final requests = <String?>[];
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final api = DropActivityRepository(
        origin: Uri.https('fogdrop.invalid'),
        client: MockClient((request) async {
          if (request.method == 'PUT') {
            enabled = (jsonDecode(request.body) as Map)['enabled'] as bool;
            return http.Response('', 204);
          }
          if (request.url.path.endsWith('settings')) {
            return http.Response(jsonEncode({'enabled': enabled}), 200);
          }
          expect(request.url.path, '/api/v1/drop-activity/entries');
          expect(enabled, isTrue);
          final cursor = request.url.queryParameters['cursor'];
          requests.add(cursor);
          return http.Response(
            jsonEncode({
              'items': [
                {
                  'event_id': cursor == null ? 'event-a' : 'event-b',
                  'drop_id': 'note-id',
                  'kind': cursor == null ? 'created' : 'updated',
                  'occurred_at_ms': stamp - (cursor == null ? 0 : 1),
                  'title': 'A title',
                  'daily_date': cursor == null ? '2025-12-05' : null,
                },
              ],
              'next_cursor': cursor == null ? 'next' : null,
            }),
            200,
          );
        }),
      );
      addTearDown(api.dispose);

      await t.pumpWidget(
        ProviderScope(
          overrides: [
            dropActivityRepositoryProvider.overrideWithValue(api),
            fogsProvider.overrideWith(_NoFogs.new),
            dropsProvider.overrideWith(() => drops),
          ],
          child: const MaterialApp(
            locale: Locale('ja'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Column(
                children: [
                  DropActivitySettings(),
                  Expanded(child: FogTimeline()),
                ],
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final toggle = find.byKey(
        const ValueKey('official-plugin-drop-activity'),
      );
      expect(t.widget<SwitchListTile>(toggle).value, isFalse);
      expect(requests, isEmpty);

      await t.tap(toggle);
      await t.pumpAndSettle();
      expect(t.widget<SwitchListTile>(toggle).value, isTrue);
      expect(requests, [null]);
      expect(find.text('デイリーノート 2025-12-05 を作成しました'), findsOneWidget);
      expect(find.byType(DateSeparator), findsOneWidget);
      await t.tap(find.text('以前の Drop アクティビティを読み込む'));
      await t.pumpAndSettle();
      expect(requests, [null, 'next']);
      expect(find.text('Drop「A title」を更新しました'), findsOneWidget);

      await t.tap(find.text('Drop「A title」を更新しました'));
      await t.pumpAndSettle();
      expect(drops.fetched, ['note-id']);
      expect(find.byType(DropEditorPage), findsOneWidget);
      Navigator.of(t.element(find.byType(DropEditorPage))).pop();
      await t.pumpAndSettle();

      await t.tap(toggle);
      await t.pumpAndSettle();
      expect(t.widget<SwitchListTile>(toggle).value, isFalse);
      expect(find.byType(DropActivityCard), findsNothing);
      expect(requests, [null, 'next']);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'pull refresh keeps shown activity, adds new entries and keeps older pages',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 720);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      final stamp = DateTime.now().millisecondsSinceEpoch;
      Map<String, Object?> item(String id, int age, String title) => {
        'event_id': id,
        'drop_id': 'note-id',
        'kind': 'updated',
        'occurred_at_ms': stamp - age,
        'title': title,
        'daily_date': null,
      };
      var firstPage = [item('event-a', 10, 'First')];
      Completer<void>? hold;
      final api = DropActivityRepository(
        origin: Uri.https('fogdrop.invalid'),
        client: MockClient((request) async {
          if (request.url.path.endsWith('settings')) {
            return http.Response(jsonEncode({'enabled': true}), 200);
          }
          final cursor = request.url.queryParameters['cursor'];
          if (cursor == null) await hold?.future;
          return http.Response(
            jsonEncode(
              cursor == null
                  ? {'items': firstPage, 'next_cursor': 'next'}
                  : {
                      'items': [item('event-b', 20, 'Older')],
                      'next_cursor': null,
                    },
            ),
            200,
          );
        }),
      );
      addTearDown(api.dispose);

      await t.pumpWidget(
        ProviderScope(
          overrides: [
            dropActivityRepositoryProvider.overrideWithValue(api),
            fogsProvider.overrideWith(_NoFogs.new),
            dropsProvider.overrideWith(_Drops.new),
          ],
          child: const MaterialApp(
            locale: Locale('ja'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: FogTimeline()),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Drop「First」を更新しました'), findsOneWidget);
      await t.tap(find.text('以前の Drop アクティビティを読み込む'));
      await t.pumpAndSettle();
      expect(find.text('Drop「Older」を更新しました'), findsOneWidget);

      firstPage = [
        item('event-new', 0, 'Newest'),
        item('event-a', 10, 'First'),
      ];
      hold = Completer<void>();
      var done = false;
      unawaited(
        t
            .widget<PullUpToRefresh>(find.byType(PullUpToRefresh))
            .onRefresh()
            .then((_) => done = true),
      );
      for (var i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 100));
        expect(find.text('Drop「First」を更新しました'), findsOneWidget);
        expect(find.text('Drop「Older」を更新しました'), findsOneWidget);
      }
      expect(done, isFalse);

      hold.complete();
      await t.pumpAndSettle();
      expect(done, isTrue);
      expect(find.text('Drop「Newest」を更新しました'), findsOneWidget);
      expect(find.text('Drop「First」を更新しました'), findsOneWidget);
      expect(find.text('Drop「Older」を更新しました'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
}
