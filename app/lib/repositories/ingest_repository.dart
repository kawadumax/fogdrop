import 'package:http/http.dart' as http;

import 'worker_json_client.dart';

/// A posting source (`ingest:<slug>`) that outside tools write into.
class IngestSource {
  IngestSource.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      label = json['label'] as String,
      enabled = json['enabled'] as bool? ?? false;

  final String id;
  final String label;
  final bool enabled;

  /// The part after `ingest:`, used in the source switch's address.
  String get slug => id.startsWith('ingest:') ? id.substring(7) : id;
}

class IngestToken {
  IngestToken.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      label = json['label'] as String,
      source = IngestSource.fromJson(json['source'] as Map<String, dynamic>),
      createdAt = DateTime.fromMillisecondsSinceEpoch(
        json['created_at_ms'] as int,
      ),
      lastUsedAt = switch (json['last_used_at_ms']) {
        final int ms => DateTime.fromMillisecondsSinceEpoch(ms),
        _ => null,
      };

  final String id;
  final String label;
  final IngestSource source;
  final DateTime createdAt;
  final DateTime? lastUsedAt;
}

typedef IngestOverview = ({
  List<IngestToken> tokens,
  List<IngestSource> sources,
});

/// A newly issued token. [secret] is returned only once by the server.
typedef IssuedIngestToken = ({String id, String secret, IngestSource source});

class IngestRepository {
  IngestRepository({
    Uri? origin,
    http.Client? client,
  }) : origin = origin ?? Uri.base,
       _api = WorkerJsonClient(
         '/api/v1/ingest-tokens',
         origin: origin,
         client: client,
       );

  /// The server that issues tokens and receives posts.
  final Uri origin;
  final WorkerJsonClient _api;

  /// Where outside tools send their posts.
  Uri get postUrl => origin.replace(path: '/api/v1/ingest/fogs', query: null);

  Future<IngestOverview> overview() async {
    final result = await _api.send('GET');
    return (
      tokens: (result['tokens'] as List? ?? const [])
          .map((item) => IngestToken.fromJson(item as Map<String, dynamic>))
          .toList(growable: false),
      sources: (result['sources'] as List? ?? const [])
          .map((item) => IngestSource.fromJson(item as Map<String, dynamic>))
          .toList(growable: false),
    );
  }

  Future<IssuedIngestToken> issue({
    required String label,
    required String source,
    String? sourceLabel,
  }) async {
    final result = await _api.send(
      'POST',
      payload: {
        'label': label,
        'source': source,
        if (sourceLabel != null && sourceLabel.trim().isNotEmpty)
          'source_label': sourceLabel.trim(),
      },
    );
    return (
      id: result['id'] as String,
      secret: result['token'] as String,
      source: IngestSource.fromJson(result['source'] as Map<String, dynamic>),
    );
  }

  Future<void> revoke(String id) async {
    await _api.send('DELETE', id: id);
  }

  Future<IngestSource> setSourceEnabled(String slug, bool enabled) async =>
      IngestSource.fromJson(
        await _api.send(
          'PATCH',
          endpoint: '/api/v1/ingest-sources/$slug',
          payload: {'enabled': enabled},
        ),
      );

  void dispose() => _api.close();
}

/// Same rule as the server: a lowercase letter or digit, then up to 31
/// lowercase letters, digits or hyphens.
bool validIngestSlug(String value) =>
    RegExp(r'^[a-z0-9][a-z0-9-]{0,31}$').hasMatch(value);
