import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/editor/stored_body.dart';
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:fogdrop/providers/drops_provider.dart';
import 'package:fogdrop/providers/fogs_provider.dart';
import 'package:fogdrop/repositories/drop_activity_repository.dart';
import 'package:fogdrop/repositories/mastodon_public_repository.dart';
import 'package:fogdrop/repositories/weather_repository.dart';
import 'package:fogdrop/models/drop_data.dart';
import 'package:fogdrop/models/timeline_item.dart';
import 'package:fogdrop/ui/components/card_copy.dart';
import 'package:fogdrop/ui/components/drop_activity_source.dart';
import 'package:fogdrop/ui/components/fog_timeline.dart';
import 'package:fogdrop/ui/components/mastodon_source.dart';
import 'package:fogdrop/ui/components/weather_source.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _EmptyDrops extends DropsNotifier {
  @override
  List<DropData> build() => [];
}

class _OneDrop extends DropsNotifier {
  static const drop = DropData(
    id: 'note-id',
    title: 'Groceries',
    content: 'milk\n\n- [ ] eggs',
    tags: [],
    createdAt: 1,
    updatedAt: 1,
    isBookmarked: false,
  );

  @override
  List<DropData> build() => [];

  @override
  Future<DropData?> getDropById(String id) async => id == drop.id ? drop : null;
}

/// Records what is put on the clipboard.
List<String> _watchClipboard(WidgetTester tester) {
  final copied = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text'] as String);
      }
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  return copied;
}

Future<void> _pumpCard(
  WidgetTester tester,
  Widget card, {
  Locale locale = const Locale('en'),
  List<Override> overrides = const [],
}) => tester.pumpWidget(
  ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: card),
    ),
  ),
);

Future<void> _openMenuAndTap(WidgetTester tester, String item) async {
  await tester.tap(find.byIcon(Icons.more_horiz));
  await tester.pumpAndSettle();
  await tester.tap(find.text(item));
  await tester.pumpAndSettle();
}

class _Timeline extends FogsNotifier {
  @override
  List<TimelineItem> build() => List.generate(
    30,
    (i) => TimelineItem(
      itemType: 'fog',
      fogId: 'fog-$i',
      fogContent: StoredBody.encode(
        'Fog number $i\n\n- [ ] task $i\n\nsee [[Note $i]] #tag$i',
      ),
      fogTags: ['tag$i'],
      fogImageAttachmentIds: [],
      createdAt: 1760000000000 - 600000 * i,
    ),
  );

  @override
  Future<void> loadMore() async {}

  @override
  bool get canLoadMore => false;
}

Future<void> _pumpTimeline(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 800);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        dropsProvider.overrideWith(_EmptyDrops.new),
        fogsProvider.overrideWith(_Timeline.new),
      ],
      child: const MaterialApp(
        locale: Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: FogTimeline()),
      ),
    ),
  );
  // The Timeline waits for its sources before it shows the cards.
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 500));
  }
}

void main() {
  testWidgets(
    'a long press on a Timeline Fog that drifts a little does not fail',
    (tester) async {
      await _pumpTimeline(tester);
      for (final text in ['Fog number 1', 'task 1']) {
        final gesture = await tester.startGesture(
          tester.getCenter(find.text(text, findRichText: true)),
        );
        await tester.pump(const Duration(milliseconds: 600));
        // A finger is never perfectly still.
        await gesture.moveBy(const Offset(0, -12));
        await tester.pump(const Duration(milliseconds: 100));
        await gesture.moveBy(const Offset(0, -12));
        await tester.pump(const Duration(milliseconds: 100));
        await gesture.up();
        // The Timeline keeps animating, so it is pumped for a while instead
        // of waiting for it to settle.
        await tester.pump(const Duration(seconds: 1));
        expect(tester.takeException(), isNull);
        // The long press still selects text inside this one Fog.
        expect(find.text('Copy'), findsOneWidget);
        await tester.tapAt(const Offset(5, 5));
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('Copy'), findsNothing);
      }
      await tester.drag(find.byType(ListView), const Offset(0, -2000));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets('a Timeline card menu copies the whole Fog as Markdown', (
    tester,
  ) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await _pumpTimeline(tester);
    final card = find
        .ancestor(
          of: find.text('Fog number 1', findRichText: true),
          matching: find.byType(Card),
        )
        .first;
    await tester.tap(
      find.descendant(of: card, matching: find.byIcon(Icons.more_horiz)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy text'));
    await tester.pumpAndSettle();
    expect(copied, ['Fog number 1\n\n- [ ] task 1\n\nsee [[Note 1]] #tag1']);
    expect(find.text('Copied'), findsOneWidget);
  });

  group('Mastodon card', () {
    final account = MastodonAccount.parse('me@mastodon.social')!;

    test('text is the warning, then the body, without the link', () {
      expect(
        mastodonCardText(
          MastodonPost(
            id: '1',
            createdAt: DateTime.utc(2026, 12, 26),
            text: 'The body',
            warning: 'Spoilers',
            url: Uri.https('mastodon.social', '/@me/1'),
          ),
        ),
        'Spoilers\n\nThe body',
      );
      expect(
        mastodonCardText(
          MastodonPost(id: '2', createdAt: DateTime.utc(2026), text: 'Hi'),
        ),
        'Hi',
      );
      expect(
        mastodonCardText(
          MastodonPost(id: '3', createdAt: DateTime.utc(2026), text: ''),
        ),
        isNull,
      );
    });

    testWidgets('copies the folded body and the link separately', (
      tester,
    ) async {
      final copied = _watchClipboard(tester);
      await _pumpCard(
        tester,
        MastodonSourceCard(
          post: MastodonPost(
            id: '1',
            createdAt: DateTime.utc(2026, 12, 26),
            text: 'The body',
            warning: 'Spoilers',
            url: Uri.https('mastodon.social', '/@me/1'),
          ),
          handle: account.handle,
          allowRefresh: false,
        ),
      );
      // The body stays folded on the card.
      expect(find.text('The body'), findsNothing);
      await _openMenuAndTap(tester, 'Copy text');
      expect(find.text('Copied'), findsOneWidget);
      await _openMenuAndTap(tester, 'Copy link');
      expect(copied, ['Spoilers\n\nThe body', 'https://mastodon.social/@me/1']);
    });

    testWidgets('a post of images only offers no text to copy', (tester) async {
      await _pumpCard(
        tester,
        MastodonSourceCard(
          post: MastodonPost(
            id: '1',
            createdAt: DateTime.utc(2026, 12, 26),
            text: '',
            images: [
              MastodonImage.oauth(Uri.https('fogdrop.invalid', '/1.png'), null),
            ],
          ),
          handle: account.handle,
        ),
      );
      await tester.tap(find.byIcon(Icons.more_horiz));
      await tester.pumpAndSettle();
      expect(find.text('Refresh this post'), findsOneWidget);
      expect(find.text('Copy text'), findsNothing);
      expect(find.text('Copy link'), findsNothing);
    });
  });

  group('weather card', () {
    WeatherEntry entry({bool estimate = false}) => WeatherEntry(
      day: DateTime(2026, 12, 26),
      region: const WeatherRegion('fukuoka', '福岡市', 'Fukuoka'),
      code: 0,
      high: 12.4,
      low: 4.6,
      estimate: estimate,
    );

    for (final (locale, item, line) in [
      (
        const Locale('ja'),
        'テキストをコピー',
        '2026年12月26日 福岡市 晴れ 最高 12℃ / 最低 5℃ · 予報',
      ),
      (
        const Locale('en'),
        'Copy text',
        'Dec 26, 2026 Fukuoka Clear High 12°C / Low 5°C · Forecast',
      ),
    ]) {
      testWidgets('copies one line with the date in $locale', (tester) async {
        final copied = _watchClipboard(tester);
        await _pumpCard(
          tester,
          WeatherSourceCard(entry: entry()),
          locale: locale,
        );
        // The data source's credit stays in view beside the menu.
        expect(find.text('Open-Meteo'), findsOneWidget);
        await _openMenuAndTap(tester, item);
        expect(copied, [line]);
      });
    }

    testWidgets('an estimate says so', (tester) async {
      final copied = _watchClipboard(tester);
      await _pumpCard(
        tester,
        WeatherSourceCard(entry: entry(estimate: true)),
        locale: const Locale('ja'),
      );
      await _openMenuAndTap(tester, 'テキストをコピー');
      expect(copied, ['2026年12月26日 福岡市 晴れ 最高 12℃ / 最低 5℃ · 過去の天気（推定）']);
    });
  });

  group('Drop activity card', () {
    DropActivityEntry activity(String dropId) => DropActivityEntry.fromJson({
      'event_id': 'event-1',
      'drop_id': dropId,
      'kind': 'updated',
      'occurred_at_ms': DateTime(2026, 12, 26, 9).millisecondsSinceEpoch,
      'title': 'Groceries',
      'daily_date': null,
    });

    testWidgets('copies the Drop itself, not the card line', (tester) async {
      final copied = _watchClipboard(tester);
      await _pumpCard(
        tester,
        DropActivityCard(entry: activity('note-id')),
        overrides: [dropsProvider.overrideWith(_OneDrop.new)],
      );
      await _openMenuAndTap(tester, 'Copy text');
      expect(copied, ['# Groceries\n\nmilk\n\n- [ ] eggs']);
      expect(find.text('Copied'), findsOneWidget);
      // Choosing the menu item does not open the Drop.
      expect(find.byType(DropActivityCard), findsOneWidget);
    });

    testWidgets('says so when the Drop cannot be read', (tester) async {
      final copied = _watchClipboard(tester);
      await _pumpCard(
        tester,
        DropActivityCard(entry: activity('gone')),
        overrides: [dropsProvider.overrideWith(_OneDrop.new)],
      );
      await _openMenuAndTap(tester, 'Copy text');
      expect(copied, isEmpty);
      expect(find.text('Could not copy this Drop.'), findsOneWidget);
    });
  });
}
