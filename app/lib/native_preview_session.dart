import 'dart:convert';

import 'package:http/http.dart' as http;

import 'deployment/server_origin.dart';

typedef Credential = ({String token, int expiry});

abstract interface class Vault {
  Future<Credential?> read();
  Future<void> write(Credential entry);
  Future<void> clear();
}

class ApiFailure implements Exception {
  const ApiFailure(this.status);
  final int status;
}

/// Pairing and the saved device credential for the paired Android app.
class Session {
  Session(this.origin, this.vault, this.httpClient, {DateTime Function()? now})
    : now = now ?? DateTime.now {
    if (!isServerOrigin(origin, allowRootPath: true)) {
      throw ArgumentError('Expected an HTTPS origin (or HTTP on this machine)');
    }
  }
  final Uri origin;
  final Vault vault;
  final http.Client httpClient;
  final DateTime Function() now;
  static final secret = RegExp(r'^[A-Za-z0-9_-]{43}$');

  Future<Credential?> current() async {
    final entry = await vault.read();
    if (entry == null) return null;
    if (entry.expiry <= now().millisecondsSinceEpoch ||
        !secret.hasMatch(entry.token)) {
      await vault.clear();
      return null;
    }
    _knownExpiry = entry.expiry;
    return entry;
  }

  /// Saves a later expiry that the server reported for [token] (#204). It is
  /// ignored for another token, for an earlier date, or for a date beyond one
  /// token lifetime from now.
  Future<void> extend(String token, int expiresAtMs) async {
    // Every device response carries the expiry; skip the vault when it is
    // not news.
    final known = _knownExpiry;
    if (known != null && expiresAtMs <= known) return;
    final entry = await vault.read();
    if (entry == null || entry.token != token) return;
    final now = this.now().millisecondsSinceEpoch;
    if (expiresAtMs <= entry.expiry ||
        expiresAtMs > now + maxLifetime.inMilliseconds) {
      return;
    }
    await vault.write((token: token, expiry: expiresAtMs));
    _knownExpiry = expiresAtMs;
  }

  int? _knownExpiry;

  /// The Worker issues and extends tokens for 30 days; a little slack covers
  /// clock differences.
  static const maxLifetime = Duration(days: 31);

  Future<void> pair(String code) async {
    if (!secret.hasMatch(code)) throw const ApiFailure(400);
    final response = await _post('/api/v1/device-session', {'code': code});
    if (response.statusCode != 201) throw ApiFailure(response.statusCode);
    final value = jsonDecode(utf8.decode(response.bodyBytes));
    if (value is! Map ||
        value['token'] is! String ||
        !secret.hasMatch(value['token'] as String) ||
        value['expires_at_ms'] is! int ||
        (value['expires_at_ms'] as int) <= now().millisecondsSinceEpoch) {
      throw const ApiFailure(502);
    }
    await vault.write((
      token: value['token'] as String,
      expiry: value['expires_at_ms'] as int,
    ));
    _knownExpiry = value['expires_at_ms'] as int;
  }

  Future<http.Response> _post(String path, Map<String, String> payload) async {
    final request = http.Request('POST', origin.resolve(path))
      ..followRedirects = false
      ..headers['Content-Type'] = 'application/json'
      ..body = jsonEncode(payload);
    return (() async => http.Response.fromStream(
      await httpClient.send(request),
    ))().timeout(const Duration(seconds: 20));
  }
}
