import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/repositories/device_fog_http_client.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  final origin = Uri.parse('https://native.example.org');
  final fogs = origin.resolve('/api/v1/fogs');
  final token = List.filled(43, 'a').join();

  test('authorizes list and create without following redirects', () async {
    final calls = <String>[];
    final client = DeviceFogHttpClient(
      origin: origin,
      readToken: () async => token,
      transport: MockClient((request) async {
        calls.add(request.method);
        expect(request.headers['Authorization'], 'Bearer $token');
        expect(request.headers['Cookie'], isNull);
        expect(request.followRedirects, isFalse);
        return http.Response(
          '',
          307,
          headers: {'location': 'https://else.org'},
        );
      }),
    );
    addTearDown(client.close);
    expect(
      (await client.get(
        fogs.replace(queryParameters: {'cursor': '1'}),
      )).statusCode,
      307,
    );
    expect(
      (await client.post(fogs, headers: {'Cookie': 'unused=test'})).statusCode,
      307,
    );
    expect(calls, ['GET', 'POST']);
  });

  test('rejects other destinations before reading token', () async {
    final client = DeviceFogHttpClient(
      origin: origin,
      readToken: () async => fail('token should not be read'),
      transport: MockClient((_) async => fail('request should not be sent')),
    );
    addTearDown(client.close);
    for (final url in [
      Uri.parse('http://native.example.org/api/v1/fogs'),
      Uri.parse('https://native.example.org:8443/api/v1/fogs'),
      Uri.parse('https://else.org/api/v1/fogs'),
      Uri.parse('https://native.example.org.else.org/api/v1/fogs'),
      Uri.parse('https://user@native.example.org/api/v1/fogs'),
      Uri.parse('https://native.example.org/api/v1/fogs#x'),
    ]) {
      await expectLater(
        client.get(url),
        throwsA(isA<http.ClientException>()),
        reason: '$url',
      );
    }
  });

  test('sends any /api/v1 path with the shared marker', () async {
    final calls = <String>[];
    final client = DeviceFogHttpClient(
      origin: origin,
      readToken: () async => token,
      transport: MockClient((request) async {
        calls.add('${request.method} ${request.url}');
        expect(request.headers['Authorization'], 'Bearer $token');
        expect(request.headers['X-Fogdrop-Device-Api'], 'shared-v1');
        expect(request.body, request.method == 'POST' ? '{"a":1}' : '');
        return http.Response('{}', 404);
      }),
    );
    addTearDown(client.close);
    final tokens = origin.resolve('/api/v1/ingest-tokens');
    await client.get(
      tokens.replace(query: 'all=1'),
      headers: {'X-Fogdrop-Device-Api': 'forged'},
    );
    await client.post(tokens, body: '{"a":1}');
    await client.delete(origin.resolve('/api/v1/some-future-api/1'));
    expect(calls, [
      'GET https://native.example.org/api/v1/ingest-tokens?all=1',
      'POST https://native.example.org/api/v1/ingest-tokens',
      'DELETE https://native.example.org/api/v1/some-future-api/1',
    ]);
  });

  test('refuses paths outside the API before reading the token', () async {
    final client = DeviceFogHttpClient(
      origin: origin,
      readToken: () async => fail('token should not be read'),
      transport: MockClient((_) async => fail('request should not be sent')),
    );
    addTearDown(client.close);
    for (final path in ['/device/api/v1/fogs', '/login', '/api/v1']) {
      await expectLater(
        client.get(origin.resolve(path)),
        throwsA(isA<http.ClientException>()),
        reason: path,
      );
    }
    await expectLater(
      client.send(http.MultipartRequest('POST', fogs)),
      throwsA(isA<http.ClientException>()),
    );
  });

  test('uses the current token and refuses disconnected requests', () async {
    String? current = token;
    var sent = 0;
    final client = DeviceFogHttpClient(
      origin: origin,
      readToken: () async => current,
      transport: MockClient((request) async {
        sent++;
        expect(request.headers['Authorization'], 'Bearer $current');
        return http.Response('{}', 200);
      }),
    );
    addTearDown(client.close);
    await client.get(fogs);
    current = List.filled(43, 'b').join();
    await client.get(fogs);
    current = null;
    await expectLater(client.get(fogs), throwsA(isA<http.ClientException>()));
    expect(sent, 2);
  });

  test('runs invalidation only on an authentication rejection', () async {
    var invalidations = 0;
    var status = 503;
    final client = DeviceFogHttpClient(
      origin: origin,
      readToken: () async => token,
      transport: MockClient((_) async => http.Response('{}', status)),
      onUnauthorized: () async {
        invalidations++;
      },
    );
    addTearDown(client.close);
    expect((await client.get(fogs)).statusCode, 503);
    expect(invalidations, 0);
    status = 401;
    expect((await client.get(fogs)).statusCode, 401);
    expect(invalidations, 1);
  });

  test('rejects a non-HTTPS or non-origin endpoint', () {
    for (final value in [
      'http://native.example.org',
      'https://user@native.example.org',
      'https://native.example.org/api',
      'https://native.example.org?x=y',
    ]) {
      expect(
        () => DeviceFogHttpClient(
          origin: Uri.parse(value),
          readToken: () async => token,
          transport: MockClient(
            (_) async => fail('request should not be sent'),
          ),
        ),
        throwsArgumentError,
      );
    }
  });

  test('passes the server\'s token expiry on, but not after a 401', () async {
    final seen = <(String, int)>[];
    var status = 200;
    final client = DeviceFogHttpClient(
      origin: origin,
      readToken: () async => token,
      onTokenExpiry: (t, e) async => seen.add((t, e)),
      onUnauthorized: () async {},
      transport: MockClient(
        (_) async => http.Response(
          '{}',
          status,
          headers: {DeviceFogHttpClient.expiresHeader: '5000'},
        ),
      ),
    );
    addTearDown(client.close);
    await client.get(fogs);
    expect(seen, [(token, 5000)]);
    status = 401;
    await client.get(fogs);
    expect(seen, hasLength(1));
  });

  test('a failing expiry update does not fail the request', () async {
    final client = DeviceFogHttpClient(
      origin: origin,
      readToken: () async => token,
      onTokenExpiry: (_, _) async => throw StateError('vault'),
      transport: MockClient(
        (_) async => http.Response(
          '{}',
          200,
          headers: {DeviceFogHttpClient.expiresHeader: '5000'},
        ),
      ),
    );
    addTearDown(client.close);
    expect((await client.get(fogs)).statusCode, 200);
  });
}
