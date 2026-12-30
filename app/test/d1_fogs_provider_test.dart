import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/editor/stored_body.dart';
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:fogdrop/providers/d1_drops_provider.dart';
import 'package:fogdrop/providers/drops_provider.dart';
import 'package:fogdrop/repositories/d1_drop_repository.dart';
import 'package:fogdrop/repositories/drop_draft_store.dart';
import 'package:fogdrop/ui/pages/drop_editor_page.dart';
import 'package:fogdrop/ui/components/hosted_fog_images.dart';
import 'package:fogdrop/ui/components/fog_card_from_timeline.dart';
import 'package:fogdrop/ui/components/fog_task_body.dart';
import 'package:fogdrop/repositories/browser_fog_repository.dart';
import 'package:fogdrop/repositories/d1_fog_repository.dart';
import 'package:fogdrop/repositories/fog_api_exception.dart';
import 'package:fogdrop/repositories/fog_repository.dart';
import 'package:fogdrop/repositories/web_demo_store.dart';
import 'package:fogdrop/models/timeline_item.dart';
import 'package:fogdrop/providers/d1_fogs_provider.dart';
import 'package:fogdrop/providers/fogs_provider.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:super_editor/super_editor.dart';

http.Response _json(Object body, [int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json'},
);

Map<String, Object> _row(String id, String body, [int revision = 1]) => {
  'id': id,
  'body': body,
  'created_at_ms': 5,
  'updated_at_ms': 5,
  'revision': revision,
};

class _MemoryNativeRepository implements FogRepository<int> {
  final offsets = <(int?, int?)>[];
  final removed = <String>[];
  FogWrite? created;
  (String, FogWrite)? edited;

  @override
  Future<FogPage<int>> readPage({int? after, int? limit}) async {
    offsets.add((after, limit));
    final offset = after ?? 0;
    final id = offset == 0 ? 'first' : 'older';
    return FogPage([
      FogTimelineEntry(
        TimelineItem(
          itemType: 'fog',
          fogId: id,
          fogContent: StoredBody.encode(id),
          fogTags: const [],
          fogImageAttachmentIds: const ['attachment'],
          createdAt: offset == 0 ? 51 : 50,
        ),
      ),
    ], offset == 0 && limit == 20 ? 20 : null);
  }

  @override
  Future<FogTimelineEntry?> create(FogWrite draft) async {
    created = draft;
    return null;
  }

  @override
  Future<FogTimelineEntry?> update(
    String id,
    FogWrite draft, {
    int? expectedRevision,
  }) async {
    edited = (id, draft);
    return null;
  }

  @override
  Future<void> delete(String id, {int? expectedRevision}) async {
    removed.add(id);
  }

  @override
  void dispose() {}
}

const _dropId = '11111111-1111-4111-8111-000000009726';

class _SharedDropFixture {
  var revision = 1;
  var body = 'Original Drop';
  final requested = <String?>[];

  D1Drops browser() => D1Drops(
    repository: D1DropRepository(
      origin: Uri.parse('https://notes.example.org'),
      client: MockClient((request) async {
        expect(request.url.origin, 'https://notes.example.org');
        expect(request.headers['authorization'], isNull);
        expect(request.url.path, startsWith('/api/v1/drops'));
        Map<String, Object> snapshot() => {
          'id': _dropId,
          'title': 'Shared Drop',
          'body': body,
          'tags': ['sync'],
          'created_at_ms': 1760000000000,
          'updated_at_ms': 1760000000000 + revision,
          'revision': revision,
          'is_bookmarked': false,
        };
        if (request.method == 'GET') {
          return _json({
            'items': [snapshot()],
            'next_cursor': null,
          });
        }
        expect(request.method, 'PATCH');
        final seen = request.headers['if-match'];
        requested.add(seen);
        if (seen != '"$revision"') {
          return _json({
            'error': {'code': 'revision_conflict'},
          }, 412);
        }
        final payload = jsonDecode(request.body) as Map;
        body = (payload['content'] as Map)['body'] as String;
        revision++;
        return _json(snapshot());
      }),
    ),
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('hosted Fog uploads just the image with a stable retry ID', () async {
    const digest =
        '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
    final requests = <String>[];
    final image = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a9XsAAAAASUVORK5CYII=',
    );
    final repo = D1FogRepository(
      origin: Uri.parse('https://notes.example.org'),
      client: MockClient((request) async {
        expect(
          request.url.toString(),
          'https://notes.example.org/api/v1/fogs/with-images',
        );
        expect(request.headers['authorization'], isNull);
        final payload = jsonDecode(request.body) as Map;
        expect(payload['body'], '');
        expect(payload['images'], [base64Encode(image)]);
        final id = payload['id'] as String;
        requests.add(id);
        if (requests.length == 1)
          throw http.ClientException('uncertain outcome');
        return _json({
          ..._row(id, ''),
          'images': [
            {'id': digest, 'mime': 'image/png'},
          ],
        }, 201);
      }),
    );
    addTearDown(repo.dispose);
    final draft = FogWrite(StoredBody.encode(''), newImages: [image]);
    await expectLater(repo.create(draft), throwsA(isA<FogApiException>()));
    final posted = await repo.create(draft);
    expect(requests, [requests.first, requests.first]);
    expect(posted.item.fogImageAttachmentIds, [
      '/api/v1/fogs/${requests.first}/images/$digest',
    ]);
  });

  testWidgets('confirmed image Fog immediately uses the submitted thumbnail', (
    tester,
  ) async {
    final image = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a9XsAAAAASUVORK5CYII=',
    );
    final digest = sha256.convert(image).toString();
    Map<String, Object>? row;
    final notifier = D1Fogs(
      repository: D1FogRepository(
        origin: Uri.parse('https://notes.example.org'),
        client: MockClient((request) async {
          if (request.method == 'GET') {
            return _json({
              'items': [if (row case final saved?) saved],
            });
          }
          final data = jsonDecode(request.body) as Map;
          expect(data['images'], [base64Encode(image)]);
          expect(data['body'], '');
          row = {
            ..._row(data['id'] as String, ''),
            'images': [
              {'id': digest, 'mime': 'image/png'},
            ],
          };
          return _json(row!, 201);
        }),
      ),
    );
    final container = ProviderContainer.test(
      overrides: [fogsProvider.overrideWith(() => notifier)],
    );
    late String path;
    late TimelineItem item;
    await tester.runAsync(() async {
      await container.read(fogsProvider.future);
      await notifier.addFogWithImages(
        StoredBody.encode(' \r\n\t　'),
        images: [image],
      );
      item = container.read(fogsProvider).value!.single;
      path = item.fogImageAttachmentIds.single;
      expect(StoredBody.text(item.fogContent!), '');
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: FogCardFromTimeline(
              item: TimelineItem(
                itemType: 'fog',
                fogId: item.fogId,
                fogContent: StoredBody.encode('\n　'),
                fogTags: const [],
                fogImageAttachmentIds: [path],
                createdAt: item.createdAt,
              ),
              onDelete: () {},
              onEdit: () {},
            ),
          ),
        ),
      ),
    );
    expect(find.byType(FogTaskBody), findsNothing);
    final thumbnail = tester.widget<Image>(find.byType(Image));
    // Thumbnails are decoded near the size they are shown.
    final posted = (thumbnail.image as ResizeImage).imageProvider;
    expect(posted, isA<MemoryImage>());
    expect((posted as MemoryImage).bytes, image);

    await tester.runAsync(notifier.refreshTimeline);
    expect(notifier.justPostedImage(path), isNull);
    expect(container.read(fogsProvider).value!.single.fogImageAttachmentIds, [
      path,
    ]);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(body: HostedFogImageGallery(paths: [path])),
        ),
      ),
    );
    final finder = find.byType(Image);
    final remote = tester.widget<Image>(finder);
    expect((remote.image as ResizeImage).imageProvider, isA<NetworkImage>());
    final context = tester.element(finder);
    const decoded = SizedBox();
    final beforeFrame = remote.frameBuilder!(context, decoded, null, false);
    expect(beforeFrame.key, const ValueKey('fog-image-loading'));
    expect((beforeFrame as SizedBox).width, 120);
    expect(beforeFrame.height, 120);
    expect(remote.frameBuilder!(context, decoded, 0, false), same(decoded));
    final error =
        remote.errorBuilder!(context, StateError('missing'), null) as SizedBox;
    expect((error.child as Icon).icon, Icons.broken_image_outlined);
  });

  test('two Drop sessions reject edits based on an older snapshot', () async {
    final shared = _SharedDropFixture();
    final a = ProviderContainer.test(
      overrides: [dropsProvider.overrideWith(shared.browser)],
    );
    final b = ProviderContainer.test(
      overrides: [dropsProvider.overrideWith(shared.browser)],
    );
    final first = (await a.read(dropsProvider.future)).single;
    final stale = (await b.read(dropsProvider.future)).single;

    await a
        .read(dropsProvider.notifier)
        .editDropFromSnapshot(
          first,
          StoredBody.encode('Windows edit'),
          title: first.title,
          tags: first.tags,
        );
    await b.read(dropsProvider.notifier).refreshDrops();
    await expectLater(
      b
          .read(dropsProvider.notifier)
          .editDropFromSnapshot(
            stale,
            StoredBody.encode('Android draft'),
            title: stale.title,
            tags: stale.tags,
          ),
      throwsA(
        isA<FogApiException>().having((error) => error.status, 'status', 412),
      ),
    );
    expect(shared.requested, ['"1"', '"1"']);
    expect(shared.revision, 2);
    expect(shared.body, 'Windows edit');
    expect(
      StoredBody.text(b.read(dropsProvider).value!.single.content),
      'Windows edit',
    );
  });

  testWidgets('a rejected Drop save retains the title and body on screen', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 800);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final shared = _SharedDropFixture();
    final container = ProviderContainer.test(
      overrides: [dropsProvider.overrideWith(shared.browser)],
    );
    final snapshot = (await container.read(dropsProvider.future)).single;
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: DropEditorPage(existingDrop: snapshot),
        ),
      ),
    );
    await t.pump(const Duration(milliseconds: 300));
    final title = find.widgetWithText(TextField, 'Shared Drop');
    await t.enterText(title, 'My unsaved title');
    final editor = t.widget<SuperEditor>(find.byType(SuperEditor)).editor;
    final first = editor.document.getNodeAt(0)!;
    editor.execute([
      InsertTextRequest(
        documentPosition: DocumentPosition(
          nodeId: first.id,
          nodePosition: first.endPosition,
        ),
        textToInsert: ' revised',
        attributions: const {},
      ),
    ]);
    await t.pump();

    shared.revision = 2;
    shared.body = 'Saved from another device';
    await container.read(dropsProvider.notifier).refreshDrops();
    await t.tap(find.widgetWithText(FilledButton, 'Save changes'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 350));
    expect(find.byType(DropEditorPage), findsOneWidget);
    expect(find.text('My unsaved title'), findsOneWidget);
    expect(
      (editor.document.getNodeAt(0)! as TextNode).text.toPlainText(),
      'Original Drop revised',
    );
    expect(find.textContaining('Your draft is still here'), findsOneWidget);
    expect(shared.requested, ['"1"']);
    expect(shared.body, 'Saved from another device');
  });

  testWidgets(
    'Drop draft survives reopening and does not silently replace a newer version',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 800);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final shared = _SharedDropFixture();
      final container = ProviderContainer.test(
        overrides: [dropsProvider.overrideWith(shared.browser)],
      );
      final initial = (await container.read(dropsProvider.future)).single;
      final store = await DropDraftStore.open();
      final key = DropDraftStore.key(remote: true, dropId: _dropId);

      Future<void> open({required bool existing}) async {
        await t.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              locale: const Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Builder(
                builder: (context) => Scaffold(
                  body: TextButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => DropEditorPage(
                          existingDrop: existing
                              ? container.read(dropsProvider).value!.single
                              : null,
                        ),
                      ),
                    ),
                    child: const Text('Open Drop'),
                  ),
                ),
              ),
            ),
          ),
        );
        await t.tap(find.text('Open Drop'));
        await t.pumpAndSettle();
      }

      await open(existing: true);
      expect(store.read(key), isNull);
      await t.enterText(
        find.widgetWithText(TextField, 'Shared Drop'),
        'Draft title',
      );
      final editor = t.widget<SuperEditor>(find.byType(SuperEditor)).editor;
      final first = editor.document.getNodeAt(0)!;
      editor.execute([
        InsertTextRequest(
          documentPosition: DocumentPosition(
            nodeId: first.id,
            nodePosition: first.endPosition,
          ),
          textToInsert: ' revised',
          attributions: const {},
        ),
      ]);
      await t.pump();
      expect(shared.requested, isEmpty);
      // The recovery copy keeps the edited document, like the saved Drop.
      expect(StoredBody.isDocument(store.read(key)!.body), isTrue);
      expect(
        StoredBody.text(store.read(key)!.body).trim(),
        'Original Drop revised',
      );
      expect(store.read(key)?.baseVersion, 'revision:1');
      Navigator.of(t.element(find.byType(DropEditorPage))).pop();
      await t.pumpAndSettle();

      // A different route must not consume the existing Drop's recovery copy.
      await open(existing: false);
      expect(find.text('Draft title'), findsNothing);
      await t.enterText(find.byType(TextField).first, 'New local Drop');
      await t.pump();
      expect(
        store.read(DropDraftStore.key(remote: true))?.title,
        'New local Drop',
      );
      Navigator.of(t.element(find.byType(DropEditorPage))).pop();
      await t.pumpAndSettle();
      shared.revision = 2;
      shared.body = 'New from other device';
      await container.read(dropsProvider.notifier).refreshDrops();
      expect(container.read(dropsProvider).value!.single, isNot(initial));

      await open(existing: true);
      expect(find.text('Draft title'), findsOneWidget);
      expect(find.textContaining('Local draft restored'), findsOneWidget);
      await t.tap(find.widgetWithText(FilledButton, 'Save changes'));
      await t.pumpAndSettle();
      expect(find.text('Review the saved Drop'), findsOneWidget);
      expect(find.textContaining('New from other device'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(shared.requested, isEmpty);
      expect(store.read(key), isNotNull);
      await t.tap(find.widgetWithText(FilledButton, 'Save changes'));
      await t.pumpAndSettle();
      await t.tap(find.text('Replace with draft'));
      await t.pumpAndSettle();
      expect(find.byType(DropEditorPage), findsNothing);
      expect(shared.requested, ['"2"']);
      expect(
        StoredBody.text(StoredBody.fromServer(shared.body)).trim(),
        'Original Drop revised',
      );
      expect(store.read(key), isNull);

      await open(existing: false);
      expect(find.text('New local Drop'), findsOneWidget);
      expect(find.text('Draft restored from this device.'), findsOneWidget);
      await t.tap(find.byTooltip('Discard draft'));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, 'Discard draft'));
      await t.pumpAndSettle();
      expect(find.text('New local Drop'), findsNothing);
      expect(store.read(DropDraftStore.key(remote: true)), isNull);
      expect(shared.requested, ['"2"']);
    },
  );

  test(
    'new Drop drafts are distinct from named and existing Drop drafts',
    () async {
      final store = await DropDraftStore.open();
      final key = DropDraftStore.key(remote: true);
      const draft = (
        title: 'Untitled',
        body: '本文',
        baseVersion: null,
        createdAt: null,
      );
      await store.write(key, draft);
      expect(store.read(key), draft);
      expect(store.read(DropDraftStore.key(remote: false)), isNull);
      expect(
        store.read(DropDraftStore.key(remote: true, initialTitle: 'Untitled')),
        isNull,
      );
      expect(
        store.read(DropDraftStore.key(remote: true, dropId: 'Untitled')),
        isNull,
      );
    },
  );

  test(
    'browser demo repository preserves the v1 keys and existing metadata',
    () async {
      const fogKey = 'fogdrop.shell.v1.fogs';
      const dropKey = 'fogdrop.shell.v1.drops';
      final body = StoredBody.encode('最初のFog');
      SharedPreferences.setMockInitialValues({
        fogKey: jsonEncode([
          {
            'id': 'old',
            'body': body,
            'tags': ['first'],
            'created': 123,
            'legacy_key': true,
          },
        ]),
        dropKey: '[]',
      });
      final prefs = await SharedPreferences.getInstance();
      final repository = BrowserFogRepository(WebDemoStore(prefs));
      final page = await repository.readPage();
      expect(page.next, isNull);
      expect(page.entries.single.item.fogContent, body);
      expect(page.entries.single.item.createdAt, 123);

      await repository.create(
        FogWrite(StoredBody.encode('new'), tags: ['added']),
      );
      await repository.update(
        'old',
        const FogWrite('edited', tags: ['changed']),
      );
      final saved = jsonDecode(prefs.getString(fogKey)!) as List;
      expect(saved.last, {
        'id': 'old',
        'body': 'edited',
        'tags': ['changed'],
        'created': 123,
        'legacy_key': true,
      });
      expect(repository.readAll().first.item.fogTags, ['added']);
      await repository.delete('old');
      expect(repository.readAll().single.item.fogTags, ['added']);
      expect(prefs.getString(dropKey), '[]');
    },
  );

  test(
    'native notifier sends storage operations through its repository',
    () async {
      final repository = _MemoryNativeRepository();
      final container = ProviderContainer.test(
        overrides: [
          fogsProvider.overrideWith(() => FogsNotifier(repository: repository)),
        ],
      );
      final first = (await container.read(fogsProvider.future)).single;
      final notifier = container.read(fogsProvider.notifier);
      expect(first.fogId, 'first');
      await notifier.loadMore();
      expect(container.read(fogsProvider).value!.map((item) => item.fogId), [
        'first',
        'older',
      ]);
      expect(notifier.canLoadMore, isFalse);

      await notifier.editFog('first', 'edited');
      expect(repository.edited!.$1, 'first');
      expect(repository.edited!.$2.content, 'edited');
      expect(repository.edited!.$2.imageAttachmentIds, ['attachment']);
      expect(repository.edited!.$2.createdAt, 51);

      await notifier.removeFog('first');
      expect(repository.removed, ['first']);
      await notifier.addFog('new', locationJson: '{}', tags: ['note']);
      expect(repository.created!.content, 'new');
      expect(repository.created!.locationJson, '{}');
      expect(repository.created!.tags, ['note']);
      expect(repository.offsets, [
        (0, 20),
        (20, 20),
        (0, 40),
        (0, 40),
        (0, 20),
      ]);
    },
  );

  test(
    'hosted Fogs send their names and fill the reference index (#181)',
    () async {
      const unread = '11111111-1111-4111-8111-000000018101';
      const posted = '11111111-1111-4111-8111-000000018102';
      final calls = <String>[];
      final sent = <String, Object?>{};
      var pending = [_row(unread, 'Old #Beans and [[Tea pot]]', 4)];
      final client = MockClient((req) async {
        calls.add('${req.method} ${req.url.path}');
        if (req.url.path == '/api/v1/fogs/refs/pending') {
          final page = {'items': pending, 'next_cursor': null};
          pending = [];
          return _json(page);
        }
        if (req.method == 'PUT') {
          expect(req.url.path, '/api/v1/fogs/$unread/refs');
          expect(req.headers['if-match'], '"4"');
          sent['put'] = (jsonDecode(req.body) as Map)['refs'];
          return http.Response('', 204);
        }
        if (req.url.path == '/api/v1/fogs/refs') {
          expect(req.url.queryParameters['name'], 'Beans');
          return _json({
            'items': [_row(unread, 'Old #Beans and [[Tea pot]]', 4)],
            'next_cursor': null,
          });
        }
        if (req.method == 'POST') {
          final data = jsonDecode(req.body) as Map;
          sent['post'] = data['refs'];
          return _json({
            ..._row(posted, data['body'] as String),
            'id': posted,
          }, 201);
        }
        return _json({'items': [], 'next_cursor': null});
      });
      final container = ProviderContainer.test(
        overrides: [
          fogsProvider.overrideWith(
            () => D1Fogs(
              repository: D1FogRepository(
                client: client,
                origin: Uri.parse('https://notes.example.org'),
              ),
              indexReferences: true,
            ),
          ),
        ],
      );
      await container.read(fogsProvider.future);
      for (var i = 0; i < 20 && sent['put'] == null; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(sent['put'], ['Beans', 'Tea pot']);
      final notifier = container.read(fogsProvider.notifier);
      expect(
        (await notifier.referencingFogs('Beans')).map((fog) => fog.fogId),
        [unread],
      );
      await notifier.addFog('New #Coffee for [[Beans]]');
      expect(sent['post'], ['Coffee', 'Beans']);
      expect(
        calls.where((call) => call.endsWith('/refs/pending')),
        hasLength(2),
      );
    },
  );

  test(
    'a rename finds every referring Fog and writes at its revision (#181)',
    () async {
      const fog = '11111111-1111-4111-8111-000000018103';
      var pending = <Object>[];
      final patched = <String, Object?>{};
      final client = MockClient((req) async {
        if (req.url.path == '/api/v1/fogs/refs/pending') {
          return _json({'items': pending, 'next_cursor': null});
        }
        if (req.url.path == '/api/v1/fogs/refs') {
          return _json({
            'items': [_row(fog, 'Old #Beans', 7)],
            'next_cursor': null,
          });
        }
        if (req.method == 'PATCH') {
          expect(req.url.path, '/api/v1/fogs/$fog');
          expect(req.headers['if-match'], '"7"');
          final data = jsonDecode(req.body) as Map;
          patched['body'] = data['body'];
          patched['refs'] = data['refs'];
          return _json(_row(fog, data['body'] as String, 8));
        }
        return _json({'items': [], 'next_cursor': null});
      });
      final container = ProviderContainer.test(
        overrides: [
          fogsProvider.overrideWith(
            () => D1Fogs(
              repository: D1FogRepository(
                client: client,
                origin: Uri.parse('https://notes.example.org'),
              ),
            ),
          ),
        ],
      );
      await container.read(fogsProvider.future);
      final notifier = container.read(fogsProvider.notifier);
      final found = await notifier.fogsToRename('Beans');
      expect(found.complete, isTrue);
      expect(found.fogs.single.revision, 7);
      await notifier.rewriteFog(
        found.fogs.single,
        StoredBody.encode('Old #Coffee'),
      );
      expect(patched, {
        'body': 'Old #Coffee',
        'refs': ['Coffee'],
      });

      // Fogs the index has not read yet may still refer to the old name.
      pending = [_row(fog, 'Old #Beans', 9)];
      expect((await notifier.fogsToRename('Beans')).complete, isFalse);
    },
  );

  test('hosted paging and delete keep the current revision', () async {
    const first = '11111111-1111-4111-8111-000000009726';
    const old = '11111111-1111-4111-8111-000000009700';
    final calls = <String>[];
    final client = MockClient((req) async {
      calls.add(req.method);
      if (req.method == 'DELETE') {
        expect(req.url.path, '/api/v1/fogs/$first');
        expect(req.headers['if-match'], '"3"');
        return http.Response('', 204);
      }
      if (req.url.queryParameters['cursor'] == 'opaque & token') {
        return _json({
          'items': [_row(first, 'stale duplicate', 1), _row(old, 'older')],
          'next_cursor': null,
        });
      }
      // The first page asks only for what fits on the screen and a few more.
      expect(req.url.queryParameters.keys, ['limit']);
      expect(
        int.parse(req.url.queryParameters['limit']!),
        firstTimelinePageSize(),
      );
      return _json({
        'items': [_row(first, 'current', 3)],
        'next_cursor': 'opaque & token',
      });
    });
    final container = ProviderContainer.test(
      overrides: [
        fogsProvider.overrideWith(
          () => D1Fogs(
            repository: D1FogRepository(
              client: client,
              origin: Uri.parse('https://notes.example.org'),
            ),
          ),
        ),
      ],
    );
    await container.read(fogsProvider.future);
    final notifier = container.read(fogsProvider.notifier);
    expect(notifier.canLoadMore, isTrue);
    await notifier.loadMore();
    expect(notifier.canLoadMore, isFalse);
    expect(notifier.fogRevision(first), 3);
    expect(
      StoredBody.text(container.read(fogsProvider).value!.first.fogContent!),
      'current',
    );
    await notifier.removeFog(first, expectedRevision: 3);
    expect(container.read(fogsProvider).value!.single.fogId, old);
    expect(calls, ['GET', 'GET', 'DELETE']);
  });

  test('same-origin Fog retry reuses UUID and preserves text', () async {
    final postIds = <String>[];
    const plain = ' 日本語\n #tag ';
    final client = MockClient((request) async {
      expect(request.url.origin, 'https://notes.example.org');
      expect(request.url.path, '/api/v1/fogs');
      expect(request.headers['authorization'], isNull);
      if (request.method == 'GET')
        return _json({'items': [], 'next_cursor': null});
      final parsed = jsonDecode(utf8.decode(request.bodyBytes)) as Map;
      expect(parsed['body'], plain);
      postIds.add(parsed['id'] as String);
      if (postIds.length == 1)
        return _json({
          'error': {'code': 'unknown_result'},
        }, 502);
      return _json(_row(postIds.last, plain), 201);
    });
    final container = ProviderContainer.test(
      overrides: [
        fogsProvider.overrideWith(
          () => D1Fogs(
            repository: D1FogRepository(
              client: client,
              origin: Uri.parse('https://notes.example.org/shell'),
            ),
          ),
        ),
      ],
    );
    await container.read(fogsProvider.future);
    final adapter = container.read(fogsProvider.notifier);
    await expectLater(
      adapter.addFog(StoredBody.encode(plain)),
      throwsA(isA<FogApiException>()),
    );
    expect(container.read(fogsProvider).value, isEmpty);
    await adapter.addFog(StoredBody.encode(plain));
    expect(postIds.first, postIds.last);
    final posted = container.read(fogsProvider).value!.single;
    expect(StoredBody.text(posted.fogContent!), plain);
    expect(posted.fogTags, ['tag']);
  });

  test('refresh does not rebase a stale editor revision', () async {
    const id = '11111111-1111-4111-8111-000000009726';
    var revision = 1;
    final client = MockClient((request) async {
      if (request.method == 'GET')
        return _json({
          'items': [
            _row(id, revision == 1 ? 'first' : 'updated elsewhere', revision),
          ],
          'next_cursor': null,
        });
      expect(request.method, 'PATCH');
      expect(request.headers['if-match'], '"1"');
      return _json({
        'error': {'code': 'revision_conflict'},
      }, 412);
    });
    final container = ProviderContainer.test(
      overrides: [
        fogsProvider.overrideWith(
          () => D1Fogs(
            repository: D1FogRepository(
              client: client,
              origin: Uri.parse('https://notes.example.org'),
            ),
          ),
        ),
      ],
    );
    await container.read(fogsProvider.future);
    final adapter = container.read(fogsProvider.notifier);
    final snapshot = adapter.fogRevision(id);
    revision++;
    await adapter.refreshTimeline();
    expect(adapter.fogRevision(id), 2);
    await expectLater(
      adapter.editFog(
        id,
        StoredBody.encode('my draft'),
        expectedRevision: snapshot,
      ),
      throwsA(isA<FogApiException>().having((e) => e.status, 'status', 412)),
    );
    expect(
      StoredBody.text(container.read(fogsProvider).value!.single.fogContent!),
      'updated elsewhere',
    );
  });
}
