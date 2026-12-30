import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../providers/app_update_provider.dart';

/// Where the app looks for updates when its Worker doesn't say (#111):
/// `worker` (only the Worker's answer counts), `github:<owner>/<repo>` (that
/// public repository's latest release) or `none`. Set it at build time with
/// `--dart-define=FOGDROP_UPDATE_SOURCE=...`.
const buildUpdateSource = String.fromEnvironment(
  'FOGDROP_UPDATE_SOURCE',
  defaultValue: 'worker',
);

/// Name of a release APK in a GitHub release: `fogdrop-android-<versionCode>.apk`.
final githubApkName = RegExp(r'^fogdrop-android-([1-9][0-9]{0,9})\.apk$');
final _repo = RegExp(r'^[A-Za-z0-9_.-]{1,100}/[A-Za-z0-9_.-]{1,100}$');
final _sha256 = RegExp(r'^[0-9a-f]{64}$');
const _workerDownload = '/api/v1/app/update/android/';
const _maxApkBytes = 256 * 1024 * 1024;

class UpdateFailed implements Exception {
  const UpdateFailed(this.reason);
  final String reason;
  @override
  String toString() => 'UpdateFailed($reason)';
}

class AppUpdateService implements AppUpdater {
  AppUpdateService({
    required Uri origin,
    required http.Client device,
    http.Client? public,
    MethodChannel channel = const MethodChannel('fogdrop/app_update'),
    Future<Directory> Function()? cacheDirectory,
    String buildSource = buildUpdateSource,
  }) : _origin = origin,
       _device = device,
       _public = public ?? http.Client(),
       _channel = channel,
       _cacheDirectory = cacheDirectory ?? getTemporaryDirectory,
       _buildSource = buildSource;

  final Uri _origin;
  final http.Client _device;
  final http.Client _public;
  final MethodChannel _channel;
  final Future<Directory> Function() _cacheDirectory;
  final String _buildSource;

  void dispose() {
    _device.close();
    _public.close();
  }

  Future<({String package, int versionCode})> _installed() async {
    final info = await _channel.invokeMapMethod<String, Object?>('info');
    final package = info?['package'];
    final code = info?['versionCode'];
    if (package is! String || code is! int) throw const UpdateFailed('info');
    return (package: package, versionCode: code);
  }

  @override
  Future<int> installedVersion() async => (await _installed()).versionCode;

  @override
  Future<bool> canInstall() async =>
      await _channel.invokeMethod<bool>('canInstall') ?? false;

  @override
  Future<void> openInstallPermission() =>
      _channel.invokeMethod<void>('openInstallPermission');

  @override
  Future<UpdateCheck> check() async {
    final installed = await _installed();
    final answer = await _askWorker();
    switch (answer?['source']) {
      case 'worker':
        return _fromWorker(answer!['latest'], installed);
      case 'github':
        return _fromGitHub(answer!['repository'], installed.versionCode);
      case 'off':
        return const UpdatesOff();
      case 'app_default' || null:
        return _fromBuild(installed.versionCode);
      default:
        throw const UpdateFailed('source');
    }
  }

  /// The Worker's answer, or null when the Worker predates #111 (404).
  Future<Map<String, dynamic>?> _askWorker() async {
    final http.Response response;
    try {
      response = await _device
          .get(
            _origin.resolve('/api/v1/app/update'),
            headers: {'Accept': 'application/json'},
          )
          .timeout(const Duration(seconds: 12));
    } on Exception {
      throw const UpdateFailed('network');
    }
    if (response.statusCode == 404) return null;
    if (response.statusCode != 200) throw const UpdateFailed('worker');
    final value = _json(response);
    if (value is! Map<String, dynamic>) throw const UpdateFailed('worker');
    return value;
  }

  Future<UpdateCheck> _fromBuild(int installed) async {
    if (_buildSource == 'none') return const UpdatesOff();
    if (_buildSource.startsWith('github:')) {
      return _fromGitHub(_buildSource.substring('github:'.length), installed);
    }
    return const UpdatesNotConfigured();
  }

  UpdateCheck _fromWorker(
    Object? latest,
    ({String package, int versionCode}) installed,
  ) {
    if (latest == null) return const UpToDate();
    if (latest is! Map) throw const UpdateFailed('worker');
    final code = latest['version_code'];
    final name = latest['version_name'];
    final sha = latest['sha256'];
    final size = latest['size'];
    final path = latest['download_path'];
    if (code is! int ||
        name is! String ||
        sha is! String ||
        !_sha256.hasMatch(sha) ||
        size is! int ||
        size <= 0 ||
        size > _maxApkBytes ||
        path is! String ||
        path != '$_workerDownload$code.apk') {
      throw const UpdateFailed('worker');
    }
    // An APK for another package (e.g. the preview build) is never offered.
    if (latest['package'] != installed.package ||
        code <= installed.versionCode) {
      return const UpToDate();
    }
    return UpdateFound(
      AvailableUpdate(
        versionCode: code,
        versionName: name,
        sha256: sha,
        size: size,
        download: _origin.resolve(path),
        viaWorker: true,
      ),
    );
  }

  Future<UpdateCheck> _fromGitHub(Object? repository, int installed) async {
    if (repository is! String || !_repo.hasMatch(repository)) {
      throw const UpdateFailed('repository');
    }
    final http.Response response;
    try {
      response = await _public
          .get(
            Uri.https('api.github.com', '/repos/$repository/releases/latest'),
            headers: {'Accept': 'application/vnd.github+json'},
          )
          .timeout(const Duration(seconds: 12));
    } on Exception {
      throw const UpdateFailed('network');
    }
    // No published release yet.
    if (response.statusCode == 404) return const UpToDate();
    if (response.statusCode != 200) throw const UpdateFailed('github');
    final release = _json(response);
    if (release is! Map) throw const UpdateFailed('github');
    final assets = release['assets'];
    if (assets is! List) throw const UpdateFailed('github');
    AvailableUpdate? best;
    for (final asset in assets) {
      if (asset is! Map) continue;
      final match = githubApkName.firstMatch('${asset['name']}');
      final digest = asset['digest'];
      final size = asset['size'];
      final url = Uri.tryParse('${asset['browser_download_url']}');
      if (match == null ||
          digest is! String ||
          !digest.startsWith('sha256:') ||
          !_sha256.hasMatch(digest.substring(7)) ||
          size is! int ||
          size <= 0 ||
          size > _maxApkBytes ||
          url == null ||
          url.scheme != 'https' ||
          url.host != 'github.com') {
        continue;
      }
      final code = int.parse(match.group(1)!);
      if (best != null && best.versionCode >= code) continue;
      best = AvailableUpdate(
        versionCode: code,
        versionName: '${release['tag_name'] ?? code}',
        sha256: digest.substring(7),
        size: size,
        download: url,
        viaWorker: false,
      );
    }
    if (best == null || best.versionCode <= installed) return const UpToDate();
    return UpdateFound(best);
  }

  Object? _json(http.Response response) {
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      return null;
    }
  }

  @override
  Future<void> install(
    AvailableUpdate update, {
    void Function(double progress)? onProgress,
  }) async {
    final folder = Directory('${(await _cacheDirectory()).path}/updates');
    // Only one APK is kept: an earlier download is removed first.
    if (await folder.exists()) await folder.delete(recursive: true);
    await folder.create(recursive: true);
    final file = File('${folder.path}/fogdrop-${update.versionCode}.apk');
    try {
      await _download(update, file, onProgress);
      await _channel.invokeMethod<void>('install', file.path);
    } catch (_) {
      if (await file.exists()) await file.delete();
      rethrow;
    }
  }

  Future<void> _download(
    AvailableUpdate update,
    File file,
    void Function(double progress)? onProgress,
  ) async {
    final client = update.viaWorker ? _device : _public;
    final http.StreamedResponse response;
    try {
      response = await client
          .send(http.Request('GET', update.download))
          .timeout(const Duration(seconds: 30));
    } on Exception {
      throw const UpdateFailed('network');
    }
    if (response.statusCode != 200) {
      await response.stream.listen(null).cancel();
      throw const UpdateFailed('download');
    }
    final digest = _DigestSink();
    final hash = sha256.startChunkedConversion(digest);
    final sink = file.openWrite();
    var received = 0;
    try {
      await for (final chunk in response.stream.timeout(
        const Duration(seconds: 60),
      )) {
        received += chunk.length;
        if (received > update.size) throw const UpdateFailed('size');
        hash.add(chunk);
        sink.add(chunk);
        onProgress?.call(received / update.size);
      }
    } on TimeoutException {
      throw const UpdateFailed('network');
    } on http.ClientException {
      throw const UpdateFailed('network');
    } finally {
      await sink.close();
    }
    hash.close();
    if (received != update.size) throw const UpdateFailed('size');
    if (digest.value.toString() != update.sha256) {
      throw const UpdateFailed('sha256');
    }
  }
}

class _DigestSink implements Sink<Digest> {
  late Digest value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}
