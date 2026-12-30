import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:fogdrop/repositories/mastodon_oauth_repository.dart';
import 'package:fogdrop/repositories/mastodon_public_repository.dart';

http.Response _json(Object data) => http.Response(
  jsonEncode(data),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  final fogdrop = Uri.parse('https://fogdrop.example.org');
  final mastodon = Uri.parse('https://mastodon.social');

  test(
    'OAuth uses only the local Worker and validates the browser redirect',
    () async {
      var destination = mastodon;
      final methods = <String>[];
      final repository = MastodonOAuthRepository(
        fogdrop,
        client: MockClient((request) async {
          expect(request.url.origin, fogdrop.origin);
          expect(request.headers['Authorization'], isNull);
          methods.add(request.method);
          if (request.url.path.endsWith('/start')) {
            return _json({
              'authorization_url': destination
                  .replace(
                    path: '/oauth/authorize',
                    queryParameters: {
                      'response_type': 'code',
                      'code_challenge_method': 'S256',
                      'redirect_uri':
                          'https://fogdrop.example.org/api/v1/mastodon/oauth/callback',
                    },
                  )
                  .toString(),
            });
          }
          return _json({
            'available': true,
            'origin': mastodon.origin,
            'handle': '@owner@mastodon.social',
          });
        }),
      );
      addTearDown(repository.dispose);
      final status = await repository.status();
      expect(status.account?.handle, '@owner@mastodon.social');
      expect(
        (await repository.authorizationUrl(mastodon)).origin,
        mastodon.origin,
      );
      expect(methods, ['GET', 'POST']);
      destination = Uri.parse('https://unrelated.example.org');
      await expectLater(
        repository.authorizationUrl(mastodon),
        throwsA(isA<MastodonOAuthException>()),
      );
    },
  );

  test(
    'protected posts are marked, direct posts dropped and remote HTML detached',
    () async {
      final repository = MastodonOAuthRepository(
        fogdrop,
        client: MockClient((request) async {
          expect(request.url.path, '/api/v1/mastodon/oauth/posts');
          final post = {
            'id': '123',
            'created_at': '2026-12-06T11:00:00Z',
            'content': '<p>Private note</p><script>Not content</script>',
            'url': 'https://unexpected.example.org/post',
          };
          return _json({
            'items': [
              {...post, 'visibility': 'private'},
              {...post, 'id': '124', 'visibility': 'direct'},
            ],
          });
        }),
      );
      addTearDown(repository.dispose);
      final account = MastodonAccount.parse('@owner@mastodon.social')!;
      final results = await repository.posts(account);
      expect(results, hasLength(1));
      expect(results.single.followersOnly, isTrue);
      expect(results.single.text, 'Private note');
      expect(results.single.url, isNull);
    },
  );

  test('archive uses same-origin reads and explicit mutation routes', () async {
    final calls = <String>[];
    final repository = MastodonOAuthRepository(
      fogdrop,
      client: MockClient((request) async {
        expect(request.url.origin, fogdrop.origin);
        expect(request.headers['Authorization'], isNull);
        calls.add('${request.method} ${request.url.path}');
        if (request.url.path == '/api/v1/mastodon/oauth') {
          return _json({
            'available': true,
            'origin': mastodon.origin,
            'archive_handle': '@owner@mastodon.social',
            'archiving': false,
          });
        }
        if (request.method == 'POST') return _json({'ok': true});
        expect(request.url.queryParameters['before'], '123');
        return _json({'items': [], 'before': '100'});
      }),
    );
    addTearDown(repository.dispose);
    final status = await repository.status();
    expect(status.account, isNull);
    expect(status.archiveAccount?.handle, '@owner@mastodon.social');
    final page = await repository.archive(
      status.archiveAccount!,
      before: '123',
    );
    expect(page.before, '100');
    await repository.removeArchived('100');
    expect(calls, [
      'GET /api/v1/mastodon/oauth',
      'GET /api/v1/mastodon/oauth/archive',
      'POST /api/v1/mastodon/oauth/archive/remove/100',
    ]);
  });

  test('the app starts the sign-in on the Worker, not in the Web app', () async {
    final requests = <Uri>[];
    final repository = MastodonOAuthRepository(
      fogdrop,
      pairedDevice: true,
      client: MockClient((request) async {
        expect(request.method, 'POST');
        requests.add(request.url);
        return _json({
          'authorization_url': mastodon
              .replace(
                path: '/oauth/authorize',
                queryParameters: {
                  'response_type': 'code',
                  'code_challenge_method': 'S256',
                  // Mastodon returns to the one public callback.
                  'redirect_uri':
                      'https://fogdrop.example.org/api/v1/mastodon/oauth/callback',
                },
              )
              .toString(),
        });
      }),
    );
    addTearDown(repository.dispose);
    final destination = await repository.authorizationUrl(mastodon);
    expect(destination.origin, mastodon.origin);
    expect(requests, [
      fogdrop.resolve('/api/v1/mastodon/oauth/start?client=app'),
    ]);
  });

  test('individual OAuth refresh uses only the selected post ID', () async {
    var responseId = '123';
    final repository = MastodonOAuthRepository(
      fogdrop,
      client: MockClient((request) async {
        expect(request.method, 'POST');
        expect(
          request.url,
          fogdrop.resolve('/api/v1/mastodon/oauth/posts/123/refresh'),
        );
        expect(request.headers['Authorization'], isNull);
        return _json({
          'items': [
            {
              'id': responseId,
              'created_at': '2026-12-06T11:00:00Z',
              'visibility': 'private',
              'content': '<p>Refreshed post</p>',
              'archived': true,
              'has_attachment': true,
              'image_refs': [
                {'id': '42'},
              ],
            },
          ],
        });
      }),
    );
    addTearDown(repository.dispose);
    final account = MastodonAccount.parse('@owner@mastodon.social')!;
    final updated = await repository.refreshPost(account, '123');
    expect(updated.text, 'Refreshed post');
    expect(updated.archived, isTrue);
    expect(updated.images, hasLength(1));
    responseId = '124';
    await expectLater(
      repository.refreshPost(account, '123'),
      throwsA(isA<MastodonOAuthException>()),
    );
  });

  test(
    'OAuth image refs stay same-origin with alt text and no bearer',
    () async {
      final repository = MastodonOAuthRepository(
        fogdrop,
        client: MockClient((request) async {
          expect(request.url.origin, fogdrop.origin);
          expect(request.headers['Authorization'], isNull);
          if (request.url.path.endsWith('/images/123/42')) {
            return http.Response.bytes(
              [1, 2, 3],
              200,
              headers: {'content-type': 'image/png'},
            );
          }
          return _json({
            'items': [
              {
                'id': '123',
                'created_at': '2026-12-06T11:00:00Z',
                'visibility': 'private',
                'content': '<p>Private image</p>',
                'sensitive': true,
                'spoiler_text': 'warning',
                'image_refs': [
                  {
                    'id': '42',
                    'alt': 'A small alt description',
                    'url': 'https://other.example.org/secret',
                  },
                  {'id': '../other', 'alt': 'invalid'},
                ],
              },
            ],
          });
        }),
      );
      addTearDown(repository.dispose);
      final account = MastodonAccount.parse('@owner@mastodon.social')!;
      final posts = await repository.posts(account);
      expect(posts.single.sensitive, isTrue);
      expect(posts.single.warning, 'warning');
      final image = posts.single.images.single;
      expect(image.description, 'A small alt description');
      expect(await repository.loadImage(image), [1, 2, 3]);
    },
  );
}
