import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/editor/fog_article.dart';
import 'package:fogdrop/repositories/article_preview_repository.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  final origin = Uri.parse('https://fogdrop.example/');
  final article = FogArticle.fromUrl('https://news.example/a/1?p=2#top')!;

  test('asks the paired server, not the page origin', () async {
    final requests = <http.Request>[];
    final repository = ArticlePreviewRepository(
      origin: origin,
      client: MockClient((request) async {
        requests.add(request);
        return http.Response(
          jsonEncode({
            'title': 'Headline',
            'description': 'Short summary',
            'thumbnail': 'https://img.example/a.jpg',
          }),
          200,
        );
      }),
    );
    final enriched = await repository.enrich(article);
    expect(requests.single.url.toString(), '${origin}api/v1/article-preview');
    expect(jsonDecode(requests.single.body), {
      'url': 'https://news.example/a/1?p=2',
    });
    expect(enriched.title, 'Headline');
    expect(enriched.description, 'Short summary');
    expect(enriched.url, article.url);
  });

  test(
    'keeps a headline the user set and saved fields the server lacks',
    () async {
      final saved = FogArticle.fromUrl(
        'https://news.example/a',
        title: 'My headline',
        description: 'Saved summary',
      )!;
      final repository = ArticlePreviewRepository(
        origin: origin,
        client: MockClient(
          (_) async =>
              http.Response(jsonEncode({'title': 'Server title'}), 200),
        ),
      );
      final enriched = await repository.enrich(saved);
      expect(enriched.title, 'My headline');
      expect(enriched.description, 'Saved summary');
    },
  );

  test('a failed preview never loses the article', () async {
    final failing = ArticlePreviewRepository(
      origin: origin,
      client: MockClient((_) async => throw http.ClientException('offline')),
    );
    expect(await failing.enrich(article), article);
    final noServer = ArticlePreviewRepository(
      origin: Uri.parse('file:///app/'),
      client: MockClient((_) async => fail('must not be called')),
    );
    expect(noServer.available, isFalse);
    expect(await noServer.enrich(article), article);
  });

  test('loads thumbnails through the server and keeps them', () async {
    var calls = 0;
    final repository = ArticlePreviewRepository(
      origin: origin,
      client: MockClient((request) async {
        calls++;
        expect(request.url.path, '/api/v1/article-preview/thumbnail');
        expect(request.url.queryParameters, {
          'url': 'https://img.example/a.jpg?w=600',
        });
        return http.Response.bytes(
          [0xff, 0xd8, 0xff, 0x00],
          200,
          headers: {'content-type': 'image/jpeg'},
        );
      }),
    );
    final source = Uri.parse('https://img.example/a.jpg?w=600');
    expect(
      await repository.thumbnail(source),
      Uint8List.fromList([0xff, 0xd8, 0xff, 0x00]),
    );
    await repository.thumbnail(source);
    expect(calls, 1);
  });

  test('refuses a thumbnail response that is not an image', () async {
    final repository = ArticlePreviewRepository(
      origin: origin,
      client: MockClient(
        (_) async => http.Response(
          '<html></html>',
          200,
          headers: {'content-type': 'text/html'},
        ),
      ),
    );
    await expectLater(
      repository.thumbnail(Uri.parse('https://img.example/a.jpg')),
      throwsFormatException,
    );
  });
}
