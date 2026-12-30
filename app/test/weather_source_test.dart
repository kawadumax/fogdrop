import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:fogdrop/providers/weather_provider.dart';
import 'package:fogdrop/providers/fogs_provider.dart';
import 'package:fogdrop/models/timeline_item.dart';
import 'package:fogdrop/ui/components/fog_timeline.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fogdrop/repositories/weather_repository.dart';
import 'package:fogdrop/ui/components/weather_source.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _region = {'id': 'fukuoka', 'ja': '福岡市', 'en': 'Fukuoka'};

class _EmptyFogs extends FogsNotifier {
  @override
  List<TimelineItem> build() => const [];
}

void main() {
  testWidgets('Timeline shows recorded weather on a day without any Fog', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final now = DateTime.now();
    final month = weatherMonth(now);
    final api = WeatherRepository(
      origin: Uri.https('fogdrop.invalid'),
      client: MockClient((r) async {
        final data = r.url.path.endsWith('/settings')
            ? {
                'enabled': true,
                'region': 'fukuoka',
                'regions': [_region],
              }
            : {
                'items': r.url.queryParameters['month'] == month
                    ? [
                        {
                          'day': '$month-01',
                          'payload_version': 1,
                          'region': _region,
                          'payload': {
                            'weather_code': 0,
                            'high_c': 14.0,
                            'low_c': 7.0,
                            'estimate': true,
                          },
                        },
                      ]
                    : [],
              };
        return http.Response(
          jsonEncode(data),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    addTearDown(api.dispose);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          fogsProvider.overrideWith(_EmptyFogs.new),
          weatherRepositoryProvider.overrideWithValue(api),
        ],
        child: const MaterialApp(
          locale: Locale('ja'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: FogTimeline()),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.byType(DateSeparator), findsOneWidget);
    expect(find.byType(WeatherSourceCard), findsOneWidget);
    expect(find.text('No fogs yet.'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'choosing a city enables weather and starts only the explicit refresh',
    (t) async {
      var enabled = false;
      String? region;
      var refreshes = 0;
      final api = WeatherRepository(
        origin: Uri.https('fogdrop.invalid'),
        client: MockClient((r) async {
          expect(r.url.host, 'fogdrop.invalid');
          if (r.url.path.endsWith('/refresh')) {
            expect(r.method, 'POST');
            refreshes++;
            return http.Response('{"item":null}', 200);
          }
          if (r.method == 'PUT') {
            final data = jsonDecode(r.body) as Map;
            enabled = data['enabled'] as bool;
            region = data['region'] as String?;
            return http.Response('', 204);
          }
          return http.Response(
            jsonEncode({
              'enabled': enabled,
              'region': region,
              'regions': [_region],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      addTearDown(api.dispose);
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 720);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(
        ProviderScope(
          overrides: [weatherRepositoryProvider.overrideWithValue(api)],
          child: const MaterialApp(
            locale: Locale('ja'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: WeatherPluginSettings()),
          ),
        ),
      );
      await t.pumpAndSettle();
      final toggle = find.byKey(const ValueKey('official-plugin-weather'));
      expect(t.widget<SwitchListTile>(toggle).value, false);
      expect(refreshes, 0);
      await t.tap(toggle);
      await t.pumpAndSettle();
      expect(enabled, false);
      await t.tap(find.text('福岡市'));
      await t.pumpAndSettle();
      expect(enabled, true);
      expect(region, 'fukuoka');
      expect(refreshes, 1);
      expect(t.widget<SwitchListTile>(toggle).value, true);
      await t.tap(toggle);
      await t.pumpAndSettle();
      expect(enabled, false);
      expect(refreshes, 1);
      expect(t.takeException(), isNull);
    },
  );

  for (final (width, brightness) in [
    (320.0, Brightness.dark),
    (1280.0, Brightness.light),
  ]) {
    testWidgets('weather state is distinctly legible at $width', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 720);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      for (final (code, condition) in [
        (0, '晴れ'),
        (2, '晴れ時々くもり'),
        (3, 'くもり'),
        (45, '霧'),
        (61, '雨'),
        (71, '雪'),
        (95, '雷雨'),
      ]) {
        await t.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness),
            locale: const Locale('ja'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: WeatherSourceCard(
                entry: WeatherEntry(
                  day: DateTime(2026, 12, 6),
                  region: const WeatherRegion('fukuoka', '福岡市', 'Fukuoka'),
                  code: code,
                  high: 21,
                  low: 17,
                  estimate: false,
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        final label = find.text(condition);
        final temperature = find.text('最高 21℃ / 最低 17℃');
        expect(label, findsOneWidget);
        expect(temperature, findsOneWidget);
        final rainCloud = find.byKey(const ValueKey('weather-rain-mark'));
        if (code == 61) {
          expect(rainCloud, findsOneWidget);
          expect(t.getSize(rainCloud), const Size.square(30));
          expect(
            t.getTopLeft(label).dx,
            greaterThan(t.getTopRight(rainCloud).dx),
          );
          final horizontalGap =
              t.getTopLeft(temperature).dx - t.getTopRight(label).dx;
          final wrappedBelow =
              t.getTopLeft(temperature).dy > t.getBottomLeft(label).dy;
          expect(horizontalGap >= 12 || wrappedBelow, isTrue);
        } else {
          expect(rainCloud, findsNothing);
        }
        expect(t.takeException(), isNull);
      }
    });
  }

  testWidgets('historical card labels estimates and fits a narrow viewport', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 720);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      MaterialApp(
        locale: const Locale('ja'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: WeatherSourceCard(
            entry: WeatherEntry(
              day: DateTime(2026, 12, 6),
              region: const WeatherRegion('fukuoka', '福岡市', 'Fukuoka'),
              code: 0,
              high: 14.3,
              low: 7.1,
              estimate: true,
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.byIcon(Icons.wb_sunny_outlined), findsOneWidget);
    expect(find.text('天気 · 福岡市 · 過去の天気（推定）'), findsOneWidget);
    expect(find.text('最高 14℃ / 最低 7℃'), findsOneWidget);
    expect(find.text('Open-Meteo'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
