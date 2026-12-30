import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fogdrop/editor/stored_body.dart';
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:fogdrop/repositories/drop_activity_repository.dart';
import 'package:fogdrop/repositories/mastodon_public_repository.dart';
import 'package:fogdrop/models/timeline_item.dart';
import 'package:fogdrop/ui/components/drop_activity_source.dart';
import 'package:fogdrop/ui/components/fog_card_from_timeline.dart';
import 'package:fogdrop/ui/components/mastodon_source.dart';
import 'package:fogdrop/theme/app_palette.dart';
import 'package:fogdrop/theme/design_tokens.dart';
import 'package:fogdrop/ui/components/timeline_card.dart';
import 'package:fogdrop/ui/components/timeline_card_time.dart';

DateTime at(int hour, int minute) => DateTime(2026, 12, 6, hour, minute);

Widget fixture({ThemeData? theme, TransitionBuilder? builder}) => ProviderScope(
  child: MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('ja'),
    theme: theme,
    builder: builder,
    home: Scaffold(
      body: ListView(
        children: [
          FogCardFromTimeline(
            key: const ValueKey('fog'),
            item: TimelineItem(
              itemType: 'fog',
              fogId: 'fog',
              fogContent: StoredBody.encode('駅まで散歩。途中でコーヒーを買った。'),
              fogTags: const [],
              fogImageAttachmentIds: const [],
              createdAt: at(9, 10).millisecondsSinceEpoch,
            ),
            onEdit: () {},
            onDelete: () {},
          ),
          DropActivityCard(
            key: const ValueKey('drop'),
            entry: DropActivityEntry.fromJson({
              'event_id': 'activity',
              'drop_id': 'drop',
              'kind': 'created',
              'occurred_at_ms': at(9, 42).millisecondsSinceEpoch,
              'title': '散歩の記録',
            }),
          ),
          MastodonSourceCard(
            key: const ValueKey('public'),
            post: MastodonPost(
              id: 'public',
              createdAt: at(10, 7).toUtc(),
              text: '今日はよく歩いた。遠回りもいいね。',
            ),
            handle: '@sample@example.social',
            useTimelineHeader: true,
          ),
          MastodonSourceCard(
            key: const ValueKey('followers'),
            post: MastodonPost(
              id: 'followers',
              createdAt: at(10, 31).toUtc(),
              text: 'またあのパン屋へ行こう。',
              followersOnly: true,
            ),
            handle: '@sample@example.social',
            allowRefresh: false,
            useTimelineHeader: true,
          ),
        ],
      ),
    ),
  ),
);

void main() {
  for (final width in [320.0, 1280.0]) {
    testWidgets('Timeline card times share a lane at width $width', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(Size(width, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(fixture());
      await tester.pumpAndSettle();

      const expected = {
        'fog': '9:10',
        'drop': '9:42',
        'public': '10:07',
        'followers': '10:31',
      };
      Offset? firstInset;
      double? firstTimeLeft;
      for (final (source, time) in expected.entries.map(
        (entry) => (entry.key, entry.value),
      )) {
        final sourceFinder = find.byKey(ValueKey(source));
        final paintedCard = find
            .descendant(of: sourceFinder, matching: find.byType(Material))
            .first;
        final timeLayout = find.descendant(
          of: sourceFinder,
          matching: find.byType(TimelineCardTime),
        );
        expect(timeLayout, findsOneWidget);
        final label = find.descendant(
          of: timeLayout,
          matching: find.text(time),
        );
        expect(label, findsOneWidget);
        final topLeft = tester.getTopLeft(label);
        final inset = topLeft - tester.getTopLeft(paintedCard);
        firstInset ??= inset;
        firstTimeLeft ??= topLeft.dx;
        expect(inset, firstInset);
        expect(topLeft.dx, firstTimeLeft);
      }
    });
  }

  for (final brightness in Brightness.values) {
    testWidgets('timeline cards share one shell ($brightness)', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final theme = buildAppTheme(AppPalette.standard, brightness);
      await tester.pumpWidget(fixture(theme: theme));
      await tester.pumpAndSettle();

      final colors = AppColors.of(theme);
      Size? firstSize;
      for (final source in ['fog', 'drop', 'public', 'followers']) {
        final shell = find.descendant(
          of: find.byKey(ValueKey(source)),
          matching: find.byKey(const ValueKey('timeline-card')),
        );
        expect(shell, findsOneWidget, reason: source);
        final card = tester.widget<Card>(shell);
        expect(card.color, colors.card, reason: source);
        expect(card.elevation, 0, reason: source);
        final shape = card.shape! as RoundedRectangleBorder;
        expect(shape.borderRadius, AppRadius.cardAll, reason: source);
        expect(shape.side.color, colors.border, reason: source);
        // Cards sit in one lane, as wide as each other.
        final size = tester.getSize(shell);
        firstSize ??= size;
        expect(size.width, firstSize.width, reason: source);
        expect(size.width, fogTimelineLaneWidth, reason: source);
      }

      // Posts brought in from Mastodon carry a thin band on the leading edge;
      // your own Fogs and Drop activity do not.
      for (final (source, external) in [
        ('fog', false),
        ('drop', false),
        ('public', true),
        ('followers', true),
      ]) {
        final band = find.descendant(
          of: find.byKey(ValueKey(source)),
          matching: find.byKey(const ValueKey('timeline-card-source-band')),
        );
        expect(band, external ? findsOneWidget : findsNothing, reason: source);
        if (!external) continue;
        final card = find.descendant(
          of: find.byKey(ValueKey(source)),
          matching: find.byKey(const ValueKey('timeline-card')),
        );
        final bandRect = tester.getRect(band);
        final cardRect = tester.getRect(card);
        expect(bandRect.width, timelineCardSourceBandWidth, reason: source);
        expect(bandRect.left, cardRect.left, reason: source);
        expect(bandRect.height, cardRect.height, reason: source);
        final fill = tester.widget<ColoredBox>(
          find.descendant(of: band, matching: find.byType(ColoredBox)),
        );
        expect(fill.color, colors.sourceBand, reason: source);
      }
    });
  }

  testWidgets('source headers are short, gray and in Japanese', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final theme = buildAppTheme(AppPalette.standard, Brightness.light);
    await tester.pumpWidget(fixture(theme: theme));
    await tester.pumpAndSettle();

    expect(find.text('Mastodon · @sample'), findsNWidgets(2));
    expect(find.text('Drop を作成'), findsOneWidget);
    final colors = AppColors.of(theme);
    for (final source in ['drop', 'public']) {
      final header = find.descendant(
        of: find.byKey(ValueKey(source)),
        matching: find.byType(TimelineCardHeader),
      );
      final icon = tester.widget<Icon>(
        find.descendant(of: header, matching: find.byType(Icon)).first,
      );
      expect(icon.color, colors.textSecondary, reason: source);
    }
  });

  test('Mastodon handles drop their server in card headers', () {
    expect(mastodonShortHandle('@alice@mastodon.social'), '@alice');
    expect(mastodonShortHandle('alice@mastodon.social'), '@alice');
    expect(mastodonShortHandle('@alice'), '@alice');
  });
}
