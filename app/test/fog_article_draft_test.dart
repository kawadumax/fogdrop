import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/editor/fog_article.dart';
import 'package:fogdrop/ui/components/fog_article_draft.dart';

void main() {
  const first = 'https://example.org/one';
  const second = 'https://example.org/two';

  test('detects prose URLs and skips inline and fenced code', () {
    final text =
        '記事「$first」。\n`https://example.org/ignored`\n'
        '```dart\nhttps://example.org/ignored\n```\n'
        'See (https://example.org/wiki/Foo_(bar)). Then $second!';
    expect(FogArticle.linksIn(text).map((link) => link.url.toString()), [
      first,
      'https://example.org/wiki/Foo_(bar)',
      second,
    ]);
  });

  test(
    'pasted link serialized by the visual editor uses its exact destination',
    () {
      const url =
          'https://gigazine.net/news/20261207-haagen-dazs-jyuwatto-ichigo/';
      expect(FogArticle.linksIn('[$url]($url)').single.url.toString(), url);
      final wrong = FogArticle.fromUrl('$url%5D($url)')!;
      final legacy = FogArticleMarkdown.join('[$url]($url)', wrong);
      expect(FogArticleMarkdown.split(legacy).article?.url.toString(), url);
    },
  );

  test(
    'short descriptions round trip without changing the URL or Fog text',
    () {
      const body = '自分の感想 https://example.org/one';
      final article = FogArticle.fromUrl(
        first,
        title: '見出し',
        description: '説明 [1] "abc" & +',
      )!;
      final stored = FogArticleMarkdown.join(body, article);
      expect(FogArticleMarkdown.split(stored), (body: body, article: article));
    },
  );

  test('round trips a public thumbnail with optional description', () {
    const body = '自分の感想';
    for (final description in [null, '短い [説明]']) {
      final article = FogArticle.fromUrl(
        'https://posfie.com/@petaritape/p/fsgmXIL',
        title: '記事のタイトル',
        description: description,
        thumbnail: 'https://pbs.twimg.com/media/sample.jpg',
      )!;
      final stored = FogArticleMarkdown.join(body, article);
      expect(FogArticleMarkdown.split(stored), (body: body, article: article));
    }
    final withQuery = FogArticle.fromUrl(
      first,
      title: 'Any public image',
      thumbnail: 'https://cdn.example/image.png?w=1200&h=630',
    )!;
    expect(
      withQuery.thumbnail.toString(),
      'https://cdn.example/image.png?w=1200&h=630',
    );
    expect(
      FogArticleMarkdown.split(
        FogArticleMarkdown.join(body, withQuery),
      ).article,
      withQuery,
    );
    for (final refused in [
      'javascript:alert(1)',
      'data:image/png;base64,AAAA',
      'https://user@cdn.example/a.png',
      'https://cdn.example:8443/a.png',
      'https://cdn.example/a.png#x',
      'https://cdn.example/${'a' * 1100}.png',
    ]) {
      final untrusted = FogArticle.fromUrl(
        first,
        title: 'Still a link',
        thumbnail: refused,
      )!;
      expect(untrusted.thumbnail, isNull, reason: refused);
      expect(
        FogArticleMarkdown.split(
          FogArticleMarkdown.join(body, untrusted),
        ).article,
        untrusted,
      );
    }
  });

  test('site name and published date round trip in Markdown and JSON', () {
    const body = '感想';
    final article = FogArticle.fromUrl(
      first,
      title: '見出し',
      description: '説明',
      siteName: 'SHAlica研究ノート',
      published: '2026-12-27T09:00:00+09:00',
    )!;
    expect(article.published, DateTime.utc(2026, 12, 27));
    final stored = FogArticleMarkdown.join(body, article);
    expect(stored, contains('fogdrop:article:2:'));
    expect(FogArticleMarkdown.split(stored), (body: body, article: article));

    // Without an image the site name alone still needs the JSON form.
    final noImage = FogArticle.fromUrl(first, siteName: 'Site')!;
    expect(
      FogArticleMarkdown.split(FogArticleMarkdown.join(body, noImage)).article,
      noImage,
    );

    for (final refused in ['yesterday', '2026/12/27', '2026-13-45x']) {
      expect(
        FogArticle.fromUrl(first, published: refused)!.published,
        isNull,
        reason: refused,
      );
    }
  });

  test('preview results fill only what is missing', () {
    final saved = FogArticle.fromUrl(
      first,
      title: 'My headline',
      description: 'Saved',
    )!;
    final updated = saved.withPreview({
      'title': 'Server title',
      'site_name': 'Publisher',
      'published': '2026-12-01',
      'thumbnail': 'https://cdn.example/a.jpg',
    });
    expect(updated.title, 'My headline');
    expect(updated.description, 'Saved');
    expect(updated.siteName, 'Publisher');
    expect(updated.published, DateTime(2026, 12, 1));
    expect(updated.thumbnail.toString(), 'https://cdn.example/a.jpg');
    expect(updated.withTitle('New').siteName, 'Publisher');
  });

  testWidgets('reopening an old card looks it up again for the save', (
    tester,
  ) async {
    final controller = TextEditingController();
    final requests = <FogArticle>[];
    final draft = FogArticleDraft(
      body: controller,
      onChanged: () {},
      enrich: (link) async {
        requests.add(link);
        return link.withPreview({
          'site_name': 'Publisher',
          'thumbnail': 'https://cdn.example/a.jpg',
        });
      },
    );
    addTearDown(() {
      draft.dispose();
      controller.dispose();
    });
    final old = FogArticle.fromUrl(
      first,
      title: 'Kept headline',
      description: 'Old',
    )!;
    draft.reset('text', saved: old);
    expect(draft.unchangedFrom(old), isTrue);
    await tester.pump(const Duration(milliseconds: 550));
    expect(requests, [old]);
    expect(draft.article?.title, 'Kept headline');
    expect(draft.article?.siteName, 'Publisher');
    // The lookup alone is not an edit to discard.
    expect(draft.unchangedFrom(old), isTrue);
    draft.editTitle(draft.article!.withTitle('Edited'));
    expect(draft.unchangedFrom(old), isFalse);

    // A card that already has everything is not looked up again.
    requests.clear();
    final complete = draft.article!;
    draft.reset('text', saved: complete);
    await tester.pump(const Duration(milliseconds: 550));
    expect(requests, isEmpty);
    expect(draft.article, complete);
  });

  testWidgets('waits for committed input and ignores a stale headline', (
    tester,
  ) async {
    final controller = TextEditingController();
    final response = Completer<FogArticle>();
    final requests = <String>[];
    final draft = FogArticleDraft(
      body: controller,
      onChanged: () {},
      enrich: (link) async {
        requests.add(link.url.toString());
        return link.url.toString() == first ? response.future : link;
      },
    )..reset('');
    addTearDown(() {
      draft.dispose();
      controller.dispose();
    });

    controller.value = TextEditingValue(
      text: first,
      composing: TextRange(start: 0, end: first.length),
    );
    expect(draft.article, isNull);
    controller.clearComposing();
    expect(draft.article?.url.toString(), first);
    await tester.pump(const Duration(milliseconds: 550));
    expect(requests, [first]);

    controller.text = second;
    response.complete(FogArticle.fromUrl(first, title: 'Old result')!);
    await tester.pump(const Duration(milliseconds: 550));
    expect(requests, [first, second]);
    expect(draft.article?.url.toString(), second);
    expect(draft.article?.title, isNull);
  });

  testWidgets('dismiss keeps text and cancel does not resurrect the card', (
    tester,
  ) async {
    final controller = TextEditingController();
    final draft = FogArticleDraft(
      body: controller,
      onChanged: () {},
      enrich: (url) async => throw StateError('Unexpected metadata request'),
    )..reset('');
    addTearDown(() {
      draft.dispose();
      controller.dispose();
    });
    controller.text = '$first $second';
    expect(draft.article?.url.toString(), first);
    draft.dismiss();
    expect(controller.text, '$first $second');
    controller.text = 'My thoughts: $first $second';
    await tester.pump(const Duration(seconds: 1));
    expect(draft.article, isNull);
    draft.reset(controller.text);
    controller.text += '!';
    expect(draft.article, isNull);
  });
}
