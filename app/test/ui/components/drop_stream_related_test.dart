import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fogdrop/editor/stored_body.dart';
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:fogdrop/main_web_demo.dart' show BrowserContext;
import 'package:fogdrop/providers/drop_context_provider.dart';
import 'package:fogdrop/providers/drops_provider.dart';
import 'package:fogdrop/providers/fogs_provider.dart';
import 'package:fogdrop/models/drop_data.dart';
import 'package:fogdrop/models/search_result.dart';
import 'package:fogdrop/models/timeline_item.dart';
import 'package:fogdrop/ui/components/drop_context_pane.dart';
import 'package:fogdrop/ui/components/drop_stream_related.dart';

DropData drop(
  String id,
  String title,
  String body, {
  List<String> tags = const [],
  int at = 1,
}) => DropData(
  id: id,
  title: title,
  content: StoredBody.encode(body),
  tags: tags,
  isBookmarked: false,
  createdAt: at,
  updatedAt: at,
);

class _Drops extends DropsNotifier {
  _Drops(this.items);
  final List<DropData> items;
  @override
  List<DropData> build() => items;
}

class _NoFogs extends FogsNotifier {
  @override
  List<TimelineItem> build() => [];
}

/// A hosted timeline whose reference index knows older Fogs the timeline
/// has not loaded (#181).
class _IndexedFogs extends FogsNotifier {
  final asked = <String>[];
  @override
  List<TimelineItem> build() => [];

  @override
  Future<List<TimelineItem>> referencingFogs(String name) async {
    asked.add(name);
    TimelineItem fog(String id, String text, List<String> tags) => TimelineItem(
      itemType: 'fog',
      fogId: id,
      fogContent: StoredBody.encode(text),
      fogTags: tags,
      fogImageAttachmentIds: const [],
      createdAt: 1,
    );
    return switch (name) {
      'coffee' => [
        fog('old-tagged', 'Old #Coffee', ['Coffee']),
      ],
      'Beans' => [fog('old-link', 'Old [[beans]] note', [])],
      _ => [],
    };
  }
}

class _Fogs implements DropContextApi {
  final queries = <String>[];
  @override
  Future<List<SearchResult>> search({
    required String query,
    int? year,
    int? month,
    int? dayOfWeek,
    String? locationLike,
  }) async {
    queries.add(query);
    SearchResult fog(String id, String text, List<String> tags, int at) =>
        SearchResult(
          id: id,
          resultType: 'fog',
          content: StoredBody.encode(text),
          tags: tags,
          createdAt: at,
        );
    return switch (query) {
      '#coffee' => [
        fog('tagged', 'Fog with coffee tag', ['coffee'], 5),
        // Native tag search also returns Drops; the Stream takes Drops from
        // the Drop list instead.
        SearchResult(
          id: 'native-drop',
          resultType: 'drop',
          content: '',
          tags: const ['coffee'],
          createdAt: 9,
        ),
      ],
      'Beans' => [
        fog('tagged', 'Fog with coffee tag', ['coffee'], 5),
        fog('mention', 'Bought Beans today', [], 4),
      ],
      _ => [],
    };
  }
}

Widget _pane(_Fogs api, List<DropData> drops, List<String> tags) =>
    ProviderScope(
      overrides: [
        dropContextApiProvider.overrideWithValue(api),
        fogsProvider.overrideWith(_NoFogs.new),
        dropsProvider.overrideWith(() => _Drops(drops)),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: DropContextPane(
            instanceId: 'related',
            initialQuery: 'Beans',
            tags: tags,
            dropId: 'self',
          ),
        ),
      ),
    );

void main() {
  test('link excerpts keep the words around the link, without marks', () {
    final excerpts = dropLinkExcerpts(
      '- [ ] Ask about **roast** for [[Beans]] at the shop\n'
          'A very long line that goes on and on before the link [[Beans]] and '
          'keeps going long after it for quite a while',
      'Beans',
      radius: 20,
    );
    expect(excerpts, hasLength(2));
    expect(excerpts.first.before, 'Ask about roast for ');
    expect(excerpts.first.link, 'Beans');
    expect(excerpts.first.after, ' at the shop');
    expect(excerpts.last.before, startsWith('…'));
    expect(excerpts.last.after, endsWith('…'));
  });

  test(
    'backlinks find Drops that link with [[title]], not the Drop itself',
    () {
      final found = dropBacklinks(
        [
          drop('self', 'Beans', 'See [[Beans]]'),
          drop('old', 'Morning', 'Ground [[Beans]] slowly', at: 1),
          drop('new', 'Shop', 'Order [[Beans]]', at: 3),
          drop('plain', 'Note', 'Beans without a link'),
          drop('code', 'Code', '`[[Beans]]`'),
          drop('case', 'Roast', 'Dark [[beans]]', at: 2),
          drop('wide', 'Wide', '[[Ｂｅａｎｓ]]', at: 2),
        ],
        title: 'Beans',
        selfId: 'self',
      );
      // A link names the Drop by the shared rule (#181): case does not
      // matter, width does.
      expect([for (final link in found) link.drop.id], ['new', 'case', 'old']);
      expect(found[1].excerpts.single.before, 'Dark ');
    },
  );

  test('BrowserContext finds Drops as well as loaded Fogs', () async {
    final context = BrowserContext(const [], [
      drop('a', 'Coffee notes', 'Body', tags: ['coffee']),
      drop('b', 'Tea', 'Nothing here'),
    ]);
    expect(
      [for (final r in await context.search(query: 'coffee')) r.id],
      ['a'],
    );
    expect(
      [for (final r in await context.search(query: '#coffee')) r.resultType],
      ['drop'],
    );
    expect(
      [for (final r in await context.search(query: '#Coffee')) r.id],
      ['a'],
    );
  });

  testWidgets('Stream finds older Fogs through the reference index (#181)', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'drop_stream_grouped': true});
    await tester.binding.setSurfaceSize(const Size(800, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final timeline = _IndexedFogs();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dropContextApiProvider.overrideWithValue(_Fogs()),
          fogsProvider.overrideWith(() => timeline),
          dropsProvider.overrideWith(
            () => _Drops([
              drop('self', 'Beans', 'Body #coffee', tags: ['coffee']),
            ]),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(
            body: DropContextPane(
              instanceId: 'related',
              initialQuery: 'Beans',
              tags: ['coffee'],
              dropId: 'self',
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(timeline.asked, unorderedEquals(['Beans', 'coffee']));
    expect(find.byKey(const ValueKey(('fog', 'old-tagged'))), findsOneWidget);
    expect(find.byKey(const ValueKey(('fog', 'old-link'))), findsOneWidget);
    // The loaded-Fog search still adds what it finds.
    expect(find.byKey(const ValueKey(('fog', 'mention'))), findsOneWidget);
  });

  testWidgets('Stream shows links, same tags and mentions for the Drop', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'drop_stream_grouped': true});
    await tester.binding.setSurfaceSize(const Size(800, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final api = _Fogs();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dropContextApiProvider.overrideWithValue(api),
          fogsProvider.overrideWith(_NoFogs.new),
          dropsProvider.overrideWith(
            () => _Drops([
              drop('self', 'Beans', 'Body #coffee', tags: ['coffee']),
              drop('linker', 'Shop', 'Order [[Beans]] soon', at: 3),
              drop(
                'same-tag',
                'Kettle',
                'Water notes #coffee',
                tags: ['coffee'],
                at: 2,
              ),
            ]),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(
            body: DropContextPane(
              instanceId: 'related',
              initialQuery: 'Beans',
              tags: ['coffee'],
              dropId: 'self',
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final search = tester.widget<TextField>(find.byType(TextField));
    expect(search.controller!.text, isEmpty);
    expect(find.text('Drops that link here'), findsOneWidget);
    expect(find.text('Same tags'), findsOneWidget);
    expect(find.text('Fogs that mention Beans'), findsOneWidget);
    expect(find.byKey(const ValueKey(('backlink', 'linker'))), findsOneWidget);
    expect(find.byKey(const ValueKey(('drop', 'same-tag'))), findsOneWidget);
    expect(find.byKey(const ValueKey(('fog', 'tagged'))), findsOneWidget);
    expect(find.byKey(const ValueKey(('fog', 'mention'))), findsOneWidget);
    expect(find.byKey(const ValueKey(('drop', 'native-drop'))), findsNothing);
    expect(find.byKey(const ValueKey(('drop', 'self'))), findsNothing);
    // The linked title is shown inside the excerpt.
    expect(find.textContaining('Order ', findRichText: true), findsOneWidget);

    // Typing switches to search.
    await tester.enterText(find.byType(TextField), 'nothing');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    expect(find.text('Drops that link here'), findsNothing);
  });

  testWidgets(
    'same tags: most shared tags first, one card per item, tag filter '
    'and one-list view',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.binding.setSurfaceSize(const Size(800, 3000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        _pane(
          _Fogs(),
          [
            drop('self', 'Beans', 'x', tags: ['coffee', 'milk']),
            drop('two', 'Latte', 'x', tags: ['coffee', 'milk'], at: 1),
            drop('one', 'Drip', 'x', tags: ['coffee'], at: 9),
            drop('linker', 'Shop', 'Order [[Beans]]', tags: ['coffee'], at: 3),
          ],
          ['coffee', 'milk'],
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // One list, newest first, is the default.
      expect(find.text('Same tags'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('stream-layout-toggle')));
      await tester.pump();
      expect(find.text('Same tags'), findsOneWidget);

      double top(Key key) => tester.getTopLeft(find.byKey(key)).dy;
      const two = ValueKey(('drop', 'two'));
      const one = ValueKey(('drop', 'one'));
      const tagged = ValueKey(('fog', 'tagged'));
      const linker = ValueKey(('backlink', 'linker'));
      expect(top(two), lessThan(top(one)));
      expect(top(one), lessThan(top(tagged)));

      // Shown once, in the first part it matches, with every reason marked.
      expect(find.byKey(linker), findsOneWidget);
      expect(find.byKey(const ValueKey(('drop', 'linker'))), findsNothing);
      Finder mark(Key card, String reason) => find.descendant(
        of: find.byKey(card),
        matching: find.byKey(ValueKey(('stream-reason', reason))),
      );
      expect(mark(linker, 'link'), findsOneWidget);
      expect(mark(linker, 'tag'), findsOneWidget);
      expect(mark(tagged, 'tag'), findsOneWidget);
      expect(mark(tagged, 'title'), findsOneWidget);
      expect(find.byKey(const ValueKey(('fog', 'mention'))), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey(('stream-tag-filter', 'milk'))),
      );
      await tester.pump();
      expect(find.byKey(two), findsOneWidget);
      expect(find.byKey(one), findsNothing);
      await tester.tap(
        find.byKey(const ValueKey(('stream-tag-filter', 'milk'))),
      );
      await tester.pump();
      expect(find.byKey(one), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('stream-layout-toggle')));
      await tester.pump();
      expect(find.text('Same tags'), findsNothing);
      expect(top(one), lessThan(top(tagged)));
      expect(top(tagged), lessThan(top(linker)));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('drop_stream_grouped'), isFalse);
    },
  );

  testWidgets('a part shows five items until Show more', (tester) async {
    SharedPreferences.setMockInitialValues({'drop_stream_grouped': true});
    await tester.binding.setSurfaceSize(const Size(800, 4000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      _pane(
        _Fogs(),
        [
          drop('self', 'Tea', 'x', tags: ['green']),
          for (var i = 0; i < 7; i++)
            drop('d$i', 'Tea $i', 'x', tags: ['green'], at: i),
        ],
        ['green'],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const ValueKey(('drop', 'd6'))), findsOneWidget);
    expect(find.byKey(const ValueKey(('drop', 'd0'))), findsNothing);
    await tester.tap(find.text('Show 2 more'));
    await tester.pump();
    expect(find.byKey(const ValueKey(('drop', 'd0'))), findsOneWidget);
    expect(find.text('Show less'), findsOneWidget);
  });
}
