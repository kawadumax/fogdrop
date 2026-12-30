import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/editor/fog_document.dart';
import 'package:fogdrop/editor/stored_body.dart';
import 'package:fogdrop/repositories/backup_repository.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  const fogId = '22222222-2222-4222-8222-222222222510';
  final image = Uint8List.fromList([1, 2, 3, 4]);
  final imageId = sha256.convert(image).toString();
  final origin = Uri.parse('https://fogdrop.example.org');

  BackupRepository repository({
    bool missing = false,
    String body = '# 自分だけのメモ',
  }) => BackupRepository(
    origin,
    client: MockClient((request) async {
      expect(request.url.origin, origin.origin);
      expect(request.headers['X-Fogdrop-Export'], '1');
      final path = request.url.path;
      if (path == '/api/v1/fogs/$fogId/images/$imageId') {
        return http.Response.bytes(
          missing ? [] : image, missing ? 404 : 200,
          headers: {'Content-Type': 'image/png'},
        );
      }
      final items = path.endsWith('/fogs')
          ? [
              {
                'id': fogId,
                'body': body,
                'created_at_ms': body.startsWith('#') ? null : 1765670400000,
                'images': [{'id': imageId, 'mime': 'image/png'}],
              },
            ]
          : [];
      return http.Response.bytes(
        utf8.encode(jsonEncode({'items': items, 'next': null})), 200,
        headers: {'Content-Type': 'application/json'},
      );
    }),
  );

  test('ZIP contains versioned data and verified original Fog image bytes', () async {
    final repo = repository();
    addTearDown(repo.dispose);
    final zip = ZipDecoder().decodeBytes(await repo.create());
    final manifest = jsonDecode(utf8.decode(zip.findFile('backup.json')!.content));
    expect(manifest['format'], 'fogdrop-backup');
    expect(manifest['version'], 1);
    expect(manifest['fogs'][0]['body'], '# 自分だけのメモ');
    final entry = manifest['fogs'][0]['images'][0];
    expect(entry['sha256'], imageId);
    expect(zip.findFile(entry['file'] as String)!.content, image);
    final markdown = zip.files.where((f) => f.name.startsWith('markdown/fogs/'));
    expect(markdown.single.name, 'markdown/fogs/undated-$fogId.md');
    expect(utf8.decode(markdown.single.content), '# 自分だけのメモ\n');
  });

  test('a Fog stored as a document is exported as Markdown too', () async {
    final document = FogDocuments.fromMarkdown('- [ ] 牛乳\n\n`そのまま`')!;
    final body = StoredBody.forServer(StoredBody.encodeDocument(document)!);
    final repo = repository(body: body);
    addTearDown(repo.dispose);
    final zip = ZipDecoder().decodeBytes(await repo.create());
    final manifest = jsonDecode(utf8.decode(zip.findFile('backup.json')!.content));
    expect(manifest['fogs'][0]['body'], body);
    final file = zip.findFile('markdown/fogs/2025-12-14-$fogId.md')!;
    expect(utf8.decode(file.content), '- [ ] 牛乳\n\n`そのまま`\n');
  });

  test('a missing attachment stops the download rather than making a partial ZIP', () async {
    final repo = repository(missing: true);
    addTearDown(repo.dispose);
    await expectLater(repo.create(), throwsFormatException);
  });
}
