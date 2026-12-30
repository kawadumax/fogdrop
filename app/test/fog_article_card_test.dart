import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/editor/fog_article.dart';
import 'package:fogdrop/ui/components/fog_article_card.dart';

void main() {
  Future<void> pump(WidgetTester tester, FogArticle article) =>
      tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(body: FogArticleCard(article: article)),
          ),
        ),
      );

  testWidgets('shows the site name and date in place of the host', (
    tester,
  ) async {
    await pump(
      tester,
      FogArticle.fromUrl(
        'https://shalica.main.jp/note/archives/7720',
        title: '記事の見出し',
        description: '説明文の1行目',
        siteName: 'SHAlica研究ノート',
        published: '2026-12-27T09:00:00+09:00',
        thumbnail: 'https://shalica.main.jp/a.jpg',
      )!,
    );
    expect(find.text('記事の見出し'), findsOneWidget);
    expect(find.text('説明文の1行目'), findsOneWidget);
    expect(find.textContaining('SHAlica研究ノート · 2026/12/'), findsOneWidget);
    // Without a Fogdrop server there is no image, and no empty space for it.
    expect(find.byType(Image), findsNothing);
    expect(find.byType(AspectRatio), findsNothing);
  });

  testWidgets('falls back to the address and host', (tester) async {
    await pump(tester, FogArticle.fromUrl('https://news.example/a')!);
    expect(find.text('https://news.example/a'), findsOneWidget);
    expect(find.text('news.example'), findsOneWidget);
  });
}
