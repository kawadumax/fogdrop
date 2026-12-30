import 'dart:math';

import 'package:http/http.dart' as http;

import '../editor/stored_body.dart';
import 'package:fogdrop/models/drop_data.dart';
import 'fog_api_exception.dart';
import 'worker_json_client.dart';

class DropSnapshot {
  DropSnapshot.fromJson(Map<String, dynamic> row)
    : drop = DropData(
        id: row['id'] as String,
        title: row['title'] as String?,
        content: StoredBody.fromServer(row['body'] as String),
        tags: (row['tags'] as List).cast<String>(),
        isBookmarked: row['is_bookmarked'] as bool,
        createdAt: row['created_at_ms'] as int,
        updatedAt: row['updated_at_ms'] as int,
        nameKey: row['name_key'] as String?,
        aliases: (row['aliases'] as List?)?.cast<String>(),
        aliasKeys: (row['alias_keys'] as List?)?.cast<String>(),
      ),
      revision = row['revision'] as int,
      dailyDate = row['daily_date'] as String?;

  final DropData drop;
  final int revision;
  final String? dailyDate;
}

class DropWrite {
  const DropWrite({
    this.title,
    required this.content,
    required this.tags,
    this.isBookmarked = false,
    this.aliases,
  });

  final String? title;
  final String content;
  final List<String> tags;
  final bool isBookmarked;

  /// The Drop's other names (#181). Left null, an edit keeps the stored
  /// ones.
  final List<String>? aliases;

  Map<String, dynamic> toJson() => {
    'title': title,
    'body': StoredBody.forServer(content),
    'tags': tags,
    'is_bookmarked': isBookmarked,
    'aliases': ?aliases,
  };
}

class D1DropRepository {
  D1DropRepository({http.Client? client, Uri? origin})
    : _api = WorkerJsonClient('/api/v1/drops', client: client, origin: origin);

  final WorkerJsonClient _api;
  final _random = Random.secure();
  final _pendingCreates = <(String?, String, String), String>{};

  void dispose() => _api.close();

  Future<List<DropSnapshot>> list() async {
    final rows = <DropSnapshot>[];
    final cursors = <String>{};
    String? cursor;
    do {
      final data = await _api.send(
        'GET',
        query: {'limit': '100', 'cursor': ?cursor},
      );
      rows.addAll(
        (data['items'] as List).map(
          (row) => DropSnapshot.fromJson(row as Map<String, dynamic>),
        ),
      );
      cursor = data['next_cursor'] as String?;
      if (cursor != null && (!cursors.add(cursor) || cursors.length > 100)) {
        throw FogApiException(502, 'invalid_cursor');
      }
    } while (cursor != null);
    return rows;
  }

  Future<DropSnapshot> openDailyNote(String localDate) async =>
      DropSnapshot.fromJson(
        await _api.send(
          'POST',
          id: 'daily',
          payload: {'local_date': localDate},
        ),
      );

  Future<DropSnapshot?> get(String id) async {
    try {
      return DropSnapshot.fromJson(await _api.send('GET', id: id));
    } on FogApiException catch (error) {
      if (error.status == 404) return null;
      rethrow;
    }
  }

  String _newId() {
    final bytes = List.generate(16, (_) => _random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 0x40;
    bytes[8] = (bytes[8] & 63) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  Future<DropSnapshot> create(DropWrite draft) async {
    final key = (draft.title, draft.content, draft.tags.join('\u0000'));
    if (_pendingCreates.length >= 32 && !_pendingCreates.containsKey(key)) {
      throw FogApiException(0, 'too_many_pending_creates');
    }
    final id = _pendingCreates.putIfAbsent(key, _newId);
    try {
      final saved = DropSnapshot.fromJson(
        await _api.send('POST', payload: {'id': id, 'content': draft.toJson()}),
      );
      _pendingCreates.remove(key);
      return saved;
    } on FogApiException catch (error) {
      if (!error.retryable) _pendingCreates.remove(key);
      rethrow;
    }
  }

  Future<DropSnapshot> edit(
    String id,
    int revision,
    DropWrite draft, {
    int? createdAt,
  }) async => DropSnapshot.fromJson(
    await _api.send(
      'PATCH',
      id: id,
      revision: revision,
      payload: {'content': draft.toJson(), 'created_at_ms': ?createdAt},
    ),
  );

  Future<void> remove(String id, int revision) async {
    await _api.send('DELETE', id: id, revision: revision);
  }
}
