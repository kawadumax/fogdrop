import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'backup_import.dart';

/// What an import wrote, and what it could not.
class ImportResult {
  int written = 0;
  int kept = 0;

  /// Items that changed on the server while the import ran, or whose name
  /// another Drop took. Importing the same ZIP again picks them up.
  int stale = 0;
}

/// Sends a backup import to the Worker (`/api/v1/import/...`, #19).
class BackupImportRepository {
  BackupImportRepository(this._origin, {http.Client? client})
    : _client = client ?? http.Client();

  final Uri _origin;
  final http.Client _client;
  static const _chunk = 100;
  static const _batch = 32;
  static const _headers = {
    'X-Fogdrop-Import': '1',
    'Content-Type': 'application/json',
  };

  void dispose() => _client.close();

  /// How the server holds what [archive] contains.
  Future<ServerState> check(BackupArchive archive) async {
    final state = ServerState();
    final fogIds = archive.section('fogs').map((row) => row['id'] as String);
    final dropIds = archive.section('drops').map((row) => row['id'] as String);
    final names = <String>{conflictTag, restoredTag};
    for (final row in archive.section('drops')) {
      final title = row['title'];
      if (title is String) names.add(title);
      names.addAll((row['aliases'] as List? ?? const []).cast<String>());
    }
    Future<void> ask(String key, Iterable<Object> values) async {
      final list = values.toList();
      for (var start = 0; start < list.length; start += _chunk) {
        final part = list.sublist(
          start,
          (start + _chunk).clamp(0, list.length),
        );
        final data = await _post('check', {key: part});
        for (final row in (data['fogs'] as List).cast<Map<String, dynamic>>()) {
          state.fogs[row['id'] as String] = ServerItem(row);
        }
        for (final row
            in (data['drops'] as List).cast<Map<String, dynamic>>()) {
          state.drops[row['id'] as String] = ServerItem(row);
        }
        for (final row
            in (data['names'] as List).cast<Map<String, dynamic>>()) {
          state.names[row['key'] as String] = row['drop_id'] as String?;
        }
        for (final row
            in (data['mastodon'] as List? ?? const [])
                .cast<Map<String, dynamic>>()) {
          state.mastodon.add(
            mastodonKey(row['origin'], row['account_id'], row['post_id']),
          );
        }
      }
    }

    await ask('fogs', fogIds);
    await ask('drops', dropIds);
    await ask('names', names);
    await ask('mastodon', [
      for (final row in archive.section('mastodon_archive'))
        {
          'origin': row['origin'],
          'account_id': row['account_id'],
          'post_id': row['post_id'],
        },
    ]);
    // Drops that share a name with a ZIP Drop: their state decides a match.
    final owners = state.names.values
        .whereType<String>()
        .where((id) => !state.drops.containsKey(id))
        .toSet();
    await ask('drops', owners);
    return state;
  }

  /// Uploads the images [plan] needs, then sends its writes in batches.
  /// [progress] gets the share done, from 0 to 1.
  Future<ImportResult> run(
    BackupArchive archive,
    ImportPlan plan, {
    void Function(double)? progress,
  }) async {
    final steps =
        plan.images.length + plan.mastodonImages.length + plan.ops.length;
    var done = 0;
    void step(int count) {
      done += count;
      if (steps > 0) progress?.call(done / steps);
    }

    for (final upload in plan.images) {
      final Uint8List bytes;
      if (upload.zipFogId != null) {
        bytes = archive.fogImage(upload.zipFogId!, upload.image);
      } else {
        bytes = await _serverImage(
          upload.serverFogId!,
          upload.image['id'] as String,
        );
      }
      final response = await _client.put(
        _origin.resolve(
          '/api/v1/import/images/fog/${upload.fogId}/${upload.image['id']}',
        ),
        headers: {
          'X-Fogdrop-Import': '1',
          'Content-Type': upload.image['mime'] as String,
        },
        body: bytes,
      );
      if (response.statusCode != 204) {
        throw BackupImportException('image_${response.statusCode}');
      }
      step(1);
    }

    for (final upload in plan.mastodonImages) {
      final response = await _client.put(
        _origin.resolveUri(
          Uri(
            path:
                '/api/v1/import/images/mastodon/${upload.account}/'
                '${upload.post}/${upload.image['id']}/${upload.nonce}',
            queryParameters: {'origin': upload.origin},
          ),
        ),
        headers: {
          'X-Fogdrop-Import': '1',
          'Content-Type': upload.image['mime'] as String,
        },
        body: archive.mastodonImage(upload.index, upload.image),
      );
      if (response.statusCode != 204) {
        throw BackupImportException('image_${response.statusCode}');
      }
      step(1);
    }

    final result = ImportResult();
    for (var start = 0; start < plan.ops.length; start += _batch) {
      final end = (start + _batch).clamp(0, plan.ops.length);
      final data = await _post('apply', {'ops': plan.ops.sublist(start, end)});
      final results = (data['results'] as List).cast<Map<String, dynamic>>();
      for (var index = 0; index < results.length; index++) {
        switch (results[index]['result']) {
          case 'written':
            result.written++;
          case 'kept':
            result.kept++;
          // A conflict copy already made by an earlier run.
          case 'stale' when plan.copies.contains(start + index):
            result.kept++;
          default:
            result.stale++;
        }
      }
      step(end - start);
    }
    return result;
  }

  Future<Uint8List> _serverImage(String fog, String id) async {
    final response = await _client.get(
      _origin.resolve('/api/v1/fogs/$fog/images/$id'),
    );
    if (response.statusCode != 200) {
      throw BackupImportException('server_image_${response.statusCode}');
    }
    return response.bodyBytes;
  }

  Future<Map<String, dynamic>> _post(String path, Object payload) async {
    final response = await _client.post(
      _origin.resolve('/api/v1/import/$path'),
      headers: _headers,
      body: jsonEncode(payload),
    );
    if (response.statusCode != 200) {
      throw BackupImportException('${path}_${response.statusCode}');
    }
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }
}
