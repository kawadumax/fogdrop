import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;

/// Configure a public account on its home server. Never accepts passwords,
/// URL credentials, an IP address, custom ports, or local/intranet hostnames.
class MastodonAccount {
  const MastodonAccount._(this.name, this.host);
  final String name;
  final String host;

  static MastodonAccount? parse(String raw) {
    final parts = raw.trim().replaceFirst(RegExp(r'^@'), '').split('@');
    if (parts.length != 2 ||
        !RegExp(r'^[a-zA-Z0-9_]{1,64}$').hasMatch(parts[0]))
      return null;
    final host = parts[1].toLowerCase();
    if (host.length > 253 ||
        !RegExp(
          r'^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$',
        ).hasMatch(host) ||
        [
          '.local',
          '.localhost',
          '.lan',
          '.internal',
          '.test',
          '.invalid',
          '.example',
          '.onion',
          '.home',
          '.arpa',
        ].any(host.endsWith) ||
        host == Uri.base.host)
      return null;
    return MastodonAccount._(parts[0], host);
  }

  String get handle => '@$name@$host';
}

class MastodonPost {
  const MastodonPost({
    required this.id,
    required this.createdAt,
    required this.text,
    this.warning,
    this.url,
    this.followersOnly = false,
    this.sensitive = false,
    this.images = const [],
    this.archived = false,
    this.hasAttachments = false,
  });
  final String id;
  final DateTime createdAt;
  final String text;
  final String? warning;
  final Uri? url;
  final bool followersOnly;
  final bool sensitive;
  final List<MastodonImage> images;
  final bool archived;
  final bool hasAttachments;

  Map<String, Object?> toJson() => {
    'id': id,
    'time': createdAt.toUtc().toIso8601String(),
    'text': text,
    'warning': warning,
    'url': url?.toString(),
    'sensitive': sensitive,
    'images': images.map((image) => image.toJson()).toList(),
  };

  factory MastodonPost.fromCache(
    Map<String, dynamic> row,
    MastodonAccount account,
  ) => MastodonPost(
    id: row['id'] as String,
    createdAt: DateTime.parse(row['time'] as String).toLocal(),
    text: row['text'] as String,
    warning: row['warning'] as String?,
    url: _safePostUrl(row['url'], account.host),
    sensitive: row['sensitive'] == true,
    images: _parseImages(row['images']),
  );
}

/// Thumbnail metadata only. This doesn't make network requests.
class MastodonImage {
  const MastodonImage._(this.previewUrl, this.description) : oauthProxy = false;
  const MastodonImage.oauth(this.previewUrl, this.description)
    : oauthProxy = true;
  final Uri previewUrl;
  final String? description;
  final bool oauthProxy;

  Map<String, Object?> toJson() => {
    'type': 'image',
    'preview_url': previewUrl.toString(),
    'description': description,
  };
}

List<MastodonImage> _parseImages(Object? raw) {
  if (raw is! List) return const [];
  final images = <MastodonImage>[];
  for (final entry in raw) {
    if (entry is! Map || entry['type'] != 'image') continue;
    final candidate = entry['preview_url'];
    if (candidate is! String || candidate.length > 2048) continue;
    final url = Uri.tryParse(candidate);
    // Mastodon can use separate asset/CDN domains. Restrict to the same
    // public hostname rules as the API, standard HTTPS, and no credentials.
    if (url == null ||
        url.scheme != 'https' ||
        url.port != 443 ||
        url.authority.contains('@') ||
        url.hasFragment ||
        MastodonAccount.parse('media@${url.host}') == null ||
        images.any((image) => image.previewUrl == url)) {
      continue;
    }
    final alt = entry['description'];
    images.add(
      MastodonImage._(
        url,
        alt is String && alt.trim().isNotEmpty
            ? _limitRunes(alt.trim(), 1500)
            : null,
      ),
    );
    if (images.length == 4) break;
  }
  return List.unmodifiable(images);
}

class MastodonBatch {
  const MastodonBatch(this.posts, this.cursor);
  final List<MastodonPost> posts;
  final String? cursor;
}

class MastodonPublicRepository {
  MastodonPublicRepository({http.Client? client})
    : _client = client ?? http.Client();
  final http.Client _client;
  void dispose() => _client.close();

  static final _id = RegExp(r'^[0-9]{1,32}$');

  Future<Object?> _get(
    MastodonAccount account,
    String path,
    Map<String, String> query,
  ) async {
    final request = http.Request('GET', Uri.https(account.host, path, query))
      ..headers['Accept'] = 'application/json'
      ..followRedirects = false;
    final response = await _client
        .send(request)
        .timeout(const Duration(seconds: 10));
    if (response.statusCode != 200 ||
        !(response.headers['content-type'] ?? '').toLowerCase().contains(
          'application/json',
        )) {
      await response.stream.listen(null).cancel();
      throw MastodonReadException(response.statusCode);
    }
    if ((response.contentLength ?? 0) > 800000) {
      await response.stream.listen(null).cancel();
      throw const MastodonReadException(null);
    }
    final bytes = <int>[];
    await for (final chunk in response.stream.timeout(
      const Duration(seconds: 10),
    )) {
      if (bytes.length + chunk.length > 800000)
        throw const MastodonReadException(null);
      bytes.addAll(chunk);
    }
    return jsonDecode(utf8.decode(bytes));
  }

  /// Only invoked after the user chooses to display a post's images.
  Future<Uint8List> loadImage(MastodonImage image) async {
    const limit = 4 * 1024 * 1024;
    final request = http.Request('GET', image.previewUrl)
      ..headers['Accept'] =
          'image/avif,image/webp,image/png,image/jpeg,image/gif'
      ..followRedirects = false;
    final response = await _client
        .send(request)
        .timeout(const Duration(seconds: 10));
    final mime = response.headers['content-type']
        ?.split(';')
        .first
        .trim()
        .toLowerCase();
    if (response.statusCode != 200 ||
        !const {
          'image/avif',
          'image/webp',
          'image/png',
          'image/jpeg',
          'image/gif',
        }.contains(mime) ||
        (response.contentLength ?? 0) > limit) {
      await response.stream.listen(null).cancel();
      throw MastodonReadException(response.statusCode);
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.stream.timeout(
      const Duration(seconds: 10),
    )) {
      if (bytes.length + chunk.length > limit) {
        throw const MastodonReadException(null);
      }
      bytes.add(chunk);
    }
    return bytes.takeBytes();
  }

  Future<String> _lookupOwnAccountId(MastodonAccount account) async {
    final user = await _get(account, '/api/v1/accounts/lookup', {
      'acct': account.name,
    });
    if (user is! Map<String, dynamic>) throw const MastodonReadException(null);
    final id = user['id'];
    if (id is! String ||
        !_id.hasMatch(id) ||
        (user['acct'] as String?)?.toLowerCase() !=
            account.name.toLowerCase()) {
      throw const MastodonReadException(null);
    }
    return id;
  }

  /// Revalidate exactly one cached status. An anonymous response cannot
  /// distinguish an unavailable private status from a deleted one.
  Future<MastodonPost> fetchPost(MastodonAccount account, String id) async {
    if (!_id.hasMatch(id)) throw const MastodonReadException(null);
    final accountId = await _lookupOwnAccountId(account);
    final row = await _get(account, '/api/v1/statuses/$id', const {});
    if (row is! Map<String, dynamic> || row['id'] != id) {
      throw const MastodonReadException(null);
    }
    return _publicPost(row, id, account, accountId) ??
        (throw const MastodonReadException(404));
  }

  MastodonPost? _publicPost(
    Map<String, dynamic> row,
    String statusId,
    MastodonAccount account,
    String accountId,
  ) {
    final author = row['account'];
    if (row['visibility'] != 'public' ||
        author is! Map ||
        author['id'] != accountId ||
        row['reblog'] != null ||
        row['in_reply_to_id'] != null) {
      return null;
    }
    final date = DateTime.tryParse(row['created_at'] as String? ?? '');
    if (date == null) return null;
    final text = mastodonPlainText(row['content'] as String? ?? '');
    final warning = (row['spoiler_text'] as String? ?? '').trim();
    final media = row['media_attachments'];
    if (text.isEmpty &&
        warning.isEmpty &&
        !(media is List && media.isNotEmpty)) {
      return null;
    }
    return MastodonPost(
      id: statusId,
      createdAt: date.toLocal(),
      text: text,
      warning: warning.isEmpty ? null : _limitRunes(warning, 240),
      url: _safePostUrl(row['url'], account.host),
      sensitive: row['sensitive'] == true,
      images: _parseImages(media),
    );
  }

  /// First import takes the latest page. Incremental imports page forward
  /// from the cursor, so a long absence does not silently skip the middle.
  Future<MastodonBatch> fetch(MastodonAccount account, {String? cursor}) async {
    final id = await _lookupOwnAccountId(account);
    String? next = cursor != null && _id.hasMatch(cursor) ? cursor : null;
    final posts = <MastodonPost>[];
    final pages = next == null ? 1 : 4;
    for (var i = 0; i < pages; i++) {
      final result = await _get(account, '/api/v1/accounts/$id/statuses', {
        'limit': next == null ? '20' : '40',
        'exclude_reblogs': 'true',
        'exclude_replies': 'true',
        if (next != null) 'min_id': next,
      });
      if (result is! List || result.length > 40)
        throw const MastodonReadException(null);
      var highest = next;
      for (final row in result) {
        if (row is! Map<String, dynamic>)
          throw const MastodonReadException(null);
        final statusId = row['id'];
        if (statusId is! String || !_id.hasMatch(statusId)) continue;
        if (next != null && BigInt.parse(statusId) <= BigInt.parse(next))
          continue;
        if (highest == null || BigInt.parse(statusId) > BigInt.parse(highest))
          highest = statusId;
        final post = _publicPost(row, statusId, account, id);
        if (post != null) posts.add(post);
      }
      if (highest == next) break;
      next = highest;
      if (result.length < 40) break;
    }
    return MastodonBatch(posts, next);
  }
}

class MastodonReadException implements Exception {
  const MastodonReadException(this.statusCode);
  final int? statusCode;
}

Uri? _safePostUrl(Object? raw, String host) {
  final url = raw is String ? Uri.tryParse(raw) : null;
  return url != null &&
          url.scheme == 'https' &&
          url.host == host &&
          url.userInfo.isEmpty &&
          url.port == 443
      ? url
      : null;
}

String _limitRunes(String text, int limit) {
  if (text.length <= limit) return text;
  return String.fromCharCodes(text.runes.take(limit));
}

/// Use detached DOM parsing and display text only. Never render remote HTML
/// or fetch avatars/media from post HTML. Preserve paragraph and line boundaries.
String mastodonPlainText(String markup) {
  final result = StringBuffer();
  void visit(dom.Node node) {
    if (node is dom.Text) {
      result.write(node.text);
      return;
    }
    if (node is dom.Element) {
      if (const {
            'script',
            'style',
            'iframe',
            'svg',
            'template',
            'object',
          }.contains(node.localName) ||
          node.attributes.containsKey('hidden'))
        return;
      if (node.localName == 'br') result.writeln();
      if (node.localName == 'img') {
        if (node.classes.contains('emoji'))
          result.write(node.attributes['alt'] ?? '');
        return;
      }
    }
    for (final child in node.nodes) {
      visit(child);
    }
    if (node is dom.Element &&
        const {'p', 'div', 'blockquote', 'li'}.contains(node.localName)) {
      result.writeln();
    }
  }

  visit(html.parseFragment(markup));
  return _limitRunes(result.toString().trim(), 4000);
}
