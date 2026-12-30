import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/deployment/server_origin.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('parseServerOrigin', () {
    test('accepts an HTTPS origin, with or without the scheme', () {
      expect(
        parseServerOrigin('https://fogdrop.example.com'),
        Uri.parse('https://fogdrop.example.com'),
      );
      expect(
        parseServerOrigin('  fogdrop.example.com/ '),
        Uri.parse('https://fogdrop.example.com'),
      );
      expect(
        parseServerOrigin('https://Fogdrop.Example.com:8443'),
        Uri.parse('https://fogdrop.example.com:8443'),
      );
    });

    test('accepts HTTP only on this machine', () {
      expect(
        parseServerOrigin('http://localhost:8787'),
        Uri.parse('http://localhost:8787'),
      );
      expect(
        parseServerOrigin('http://127.0.0.1:8787'),
        Uri.parse('http://127.0.0.1:8787'),
      );
      expect(parseServerOrigin('http://fogdrop.example.com'), isNull);
      expect(parseServerOrigin('http://192.168.1.2:8787'), isNull);
    });

    test('rejects anything but a bare origin', () {
      for (final input in [
        '',
        '   ',
        'ftp://fogdrop.example.com',
        'https://',
        'https://fogdrop.example.com/app',
        'https://fogdrop.example.com/?a=1',
        'https://fogdrop.example.com/#top',
        'https://user:pass@fogdrop.example.com',
        'https://fogdrop .example.com',
      ]) {
        expect(parseServerOrigin(input), isNull, reason: input);
      }
    });
  });

  test('serverLabel shows the port only when it is not the default', () {
    expect(
      serverLabel(Uri.parse('https://fogdrop.example.com')),
      'fogdrop.example.com',
    );
    expect(serverLabel(Uri.parse('http://localhost:8787')), 'localhost:8787');
  });

  test('the chosen server is kept on the device', () async {
    SharedPreferences.setMockInitialValues({});
    final store = ServerOriginStore();
    expect(await store.read(), isNull);
    await store.write(Uri.parse('https://fogdrop.example.com'));
    expect(await store.read(), Uri.parse('https://fogdrop.example.com'));
    SharedPreferences.setMockInitialValues({
      'fogdrop_server_origin': 'http://evil.example',
    });
    expect(await ServerOriginStore().read(), isNull);
  });

  group('checkServer', () {
    final origin = Uri.parse('https://fogdrop.example.com');
    Future<ServerCheck> check(int status, String body) => checkServer(
      origin,
      MockClient((request) async {
        expect(
          request.url.toString(),
          'https://fogdrop.example.com/api/v1/instance',
        );
        expect(request.method, 'GET');
        return http.Response(body, status);
      }),
    );

    test('reads the instance answer', () async {
      expect(
        await check(200, '{"service":"fogdrop","device_pairing":true}'),
        ServerCheck.ok,
      );
      expect(
        await check(200, '{"service":"fogdrop","device_pairing":false}'),
        ServerCheck.noAppConnections,
      );
      expect(await check(200, '{"service":"other"}'), ServerCheck.notFogdrop);
      expect(await check(200, '<html>'), ServerCheck.notFogdrop);
      expect(await check(404, 'not found'), ServerCheck.notFogdrop);
      expect(await check(302, ''), ServerCheck.notFogdrop);
    });

    test('a network failure is unreachable', () async {
      final result = await checkServer(
        origin,
        MockClient((_) async => throw http.ClientException('offline')),
      );
      expect(result, ServerCheck.unreachable);
    });
  });
}
