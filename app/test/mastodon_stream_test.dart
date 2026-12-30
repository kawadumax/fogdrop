import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fogdrop/editor/stored_body.dart';
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:fogdrop/providers/drop_context_provider.dart';
import 'package:fogdrop/providers/fogs_provider.dart';
import 'package:fogdrop/providers/mastodon_source_provider.dart';
import 'package:fogdrop/providers/weather_provider.dart';
import 'package:fogdrop/repositories/fog_repository.dart';
import 'package:fogdrop/repositories/mastodon_public_repository.dart';
import 'package:fogdrop/models/search_result.dart';
import 'package:fogdrop/models/timeline_item.dart';
import 'package:fogdrop/ui/components/daily_note_stream.dart';
import 'package:fogdrop/ui/components/drop_context_pane.dart';
import 'package:fogdrop/ui/components/mastodon_stream.dart';

class _EmptyFogs extends FogsNotifier {
  @override
  List<TimelineItem> build() => [];
}

class _DropQuery extends DropContextApi {
  @override
  Future<List<SearchResult>> search({
    required String query,
    int? year,
    int? month,
    int? dayOfWeek,
    String? locationLike,
  }) async => [
    SearchResult(
      id: 'fog',
      resultType: 'fog',
      content: StoredBody.encode('A Fog about the same topic'),
      tags: const [],
      createdAt: DateTime(2026, 12, 6, 11).millisecondsSinceEpoch,
    ),
  ];
}

void main() {
  final account = MastodonAccount.parse('me@mastodon.social')!;
  MastodonPost post(String id, DateTime time, String text) =>
      MastodonPost(id: id, createdAt: time.toUtc(), text: text);
  final entries = [
    post('3', DateTime(2026, 12, 7), 'Next day mental health'),
    post('2', DateTime(2026, 12, 6, 17), 'Other topic #music'),
    post('1', DateTime(2026, 12, 6, 10), 'mental health #notes-long'),
  ];
  final cache = MastodonSourceState(
    account: account,
    enabled: true,
    posts: entries,
  );

  Widget shell(Widget content, MastodonSourceState? source) => ProviderScope(
    key: ValueKey(source),
    overrides: [
      mastodonStreamCacheProvider.overrideWithValue(source),
      weatherDayProvider.overrideWith((ref, day) async => null),
      fogsProvider.overrideWith(_EmptyFogs.new),
      dropContextApiProvider.overrideWithValue(_DropQuery()),
      dailyNoteFogsProvider.overrideWithValue(
        ({required from, required before, after}) async => FogPage([
          FogTimelineEntry(
            TimelineItem(
              itemType: 'fog',
              fogId: 'daily',
              fogContent: StoredBody.encode('Daily Fog'),
              fogTags: const [],
              fogImageAttachmentIds: const [],
              createdAt: DateTime(2026, 12, 6, 11).millisecondsSinceEpoch,
            ),
          ),
        ], null),
      ),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: content),
    ),
  );

  test('Stream matches literal Japanese, exact hashtags and date filters', () {
    final entry = post('4', DateTime(2026, 12, 6), 'メモ。精神障害 #日本語');
    expect(mastodonStreamMatches(entry, '精神障害'), isTrue);
    expect(mastodonStreamMatches(entry, '#日本語'), isTrue);
    expect(mastodonStreamMatches(entries.last, '#notes'), isFalse);
    expect(
      mastodonStreamMatches(entry, '', year: 2026, month: 12, weekday: 0),
      isTrue,
    );
    expect(mastodonStreamMatches(entry, '', month: 11), isFalse);
  });

  testWidgets('Daily Stream interleaves only the local calendar day with Fog', (
    tester,
  ) async {
    await tester.pumpWidget(
      shell(DailyNoteStream(day: DateTime(2026, 12, 6)), cache),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Next day mental health'), findsNothing);
    final first = find.text('Other topic #music');
    final middle = find.byKey(const ValueKey('daily'));
    final last = find.text('mental health #notes-long');
    expect(tester.getTopLeft(first).dy, lessThan(tester.getTopLeft(middle).dy));
    expect(tester.getTopLeft(middle).dy, lessThan(tester.getTopLeft(last).dy));
    await tester.enterText(find.byType(TextField), 'mental health');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(first, findsNothing);
    expect(last, findsOneWidget);
  });

  testWidgets('Drop Stream uses the active search term and keeps opt-out', (
    tester,
  ) async {
    const pane = DropContextPane(
      instanceId: 'topic',
      initialQuery: 'mental health',
    );
    await tester.pumpWidget(shell(pane, cache));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final newer = find.text('Next day mental health');
    final fog = find.byKey(const ValueKey(('fog', 'fog')));
    final older = find.text('mental health #notes-long');
    expect(find.text('Other topic #music'), findsNothing);
    expect(tester.getTopLeft(newer).dy, lessThan(tester.getTopLeft(fog).dy));
    expect(tester.getTopLeft(fog).dy, lessThan(tester.getTopLeft(older).dy));
    await tester.pumpWidget(shell(pane, null));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(newer, findsNothing);
    expect(older, findsNothing);
    expect(fog, findsOneWidget);
  });

  for (final width in [420.0, 1200.0]) {
    testWidgets('Stream cards share both painted edges at width $width', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(Size(width, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      Rect paintedCard(Key key) => tester.getRect(
        find
            .descendant(of: find.byKey(key), matching: find.byType(Material))
            .first,
      );

      final streams = <(Widget, Key)>[
        (DailyNoteStream(day: DateTime(2026, 12, 6)), const ValueKey('daily')),
        (
          const DropContextPane(
            instanceId: 'topic',
            initialQuery: 'mental health',
          ),
          const ValueKey(('fog', 'fog')),
        ),
      ];
      for (final (stream, fogKey) in streams) {
        await tester.pumpWidget(shell(stream, cache));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        final fog = paintedCard(fogKey);
        final mastodon = paintedCard(const ValueKey(('mastodon', '1')));
        expect(fog.left, mastodon.left);
        expect(fog.right, mastodon.right);
        expect(fog.width, width == 420 ? 380 : 800);
      }
    });
  }
}
