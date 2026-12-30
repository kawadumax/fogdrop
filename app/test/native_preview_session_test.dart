import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/native_preview_session.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class MemoryVault implements Vault {
  Credential? value;
  @override
  Future<Credential?> read() async => value;
  @override
  Future<void> write(Credential entry) async {
    value = entry;
  }

  @override
  Future<void> clear() async {
    value = null;
  }
}

void main() {
  final origin = Uri.parse('https://example.test');
  final code = List.filled(43, 'A').join();
  final token = List.filled(43, 'B').join();
  DateTime now() => DateTime.fromMillisecondsSinceEpoch(1000);
  late MemoryVault vault;
  setUp(() {
    vault = MemoryVault();
  });

  test('pairing saves the credential', () async {
    final session = Session(
      origin,
      vault,
      MockClient((r) async {
        expect(r.url.origin, origin.origin);
        expect(r.followRedirects, isFalse);
        expect(r.method, 'POST');
        expect(r.url.path, '/api/v1/device-session');
        expect(r.headers['Authorization'], isNull);
        expect(jsonDecode(r.body), {'code': code});
        return http.Response(
          jsonEncode({'token': token, 'expires_at_ms': 2000}),
          201,
        );
      }),
      now: now,
    );
    await session.pair(code);
    expect(vault.value?.token, token);
    expect((await session.current())?.token, token);
  });

  test('a malformed code is refused without a request', () async {
    final session = Session(
      origin,
      vault,
      MockClient((_) async => fail('no requests')),
      now: now,
    );
    await expectLater(session.pair('short'), throwsA(isA<ApiFailure>()));
    expect(vault.value, isNull);
  });

  test('redirects do not lead to saving a credential', () async {
    final session = Session(
      origin,
      vault,
      MockClient((request) async {
        expect(request.followRedirects, isFalse);
        return http.Response(
          '',
          307,
          headers: {'location': 'https://other.test'},
        );
      }),
    );
    await expectLater(session.pair(code), throwsA(isA<ApiFailure>()));
    expect(vault.value, isNull);
  });

  test('an expired credential is cleared', () async {
    vault.value = (token: token, expiry: 1);
    final session = Session(
      origin,
      vault,
      MockClient((_) async => fail('no requests')),
      now: now,
    );
    expect(await session.current(), isNull);
    expect(vault.value, isNull);
  });

  test('a later expiry from the server is saved for the same token', () async {
    const day = 24 * 60 * 60 * 1000;
    vault.value = (token: token, expiry: 2000);
    final session = Session(
      origin,
      vault,
      MockClient((_) async => fail('no requests')),
      now: now,
    );
    await session.extend(token, 1500);
    expect(vault.value?.expiry, 2000);
    await session.extend(List.filled(43, 'C').join(), 9000);
    expect(vault.value?.expiry, 2000);
    await session.extend(token, 1000 + 40 * day);
    expect(vault.value?.expiry, 2000);
    await session.extend(token, 1000 + 30 * day);
    expect(vault.value, (token: token, expiry: 1000 + 30 * day));
    expect((await session.current())?.expiry, 1000 + 30 * day);
  });

  test('a non-HTTPS origin is refused', () {
    expect(
      () => Session(
        Uri.parse('http://example.test'),
        vault,
        MockClient((_) async => fail('no requests')),
      ),
      throwsArgumentError,
    );
  });
}
