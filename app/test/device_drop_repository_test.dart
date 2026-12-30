import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/editor/stored_body.dart';
import 'package:fogdrop/repositories/d1_drop_repository.dart';
import 'package:fogdrop/repositories/device_fog_http_client.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test(
    'one device token is used for Drop list, create and versioned edit',
    () async {
      final origin = Uri.parse('https://preview.example.org');
      final token = List.filled(43, 'a').join();
      final calls = <String>[];
      String? id;
      final client = DeviceFogHttpClient(
        origin: origin,
        readToken: () async => token,
        transport: MockClient((request) async {
          calls.add(request.method);
          expect(request.headers['Authorization'], 'Bearer $token');
          expect(request.followRedirects, false);
          if (request.method == 'GET') {
            expect(request.url.path, '/api/v1/drops');
            return http.Response('{"items":[],"next_cursor":null}', 200);
          }
          final input = jsonDecode(request.body) as Map<String, dynamic>;
          final isEdit = request.method == 'PATCH';
          if (isEdit) {
            expect(request.url.path, '/api/v1/drops/$id');
            expect(request.headers['If-Match'], '"1"');
          } else {
            expect(request.url.path, '/api/v1/drops');
            id = input['id'] as String;
          }
          return http.Response(
            jsonEncode({
              'id': id,
              ...input['content'] as Map<String, dynamic>,
              'revision': isEdit ? 2 : 1,
              'created_at_ms': 1,
              'updated_at_ms': 2,
            }),
            isEdit ? 200 : 201,
          );
        }),
      );
      final drops = D1DropRepository(client: client, origin: origin);
      addTearDown(drops.dispose);
      expect(await drops.list(), isEmpty);
      final initial = await drops.create(
        const DropWrite(title: 'Tests', content: 'Created', tags: ['one']),
      );
      final changed = await drops.edit(
        initial.drop.id,
        initial.revision,
        const DropWrite(title: 'Tests', content: 'Edited', tags: ['one']),
      );
      expect(StoredBody.text(changed.drop.content), 'Edited');
      expect(changed.revision, 2);
      expect(calls, ['GET', 'POST', 'PATCH']);

      // Which routes a device may use is the server's decision; the client
      // only keeps the token on the paired origin.
      await expectLater(
        client.get(Uri.parse('https://else.example.org/api/v1/drops')),
        throwsA(isA<http.ClientException>()),
      );
    },
  );
}
