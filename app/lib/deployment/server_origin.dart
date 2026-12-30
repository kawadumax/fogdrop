import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// The Worker the Android app talks to (#146).
///
/// A build may give one with `--dart-define=FOGDROP_ANDROID_PREVIEW_ORIGIN`
/// ([buildServerOrigin]); it is then the default and the app connects with no
/// setup. Without it, the app asks for the server's address on first start.
/// An address chosen in the app is kept on the device and wins over the
/// build's.

/// The server address a build was given, or null for none.
Uri? get buildServerOrigin => parseServerOrigin(_buildServerOrigin);
const _buildServerOrigin = String.fromEnvironment(
  'FOGDROP_ANDROID_PREVIEW_ORIGIN',
);

/// Hosts that may use plain `http://`, only for trying a Worker on this
/// machine (`wrangler dev`). Every other server needs `https://`.
const _localHosts = {'localhost', '127.0.0.1'};

/// Reads a server address the way a person types it: `https://` is added when
/// no scheme is given, and one trailing `/` is dropped. Returns the origin
/// (scheme, host and port only), or null when it is not one: another scheme,
/// `http://` to a host that is not local, or a user name, path, query or
/// fragment.
Uri? parseServerOrigin(String input) {
  var text = input.trim();
  if (text.isEmpty || text.contains(RegExp(r'\s'))) return null;
  if (!text.contains('://')) text = 'https://$text';
  final uri = Uri.tryParse(text);
  if (uri == null || !isServerOrigin(uri, allowRootPath: true)) return null;
  return Uri(scheme: uri.scheme, host: uri.host, port: uri.port);
}

/// Whether [uri] is a server origin the app may talk to. See
/// [parseServerOrigin].
bool isServerOrigin(Uri uri, {bool allowRootPath = false}) {
  final scheme = uri.scheme.toLowerCase();
  final host = uri.host.toLowerCase();
  if (host.isEmpty || uri.userInfo.isNotEmpty) return false;
  if (uri.hasQuery || uri.hasFragment) return false;
  if (uri.path.isNotEmpty && !(allowRootPath && uri.path == '/')) {
    return false;
  }
  return scheme == 'https' || (scheme == 'http' && _localHosts.contains(host));
}

/// The text shown for [origin]: the host, with the port when it is not the
/// scheme's default.
String serverLabel(Uri origin) =>
    origin.hasPort && origin.port != (origin.scheme == 'http' ? 80 : 443)
    ? '${origin.host}:${origin.port}'
    : origin.host;

/// The server address chosen in the app, kept on this device.
class ServerOriginStore {
  const ServerOriginStore();

  static const _key = 'fogdrop_server_origin';

  Future<Uri?> read() async {
    final prefs = await SharedPreferences.getInstance();
    final value = prefs.getString(_key);
    return value == null ? null : parseServerOrigin(value);
  }

  Future<void> write(Uri origin) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, origin.toString());
  }
}

/// What a server answered when the app checked it.
enum ServerCheck {
  /// A Fogdrop Worker that lets apps connect with a connection code.
  ok,

  /// A Fogdrop Worker whose settings do not let apps connect yet.
  noAppConnections,

  /// Something answered, but not a Fogdrop Worker.
  notFogdrop,

  /// Nothing answered in time, or the connection failed.
  unreachable,
}

/// Asks [origin] whether it is a Fogdrop Worker, through its public
/// `/api/v1/instance` endpoint. Nothing about the user is sent.
Future<ServerCheck> checkServer(Uri origin, http.Client client) async {
  final request = http.Request('GET', origin.resolve('/api/v1/instance'))
    ..followRedirects = false
    ..headers['Accept'] = 'application/json';
  final http.Response response;
  try {
    response = await http.Response.fromStream(
      await client.send(request),
    ).timeout(const Duration(seconds: 15));
  } on Exception {
    return ServerCheck.unreachable;
  }
  if (response.statusCode != 200) return ServerCheck.notFogdrop;
  final Object? value;
  try {
    value = jsonDecode(utf8.decode(response.bodyBytes));
  } on FormatException {
    return ServerCheck.notFogdrop;
  }
  if (value is! Map || value['service'] != 'fogdrop') {
    return ServerCheck.notFogdrop;
  }
  return value['device_pairing'] == true
      ? ServerCheck.ok
      : ServerCheck.noAppConnections;
}
