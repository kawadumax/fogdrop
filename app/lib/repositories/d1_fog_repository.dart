import 'dart:convert';

import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:crypto/crypto.dart';

import '../editor/fog_references.dart';
import '../editor/stored_body.dart';
import 'package:fogdrop/models/timeline_item.dart';
import 'fog_api_exception.dart';
import 'fog_repository.dart';
import 'worker_json_client.dart';

/// The deployed Fog HTTP API; the Worker owns D1 and authentication.
/// Browser calls stay on the current origin and never carry a compiled-in token.
class D1FogRepository implements FogRepository<String> {
  D1FogRepository({http.Client? client, Uri? origin})
    : _api = WorkerJsonClient('/api/v1/fogs', client: client, origin: origin);

  final WorkerJsonClient _api;
  static const _imagesEndpoint = '/api/v1/fogs/with-images';
  static const _referencesEndpoint = '/api/v1/fogs/refs';
  final _pendingCreates = <String, String>{};
  final _random = Random.secure();

  @override
  void dispose() => _api.close();

  FogTimelineEntry _entry(Map<String, dynamic> value, {bool readOnly = false}) {
    final content = StoredBody.fromServer(value['body'] as String);
    final fogId = value['id'] as String;
    final ids = <String>[
      for (final data in (value['images'] as List<dynamic>?) ?? const [])
        if (data is Map &&
            data['id'] is String &&
            RegExp(r'^[a-f0-9]{64}$').hasMatch(data['id'] as String))
          '/api/v1/fogs/$fogId/images/${data['id']}',
    ];
    return FogTimelineEntry(
      TimelineItem(
        itemType: 'fog',
        fogId: fogId,
        fogContent: content,
        fogTags: FogReferences.values(
          StoredBody.text(content),
          FogReferenceKind.tag,
        ).toList(),
        fogImageAttachmentIds: ids,
        createdAt: value['created_at_ms'] as int,
      ),
      revision: readOnly ? null : value['revision'] as int,
    );
  }

  @override
  Future<FogPage<String>> readPage({String? after, int? limit}) async {
    return _readPage({
      if (after != null) 'cursor': after,
      if (limit != null) 'limit': limit.clamp(1, 100).toString(),
    });
  }

  Future<FogPage<String>> readDailyPage({
    required int from,
    required int before,
    String? after,
  }) => _readPage({
    'created_from_ms': from.toString(),
    'created_before_ms': before.toString(),
    if (after != null) 'cursor': after,
  });

  Future<FogPage<String>> _readPage(
    Map<String, String> query, {
    String? endpoint,
  }) async {
    final page = await _api.send('GET', endpoint: endpoint, query: query);
    final readOnly = (page['read_only_ids'] as List<dynamic>? ?? const [])
        .whereType<String>()
        .toSet();
    return FogPage(
      (page['items'] as List)
          .cast<Map<String, dynamic>>()
          .map((item) => _entry(item, readOnly: readOnly.contains(item['id'])))
          .toList(),
      page['next_cursor'] as String?,
    );
  }

  String _newId() {
    final bytes = List.generate(16, (_) => _random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 0x40;
    bytes[8] = (bytes[8] & 63) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  @override
  Future<FogTimelineEntry> create(FogWrite draft) async {
    assert(draft.imageAttachmentIds.isEmpty);
    final body = StoredBody.forServer(draft.content);
    final images = draft.newImages;
    final requestKey = images.isEmpty
        ? body
        : '$body\u0000${images.map((bytes) => sha256.convert(bytes)).join(',')}';
    // A retry with the same content keeps its ID after an uncertain result.
    // This cache is in memory only.
    if (_pendingCreates.length >= 32 &&
        !_pendingCreates.containsKey(requestKey)) {
      throw FogApiException(0, 'too_many_pending_creates');
    }
    final id = _pendingCreates.putIfAbsent(requestKey, _newId);
    try {
      final row = _entry(
        await _api.send(
          'POST',
          endpoint: images.isEmpty ? null : _imagesEndpoint,
          timeout: Duration(seconds: images.isEmpty ? 12 : 90),
          payload: {
            'id': id,
            'body': body,
            'refs': FogReferences.names(StoredBody.text(draft.content)),
            if (images.isNotEmpty) 'images': images.map(base64Encode).toList(),
          },
        ),
      );
      _pendingCreates.remove(requestKey);
      return row;
    } on FogApiException catch (e) {
      if (!e.retryable) _pendingCreates.remove(requestKey);
      rethrow;
    }
  }

  @override
  Future<FogTimelineEntry> update(
    String id,
    FogWrite draft, {
    int? expectedRevision,
  }) async {
    if (expectedRevision == null) throw FogApiException(404, 'not_found');
    return _entry(
      await _api.send(
        'PATCH',
        id: id,
        revision: expectedRevision,
        payload: {
          'body': StoredBody.forServer(draft.content),
          'refs': FogReferences.names(StoredBody.text(draft.content)),
        },
      ),
    );
  }

  /// Fogs whose current text refers to [name] with `#name` or `[[name]]`,
  /// newest first, from the Worker's reference index (#181). Unlike the
  /// timeline, this reaches Fogs the app has not loaded.
  Future<FogPage<String>> readReferencing(String name, {String? after}) =>
      _readPage({
        'name': name,
        'limit': '100',
        if (after != null) 'cursor': after,
      }, endpoint: _referencesEndpoint);

  /// Fogs whose names the Worker does not have for their current text:
  /// written before the index, by an older app, or by a posting tool.
  Future<List<FogTimelineEntry>> readUnindexed({int limit = 50}) async =>
      (await _readPage({
        'limit': '$limit',
      }, endpoint: '$_referencesEndpoint/pending')).entries;

  /// Sends the names [entry]'s text refers to, for its revision.
  Future<void> sendReferences(FogTimelineEntry entry) async {
    final id = entry.item.fogId;
    final revision = entry.revision;
    if (id == null || revision == null) return;
    await _api.send(
      'PUT',
      endpoint: '/api/v1/fogs/$id/refs',
      revision: revision,
      payload: {
        'refs': FogReferences.names(
          StoredBody.text(entry.item.fogContent ?? ''),
        ),
      },
    );
  }

  @override
  Future<void> delete(String id, {int? expectedRevision}) async {
    if (expectedRevision == null) throw FogApiException(404, 'not_found');
    await _api.send('DELETE', id: id, revision: expectedRevision);
  }
}
