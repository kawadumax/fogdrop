import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/providers/app_update_provider.dart';
import 'package:fogdrop/services/app_update_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('fogdrop/app_update');
  final origin = Uri.parse('https://fogdrop.example');
  final apk = List<int>.generate(5000, (i) => i % 251);
  final apkSha = sha256.convert(apk).toString();
  late List<String> calls;
  late Directory cache;

  setUp(() async {
    calls = [];
    cache = await Directory.systemTemp.createTemp('fogdrop-update-test');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          return switch (call.method) {
            'info' => {'package': 'com.example.app', 'versionCode': 2010},
            'canInstall' => true,
            _ => null,
          };
        });
  });
  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    await cache.delete(recursive: true);
  });

  http.Response json(Object body, [int status = 200]) =>
      http.Response(jsonEncode(body), status);

  AppUpdateService service(
    http.Client device, {
    http.Client? public,
    String buildSource = 'worker',
  }) => AppUpdateService(
    origin: origin,
    device: device,
    public: public ?? MockClient((_) async => http.Response('', 500)),
    cacheDirectory: () async => cache,
    buildSource: buildSource,
  );

  Map<String, Object?> latest({
    String package = 'com.example.app',
    int code = 2011,
  }) => {
    'package': package,
    'version_code': code,
    'version_name': '$code',
    'sha256': apkSha,
    'size': apk.length,
    'download_path': '/api/v1/app/update/android/$code.apk',
  };

  test('the Worker offers a newer APK of the same package', () async {
    final updater = service(
      MockClient((request) async {
        expect(request.url.path, '/api/v1/app/update');
        return json({'source': 'worker', 'latest': latest()});
      }),
    );
    final found = await updater.check() as UpdateFound;
    expect(found.update.versionCode, 2011);
    expect(found.update.viaWorker, isTrue);
    expect(
      found.update.download.toString(),
      'https://fogdrop.example/api/v1/app/update/android/2011.apk',
    );
  });

  test('older, equal or other-package builds are not offered', () async {
    for (final body in [
      {'source': 'worker', 'latest': null},
      {'source': 'worker', 'latest': latest(code: 2010)},
      {'source': 'worker', 'latest': latest(package: 'com.other')},
    ]) {
      final updater = service(MockClient((_) async => json(body)));
      expect(await updater.check(), isA<UpToDate>());
    }
  });

  test('off and unset sources', () async {
    expect(
      await service(MockClient((_) async => json({'source': 'off'}))).check(),
      isA<UpdatesOff>(),
    );
    expect(
      await service(
        MockClient((_) async => json({'source': 'app_default'})),
      ).check(),
      isA<UpdatesNotConfigured>(),
    );
    // A Worker from before #111 answers 404: the build default applies.
    expect(
      await service(
        MockClient((_) async => http.Response('', 404)),
        buildSource: 'none',
      ).check(),
      isA<UpdatesOff>(),
    );
  });

  test('GitHub releases, from the Worker or the build default', () async {
    final public = MockClient((request) async {
      expect(
        request.url.toString(),
        'https://api.github.com/repos/owner/repo/releases/latest',
      );
      return json({
        'tag_name': 'v1.2.0',
        'assets': [
          {
            'name': 'fogdrop-android-2012.apk',
            'size': apk.length,
            'digest': 'sha256:$apkSha',
            'browser_download_url':
                'https://github.com/owner/repo/releases/download/v1.2.0/fogdrop-android-2012.apk',
          },
          {
            'name': 'fogdrop-android-2999.apk',
            'size': 1,
            'digest': 'sha256:$apkSha',
            'browser_download_url': 'https://evil.example/x.apk',
          },
          {'name': 'notes.txt'},
        ],
      });
    });
    final fromWorker = service(
      MockClient(
        (_) async => json({'source': 'github', 'repository': 'owner/repo'}),
      ),
      public: public,
    );
    final found = await fromWorker.check() as UpdateFound;
    expect(found.update.versionCode, 2012);
    expect(found.update.versionName, 'v1.2.0');
    expect(found.update.viaWorker, isFalse);
    final fromBuild = service(
      MockClient((_) async => json({'source': 'app_default'})),
      public: public,
      buildSource: 'github:owner/repo',
    );
    expect(await fromBuild.check(), isA<UpdateFound>());
  });

  test('a checked APK goes to the installer; a bad one does not', () async {
    var body = apk;
    final updater = service(
      MockClient((request) async {
        expect(request.url.path, '/api/v1/app/update/android/2011.apk');
        return http.Response.bytes(body, 200);
      }),
    );
    final update = AvailableUpdate(
      versionCode: 2011,
      versionName: '2011',
      sha256: apkSha,
      size: apk.length,
      download: origin.resolve('/api/v1/app/update/android/2011.apk'),
      viaWorker: true,
    );
    final progress = <double>[];
    await updater.install(update, onProgress: progress.add);
    expect(calls, ['install']);
    expect(progress.last, 1.0);

    calls.clear();
    body = [...apk]..[0] = 255;
    await expectLater(updater.install(update), throwsA(isA<UpdateFailed>()));
    expect(calls, isEmpty);
    expect(Directory('${cache.path}/updates').listSync(), isEmpty);
  });
}
