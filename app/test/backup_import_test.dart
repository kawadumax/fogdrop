import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/editor/fog_document.dart';
import 'package:fogdrop/editor/stored_body.dart';
import 'package:fogdrop/repositories/backup_import.dart';
import 'package:fogdrop/repositories/backup_import_repository.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  const fog = '22222222-2222-4222-8222-222222222510';
  const other = '22222222-2222-4222-8222-222222222511';
  const drop = '33333333-3333-4333-8333-3333333339e8';
  const serverDrop = '33333333-3333-4333-8333-3333333339e9';
  final png = Uint8List.fromList([137, 80, 78, 71, 1, 2, 3]);
  final pngId = sha256.convert(png).toString();

  Uint8List zip({
    List<Map<String, Object?>>? fogs,
    List<Map<String, Object?>>? drops,
    Map<String, Uint8List> extra = const {},
    String format = 'fogdrop-backup',
    List<Map<String, Object?>>? mastodon,
  }) {
    final manifest = {
      'format': format,
      'version': 1,
      'fogs': fogs ?? [],
      'drops': drops ?? [],
      'daily_notes': [
        {'local_date': '2026-12-05', 'drop_id': drop},
      ],
      'drop_activity': [],
      'source_entries': [],
      'mastodon_archive': mastodon ?? [],
      'mastodon_archive_settings': [],
    };
    final archive = Archive()
      ..add(ArchiveFile.bytes('backup.json', utf8.encode(jsonEncode(manifest))))
      ..add(
        ArchiveFile.bytes(
          'markdown/fogs/2026-12-05-$fog.md',
          utf8.encode('# x\n'),
        ),
      );
    extra.forEach((name, bytes) => archive.add(ArchiveFile.bytes(name, bytes)));
    return Uint8List.fromList(ZipEncoder().encode(archive));
  }

  Map<String, Object?> fogRow(
    String id,
    String body, {
    int updated = 100,
    bool image = false,
  }) => {
    'id': id,
    'body': body,
    'created_at_ms': 10,
    'updated_at_ms': updated,
    'revision': 1,
    'images': image
        ? [
            {
              'id': pngId,
              'mime': 'image/png',
              'file': 'images/fog/$id/$pngId.png',
              'sha256': pngId,
              'bytes': png.length,
            },
          ]
        : [],
  };
  Map<String, Object?> dropRow(
    String id,
    String title,
    String body, {
    int updated = 100,
  }) => {
    'id': id,
    'title': title,
    'body': body,
    'tags': <String>[],
    'aliases': <String>[],
    'is_bookmarked': 0,
    'created_at_ms': 10,
    'updated_at_ms': updated,
    'revision': 1,
  };
  ServerItem server(
    Map<String, Object?> row, {
    int revision = 4,
    bool deleted = false,
  }) => ServerItem({
    ...row,
    'revision': revision,
    'deleted_at_ms': deleted ? 200 : null,
    if (deleted) 'body': '',
  });

  ImportPlan plan(
    BackupArchive archive,
    ServerState state, {
    ConflictRule rule = ConflictRule.newer,
    bool restore = false,
    bool tag = false,
  }) => planImport(
    archive,
    state,
    rule: rule,
    restoreDeleted: restore,
    tagRestored: tag,
    now: 1000,
  );

  test('reads the ZIP the Web app makes and refuses others', () {
    final archive = BackupArchive.read(
      zip(
        fogs: [fogRow(fog, 'a', image: true)],
        extra: {'images/fog/$fog/$pngId.png': png},
      ),
    );
    expect(archive.section('fogs'), hasLength(1));
    expect(archive.fogImage(fog, {'id': pngId, 'mime': 'image/png'}), png);
    expect(
      () => BackupArchive.read(zip(format: 'other')),
      throwsA(isA<BackupImportException>()),
    );
    expect(
      () => BackupArchive.read(zip(extra: {'../escape': png})),
      throwsA(isA<BackupImportException>()),
    );
    expect(
      () => BackupArchive.read(Uint8List.fromList([1, 2, 3])),
      throwsA(isA<BackupImportException>()),
    );
  });

  test('new, identical and deleted items', () {
    final archive = BackupArchive.read(
      zip(
        fogs: [
          {
            ...fogRow(fog, 'new'),
            'source_id': 'daily-summary',
            'source_ref': '2026-12-05',
          },
          fogRow(other, 'same'),
        ],
        drops: [dropRow(drop, 'Daily', 'body')],
      ),
    );
    final state = ServerState(
      fogs: {other: server(fogRow(other, 'same'))},
      drops: {drop: server(dropRow(drop, 'Daily', 'x'), deleted: true)},
      names: {'daily': null},
    );
    final skipped = plan(archive, state);
    expect(skipped.ops.single['source_id'], 'daily-summary');
    expect(skipped.ops.single['source_ref'], '2026-12-05');
    expect(skipped.summary.fresh, 1);
    expect(skipped.summary.identical, 1);
    expect(skipped.summary.deleted, 1);
    expect(skipped.ops.map((op) => op['op']), ['put_fog']);

    final restored = plan(archive, state, restore: true, tag: true);
    final putDrop = restored.ops.firstWhere((op) => op['id'] == drop);
    expect(putDrop['expect'], {'state': 'deleted', 'revision': 4});
    expect(putDrop['body'], 'body\n\n#fogdrop-restored');
    expect(putDrop['tags'], ['fogdrop-restored']);
    // Fogdrop makes no Drop of its own for the tag.
    expect(
      restored.ops.where((op) => op['title'] == 'fogdrop-restored'),
      isEmpty,
    );
    expect(restored.ops.last, {
      'op': 'daily_note',
      'local_date': '2026-12-05',
      'drop_id': drop,
    });

    // After that import, the same ZIP finds the restored Drop identical.
    final again = plan(
      archive,
      ServerState(
        fogs: state.fogs,
        drops: {
          drop: server({
            ...dropRow(drop, 'Daily', 'body\n\n#fogdrop-restored'),
            'tags': ['fogdrop-restored'],
          }),
        },
        names: {'daily': drop, 'fogdrop-restored': 'x'},
      ),
      restore: true,
      tag: true,
    );
    expect(again.summary.identical, 2);
    expect(again.ops.where((op) => op['op'] == 'put_drop'), isEmpty);
  });

  test(
    'a conflict keeps the winner by the rule and the loser as a tagged copy',
    () {
      final archive = BackupArchive.read(
        zip(
          fogs: [fogRow(fog, 'from the ZIP', updated: 50, image: true)],
          extra: {'images/fog/$fog/$pngId.png': png},
        ),
      );
      final state = ServerState(
        fogs: {fog: server(fogRow(fog, 'on the server', updated: 90))},
      );

      final newer = plan(archive, state);
      expect(newer.summary.conflicts, 1);
      final copy = newer.ops.last;
      expect(copy['expect'], {'state': 'absent'});
      expect(copy['body'], 'from the ZIP\n\n#fogdrop-conflict');
      expect(copy['id'], isNot(fog));
      expect(newer.copies, {newer.ops.length - 1});
      expect(newer.images.single.fogId, copy['id']);
      expect(newer.images.single.zipFogId, fog);
      // The copy's ID is the same on every run.
      expect(plan(archive, state).ops.last['id'], copy['id']);

      final zipWins = plan(archive, state, rule: ConflictRule.zip);
      final write = zipWins.ops.firstWhere((op) => op['id'] == fog);
      expect(write['body'], 'from the ZIP');
      expect(write['expect'], {'state': 'live', 'revision': 4});
      expect(zipWins.ops.last['body'], 'on the server\n\n#fogdrop-conflict');
      expect(zipWins.images.map((image) => image.fogId), contains(fog));
    },
  );

  test('a Drop with the same name is the same Drop', () {
    final archive = BackupArchive.read(
      zip(drops: [dropRow(drop, '#DAILY', 'zip body', updated: 500)]),
    );
    final state = ServerState(
      drops: {serverDrop: server(dropRow(serverDrop, 'Daily', 'server body'))},
      names: {'daily': serverDrop},
    );
    final result = plan(archive, state);
    final write = result.ops.firstWhere(
      (op) => op['op'] == 'put_drop' && op['id'] == serverDrop,
    );
    expect(write['title'], 'Daily');
    // One Drop: the losing text goes under a rule at its end, with the tag.
    expect(
      write['body'],
      'zip body\n\n---\n\nserver body\n\n#fogdrop-conflict',
    );
    expect(write['tags'], ['fogdrop-conflict']);
    expect(result.ops.where((op) => op['op'] == 'put_fog'), isEmpty);
    expect(result.ops.last, {
      'op': 'daily_note',
      'local_date': '2026-12-05',
      'drop_id': serverDrop,
    });

    // After that import, the same ZIP changes nothing more.
    final again = plan(
      archive,
      ServerState(
        drops: {
          serverDrop: server({
            ...dropRow(serverDrop, 'Daily', write['body'] as String),
            'tags': ['fogdrop-conflict'],
          }),
        },
        names: {'daily': serverDrop},
      ),
    );
    expect(again.summary.identical, 1);
    expect(again.ops.where((op) => op['op'] == 'put_drop'), isEmpty);

    // The server keeping its version takes the ZIP's text under the rule.
    final serverWins = plan(archive, state, rule: ConflictRule.server);
    expect(
      serverWins.ops.firstWhere((op) => op['op'] == 'put_drop')['body'],
      'server body\n\n---\n\nzip body\n\n#fogdrop-conflict',
    );
  });

  test('an empty side is no conflict', () {
    final archive = BackupArchive.read(
      zip(drops: [dropRow(drop, 'Daily', 'written before', updated: 10)]),
    );
    final result = plan(
      archive,
      ServerState(
        drops: {drop: server(dropRow(drop, 'Daily', '', updated: 900))},
        names: {'daily': drop},
      ),
    );
    final write = result.ops.firstWhere((op) => op['op'] == 'put_drop');
    expect(write['body'], 'written before');
    expect(write['tags'], isEmpty);
  });

  test('a document Drop gets the other text after a rule node', () {
    final doc = StoredBody.forServer(
      StoredBody.encodeDocument(FogDocuments.fromMarkdown('kept')!)!,
    );
    final merged = withSection(doc, 'other text', '#fogdrop-conflict');
    expect(StoredBody.isDocument(merged), isTrue);
    final text = StoredBody.text(merged);
    expect(text, contains('kept'));
    expect(text, contains('other text'));
    expect(text, contains('#fogdrop-conflict'));
    expect(withSection(doc, 'other text', '#fogdrop-conflict'), merged);
  });

  test('a document body gets the tag as its last paragraph', () {
    final document = StoredBody.encodeDocument(
      FogDocuments.fromMarkdown('hello')!,
    )!;
    expect(StoredBody.isDocument(document), isTrue);
    final tagged = withLine(document, '#fogdrop-conflict');
    expect(StoredBody.isDocument(tagged), isTrue);
    expect(StoredBody.text(tagged), contains('#fogdrop-conflict'));
    expect(withLine(document, '#fogdrop-conflict'), tagged);
  });

  test(
    'the repository uploads images first and counts what it wrote',
    () async {
      final archive = BackupArchive.read(
        zip(
          fogs: [fogRow(fog, 'new', image: true)],
          extra: {'images/fog/$fog/$pngId.png': png},
        ),
      );
      final calls = <String>[];
      final repository = BackupImportRepository(
        Uri.parse('https://fogdrop.example.org'),
        client: MockClient((request) async {
          expect(request.headers['X-Fogdrop-Import'], '1');
          calls.add('${request.method} ${request.url.path}');
          if (request.url.path.endsWith('/check')) {
            return http.Response(
              jsonEncode({'fogs': [], 'drops': [], 'names': []}),
              200,
            );
          }
          if (request.url.path.endsWith('/apply')) {
            final ops = (jsonDecode(request.body) as Map)['ops'] as List;
            return http.Response(
              jsonEncode({
                'results': [
                  for (final _ in ops) {'result': 'written'},
                ],
              }),
              200,
            );
          }
          expect(request.bodyBytes, png);
          return http.Response('', 204);
        }),
      );
      final state = await repository.check(archive);
      final result = await repository.run(archive, plan(archive, state));
      expect(result.written, 1);
      expect(calls.where((call) => call.startsWith('PUT')), [
        'PUT /api/v1/import/images/fog/$fog/$pngId',
      ]);
      expect(calls.last, 'POST /api/v1/import/apply');
    },
  );

  test(
    'archived Mastodon posts the server lacks come with their thumbnails',
    () async {
      const social = 'https://social.example.org';
      Map<String, Object?> archived(String id, {bool image = false}) => {
        'origin': social,
        'account_id': '20',
        'post_id': id,
        'post': {
          'id': id,
          'created_at': '2026-12-05T10:00:00Z',
          'content': '<p>hi</p>',
          'visibility': 'public',
          'sensitive': false,
          'spoiler_text': '',
          'url': null,
          'has_attachment': image,
          'image_refs': image
              ? [
                  {
                    'id': '7',
                    'alt': 'alt',
                    'file': 'images/mastodon/0/7.png',
                    'mime': 'image/png',
                    'sha256': pngId,
                    'bytes': png.length,
                  },
                ]
              : [],
        },
      };
      final archive = BackupArchive.read(
        zip(
          mastodon: [archived('101', image: true), archived('102')],
          extra: {'images/mastodon/0/7.png': png},
        ),
      );
      final result = plan(
        archive,
        ServerState(mastodon: {mastodonKey(social, '20', '102')}),
      );
      expect(result.summary.identical, 1);
      final op = result.ops.singleWhere((op) => op['op'] == 'mastodon_post');
      final refs = ((op['post'] as Map)['image_refs'] as List).cast<Map>();
      expect(refs.single['nonce'], result.mastodonImages.single.nonce);
      expect(refs.single['nonce'], hasLength(22));
      expect(refs.single.containsKey('sha256'), isFalse);
      expect(archive.mastodonImage(0, result.mastodonImages.single.image), png);
      // The same ZIP picks the same nonce.
      expect(
        plan(archive, ServerState()).mastodonImages.first.nonce,
        refs.single['nonce'],
      );
    },
  );
}
