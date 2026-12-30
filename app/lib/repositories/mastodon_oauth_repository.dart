import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'mastodon_public_repository.dart';

class MastodonOAuthStatus {
  const MastodonOAuthStatus({
    this.available = false,
    this.origin,
    this.account,
    this.archiveAccount,
    this.archiving = false,
  });

  final bool available;
  final Uri? origin;
  final MastodonAccount? account;
  final MastodonAccount? archiveAccount;
  final bool archiving;
}

class MastodonArchivePage {
  const MastodonArchivePage(this.posts, this.before);
  final List<MastodonPost> posts;
  final String? before;
}

class MastodonOAuthException implements Exception {
  const MastodonOAuthException(this.statusCode);
  final int statusCode;
}

/// The browser talks exclusively to its authenticated Fogdrop origin. OAuth
/// credentials and tokens are exchanged and held by the Worker, not Dart.
class MastodonOAuthRepository {
  MastodonOAuthRepository(
    this.origin, {
    http.Client? client,
    this.pairedDevice = false,
  }) : _client = client ?? http.Client();

  final Uri origin;
  final http.Client _client;
  final bool pairedDevice;
  static const _base = '/api/v1/mastodon/oauth';

  void dispose() => _client.close();

  Future<Map<String, dynamic>> _request(
    String endpoint, {
    bool post = false,
  }) async {
    final request =
        http.Request(post ? 'POST' : 'GET', origin.resolve(endpoint))
          ..headers['Accept'] = 'application/json'
          ..followRedirects = false;
    final response = await _client
        .send(request)
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200 ||
        !(response.headers['content-type'] ?? '').startsWith(
          'application/json',
        )) {
      await response.stream.listen(null).cancel();
      throw MastodonOAuthException(response.statusCode);
    }
    final bytes = <int>[];
    await for (final chunk in response.stream.timeout(
      const Duration(seconds: 15),
    )) {
      if (bytes.length + chunk.length > 600 * 1024) {
        throw const MastodonOAuthException(502);
      }
      bytes.addAll(chunk);
    }
    final data = jsonDecode(utf8.decode(bytes));
    if (data is! Map<String, dynamic>) throw const MastodonOAuthException(502);
    return data;
  }

  Future<MastodonOAuthStatus> status() async {
    final data = await _request(_base);
    if (data['available'] != true) return const MastodonOAuthStatus();
    final remote = _validOrigin(data['origin']);
    if (remote == null) throw const MastodonOAuthException(502);
    final account = MastodonAccount.parse(data['handle'] as String? ?? '');
    final archive = MastodonAccount.parse(
      data['archive_handle'] as String? ?? '',
    );
    if ((account != null && account.host != remote.host) ||
        (archive != null && archive.host != remote.host)) {
      throw const MastodonOAuthException(502);
    }
    return MastodonOAuthStatus(
      available: true,
      origin: remote,
      account: account,
      archiveAccount: archive,
      archiving: data['archiving'] == true,
    );
  }

  /// The Worker keeps the sign-in in progress, so it can finish in a browser
  /// that has no Fogdrop login, such as the one the Android app opens.
  Future<Uri> authorizationUrl(Uri expectedOrigin) async {
    final data = await _request(
      pairedDevice ? '$_base/start?client=app' : '$_base/start',
      post: true,
    );
    final destination = Uri.tryParse(
      data['authorization_url'] as String? ?? '',
    );
    if (destination == null ||
        !destination.isScheme('https') ||
        destination.origin != expectedOrigin.origin ||
        destination.userInfo.isNotEmpty ||
        destination.path != '/oauth/authorize' ||
        destination.hasFragment ||
        destination.queryParameters['response_type'] != 'code' ||
        destination.queryParameters['code_challenge_method'] != 'S256' ||
        destination.queryParameters['redirect_uri'] !=
            origin.resolve('/api/v1/mastodon/oauth/callback').toString()) {
      throw const MastodonOAuthException(502);
    }
    return destination;
  }

  Future<bool> disconnect() async =>
      (await _request('$_base/disconnect', post: true))['revoked'] == true;

  Future<List<MastodonPost>> posts(MastodonAccount account) async {
    final data = await _request('$_base/posts');
    return _page(data, account).posts;
  }

  Future<MastodonPost> refreshPost(
    MastodonAccount account,
    String postId,
  ) async {
    if (!_validId(postId)) throw ArgumentError.value(postId);
    final data = await _request('$_base/posts/$postId/refresh', post: true);
    final posts = _page(data, account).posts;
    if (posts.length != 1 || posts.single.id != postId) {
      throw const MastodonOAuthException(502);
    }
    return posts.single;
  }

  Future<MastodonArchivePage> archive(
    MastodonAccount account, {
    bool refresh = false,
    String? before,
  }) async {
    final endpoint = refresh
        ? '$_base/archive/refresh'
        : Uri(
            path: '$_base/archive',
            queryParameters: before == null ? null : {'before': before},
          ).toString();
    return _page(await _request(endpoint, post: refresh), account);
  }

  Future<void> removeArchived(String postId) async {
    if (!_validId(postId)) throw ArgumentError.value(postId);
    await _request('$_base/archive/remove/$postId', post: true);
  }

  static bool _validId(String value) =>
      RegExp(r'^[0-9]{1,32}$').hasMatch(value);

  MastodonArchivePage _page(
    Map<String, dynamic> data,
    MastodonAccount account,
  ) {
    final rows = data['items'];
    if (rows is! List || rows.length > 20) {
      throw const MastodonOAuthException(502);
    }
    final posts = [
      for (final row in rows)
        if (row is Map<String, dynamic>)
          if (_post(row, account) case final post?) post,
    ];
    final cursor = data['before'];
    if (cursor != null && (cursor is! String || !_validId(cursor))) {
      throw const MastodonOAuthException(502);
    }
    return MastodonArchivePage(posts, cursor as String?);
  }

  MastodonPost? _post(Map<String, dynamic> row, MastodonAccount account) {
    final visibility = row['visibility'];
    final id = row['id'];
    final rawDate = row['created_at'];
    final date = rawDate is String ? DateTime.tryParse(rawDate) : null;
    if ((visibility != 'public' && visibility != 'private') ||
        id is! String ||
        !RegExp(r'^[0-9]{1,32}$').hasMatch(id) ||
        date == null ||
        row['content'] is! String) {
      return null;
    }
    final text = mastodonPlainText(row['content'] as String);
    final warning = (row['spoiler_text'] as String? ?? '').trim();
    final source = Uri.tryParse(row['url'] as String? ?? '');
    if (text.isEmpty && warning.isEmpty && row['has_attachment'] != true) {
      return null;
    }
    return MastodonPost(
      id: id,
      createdAt: date.toLocal(),
      text: text,
      warning: warning.isEmpty
          ? null
          : String.fromCharCodes(warning.runes.take(240)),
      followersOnly: visibility == 'private',
      sensitive: row['sensitive'] == true,
      archived: row['archived'] == true,
      hasAttachments: row['has_attachment'] == true,
      images: _imageRefs(id, row['image_refs']),
      url:
          source != null &&
              source.isScheme('https') &&
              source.host == account.host &&
              source.port == 443 &&
              source.userInfo.isEmpty
          ? source
          : null,
    );
  }

  List<MastodonImage> _imageRefs(String postId, Object? raw) {
    if (raw is! List) return const [];
    final result = <MastodonImage>[];
    final ids = <String>{};
    for (final ref in raw.take(4)) {
      if (ref is! Map) continue;
      final id = ref['id'];
      if (id is! String || !_validId(id) || !ids.add(id)) continue;
      final alt = ref['alt'];
      result.add(
        MastodonImage.oauth(
          origin.resolve('$_base/images/$postId/$id'),
          alt is String && alt.trim().isNotEmpty
              ? String.fromCharCodes(alt.trim().runes.take(1500))
              : null,
        ),
      );
    }
    return List.unmodifiable(result);
  }

  Future<Uint8List?> loadImage(MastodonImage image) async {
    final url = image.previewUrl;
    if (!image.oauthProxy ||
        url.origin != origin.origin ||
        url.hasQuery ||
        url.hasFragment ||
        !url.path.startsWith('$_base/images/')) {
      return null;
    }
    final parts = url.path.substring('$_base/images/'.length).split('/');
    if (parts.length != 2 || parts.any((part) => !_validId(part))) return null;
    final request = http.Request('GET', url)
      ..headers['Accept'] = 'image/jpeg, image/png'
      ..followRedirects = false;
    final response = await _client
        .send(request)
        .timeout(const Duration(seconds: 12));
    final mime = (response.headers['content-type'] ?? '').split(';').first;
    if (response.statusCode != 200 ||
        (mime != 'image/jpeg' && mime != 'image/png') ||
        (response.contentLength ?? 0) > 512 * 1024) {
      await response.stream.listen(null).cancel();
      return null;
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.stream.timeout(
      const Duration(seconds: 12),
    )) {
      if (bytes.length + chunk.length > 512 * 1024) return null;
      bytes.add(chunk);
    }
    return bytes.isEmpty ? null : bytes.takeBytes();
  }

  static Uri? _validOrigin(Object? raw) {
    final uri = raw is String ? Uri.tryParse(raw) : null;
    return uri != null &&
            uri.isScheme('https') &&
            uri.host.isNotEmpty &&
            uri.port == 443 &&
            uri.userInfo.isEmpty &&
            (uri.path.isEmpty || uri.path == '/') &&
            !uri.hasQuery &&
            !uri.hasFragment
        ? uri
        : null;
  }
}
