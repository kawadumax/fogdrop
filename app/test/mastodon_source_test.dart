import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fogdrop/providers/mastodon_source_provider.dart';
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:fogdrop/providers/fogs_provider.dart';
import 'package:fogdrop/models/timeline_item.dart';
import 'package:fogdrop/ui/components/fog_timeline.dart';
import 'package:fogdrop/ui/components/mastodon_source.dart';

import 'package:fogdrop/repositories/mastodon_public_repository.dart';

http.Response jsonResponse(Object body) => http.Response(
  jsonEncode(body),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Map<String, Object?> post(
  String id, {
  String visibility = 'public',
  String author = '41',
  String? url,
}) => {
  'id': id,
  'account': {'id': author},
  'visibility': visibility,
  'created_at': '2026-12-06T10:30:00.000Z',
  'content': '<p>こんにちは &amp; world</p><script>Not text</script>',
  'url': url ?? 'https://mastodon.social/@my_account/$id',
};

const _image = {
  'type': 'image',
  'preview_url': 'https://cdn.example.org/image.png',
  'description': 'A cat in sunlight',
};

class _UnavailableThumbnail extends MastodonPublicRepository {
  final requested = <Uri>[];

  @override
  Future<Uint8List> loadImage(MastodonImage image) async {
    requested.add(image.previewUrl);
    throw const MastodonReadException(403);
  }
}

class _EmptyTimeline extends FogsNotifier {
  @override
  List<TimelineItem> build() => [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('only explicit internet handles, no raw URL or secret input', () {
    final account = MastodonAccount.parse(' @my_account@Mastodon.social ')!;
    expect(account.handle, '@my_account@mastodon.social');
    for (final input in [
      'me@localhost',
      'me@127.0.0.1',
      'me@office.local',
      'https://mastodon.social/@me',
      'me@mastodon.social:8080',
      'me@host.lan',
      'bad@mastodon.social/hidden',
    ]) {
      expect(MastodonAccount.parse(input), isNull, reason: input);
    }
  });

  test(
    'anonymous account-only reads, safe plain text and no DM or remote links',
    () async {
      final requests = <http.Request>[];
      final repo = MastodonPublicRepository(
        client: MockClient((r) async {
          requests.add(r);
          if (r.url.path.endsWith('/lookup'))
            return jsonResponse({'id': '41', 'acct': 'my_account'});
          return jsonResponse([
            post('450', visibility: 'direct'),
            post('449', visibility: 'private'),
            post('448', visibility: 'unlisted'),
            post('447', author: '999'),
            post('446', url: 'https://other.social/'),
            {
              ...post('445'),
              'reblog': {'id': '123'},
            },
            {...post('444'), 'in_reply_to_id': '123'},
          ]);
        }),
      );
      addTearDown(repo.dispose);
      final result = await repo.fetch(
        MastodonAccount.parse('@my_account@mastodon.social')!,
      );
      expect(result.posts.single.id, '446');
      expect(result.posts.single.text, 'こんにちは & world');
      expect(result.posts.single.url, isNull);
      expect(result.cursor, '450');
      expect(requests.map((r) => r.url.path), [
        '/api/v1/accounts/lookup',
        '/api/v1/accounts/41/statuses',
      ]);
      expect(
        requests.every(
          (r) => !r.followRedirects && !r.headers.containsKey('authorization'),
        ),
        isTrue,
      );
    },
  );

  test(
    'incremental pagination catches up from the oldest unread page',
    () async {
      final requested = <String?>[];
      final repo = MastodonPublicRepository(
        client: MockClient((r) async {
          if (r.url.path.endsWith('/lookup'))
            return jsonResponse({'id': '41', 'acct': 'my_account'});
          final cursor = r.url.queryParameters['min_id'];
          requested.add(cursor);
          if (cursor == '100')
            return jsonResponse([
              for (var i = 140; i > 100; i--) post(i.toString()),
            ]);
          return jsonResponse([post('141')]);
        }),
      );
      addTearDown(repo.dispose);
      final result = await repo.fetch(
        MastodonAccount.parse('@my_account@mastodon.social')!,
        cursor: '100',
      );
      expect(requested, ['100', '140']);
      expect(result.posts, hasLength(41));
      expect(result.cursor, '141');
    },
  );

  test(
    'opt-in and cooldown keep opening the app from repeatedly requesting',
    () async {
      var requests = 0;
      var now = DateTime.utc(2026, 12, 6);
      final container = ProviderContainer(
        overrides: [
          mastodonClockProvider.overrideWithValue(() => now),
          mastodonRepositoryProvider.overrideWithValue(
            MastodonPublicRepository(
              client: MockClient((r) async {
                requests++;
                if (r.url.path.endsWith('/lookup'))
                  return jsonResponse({'id': '41', 'acct': 'my_account'});
                return jsonResponse([post('120')]);
              }),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      final source = container.read(mastodonSourceProvider.notifier);
      await source.refresh();
      expect(requests, 0);
      await source.configure(
        MastodonAccount.parse('my_account@mastodon.social')!,
      );
      expect(requests, 2);
      await source.refresh();
      expect(requests, 2);
      now = now.add(const Duration(minutes: 16));
      await source.refresh();
      expect(requests, 4);
      expect(
        (await container.read(mastodonSourceProvider.future)).posts,
        hasLength(1),
      );
      await source.disable();
      await source.refresh(force: true);
      expect(requests, 4);
      expect(container.read(mastodonTimelineSourceProvider), isNull);
    },
  );

  test(
    'disabling while a request is outstanding cannot publish results',
    () async {
      final blocked = Completer<http.Response>();
      final requested = Completer<void>();
      final repo = MastodonPublicRepository(
        client: MockClient((r) async {
          if (r.url.path.endsWith('/lookup'))
            return jsonResponse({'id': '41', 'acct': 'my_account'});
          requested.complete();
          return blocked.future;
        }),
      );
      final container = ProviderContainer(
        overrides: [mastodonRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);
      addTearDown(repo.dispose);
      final source = container.read(mastodonSourceProvider.notifier);
      final configuring = source.configure(
        MastodonAccount.parse('my_account@mastodon.social')!,
      );
      await requested.future;
      await source.disable();
      blocked.complete(jsonResponse([post('123')]));
      await configuring;
      expect(
        (await container.read(mastodonSourceProvider.future)).enabled,
        isFalse,
      );
      expect(
        (await container.read(mastodonSourceProvider.future)).posts,
        isEmpty,
      );
    },
  );
  test(
    'only accepted public thumbnail metadata is cached, with alt text',
    () async {
      final repo = MastodonPublicRepository(
        client: MockClient((request) async {
          if (request.url.path.endsWith('/lookup')) {
            return jsonResponse({'id': '41', 'acct': 'my_account'});
          }
          return jsonResponse([
            {
              ...post('450'),
              'sensitive': true,
              'media_attachments': [
                _image,
                {..._image, 'preview_url': 'https://office.local/img.png'},
                {..._image, 'preview_url': 'https://cdn.example.org:8443/a'},
                {..._image, 'preview_url': 'http://cdn.example.org/img.png'},
                {..._image, 'preview_url': 'https://user@cdn.example.org/a'},
                {..._image, 'type': 'video'},
              ],
            },
            {
              ...post('449', visibility: 'private'),
              'media_attachments': [_image],
            },
          ]);
        }),
      );
      addTearDown(repo.dispose);
      final account = MastodonAccount.parse('my_account@mastodon.social')!;
      final batch = await repo.fetch(account);
      final restored = MastodonPost.fromCache(
        batch.posts.single.toJson(),
        account,
      );
      expect(restored.sensitive, isTrue);
      expect(restored.images.single.description, 'A cat in sunlight');
      expect(restored.images.single.previewUrl.host, 'cdn.example.org');
    },
  );

  test('single post re-fetch also parses image metadata', () async {
    final repo = MastodonPublicRepository(
      client: MockClient((request) async {
        if (request.url.path.endsWith('/lookup')) {
          return jsonResponse({'id': '41', 'acct': 'my_account'});
        }
        expect(request.url.path, '/api/v1/statuses/450');
        return jsonResponse({
          ...post('450'),
          'sensitive': true,
          'media_attachments': [_image],
        });
      }),
    );
    addTearDown(repo.dispose);
    final account = MastodonAccount.parse('@my_account@mastodon.social')!;
    final result = await repo.fetchPost(account, '450');
    expect(result.sensitive, isTrue);
    expect(result.images.single.description, 'A cat in sunlight');
  });

  test('thumbnail fetch accepts only supported image responses', () async {
    final account = MastodonAccount.parse('my_account@mastodon.social')!;
    final entry = MastodonPost.fromCache({
      'id': '450',
      'time': '2026-12-06T10:30:00.000Z',
      'text': 'Image',
      'images': [_image],
    }, account);
    var mime = 'image/png';
    final payload = Uint8List.fromList([1, 2, 3]);
    final repo = MastodonPublicRepository(
      client: MockClient((request) async {
        expect(request.url, entry.images.single.previewUrl);
        expect(request.followRedirects, isFalse);
        expect(request.headers['Authorization'], isNull);
        return http.Response.bytes(
          payload,
          200,
          headers: {'content-type': mime},
        );
      }),
    );
    addTearDown(repo.dispose);
    expect(await repo.loadImage(entry.images.single), payload);
    mime = 'image/svg+xml';
    await expectLater(
      repo.loadImage(entry.images.single),
      throwsA(isA<MastodonReadException>()),
    );
  });

  testWidgets('warning and image reveal are separate and requests are opt-in', (
    tester,
  ) async {
    final account = MastodonAccount.parse('my_account@mastodon.social')!;
    final entry = MastodonPost.fromCache({
      'id': '450',
      'time': '2026-12-06T10:30:00.000Z',
      'text': 'Body hidden by the content warning',
      'warning': 'Sensitive topic',
      'sensitive': true,
      'images': [_image],
    }, account);
    final repo = _UnavailableThumbnail();
    final requests = repo.requested;
    addTearDown(repo.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [mastodonRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          home: Scaffold(
            body: MastodonSourceCard(post: entry, handle: account.handle),
          ),
        ),
      ),
    );
    expect(find.text('Sensitive topic'), findsOneWidget);
    expect(find.text('Show sensitive images'), findsNothing);
    expect(requests, isEmpty);
    await tester.tap(find.text('Show content'));
    await tester.pumpAndSettle();
    expect(find.text('Body hidden by the content warning'), findsOneWidget);
    expect(requests, isEmpty);
    await tester.tap(find.text('Show sensitive images'));
    await tester.pumpAndSettle();
    expect(requests.single, entry.images.single.previewUrl);
    expect(find.textContaining('Image unavailable'), findsOneWidget);
    await tester.tap(find.text('Hide content'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Image unavailable'), findsNothing);
    expect(requests, hasLength(1));
  });

  testWidgets(
    'active Mastodon source is visible in an otherwise empty timeline',
    (tester) async {
      final account = MastodonAccount.parse('my_account@mastodon.social')!;
      final entry = MastodonPost(
        id: '412',
        createdAt: DateTime(2026, 12, 6, 19, 47).toUtc(),
        text: 'こんにちは & world',
      );
      Widget shell(bool enabled) => ProviderScope(
        key: ValueKey(enabled),
        overrides: [
          mastodonTimelineSourceProvider.overrideWithValue(
            enabled
                ? MastodonSourceState(
                    account: account,
                    enabled: true,
                    posts: [entry],
                  )
                : null,
          ),
          fogsProvider.overrideWith(_EmptyTimeline.new),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: FogTimeline()),
        ),
      );
      await tester.pumpWidget(shell(false));
      await tester.pumpAndSettle();
      expect(find.byType(MastodonSourceCard), findsNothing);
      await tester.pumpWidget(shell(true));
      await tester.pumpAndSettle();
      expect(find.text('こんにちは & world'), findsOneWidget);
      expect(find.byType(MastodonSourceCard), findsOneWidget);
      expect(find.text('19:47'), findsOneWidget);
    },
  );
}
