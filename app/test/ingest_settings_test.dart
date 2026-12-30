import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:fogdrop/providers/ingest_provider.dart';
import 'package:fogdrop/repositories/ingest_repository.dart';
import 'package:fogdrop/ui/components/ingest_settings.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _secret = 'fdi_AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA';
const _tokenId = 'BBBBBBBBBBBBBBBBBBBBBB';

http.Response _json(Object body, int status) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  test('manages tokens and sources under /api/v1', () async {
    final paths = <String>[];
    final api = IngestRepository(
      origin: Uri.https('fogdrop.invalid'),
      client: MockClient((request) async {
        paths.add('${request.method} ${request.url.path}');
        if (request.method == 'PATCH') {
          return http.Response(
            jsonEncode({'id': 'ingest:ai', 'label': 'AI', 'enabled': false}),
            200,
          );
        }
        return http.Response(jsonEncode({'tokens': [], 'sources': []}), 200);
      }),
    );
    addTearDown(api.dispose);
    await api.overview();
    final source = await api.setSourceEnabled('ai', false);
    expect(source.enabled, isFalse);
    expect(paths, [
      'GET /api/v1/ingest-tokens',
      'PATCH /api/v1/ingest-sources/ai',
    ]);
    expect(
      api.postUrl.toString(),
      'https://fogdrop.invalid/api/v1/ingest/fogs',
    );
  });

  test('source IDs follow the server rule', () {
    expect(validIngestSlug('ai'), isTrue);
    expect(validIngestSlug('daily-summary'), isTrue);
    expect(validIngestSlug('-ai'), isFalse);
    expect(validIngestSlug('AI'), isFalse);
    expect(validIngestSlug('a' * 33), isFalse);
  });

  testWidgets('lists, issues once and revokes', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(480, 1400);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    var enabled = true;
    var tokens = <Map<String, Object?>>[];
    final posted = <Map<String, Object?>>[];
    final revoked = <String>[];
    Map<String, Object?> source() => {
      'id': 'ingest:ai',
      'label': 'AIのまとめ',
      'enabled': enabled,
    };
    final api = IngestRepository(
      origin: Uri.https('fogdrop.invalid'),
      client: MockClient((request) async {
        final path = request.url.path;
        switch ((request.method, path)) {
          case ('GET', '/api/v1/ingest-tokens'):
            return _json({
              'tokens': tokens,
              'sources': [source()],
            }, 200);
          case ('PATCH', '/api/v1/ingest-sources/ai'):
            enabled = (jsonDecode(request.body) as Map)['enabled'] as bool;
            return _json(source(), 200);
          case ('POST', '/api/v1/ingest-tokens'):
            final body = jsonDecode(request.body) as Map<String, Object?>;
            posted.add(body);
            tokens = [
              {
                'id': _tokenId,
                'label': body['label'],
                'source': source(),
                'created_at_ms': 1,
                'last_used_at_ms': null,
              },
            ];
            return _json({
              'id': _tokenId,
              'token': _secret,
              'label': body['label'],
              'source': {'id': 'ingest:ai', 'label': 'AIのまとめ'},
            }, 201);
          case ('DELETE', '/api/v1/ingest-tokens/$_tokenId'):
            revoked.add(_tokenId);
            tokens = [];
            return http.Response('', 204);
        }
        return http.Response('{}', 404);
      }),
    );
    addTearDown(api.dispose);

    await t.pumpWidget(
      ProviderScope(
        overrides: [ingestRepositoryProvider.overrideWithValue(api)],
        child: const MaterialApp(
          locale: Locale('ja'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: SingleChildScrollView(child: IngestSettings())),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('APIトークン'), findsOneWidget);
    expect(find.byType(SwitchListTile), findsNothing);

    await t.tap(find.byKey(const ValueKey('ingest-issue')));
    await t.pumpAndSettle();
    await t.enterText(
      find.byKey(const ValueKey('ingest-issue-label')),
      '夜のまとめ',
    );
    await t.pump();
    await t.tap(find.byKey(const ValueKey('ingest-issue-confirm')));
    await t.pumpAndSettle();
    expect(posted, [
      {'label': '夜のまとめ', 'source': 'ai'},
    ]);
    expect(find.text(_secret), findsOneWidget);
    expect(
      find.text('https://fogdrop.invalid/api/v1/ingest/fogs'),
      findsOneWidget,
    );
    await t.tap(find.byKey(const ValueKey('ingest-issued-close')));
    await t.pumpAndSettle();
    // The secret is not kept anywhere on the settings screen.
    expect(find.text(_secret), findsNothing);
    expect(find.text('夜のまとめ'), findsOneWidget);
    expect(find.textContaining('まだ使われていません'), findsOneWidget);
    expect(find.textContaining('ソース: ai'), findsOneWidget);

    await t.tap(find.byTooltip('取り消す'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(TextButton, '取り消す'));
    await t.pumpAndSettle();
    expect(revoked, [_tokenId]);
    expect(find.text('夜のまとめ'), findsNothing);
  });
}
