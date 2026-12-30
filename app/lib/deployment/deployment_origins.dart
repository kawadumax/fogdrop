/// Origins of the maintainer's own preview and Dogfood deployments, given at
/// build time with `--dart-define`. A build without them (any self-hosted
/// build) treats every origin as a normal deployment.
const previewOrigin = String.fromEnvironment('FOGDROP_PREVIEW_ORIGIN');
const dogfoodOrigin = String.fromEnvironment('FOGDROP_DOGFOOD_ORIGIN');

/// The host of [origin], or null when no origin was given.
String? hostOf(String origin) =>
    origin.isEmpty ? null : Uri.tryParse(origin)?.host;
