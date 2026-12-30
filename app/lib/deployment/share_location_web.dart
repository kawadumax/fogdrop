import 'package:web/web.dart' as web;

Uri? takeShareLocation() {
  final uri = Uri.base;
  final params = Map<String, List<String>>.of(uri.queryParametersAll);
  var found = false;
  for (final key in ['fog_share_url', 'fog_share_title', 'fog_share_text']) {
    if (params.remove(key) != null) found = true;
  }
  if (!found) return null;
  final cleaned = uri.replace(queryParameters: params);
  web.window.history.replaceState(
    web.window.history.state,
    '',
    cleaned.toString(),
  );
  return uri;
}
