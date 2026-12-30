import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import '../editor/stored_body.dart';

class BackupTooLarge implements Exception {
  const BackupTooLarge();
}

class BackupRepository {
  BackupRepository(this._origin, {http.Client? client})
    : _client = client ?? http.Client();

  final Uri _origin;
  final http.Client _client;
  static const _prefix = '/api/v1/export/';
  static const _budget = 64 * 1024 * 1024;
  static const _sections = [
    'fogs', 'drops', 'daily_notes', 'drop_activity', 'source_entries',
    'mastodon_archive', 'mastodon_archive_settings',
  ];
  static final _fogId = RegExp(r'^[a-f0-9-]{36}$');
  static final _hashId = RegExp(r'^[a-f0-9]{64}$');
  static final _numericId = RegExp(r'^[0-9]{1,32}$');

  void dispose() => _client.close();

  Future<Uint8List> create({DateTime? startedAt}) async {
    final archive = Archive();
    final manifest = <String, Object?>{
      'format': 'fogdrop-backup',
      'version': 1,
      'started_at': (startedAt ?? DateTime.now()).toUtc().toIso8601String(),
    };
    // Each Fog also as plain Markdown, readable without Fogdrop.
    final markdown = <ArchiveFile>[];
    var imageBytes = 0;
    var pageBytes = 0;

    Future<void> addImage(
      Map<String, dynamic> image,
      Uri uri,
      String name, {
      String? expectedHash,
      String? expectedMime,
    }) async {
      final (bytes, type) = await _get(uri, 4 * 1024 * 1024);
      final extension = switch (type) {
        'image/jpeg' => 'jpg',
        'image/png' => 'png',
        _ => throw const FormatException('Invalid attachment type'),
      };
      if (bytes.isEmpty || (expectedMime != null && expectedMime != type)) {
        throw const FormatException('Invalid attachment');
      }
      final digest = sha256.convert(bytes).toString();
      if (expectedHash != null && expectedHash != digest) {
        throw const FormatException('Attachment digest mismatch');
      }
      imageBytes += bytes.length;
      if (imageBytes + pageBytes > _budget) throw const BackupTooLarge();
      final path = '$name.$extension';
      archive.add(ArchiveFile.noCompress(path, bytes.length, bytes));
      image.addAll({'file': path, 'mime': type, 'sha256': digest, 'bytes': bytes.length});
    }

    for (final section in _sections) {
      final records = <Map<String, dynamic>>[];
      final cursors = <String>{};
      String? after;
      do {
        final uri = _origin.resolveUri(Uri(
          path: '$_prefix$section',
          queryParameters: after == null ? null : {'after': after},
        ));
        final (bytes, type) = await _get(uri, 2 * 1024 * 1024);
        if (type != 'application/json') throw const FormatException('Invalid page');
        pageBytes += bytes.length;
        if (imageBytes + pageBytes > _budget) throw const BackupTooLarge();
        final response = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
        final items = response['items'] as List<dynamic>;
        after = response['next'] as String?;
        if (!response.containsKey('next') || items.length > 16 ||
            (after != null && (after.isEmpty || !cursors.add(after) || items.length != 16))) {
          throw const FormatException('Invalid export cursor');
        }
        for (final row in items.cast<Map<String, dynamic>>()) {
          if (section == 'fogs') {
            final fogId = _validatedId(row['id'], _fogId);
            final images = row['images'] as List<dynamic>;
            if (images.length > 4) throw const FormatException('Too many images');
            for (final image in images.cast<Map<String, dynamic>>()) {
              final id = _validatedId(image['id'], _hashId);
              await addImage(
                image, _origin.resolve('/api/v1/fogs/$fogId/images/$id'),
                'images/fog/$fogId/$id',
                expectedHash: id, expectedMime: image['mime'] as String,
              );
            }
          } else if (section == 'mastodon_archive' && row['post'] != null) {
            final post = row['post'] as Map<String, dynamic>;
            final account = _validatedId(row['account_id'], _numericId);
            final postId = _validatedId(row['post_id'], _numericId);
            final origin = row['origin'] as String;
            final images = post['image_refs'] as List<dynamic>;
            if (images.length > 4) throw const FormatException('Too many images');
            final index = records.length;
            for (final image in images.cast<Map<String, dynamic>>()) {
              final id = _validatedId(image['id'], _numericId);
              await addImage(image, _origin.resolveUri(Uri(
                path: '$_prefix' 'mastodon-image',
                queryParameters: {'origin': origin, 'account': account, 'post': postId, 'image': id},
              )), 'images/mastodon/$index/$id');
            }
          }
          if (section == 'fogs') markdown.add(_markdownFile(row));
          records.add(row);
        }
      } while (after != null);
      manifest[section] = records;
    }
    final manifestBytes = utf8.encode(jsonEncode(manifest));
    if (manifestBytes.length + imageBytes > _budget) throw const BackupTooLarge();
    archive.add(ArchiveFile.bytes('backup.json', manifestBytes));
    markdown.forEach(archive.add);
    return Uint8List.fromList(ZipEncoder().encode(archive));
  }

  static ArchiveFile _markdownFile(Map<String, dynamic> row) {
    final id = _validatedId(row['id'], _fogId);
    final created = row['created_at_ms'];
    final date = created is int
        ? DateTime.fromMillisecondsSinceEpoch(created, isUtc: true)
              .toIso8601String()
              .split('T')
              .first
        : 'undated';
    final body = row['body'];
    final text = body is String
        ? StoredBody.text(StoredBody.fromServer(body))
        : '';
    final bytes = utf8.encode(text.endsWith('\n') || text.isEmpty ? text : '$text\n');
    return ArchiveFile.bytes('markdown/fogs/$date-$id.md', bytes);
  }

  static String _validatedId(Object? value, RegExp expression) {
    if (value is! String || !expression.hasMatch(value)) {
      throw const FormatException('Invalid backup identifier');
    }
    return value;
  }

  Future<(Uint8List, String)> _get(Uri url, int maxBytes) async {
    if (url.origin != _origin.origin) throw const FormatException('Invalid origin');
    final request = http.Request('GET', url)
      ..followRedirects = false
      ..headers['X-Fogdrop-Export'] = '1';
    final response = await _client.send(request).timeout(const Duration(seconds: 20));
    if (response.statusCode != 200 ||
        (response.contentLength ?? 0) > maxBytes) {
      await response.stream.listen(null).cancel();
      throw const FormatException('Could not read backup');
    }
    final output = BytesBuilder(copy: false);
    await for (final chunk in response.stream.timeout(const Duration(seconds: 20))) {
      if (output.length + chunk.length > maxBytes) throw const BackupTooLarge();
      output.add(chunk);
    }
    final headers = response.headers.map(
      (name, value) => MapEntry(name.toLowerCase(), value),
    );
    final mime = (headers['content-type'] ?? '').split(';').first;
    return (output.takeBytes(), mime.trim().toLowerCase());
  }
}
