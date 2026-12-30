import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/editor/drop_rename.dart';
import 'package:fogdrop/editor/fog_references.dart';
import 'package:fogdrop/editor/stored_body.dart';
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:fogdrop/main_web_demo.dart' show BrowserContext;
import 'package:fogdrop/providers/drop_context_provider.dart';
import 'package:fogdrop/providers/drops_provider.dart';
import 'package:fogdrop/providers/fogs_provider.dart';
import 'package:fogdrop/repositories/fog_repository.dart';
import 'package:fogdrop/models/drop_data.dart';
import 'package:fogdrop/models/timeline_item.dart';
import 'package:fogdrop/ui/components/drop_rename_flow.dart';
import 'package:fogdrop/ui/pages/drop_editor_page.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:super_editor/super_editor.dart';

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

String _markdown(String? stored) => stored!.substring(StoredBody.prefix.length);

class _RenameDrops extends DropsNotifier {
  _RenameDrops(this.items);

  List<DropData> items;
  final edits =
      <({String id, String? title, String body, List<String>? aliases})>[];

  @override
  List<DropData> build() => items;

  @override
  bool get supportsAliases => true;

  @override
  Future<void> editDropFromSnapshot(
    DropData snapshot,
    String content, {
    String? title,
    List<String> tags = const [],
    int? createdAt,
    List<String>? aliases,
  }) async {
    edits.add((id: snapshot.id, title: title, body: content, aliases: aliases));
    items = [
      for (final drop in items)
        drop.id == snapshot.id
            ? DropData(
                id: drop.id,
                title: title,
                content: content,
                tags: tags,
                isBookmarked: drop.isBookmarked,
                createdAt: drop.createdAt,
                updatedAt: drop.updatedAt,
                aliases: aliases ?? drop.aliases,
              )
            : drop,
    ];
    state = AsyncData(items);
  }
}

class _RenameFogs extends FogsNotifier {
  _RenameFogs(this.found, this.rewritten, {this.complete = true});

  final List<FogTimelineEntry> found;
  final bool complete;
  final Map<String, String> rewritten;

  @override
  List<TimelineItem> build() => [];

  @override
  Future<({List<FogTimelineEntry> fogs, bool complete})> fogsToRename(
    String name,
  ) async => (fogs: found, complete: complete);

  @override
  Future<void> rewriteFog(FogTimelineEntry entry, String content) async {
    rewritten[entry.item.fogId!] = content;
  }
}

FogTimelineEntry _fog(String id, String text) => FogTimelineEntry(
  TimelineItem(
    itemType: 'fog',
    fogId: id,
    fogContent: StoredBody.encode(text),
    fogTags: const [],
    fogImageAttachmentIds: const [],
    createdAt: 1,
  ),
  revision: 1,
);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  group('DropRename (#181)', () {
    test('rewrites #tags and [[links]] by the shared name rule', () {
      final stored = StoredBody.encode(
        'Cup of #coffee and [[Coffee]] and [[#COFFEE]]\n'
        'issue#coffee and #coffeebeans stay',
      );
      expect(
        _markdown(DropRename.rewrite(stored, 'Coffee', 'Kaffee')),
        'Cup of #Kaffee and [[Kaffee]] and [[Kaffee]]\n'
        'issue#coffee and #coffeebeans stay',
      );
    });

    test('a name a tag cannot hold becomes a [[link]]', () {
      expect(
        DropRename.reference('Morning coffee', FogReferenceKind.tag),
        '[[Morning coffee]]',
      );
      expect(DropRename.reference('Kaffee', FogReferenceKind.tag), '#Kaffee');
      expect(
        _markdown(
          DropRename.rewrite(
            StoredBody.encode('- #coffee first'),
            'coffee',
            'Morning coffee',
          ),
        ),
        '- [[Morning coffee]] first',
      );
    });

    test('code is left as written', () {
      final stored = StoredBody.encode(
        'Use `#coffee` here\n```\n#coffee\n```\nbut #coffee here',
      );
      expect(
        _markdown(DropRename.rewrite(stored, 'coffee', 'tea')),
        'Use `#coffee` here\n```\n#coffee\n```\nbut #tea here',
      );
    });

    test('a body without the name, or too old to rewrite, gives null', () {
      expect(
        DropRename.rewrite(StoredBody.encode('#tea'), 'coffee', 'x'),
        isNull,
      );
      expect(DropRename.rewrite('#coffee legacy', 'coffee', 'x'), isNull);
      expect(
        DropRename.refersTo(StoredBody.encode('[[Coffee]]'), '#coffee'),
        isTrue,
      );
    });

    test('a document keeps its tasks and the rest of its text', () {
      final stored = StoredBody.encodeDocument(
        MutableDocument(
          nodes: [
            ParagraphNode(id: 'p', text: AttributedText('About #coffee')),
            TaskNode(
              id: 't',
              text: AttributedText('Buy [[coffee]] beans'),
              isComplete: true,
            ),
          ],
        ),
      )!;
      final rewritten = DropRename.rewrite(stored, 'coffee', 'Kaffee')!;
      final document = StoredBody.document(rewritten)!.document;
      final nodes = document.toList();
      expect((nodes[0] as ParagraphNode).text.toPlainText(), 'About #Kaffee');
      final task = nodes[1] as TaskNode;
      expect(task.text.toPlainText(), 'Buy [[Kaffee]] beans');
      expect(task.isComplete, isTrue);
    });
  });

  test('renamed aliases drop the new name and keep the old one', () {
    final drop = _drop('a', 'Coffee', aliases: ['Kaffee', 'Java']);
    expect(renamedAliases(drop, 'kaffee', keepOld: true), ['Java', 'Coffee']);
    expect(renamedAliases(drop, 'Tea', keepOld: false), ['Kaffee', 'Java']);
  });

  Future<void> pumpEditor(
    WidgetTester tester,
    _RenameDrops drops,
    _RenameFogs Function() fogs,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dropsProvider.overrideWith(() => drops),
          fogsProvider.overrideWith(fogs),
          dropContextApiProvider.overrideWith(
            (ref) => BrowserContext(const []),
          ),
        ],
        child: MaterialApp(
          locale: const Locale('ja'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        DropEditorPage(existingDrop: drops.items.first),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await _settle(tester);
    await tester.enterText(find.byType(TextField).first, 'Kaffee');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('drop-save-changed')));
    await _settle(tester);
  }

  testWidgets('renaming asks, then rewrites the references', (tester) async {
    final drops = _RenameDrops([
      _drop('coffee', 'Coffee', body: 'Notes'),
      _drop('morning', 'Morning', body: 'A cup of [[coffee]]'),
      _drop('tea', 'Tea', body: 'Nothing'),
    ]);
    final rewritten = <String, String>{};
    await pumpEditor(
      tester,
      drops,
      () => _RenameFogs([_fog('f1', 'Brewed #Coffee')], rewritten),
    );

    expect(find.byKey(const ValueKey('drop-rename-dialog')), findsOneWidget);
    expect(find.textContaining('Fog が 1 件、Drop が 1 件'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('drop-rename-rewrite')));
    await _settle(tester);

    final rename = drops.edits.first;
    expect(rename.title, 'Kaffee');
    expect(rename.aliases, isEmpty);
    expect(_markdown(rewritten['f1']), 'Brewed #Kaffee');
    final morning = drops.edits.firstWhere((edit) => edit.id == 'morning');
    expect(_markdown(morning.body), 'A cup of [[Kaffee]]');
    expect(drops.edits.where((edit) => edit.id == 'tea'), isEmpty);
    expect(find.text('2 件の参照を書き換えました。'), findsOneWidget);
  });

  testWidgets('not rewriting keeps the old name as an alias', (tester) async {
    final drops = _RenameDrops([
      _drop('coffee', 'Coffee', body: 'Notes'),
      _drop('morning', 'Morning', body: 'A cup of [[coffee]]'),
    ]);
    await pumpEditor(tester, drops, () => _RenameFogs(const [], {}));

    await tester.tap(find.byKey(const ValueKey('drop-rename-keep')));
    await _settle(tester);

    expect(drops.edits, hasLength(1));
    expect(drops.edits.single.title, 'Kaffee');
    expect(drops.edits.single.aliases, ['Coffee']);
    expect(find.text('旧名「Coffee」をエイリアスに残しました。'), findsOneWidget);
  });

  testWidgets('with nothing to rewrite, it renames without asking', (
    tester,
  ) async {
    final drops = _RenameDrops([_drop('coffee', 'Coffee', body: 'Notes')]);
    await pumpEditor(tester, drops, () => _RenameFogs(const [], {}));

    expect(find.byKey(const ValueKey('drop-rename-dialog')), findsNothing);
    expect(drops.edits.single.title, 'Kaffee');
    expect(drops.edits.single.aliases, isEmpty);
  });

  testWidgets('references that may be missed keep the old name too', (
    tester,
  ) async {
    final drops = _RenameDrops([_drop('coffee', 'Coffee', body: 'Notes')]);
    await pumpEditor(
      tester,
      drops,
      () => _RenameFogs(const [], {}, complete: false),
    );

    expect(find.byKey(const ValueKey('drop-rename-dialog')), findsNothing);
    expect(drops.edits.single.aliases, ['Coffee']);
  });
}
