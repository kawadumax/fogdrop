import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:fogdrop/providers/mastodon_source_provider.dart';
import 'package:fogdrop/repositories/mastodon_public_repository.dart';
import 'package:fogdrop/ui/components/mastodon_source.dart';

class _FakeRefresh extends MastodonSource {
  final requested = <String>[];
  @override
  Future<MastodonSourceState> build() async => const MastodonSourceState();

  @override
  Future<MastodonPostRefresh> refreshPost(String id) async {
    requested.add(id);
    return MastodonPostRefresh.unavailable;
  }
}

void main() {
  final account = MastodonAccount.parse('me@mastodon.social')!;
  final entry = MastodonPost(
    id: '1',
    createdAt: DateTime(2026, 12, 6, 10).toUtc(),
    text: 'mental health #notes-long',
  );

  test('single status read verifies owner and public visibility', () async {
    final paths = <String>[];
    var visibility = 'public';
    final api = MastodonPublicRepository(
      client: MockClient((request) async {
        paths.add(request.url.path);
        if (request.url.path.endsWith('/lookup')) {
          return http.Response(
            jsonEncode({'id': '4', 'acct': 'me'}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response(
          jsonEncode({
            'id': '2',
            'visibility': visibility,
            'account': {'id': '4'},
            'created_at': '2026-12-06T08:00:00Z',
            'content': '<p>Edited</p>',
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(api.dispose);
    expect((await api.fetchPost(account, '2')).text, 'Edited');
    expect(paths, ['/api/v1/accounts/lookup', '/api/v1/statuses/2']);
    visibility = 'private';
    await expectLater(
      api.fetchPost(account, '2'),
      throwsA(isA<MastodonReadException>()),
    );
  });

  testWidgets('card menu refreshes one ID without calling it deleted', (
    tester,
  ) async {
    final source = _FakeRefresh();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [mastodonSourceProvider.overrideWith(() => source)],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: MastodonSourceCard(post: entry, handle: account.handle),
          ),
        ),
      ),
    );
    await tester.tap(find.byIcon(Icons.more_horiz));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Refresh this post'));
    await tester.pumpAndSettle();
    expect(source.requested, ['1']);
    expect(find.text('The original post is unavailable'), findsOneWidget);
    expect(find.text('mental health #notes-long'), findsOneWidget);
  });
}
