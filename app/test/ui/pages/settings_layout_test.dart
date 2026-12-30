import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:fogdrop/providers/drop_activity_provider.dart';
import 'package:fogdrop/providers/ingest_provider.dart';
import 'package:fogdrop/providers/mastodon_oauth_provider.dart';
import 'package:fogdrop/providers/native_device_ui_provider.dart';
import 'package:fogdrop/providers/official_plugin_settings.dart';
import 'package:fogdrop/providers/weather_provider.dart';
import 'package:fogdrop/repositories/drop_activity_repository.dart';
import 'package:fogdrop/repositories/ingest_repository.dart';
import 'package:fogdrop/repositories/mastodon_oauth_repository.dart';
import 'package:fogdrop/repositories/weather_repository.dart';
import 'package:fogdrop/theme/app_palette.dart';
import 'package:fogdrop/ui/components/settings_section.dart';
import 'package:fogdrop/ui/pages/settings_page.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response _json(Object body) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

final _origin = Uri.https('fogdrop.invalid');

final _client = MockClient((r) async {
  final path = r.url.path;
  if (path.endsWith('/weather/settings')) {
    return _json({
      'enabled': true,
      'region': 'fukuoka',
      'regions': [
        {'id': 'fukuoka', 'ja': '福岡市', 'en': 'Fukuoka'},
      ],
    });
  }
  if (path.contains('drop-activity')) return _json({'enabled': true});
  if (path.endsWith('ingest-tokens')) {
    return _json({
      'tokens': [
        {
          'id': 'BBBBBBBBBBBBBBBBBBBBBB',
          'label': 'AIのまとめ',
          'source': {'id': 'ingest:ai', 'label': 'ai', 'enabled': true},
          'created_at_ms': 1,
          'last_used_at_ms': null,
        },
      ],
      'sources': [
        {'id': 'ingest:ai', 'label': 'ai', 'enabled': true},
      ],
    });
  }
  if (path.endsWith('/mastodon/oauth')) {
    return _json({
      'available': true,
      'origin': 'https://mastodon.social',
      'handle': '@owner@mastodon.social',
      'archiving': true,
    });
  }
  return _json({'items': []});
});

/// The settings page as the paired Android app shows it.
Widget _pairedApp() => ProviderScope(
  overrides: [
    weatherRepositoryProvider.overrideWithValue(
      WeatherRepository(origin: _origin, client: _client),
    ),
    dropActivityRepositoryProvider.overrideWithValue(
      DropActivityRepository(origin: _origin, client: _client),
    ),
    ingestRepositoryProvider.overrideWithValue(
      IngestRepository(origin: _origin, client: _client),
    ),
    mastodonOAuthRepositoryProvider.overrideWithValue(
      MastodonOAuthRepository(_origin, client: _client, pairedDevice: true),
    ),
    dailyNoteAvailableProvider.overrideWithValue(true),
    nativeDeviceUiProvider.overrideWithValue(
      NativeDeviceUi(
        origin: _origin,
        disconnect: () async {},
        loadImage: (_) async => Uint8List(0),
      ),
    ),
  ],
  child: MaterialApp(
    theme: buildAppTheme(AppPalette.standard, Brightness.light),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('ja'),
    home: const SettingsPage(),
  ),
);

Future<void> _pumpLoaded(WidgetTester t) async {
  await t.pumpWidget(_pairedApp());
  // The repositories answer through real futures; let them finish.
  for (var i = 0; i < 8; i++) {
    await t.runAsync(() => Future<void>.delayed(Duration.zero));
    await t.pump(const Duration(milliseconds: 50));
  }
  await t.pumpAndSettle();
}

double _textStart(WidgetTester t, String text) =>
    t.getTopLeft(find.text(text)).dx;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('each group appears once and unfinished rows are hidden', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(412, 4000);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    await _pumpLoaded(t);

    for (final heading in [
      '外観',
      '言語・地域',
      '公式プラグイン',
      '外部からの投稿',
      '端末の接続',
      '情報',
    ]) {
      expect(find.text(heading), findsOneWidget, reason: heading);
    }
    expect(find.byType(SettingsSection), findsNWidgets(6));
    expect(find.text('プライバシーポリシー'), findsOneWidget);
    for (final unfinished in ['データインポート', 'リマインダー通知', 'アプリロック', '未実装']) {
      expect(find.textContaining(unfinished), findsNothing);
    }
    // The paired app cannot clear the server, so it has no data group.
    expect(find.text('データ'), findsNothing);
  });

  testWidgets('rows that belong to the row above line up with its text', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(412, 4000);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    await _pumpLoaded(t);

    final text = _textStart(t, '天気');
    expect(text, settingsTextInset);
    for (final row in [
      '予報を見る都市',
      '連携したアカウントの投稿を再取得',
      'Mastodonの連携を解除',
      'AIのまとめ',
      'トークンを発行',
      '接続を解除',
    ]) {
      expect(_textStart(t, row), text, reason: row);
    }

    final error = Theme.of(t.element(find.text('接続を解除'))).colorScheme.error;
    for (final row in ['接続を解除', 'Mastodonの連携を解除']) {
      final style = t.widget<RichText>(
        find.descendant(of: find.text(row), matching: find.byType(RichText)),
      );
      expect(style.text.style?.color, error, reason: row);
    }
  });

  testWidgets('the weekday and daily note plugins have their own icons', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(412, 4000);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    await _pumpLoaded(t);

    expect(find.byIcon(Icons.extension_outlined), findsNothing);
    expect(find.byIcon(Icons.calendar_view_week_outlined), findsOneWidget);
    expect(find.byIcon(Icons.today_outlined), findsOneWidget);
    expect(find.byIcon(Icons.lock_outline), findsNothing);
  });
}
