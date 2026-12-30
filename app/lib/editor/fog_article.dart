import 'dart:convert';

import 'package:markdown/markdown.dart' as md;

/// A single article attachment stored as a portable Markdown link.
final class FogArticle {
  const FogArticle._(
    this.url,
    this.title,
    this.description,
    this.thumbnail,
    this.siteName,
    this.published,
  );
  final Uri url;
  final String? title;
  final String? description;
  final Uri? thumbnail;

  /// The publisher's own name (og:site_name), shown in place of the host.
  final String? siteName;

  /// When the article says it was published, as the publisher wrote it.
  final DateTime? published;

  static FogArticle? fromUrl(
    String input, {
    String? title,
    String? description,
    String? thumbnail,
    String? siteName,
    String? published,
  }) {
    final raw = input.trim();
    if (raw.length > 2048 ||
        RegExp(r'[\s\u0000-\u001f\u007f<>\x5c]').hasMatch(raw)) {
      return null;
    }
    final url = Uri.tryParse(raw);
    if (url == null ||
        (url.scheme != 'https' && url.scheme != 'http') ||
        !url.hasAuthority ||
        url.host.isEmpty ||
        url.authority.contains('@')) {
      return null;
    }
    return FogArticle._(
      url,
      _clean(title, 180),
      _clean(description, 240),
      _thumbnail(thumbnail),
      _clean(siteName, 80),
      _published(published),
    );
  }

  static DateTime? _published(String? input) {
    if (input == null || input.length > 40) return null;
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}').hasMatch(input)) return null;
    return DateTime.tryParse(input);
  }

  /// The stored form of [published], which [fromUrl] reads back.
  String? get publishedText => published?.toIso8601String();

  FogArticle withTitle(String? title) =>
      FogArticle.fromUrl(
        url.toString(),
        title: title,
        description: description,
        thumbnail: thumbnail?.toString(),
        siteName: siteName,
        published: publishedText,
      ) ??
      this;

  /// Fills what the Worker's preview found. A headline the user already set
  /// is kept, and a field the preview left empty keeps its saved value.
  FogArticle withPreview(Map<dynamic, dynamic> payload) {
    String? text(String key) =>
        payload[key] is String ? payload[key] as String : null;
    return FogArticle.fromUrl(
          url.toString(),
          title: title ?? text('title'),
          description: text('description') ?? description,
          thumbnail: text('thumbnail') ?? thumbnail?.toString(),
          siteName: text('site_name') ?? siteName,
          published: text('published') ?? publishedText,
        ) ??
        this;
  }

  /// Any public http(s) image the server found. The app never loads it
  /// directly: the Worker fetches and checks it again.
  static Uri? _thumbnail(String? input) {
    if (input == null || input.length > 1024) return null;
    final uri = Uri.tryParse(input);
    if (uri == null ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasPort ||
        uri.hasFragment) {
      return null;
    }
    return uri;
  }

  static String? _clean(String? value, int limit) {
    final clean = value
        ?.replaceAll(
          RegExp(r'[\u0000-\u001f\u007f\u202a-\u202e\u2066-\u2069]'),
          ' ',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (clean == null || clean.isEmpty) return null;
    return String.fromCharCodes(clean.runes.take(limit));
  }

  /// Use Markdown destinations, not the surrounding label or delimiter.
  static Iterable<FogArticle> linksIn(String text) sync* {
    if (text.length > 40000) return;
    final seen = <Uri>{};
    final document = md.Document(encodeHtml: false);
    for (final node in document.parseLines(text.split('\n'))) {
      for (final link in _linksInNode(node)) {
        if (seen.add(link.url)) yield link;
      }
    }
  }

  static Iterable<FogArticle> _linksInNode(md.Node node) sync* {
    if (node is md.Text) {
      yield* plainLinks(node.text).map((item) => item.article);
    } else if (node is md.Element) {
      if (const {'code', 'pre', 'img'}.contains(node.tag)) return;
      if (node.tag == 'a') {
        final href = node.attributes['href'];
        final article = href == null ? null : fromUrl(href);
        if (article != null) yield article;
        return;
      }
      for (final child in node.children ?? const <md.Node>[]) {
        yield* _linksInNode(child);
      }
    }
  }

  /// Offsets in already parsed plain text, used for reader-only link styling.
  static Iterable<({int start, int end, FogArticle article})> plainLinks(
    String text,
  ) sync* {
    for (final match in _urlInProse.allMatches(text)) {
      final matched = match[1]!;
      if (matched.length > 2048) continue;
      var raw = matched.replaceFirst(RegExp(r'[.,!?;:、。！？；：）】」』”’]+$'), '');
      for (final (open, close) in [('(', ')'), ('[', ']')]) {
        final left = open.allMatches(raw).length;
        var right = close.allMatches(raw).length;
        while (raw.endsWith(close) && right > left) {
          raw = raw.substring(0, raw.length - 1);
          right--;
        }
      }
      final article = fromUrl(raw);
      if (article != null) {
        final start = match.end - matched.length;
        yield (start: start, end: start + raw.length, article: article);
      }
    }
  }

  static final _urlInProse = RegExp(
    r'(?:^|[^a-z0-9+./:=_-])(https?://[^\s<>`\x5c「」『』【】（）“”‘’、。]+)',
    caseSensitive: false,
  );

  static FogArticle? fromShare(Uri uri) {
    final params = uri.queryParameters;
    final direct = params['fog_share_url'];
    final title = params['fog_share_title'];
    final fallback = params['fog_share_text'] ?? '';
    if (direct != null) {
      final article = fromUrl(direct, title: title);
      if (article != null) return article;
    }
    if (fallback.length > 4096) return null;
    final link = linksIn(fallback).firstOrNull;
    return link == null ? null : fromUrl(link.url.toString(), title: title);
  }

  @override
  bool operator ==(Object other) =>
      other is FogArticle &&
      other.url == url &&
      other.title == title &&
      other.description == description &&
      other.thumbnail == thumbnail &&
      other.siteName == siteName &&
      other.published == published;

  @override
  int get hashCode =>
      Object.hash(url, title, description, thumbnail, siteName, published);
}

abstract final class FogArticleMarkdown {
  static final _attachment = RegExp(
    r'(?:^|\n\n)\[((?:\\.|[^\[\]\\\n])*)\]\(<([^>\n]+)> "fogdrop:article:([12])(?::([A-Za-z0-9%_.!~*\x27()-]{1,12000}))?"\)$',
  );

  static ({String body, FogArticle? article}) split(String markdown) {
    final match = _attachment.firstMatch(markdown);
    if (match != null && match.end == markdown.length) {
      final title = match[1]!.replaceAllMapped(RegExp(r'\\(.)'), (m) => m[1]!);
      final body = markdown.substring(0, match.start);
      final storedUrl = match[2]!;
      final url = _repairRepeatedUrl(body, storedUrl);
      String? description;
      String? thumbnail;
      String? siteName;
      String? published;
      if (match[4] case final encoded?) {
        try {
          final decoded = Uri.decodeComponent(encoded);
          if (match[3] == '1') {
            description = decoded;
          } else {
            final metadata = jsonDecode(decoded);
            if (metadata is Map) {
              if (metadata['description'] case final String value) {
                description = value;
              }
              if (metadata['thumbnail'] case final String value) {
                thumbnail = value;
              }
              if (metadata['site_name'] case final String value) {
                siteName = value;
              }
              if (metadata['published'] case final String value) {
                published = value;
              }
            }
          }
        } on FormatException {
          // A damaged optional description must not hide a usable link.
        } on ArgumentError {
          // Invalid percent escapes.
        }
      }
      final article = FogArticle.fromUrl(
        url,
        title: title == storedUrl ? null : title,
        description: description,
        thumbnail: thumbnail,
        siteName: siteName,
        published: published,
      );
      if (article != null) return (body: body, article: article);
    }
    return (body: markdown, article: null);
  }

  // The earlier scanner could attach URL%5D(URL) after the visual editor
  // serialized a pasted link. Repair only the exact repeated-URL pattern,
  // and only if the original destination still exists in the post itself.
  static String _repairRepeatedUrl(String body, String stored) {
    if (!stored.contains('%5D(')) return stored;
    final decoded = stored.replaceFirst('%5D(', '](');
    for (final item in FogArticle.linksIn(body)) {
      final url = item.url.toString();
      if (decoded == '$url]($url)') return url;
    }
    return stored;
  }

  static String join(String markdown, FogArticle? article) {
    if (article == null) return markdown;
    final label = (article.title ?? article.url.toString()).replaceAllMapped(
      RegExp(r'[\\\[\]&*_<>\x60]'),
      (m) => '\\' + m[0]!,
    );
    final separator = markdown.isEmpty ? '' : '\n\n';
    final url = article.url;
    final description = article.description;
    final thumbnail = article.thumbnail;
    final String marker;
    // Version 2 is a JSON object; readers ignore keys they don't know, so
    // site_name and published need no new version.
    if (thumbnail != null ||
        article.siteName != null ||
        article.published != null) {
      final encoded = Uri.encodeComponent(
        jsonEncode({
          'description': description,
          if (thumbnail != null) 'thumbnail': thumbnail.toString(),
          'site_name': ?article.siteName,
          'published': ?article.publishedText,
        }),
      );
      marker = '2:$encoded';
    } else {
      marker = description == null
          ? '1'
          : '1:${Uri.encodeComponent(description)}';
    }
    return '$markdown$separator[$label](<$url> "fogdrop:article:$marker")';
  }
}
