import 'package:http/http.dart' as http;

import 'worker_json_client.dart';

class WeatherRegion {
  const WeatherRegion(this.id, this.ja, this.en);
  factory WeatherRegion.fromJson(Map<String, dynamic> json) => WeatherRegion(
    json['id'] as String,
    json['ja'] as String,
    json['en'] as String,
  );
  final String id;
  final String ja;
  final String en;
  String label(String language) => language == 'ja' ? ja : en;
}

class WeatherSettings {
  const WeatherSettings(this.enabled, this.region, this.regions);
  final bool enabled;
  final String? region;
  final List<WeatherRegion> regions;
}

class WeatherEntry {
  const WeatherEntry({
    required this.day,
    required this.region,
    required this.code,
    required this.high,
    required this.low,
    required this.estimate,
  });

  factory WeatherEntry.fromJson(Map<String, dynamic> json) {
    final payload = json['payload'] as Map<String, dynamic>;
    return WeatherEntry(
      day: DateTime.parse(json['day'] as String),
      region: WeatherRegion.fromJson(json['region'] as Map<String, dynamic>),
      code: payload['weather_code'] as int,
      high: (payload['high_c'] as num).toDouble(),
      low: (payload['low_c'] as num).toDouble(),
      estimate: payload['estimate'] as bool,
    );
  }

  final DateTime day; // The source's calendar day, not an instant.
  final WeatherRegion region;
  final int code;
  final double high;
  final double low;
  final bool estimate;
}

/// Private same-origin API. No location is inferred on the client.
class WeatherRepository {
  WeatherRepository({http.Client? client, Uri? origin})
    : _api = WorkerJsonClient(
        '/api/v1/weather',
        client: client,
        origin: origin,
      );

  final WorkerJsonClient _api;
  void dispose() => _api.close();

  Future<WeatherSettings> settings() async {
    final json = await _api.send('GET', id: 'settings');
    return WeatherSettings(
      json['enabled'] as bool,
      json['region'] as String?,
      (json['regions'] as List)
          .map((r) => WeatherRegion.fromJson(r as Map<String, dynamic>))
          .toList(growable: false),
    );
  }

  Future<void> configure({
    required String? region,
    required bool enabled,
  }) async {
    await _api.send(
      'PUT',
      id: 'settings',
      payload: {'enabled': enabled, 'region': region},
    );
  }

  Future<WeatherEntry?> readOrFetchDay(String day) async {
    final json = await _api.send('POST', id: 'refresh', payload: {'day': day});
    final item = json['item'];
    if (item is! Map<String, dynamic> || item['payload_version'] != 1) {
      return null;
    }
    return WeatherEntry.fromJson(item);
  }

  Future<List<WeatherEntry>> readMonth(String month) async {
    final json = await _api.send('GET', id: 'entries', query: {'month': month});
    return (json['items'] as List)
        .cast<Map<String, dynamic>>()
        .where((entry) => entry['payload_version'] == 1)
        .map(WeatherEntry.fromJson)
        .toList(growable: false);
  }
}
