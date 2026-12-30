import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/editor/drop_names.dart';
import 'package:fogdrop/editor/stored_body.dart';
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:fogdrop/main_web_demo.dart' show BrowserContext;
import 'package:fogdrop/providers/drop_context_provider.dart';
import 'package:fogdrop/providers/drops_provider.dart';
import 'package:fogdrop/repositories/d1_drop_repository.dart';
import 'package:fogdrop/models/drop_data.dart';
import 'package:fogdrop/ui/components/drop_stream_related.dart';
import 'package:fogdrop/ui/pages/drop_editor_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

DropData _drop(
  String id,
  String? title, {
  String body = '',
  List<String>? aliases,
}) => DropData(
  id: id,
  title: title,
  content: StoredBody.encode(body),
  tags: const [],
  isBookmarked: false,
  createdAt: 1,
  updatedAt: 1,
  aliases: aliases,
);

class _AliasDrops extends DropsNotifier {
  _AliasDrops(this.drop);

  final DropData drop;
  final saved = <List<String>>[];

  @override
  List<DropData> build() => [drop];

  @override
  bool get supportsAliases => true;

  @override
  Future<DropData?> setAliasesFromSnapshot(
    DropData snapshot,
    List<String> aliases,
  ) async {
    saved.add(aliases);
    final next = DropData(
      id: snapshot.id,
      title: snapshot.title,
      content: snapshot.content,
      tags: snapshot.tags,
      isBookmarked: snapshot.isBookmarked,
      createdAt: snapshot.createdAt,
      updatedAt: snapshot.updatedAt,
      aliases: aliases,
    );
    state = AsyncData([next]);
    return next;
  }
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  test('a Drop is found by any of its names (#181)', () {
    final coffee = _drop('coffee', 'Coffee', aliases: ['コーヒー', 'Kaffee']);
    final drops = [coffee, _drop('tea', 'Tea')];
    expect(dropNamed(drops, '#kaffee')?.id, 'coffee');
    expect(dropNamed(drops, 'コーヒー')?.id, 'coffee');
    expect(dropHasName(coffee, 'COFFEE'), isTrue);
    expect(dropHasName(coffee, 'ｺｰﾋｰ'), isFalse);
    expect(dropNameKeys(coffee), ['coffee', 'コーヒー', 'kaffee']);
  });

  test('links with an alias are backlinks too', () {
    final found = dropBacklinks(
      [
        _drop('a', 'Morning', body: 'A cup of [[kaffee]] first'),
        _drop('b', 'Shop', body: 'Buy [[Coffee]]'),
        _drop('c', 'Note', body: 'Nothing here'),
      ],
      title: 'Coffee',
      aliases: const ['Kaffee'],
    );
    expect([for (final link in found) link.drop.id]..sort(), ['a', 'b']);
    final morning = found.firstWhere((link) => link.drop.id == 'a');
    expect(morning.excerpts.single.before, 'A cup of ');
  });

  test('aliases travel with the Worker rows and writes', () {
    final drop = DropSnapshot.fromJson({
      'id': 'a',
      'title': 'Coffee',
      'body': '',
      'tags': <String>[],
      'is_bookmarked': false,
      'created_at_ms': 1,
      'updated_at_ms': 1,
      'revision': 2,
      'name_key': 'coffee',
      'aliases': ['Kaffee'],
      'alias_keys': ['kaffee'],
    }).drop;
    expect(drop.aliases, ['Kaffee']);
    expect(dropNameKeys(drop), ['coffee', 'kaffee']);
    // Left out, an edit keeps the stored aliases.
    expect(
      const DropWrite(content: '', tags: []).toJson().containsKey('aliases'),
      isFalse,
    );
    expect(
      const DropWrite(
        content: '',
        tags: [],
        aliases: ['Kaffee'],
      ).toJson()['aliases'],
      ['Kaffee'],
    );
  });

  testWidgets(
    'aliases are edited from the Drop menu and shown under the title',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final drop = _drop('coffee', 'Coffee', body: 'Notes');
      final drops = _AliasDrops(drop);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            dropsProvider.overrideWith(() => drops),
            dropContextApiProvider.overrideWith(
              (ref) => BrowserContext(const []),
            ),
          ],
          child: MaterialApp(
            locale: const Locale('ja'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: DropEditorPage(existingDrop: drop),
          ),
        ),
      );
      await _settle(tester);
      expect(
        find.byKey(const ValueKey('drop-editor-alias-line')),
        findsNothing,
      );

      await tester.tap(find.byKey(const ValueKey('drop-editor-menu')));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('drop-editor-aliases')));
      await _settle(tester);

      final input = find.byKey(const ValueKey('drop-alias-input'));
      await tester.enterText(input, '#coffee');
      await tester.tap(find.byKey(const ValueKey('drop-alias-add')));
      await _settle(tester);
      expect(find.text('この Drop にもうある名前です。'), findsOneWidget);
      await tester.enterText(input, 'Kaffee');
      await tester.tap(find.byKey(const ValueKey('drop-alias-add')));
      await _settle(tester);
      await tester.enterText(input, 'コーヒー');
      await tester.tap(find.byKey(const ValueKey('drop-aliases-save')));
      await _settle(tester);

      expect(drops.saved, [
        ['Kaffee', 'コーヒー'],
      ]);
      expect(find.text('Kaffee / コーヒー'), findsOneWidget);
    },
  );
}
