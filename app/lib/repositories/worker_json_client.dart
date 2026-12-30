import 'dart:convert';

import 'package:http/http.dart' as http;

import 'fog_api_exception.dart';

/// Same-origin JSON transport for the hosted Fogdrop API. The hosting origin
/// authenticates requests; there is no bearer credential in the app.
class WorkerJsonClient {
  WorkerJsonClient(this._collection, {http.Client? client, Uri? origin})
    : _client = client ?? http.Client(),
      _origin = origin ?? Uri.base;

  final String _collection;
  final http.Client _client;
  final Uri _origin;

  void close() => _client.close();

  Future<Map<String, dynamic>> send(
    String method, {
    String? id,
    String? endpoint,
    Map<String, String> query = const {},
    Map<String, dynamic>? payload,
    int? revision,
    Duration timeout = const Duration(seconds: 12),
  }) async {
    final uri = _origin.resolve(
      endpoint ?? (id == null ? _collection : '$_collection/$id'),
    );
    final request = http.Request(
      method,
      query.isEmpty ? uri : uri.replace(queryParameters: query),
    )..headers['Accept'] = 'application/json';
    if (revision != null) request.headers['If-Match'] = '"$revision"';
    if (payload != null) {
      request.headers['Content-Type'] = 'application/json; charset=utf-8';
      request.bodyBytes = utf8.encode(jsonEncode(payload));
    }
    final http.Response response;
    try {
      response = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(timeout);
    } on Exception {
      throw FogApiException(0, 'network_error');
    }
    if (response.statusCode == 204) return {};
    final successful = response.statusCode >= 200 && response.statusCode < 300;
    try {
      final value = jsonDecode(utf8.decode(response.bodyBytes));
      if (value is Map<String, dynamic>) {
        if (successful) return value;
        final error = value['error'];
        throw FogApiException(
          response.statusCode,
          error is Map ? error['code']?.toString() ?? '' : '',
        );
      }
    } on FormatException {
      // An authentication redirect or gateway error can return HTML instead.
    }
    throw FogApiException(
      successful &&
              response.headers['content-type']?.contains('text/html') == true
          ? 401
          : successful
          ? 502
          : response.statusCode,
      'unexpected_response',
    );
  }
}
