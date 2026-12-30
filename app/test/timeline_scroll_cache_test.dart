import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/providers/native_device_ui_provider.dart';
import 'package:fogdrop/providers/weather_provider.dart';
import 'package:fogdrop/repositories/weather_repository.dart';
import 'package:fogdrop/ui/components/hosted_fog_images.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

// A 1x1 PNG.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

void main() {
  test('a past day\'s weather is asked for once per session', () async {
    var refreshes = 0;
    final api = WeatherRepository(
      origin: Uri.https('fogdrop.invalid'),
      client: MockClient((r) async {
        if (r.url.path.endsWith('/refresh')) refreshes++;
        final data = r.url.path.endsWith('/settings')
            ? {'enabled': true, 'region': 'fukuoka', 'regions': []}
            : {'item': null};
        return http.Response(
          jsonEncode(data),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    addTearDown(api.dispose);
    final container = ProviderContainer(
      overrides: [weatherRepositoryProvider.overrideWithValue(api)],
    );
    addTearDown(container.dispose);
    // Keep the settings alive, as the Timeline does.
    container.listen(weatherSettingsProvider, (_, _) {});

    Future<void> showThenHide(String day) async {
      final sub = container.listen(weatherDayProvider(day), (_, _) {});
      await container.read(weatherDayProvider(day).future);
      sub.close();
      await Future<void>.delayed(Duration.zero);
    }

    await showThenHide('2020-01-05');
    await showThenHide('2020-01-05');
    expect(refreshes, 1);

    final today = weatherToday();
    await showThenHide(today);
    await showThenHide(today);
    expect(refreshes, 3, reason: "today's weather may still change");
  });

  testWidgets('a photo scrolled back into view is not downloaded again', (
    tester,
  ) async {
    const path =
        '/api/v1/fogs/0f8fad5b-d9cb-469f-a165-70867728950e/images/'
        '1111111111111111111111111111111111111111111111111111111111111111';
    var loads = 0;
    Widget gallery() => ProviderScope(
      overrides: [
        nativeDeviceUiProvider.overrideWithValue(
          NativeDeviceUi(
            origin: Uri.https('fogdrop.invalid'),
            disconnect: () async {},
            loadImage: (_) async {
              loads++;
              return Uint8List.fromList(_png);
            },
          ),
        ),
      ],
      child: const MaterialApp(
        home: Scaffold(body: HostedFogImageGallery(paths: [path])),
      ),
    );

    await tester.pumpWidget(gallery());
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(gallery());
    // Drawn in the first frame, without a loading spinner.
    expect(find.byType(CircularProgressIndicator), findsNothing);
    final image = tester.widget<Image>(find.byType(Image));
    expect(image.image, isA<ResizeImage>());
    expect(loads, 1);
  });
}
