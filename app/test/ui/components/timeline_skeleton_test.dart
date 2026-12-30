import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:fogdrop/providers/drop_activity_provider.dart';
import 'package:fogdrop/providers/fogs_provider.dart';
import 'package:fogdrop/repositories/drop_activity_repository.dart';
import 'package:fogdrop/models/timeline_item.dart';
import 'package:fogdrop/theme/app_motion.dart';
import 'package:fogdrop/ui/components/fog_timeline.dart';
import 'package:fogdrop/ui/components/timeline_skeleton.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _skeleton = find.byKey(const ValueKey('timeline-skeleton'));

/// A Timeline whose first load finishes when the test says so.
class _SlowFogs extends FogsNotifier {
  _SlowFogs(this.load);

  final Completer<List<TimelineItem>> load;

  @override
  Future<List<TimelineItem>> build() => load.future;
}

Widget _app(
  Completer<List<TimelineItem>> load, {
  DropActivityRepository? activity,
}) => ProviderScope(
  overrides: [
    fogsProvider.overrideWith(() => _SlowFogs(load)),
    if (activity != null)
      dropActivityRepositoryProvider.overrideWithValue(activity),
  ],
  child: const MaterialApp(
    locale: Locale('ja'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: FogTimeline()),
  ),
);

/// Drop activity that is turned on and answers its entries when [entries]
/// completes.
DropActivityRepository _slowActivity(Completer<void> entries) {
  final stamp = DateTime.now().millisecondsSinceEpoch;
  return DropActivityRepository(
    origin: Uri.https('fogdrop.invalid'),
    client: MockClient((request) async {
      if (request.url.path.endsWith('settings')) {
        return http.Response(jsonEncode({'enabled': true}), 200);
      }
      await entries.future;
      return http.Response(
        jsonEncode({
          'items': [
            {
              'event_id': 'event-a',
              'drop_id': 'note-id',
              'kind': 'created',
              'occurred_at_ms': stamp,
              'title': 'A title',
              'daily_date': null,
            },
          ],
          'next_cursor': null,
        }),
        200,
      );
    }),
  );
}

final _activityCard = find.byKey(const ValueKey('drop-activity-event-a'));

TimelineAppear _appearOf(WidgetTester tester, Finder card) => tester.widget(
  find.ancestor(of: card, matching: find.byType(TimelineAppear)).first,
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a fast first load never shows the skeleton', (tester) async {
    final load = Completer<List<TimelineItem>>();
    await tester.pumpWidget(_app(load));
    expect(_skeleton, findsNothing);

    load.complete(const []);
    await tester.pump();
    await tester.pump(AppMotion.skeletonDelay * 2);
    await tester.pumpAndSettle();
    expect(_skeleton, findsNothing);
  });

  testWidgets('a slow first load shows the skeleton, then fades it out', (
    tester,
  ) async {
    final load = Completer<List<TimelineItem>>();
    await tester.pumpWidget(_app(load));
    await tester.pump(AppMotion.skeletonDelay ~/ 2);
    expect(_skeleton, findsNothing);

    await tester.pump(AppMotion.skeletonDelay);
    await tester.pump(AppMotion.skeletonFade);
    expect(_skeleton, findsOneWidget);
    expect(find.byKey(const ValueKey('timeline-card')), findsWidgets);

    load.complete(const []);
    await tester.pump();
    await tester.pumpAndSettle();
    expect(_skeleton, findsNothing);
  });

  testWidgets('fills the screen from the bottom without moving', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: TimelineSkeleton())),
    );
    await tester.pump(AppMotion.skeletonDelay);
    await tester.pumpAndSettle();
    final height = tester.getSize(find.byType(Scaffold)).height;
    final cards = find.byKey(const ValueKey('timeline-card'));
    expect(
      tester.widgetList(cards).length,
      greaterThanOrEqualTo((height / timelineSkeletonCardExtent).floor()),
    );
    // Nothing keeps animating once it has faded in.
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('the first Timeline waits for the other sources and shows '
      'them together', (tester) async {
    final load = Completer<List<TimelineItem>>()..complete(const []);
    final entries = Completer<void>();
    final api = _slowActivity(entries);
    addTearDown(api.dispose);
    await tester.pumpWidget(_app(load, activity: api));
    await tester.pump(AppMotion.skeletonDelay);
    await tester.pump(AppMotion.skeletonFade);
    // Fogs are in, but the Drop activity is not: keep the skeleton.
    expect(_skeleton, findsOneWidget);
    expect(_activityCard, findsNothing);

    entries.complete();
    await tester.pumpAndSettle();
    expect(_skeleton, findsNothing);
    expect(_activityCard, findsOneWidget);
    // It came with the first Timeline, so it does not open up on its own.
    expect(_appearOf(tester, _activityCard).animate, isFalse);
  });

  testWidgets('a source later than the wait opens up instead of jumping in', (
    tester,
  ) async {
    final load = Completer<List<TimelineItem>>()..complete(const []);
    final entries = Completer<void>();
    final api = _slowActivity(entries);
    addTearDown(api.dispose);
    await tester.pumpWidget(_app(load, activity: api));
    await tester.pump(AppMotion.sourcesSettleTimeout);
    await tester.pumpAndSettle();
    expect(_skeleton, findsNothing);
    expect(_activityCard, findsNothing);

    entries.complete();
    // Let the answer reach the list, but stop before the card finishes
    // opening.
    for (var i = 0; i < 5 && _activityCard.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 1));
    }
    expect(_activityCard, findsOneWidget);
    expect(_appearOf(tester, _activityCard).animate, isTrue);
    await tester.pump(AppMotion.lateCardAppear);
    final opened = tester.widget<SizeTransition>(
      find
          .ancestor(of: _activityCard, matching: find.byType(SizeTransition))
          .first,
    );
    expect(opened.sizeFactor.value, 1);
  });
}
