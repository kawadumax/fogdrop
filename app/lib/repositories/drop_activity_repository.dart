import 'package:http/http.dart' as http;

import 'worker_json_client.dart';

typedef DropActivityPage = ({List<DropActivityEntry> entries, String? next});

class DropActivityEntry {
  DropActivityEntry.fromJson(Map<String, dynamic> json)
    : id = json['event_id'] as String,
      dropId = json['drop_id'] as String,
      created = json['kind'] as String == 'created',
      occurredAt = DateTime.fromMillisecondsSinceEpoch(
        json['occurred_at_ms'] as int,
      ),
      title = json['title'] as String?,
      dailyDate = json['daily_date'] as String?;

  final String id;
  final String dropId;
  final bool created;
  final DateTime occurredAt;
  final String? title;
  final String? dailyDate;
}

class DropActivityRepository {
  DropActivityRepository({Uri? origin, http.Client? client})
    : _api = WorkerJsonClient(
        '/api/v1/drop-activity',
        origin: origin,
        client: client,
      );

  final WorkerJsonClient _api;

  Future<bool> enabled() async =>
      (await _api.send('GET', id: 'settings'))['enabled'] as bool;

  Future<void> configure(bool enabled) async {
    await _api.send('PUT', id: 'settings', payload: {'enabled': enabled});
  }

  Future<DropActivityPage> list({String? cursor}) async {
    final result = await _api.send(
      'GET',
      id: 'entries',
      query: {if (cursor != null) 'cursor': cursor},
    );
    return (
      entries: (result['items'] as List)
          .map(
            (item) => DropActivityEntry.fromJson(item as Map<String, dynamic>),
          )
          .toList(growable: false),
      next: result['next_cursor'] as String?,
    );
  }

  void dispose() => _api.close();
}
