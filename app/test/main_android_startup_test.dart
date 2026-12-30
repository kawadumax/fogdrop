import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fogdrop/providers/drops_provider.dart';
import 'package:fogdrop/providers/native_device_ui_provider.dart';
import 'package:fogdrop/ui/components/drop_glyph.dart';
import 'package:fogdrop/main_android.dart' as preview;
import 'package:fogdrop/ui/layouts/home_layout.dart';
import 'package:fogdrop/ui/pages/all_drops_page.dart';
import 'package:fogdrop/ui/pages/settings_page.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const server = {'fogdrop_server_origin': 'https://fogdrop.invalid'};

void main() {
  testWidgets('a credential saved by the old single-path build is cleared', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(server);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(preview.channel, (call) async {
      calls.add(call.method);
      if (call.method != 'read') return null;
      return jsonEncode({
        'origin': 'https://fogdrop.invalid',
        'sharedDevicePath': false,
        'token': List<String>.filled(43, 'a').join(),
        'expiry': DateTime.now()
            .add(const Duration(hours: 1))
            .millisecondsSinceEpoch,
      });
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(preview.channel, null),
    );
    await tester.pumpWidget(
      preview.createPreviewApp(
        createClient: () =>
            MockClient((_) async => fail('no requests before pairing')),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(calls, ['read', 'clear']);
    expect(find.text('Connection code'), findsOneWidget);
    expect(find.byType(HomeLayout), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('paired Dogfood uses the same navigation and pages as Web', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues(server);
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final token = List<String>.filled(43, 'a').join();
    messenger.setMockMethodCallHandler(preview.channel, (call) async {
      expect(call.method, 'read');
      return jsonEncode({
        'origin': 'https://fogdrop.invalid',
        'sharedDevicePath': true,
        'token': token,
        'expiry': DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch,
      });
    });
    addTearDown(() => messenger.setMockMethodCallHandler(preview.channel, null));
    final requests = <http.Request>[];
    await tester.pumpWidget(preview.createPreviewApp(
      createClient: () => MockClient((request) async {
        requests.add(request);
        final path = request.url.path;
        if (path.contains('/images/')) {
          return http.Response.bytes([137, 80, 78, 71], 200,
            headers: {'content-type': 'image/png'});
        }
        final body = switch (path) {
          '/api/v1/mastodon/oauth' => '{"available":true,"origin":"https://mastodon.example.org","archive_handle":"@owner@mastodon.example.org"}',
          '/api/v1/weather/settings' => '{"enabled":false,"regions":[]}',
          '/api/v1/drop-activity/settings' => '{"enabled":false}',
          '/api/v1/drops/daily' => '{"id":"test-daily","title":"2026-12-10","body":"","tags":[],"is_bookmarked":false,"created_at_ms":1,"updated_at_ms":1,"revision":1,"daily_date":"2026-12-10"}',
          '/api/v1/drops/test-daily' => '{"id":"test-daily","title":"2026-12-10","body":"note","tags":[],"is_bookmarked":false,"created_at_ms":1,"updated_at_ms":2,"revision":2,"daily_date":"2026-12-10"}',
          _ => '{"items":[],"next_cursor":null,"before":null}',
        };
        return http.Response(body, 200,
          headers: {'content-type': 'application/json'});
      }),
    ));
    Future<void> show(Finder widget) async {
      for (var ticks = 0; ticks < 60 && widget.evaluate().isEmpty; ticks++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(widget, findsOneWidget);
    }
    final navigation = find.byKey(const ValueKey('mobile-nav-boundary'));
    await show(navigation);
    expect(find.byType(HomeLayout), findsOneWidget);
    await show(find.text('No fogs yet.'));
    final scope = ProviderScope.containerOf(tester.element(find.byType(HomeLayout)));
    final daily = await tester.runAsync(() => scope.read(dropsProvider.notifier).saveNewDailyNote('2026-12-10', 'note'));
    expect(daily?.id, 'test-daily');
    expect(requests.where((r) => r.url.path == '/api/v1/drops/test-daily').single.method, 'PATCH');
    final native = scope.read(nativeDeviceUiProvider)!;
    final image = '/api/v1/fogs/12345678-1234-4234-8234-123456789abc/images/' + List<String>.filled(64, 'a').join();
    expect(await tester.runAsync(() => native.loadImage(image)), [137, 80, 78, 71]);
    await tester.tap(find.descendant(of: navigation, matching: find.byType(DropGlyph)).first);
    await show(find.byType(AllDropsPage));
    await tester.pump(const Duration(milliseconds: 450));
    expect(requests.any((r) => r.url.path == '/api/v1/drops'), isTrue);
    await tester.pageBack();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.descendant(of: navigation, matching: find.byIcon(Icons.settings)));
    await show(find.byType(SettingsPage));
    await tester.pump(const Duration(milliseconds: 450));
    await tester.scrollUntilVisible(find.text('No saved posts yet'), 130, maxScrolls: 15);
    expect(requests.any((r) => r.url.path == '/api/v1/mastodon/oauth/archive'), isTrue);
    expect(requests.any((r) => r.url.path == '/api/v1/drops/daily'), isTrue);
    expect(requests.every((r) => r.headers['Authorization'] == 'Bearer $token'), isTrue);
    expect(requests.every((r) => r.headers['X-Fogdrop-Device-Api'] == 'shared-v1'), isTrue);
    expect(tester.takeException(), isNull);
  });
  testWidgets('with no server yet, the app asks for one before pairing', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(preview.channel, (call) async {
      calls.add(call.method);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(preview.channel, null),
    );
    final requests = <Uri>[];
    var answer = '{"service":"something-else"}';
    await tester.pumpWidget(
      preview.createPreviewApp(
        createClient: () => MockClient((request) async {
          requests.add(request.url);
          return http.Response(answer, 200);
        }),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byType(preview.ServerHome), findsOneWidget);
    expect(calls, isEmpty);

    final field = find.byKey(const ValueKey('server-url'));
    await tester.enterText(field, 'http://fogdrop.example.com');
    await tester.tap(find.text('Next'));
    await tester.pump();
    expect(requests, isEmpty);
    expect(find.textContaining('https://'), findsWidgets);

    await tester.enterText(field, 'fogdrop.example.com');
    await tester.tap(find.text('Next'));
    await tester.pump();
    await tester.pump();
    expect(
      requests.single.toString(),
      'https://fogdrop.example.com/api/v1/instance',
    );
    expect(
      find.text('This URL does not look like a Fogdrop server.'),
      findsOneWidget,
    );

    answer = '{"service":"fogdrop","device_pairing":true}';
    await tester.tap(find.text('Next'));
    for (
      var ticks = 0;
      ticks < 20 && find.text('Connection code').evaluate().isEmpty;
      ticks++
    ) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('Connection code'), findsOneWidget);
    expect(find.text('fogdrop.example.com'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getString('fogdrop_server_origin'),
      'https://fogdrop.example.com',
    );

    await tester.tap(find.text('Change server'));
    for (
      var ticks = 0;
      ticks < 20 && find.byType(preview.ServerHome).evaluate().isEmpty;
      ticks++
    ) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(preview.ServerHome), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('server-url')))
          .controller!
          .text,
      'https://fogdrop.example.com',
    );
    expect(calls, contains('clear'));
    expect(tester.takeException(), isNull);
  });
}
