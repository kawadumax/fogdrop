import 'package:http/http.dart' as http;

/// JSON transport for the paired Android app. It sends the app's requests to
/// the same `/api/v1` paths as the Web app, with the device token.
/// The browser keeps using its existing client and session.
class DeviceFogHttpClient extends http.BaseClient {
  DeviceFogHttpClient({
    required Uri origin,
    required Future<String?> Function() readToken,
    required http.Client transport,
    Future<void> Function()? onUnauthorized,
    Future<void> Function(String token, int expiresAtMs)? onTokenExpiry,
  }) : _origin = _validatedOrigin(origin),
       _readToken = readToken,
       _transport = transport,
       _onUnauthorized = onUnauthorized,
       _onTokenExpiry = onTokenExpiry;

  /// The Worker's answer to when the token now expires (#204).
  static const expiresHeader = 'x-fogdrop-token-expires';

  static final _tokenPattern = RegExp(r'^[A-Za-z0-9_-]{43}$');
  final String _origin;
  final Future<String?> Function() _readToken;
  final http.Client _transport;
  final Future<void> Function()? _onUnauthorized;
  final Future<void> Function(String token, int expiresAtMs)? _onTokenExpiry;

  static String _validatedOrigin(Uri uri) {
    if (uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        (uri.path.isNotEmpty && uri.path != '/') ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw ArgumentError('The device API requires an HTTPS origin');
    }
    return uri.origin;
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final url = request.url;
    // The token only ever goes to the paired server over HTTPS. Which routes a
    // device may use is the server's decision, so a new API needs no change
    // here.
    if (url.scheme != 'https' ||
        !url.hasAuthority ||
        url.userInfo.isNotEmpty ||
        url.hasFragment ||
        url.origin != _origin) {
      throw http.ClientException('Request is outside the device API');
    }
    if (request is! http.Request || !url.path.startsWith('/api/v1/')) {
      throw http.ClientException('Invalid device request');
    }

    final token = await _readToken();
    if (token == null || token.length != 43 || !_tokenPattern.hasMatch(token)) {
      throw http.ClientException('Device authentication is required');
    }

    request.followRedirects = false;
    request.headers.remove('Cookie');
    request.headers['X-Fogdrop-Device-Api'] = 'shared-v1';
    request.headers['Authorization'] = 'Bearer $token';
    final response = await _transport.send(request);
    if (response.statusCode == 401) {
      await _onUnauthorized?.call();
    } else {
      final expires = int.tryParse(response.headers[expiresHeader] ?? '');
      if (expires != null) {
        // Keeping a longer expiry is best effort; the request itself worked.
        try {
          await _onTokenExpiry?.call(token, expires);
        } catch (_) {}
      }
    }
    return response;
  }

  @override
  void close() => _transport.close();
}
