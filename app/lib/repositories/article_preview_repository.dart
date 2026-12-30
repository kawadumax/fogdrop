import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../editor/fog_article.dart';

/// Asks the Fogdrop Worker for an article's public preview. The Worker does
/// the outbound fetch, so the publisher never sees this device. Web uses its
/// own origin; the Android app passes its server and authenticated client.
class ArticlePreviewRepository {
  ArticlePreviewRepository({http.Client? client, Uri? origin})
    : _client = client ?? http.Client(),
      _origin = origin ?? Uri.base;

  static const _previewPath = '/api/v1/article-preview';
  static const _thumbnailPath = '/api/v1/article-preview/thumbnail';
  static const _thumbnailLimit = 2 * 1024 * 1024;
  static const _cachedThumbnails = 48;

  final http.Client _client;
  final Uri _origin;
  final _thumbnails = LinkedHashMap<Uri, Future<Uint8List>>();

  bool get available => _origin.scheme == 'https' || _origin.scheme == 'http';

  void dispose() {
    _thumbnails.clear();
    _client.close();
  }

  /// Enrichment is optional: a blocked or unreachable publisher never prevents
  /// typing or saving. The server decides which addresses it may contact.
  Future<FogArticle> enrich(FogArticle article) async {
    if (!available) return article;
    final previewUrl = article.url.removeFragment();
    try {
      final response = await _client
          .post(
            _origin.resolve(_previewPath),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'url': previewUrl.toString()}),
          )
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return article;
      final payload = jsonDecode(utf8.decode(response.bodyBytes));
      if (payload is! Map) return article;
      return article.withPreview(payload);
    } on Exception {
      return article;
    }
  }

  /// Image bytes from the Worker's proxy, kept for this session so a card
  /// scrolled back into view does not ask again.
  Future<Uint8List> thumbnail(Uri source) {
    final cached = _thumbnails.remove(source);
    final future = cached ?? _loadThumbnail(source);
    _thumbnails[source] = future;
    while (_thumbnails.length > _cachedThumbnails) {
      _thumbnails.remove(_thumbnails.keys.first);
    }
    if (cached == null) {
      future.catchError((Object _) {
        // A failed image may succeed later; do not keep the error.
        if (identical(_thumbnails[source], future)) _thumbnails.remove(source);
        return Uint8List(0);
      });
    }
    return future;
  }

  Future<Uint8List> _loadThumbnail(Uri source) async {
    if (!available) throw const FormatException('No preview server');
    final uri = _origin
        .resolve(_thumbnailPath)
        .replace(queryParameters: {'url': source.toString()});
    final response = await _client
        .send(http.Request('GET', uri))
        .timeout(const Duration(seconds: 15));
    final type = response.headers['content-type']
        ?.split(';')
        .first
        .trim()
        .toLowerCase();
    if (response.statusCode != 200 ||
        !const [
          'image/png',
          'image/jpeg',
          'image/webp',
          'image/gif',
        ].contains(type)) {
      await response.stream.listen(null).cancel();
      throw const FormatException('Invalid thumbnail response');
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.stream.timeout(
      const Duration(seconds: 15),
    )) {
      if (bytes.length + chunk.length > _thumbnailLimit) {
        throw const FormatException('Thumbnail too large');
      }
      bytes.add(chunk);
    }
    return bytes.takeBytes();
  }
}
