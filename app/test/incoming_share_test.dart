import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/editor/fogdrop_editor.dart';
import 'package:fogdrop/editor/stored_body.dart';
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:fogdrop/providers/drops_provider.dart';
import 'package:fogdrop/providers/fogs_provider.dart';
import 'package:fogdrop/services/incoming_share.dart';
import 'package:fogdrop/models/drop_data.dart';
import 'package:fogdrop/models/timeline_item.dart';
import 'package:fogdrop/ui/components/mobile_composer_sheet.dart';
import 'package:fogdrop/ui/layouts/home_layout.dart';

class _EmptyDrops extends DropsNotifier {
  @override
  List<DropData> build() => [];
}

class _Timeline extends FogsNotifier {
  final saved = <String>[];

  @override
  List<TimelineItem> build() => [
    TimelineItem(
      itemType: 'fog',
      fogId: 'prior',
      fogContent: StoredBody.encode('Earlier fog'),
      fogTags: [],
      fogImageAttachmentIds: [],
      createdAt: 1760000000000,
    ),
  ];

  @override
  Future<void> loadMore() async {}

  @override
  Future<void> addFog(
    String content, {
    String? locationJson,
    List<String> tags = const [],
    List<String> imageAttachmentIds = const [],
  }) async {
    saved.add(content);
  }
}

const _channel = MethodChannel('fogdrop/share');

void main() {
  group('sharedDraft', () {
    test('keeps the shared words and makes the link a card titled by the subject', () {
      final draft = sharedDraft((
        text: 'Worth reading https://example.org/post?id=1',
        subject: 'Example post',
        launch: true,
      ))!;
      expect(draft.body, 'Worth reading https://example.org/post?id=1');
      expect(draft.article!.url.toString(), 'https://example.org/post?id=1');
      expect(draft.article!.title, 'Example post');
    });

    test('plain text has no card', () {
      final draft = sharedDraft((
        text: '  a quoted line  ',
        subject: null,
        launch: false,
      ))!;
      expect(draft.body, 'a quoted line');
      expect(draft.article, isNull);
    });

    test('a subject alone becomes the text; nothing usable is ignored', () {
      expect(
        sharedDraft((text: null, subject: 'Only a title', launch: true))!.body,
        'Only a title',
      );
      expect(sharedDraft((text: ' ', subject: null, launch: true)), isNull);
    });
  });

  group('IncomingShares', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    tearDown(() => messenger.setMockMethodCallHandler(_channel, null));

    test('reads a waiting share from Android once', () async {
      var pending = <String, Object?>{
        'text': 'https://example.org',
        'subject': 'Title',
        'launch': true,
      };
      messenger.setMockMethodCallHandler(_channel, (call) async {
        expect(call.method, 'take');
        final value = pending;
        pending = {};
        return value.isEmpty ? null : value;
      });
      final shares = IncomingShares.forTesting(_channel);
      final first = await shares.take();
      expect(first, (text: 'https://example.org', subject: 'Title', launch: true));
      expect(await shares.take(), isNull);
    });

    test('a missing native side means no share', () async {
      expect(await IncomingShares.forTesting(_channel).take(), isNull);
    });

    test('tells listeners when a share arrives while open', () async {
      final shares = IncomingShares.forTesting(_channel);
      final heard = shares.available.first;
      await messenger.handlePlatformMessage(
        _channel.name,
        _channel.codec.encodeMethodCall(const MethodCall('available')),
        (_) {},
      );
      await heard;
    });
  });

  testWidgets(
    'an Android share opens the composer, posts only on Post, then returns',
    (tester) async {
      expect(defaultTargetPlatform, TargetPlatform.android);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 800);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final messenger = tester.binding.defaultBinaryMessenger;
      Map<String, Object?>? pending = {
        'text': 'Look at this https://example.org/shared',
        'subject': 'Shared page',
        'launch': true,
      };
      messenger.setMockMethodCallHandler(_channel, (call) async {
        final value = pending;
        pending = null;
        return value;
      });
      final systemCalls = <String>[];
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        systemCalls.add(call.method);
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(_channel, null);
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      });

      final store = _Timeline();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            dropsProvider.overrideWith(_EmptyDrops.new),
            fogsProvider.overrideWith(() => store),
          ],
          child: const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: HomeLayout(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.byType(MobileComposerSheet), findsOneWidget);
      expect(
        tester.widget<FogdropEditor>(find.byType(FogdropEditor)).controller.text,
        'Look at this https://example.org/shared',
      );
      expect(find.text('Shared page'), findsOneWidget);
      expect(store.saved, isEmpty);
      expect(systemCalls, isNot(contains('SystemNavigator.pop')));

      await tester.tap(find.byKey(const ValueKey('mobile-fog-submit')));
      // The Home layout keeps a water animation running, so pump, not settle.
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(store.saved, hasLength(1));
      expect(
        StoredBody.text(store.saved.single),
        startsWith('Look at this https://example.org/shared'),
      );
      expect(find.byType(MobileComposerSheet), findsNothing);
      expect(systemCalls, contains('SystemNavigator.pop'));
    },
  );
}
