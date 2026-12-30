import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fogdrop/models/timeline_item.dart';
import 'package:fogdrop/models/drop_data.dart';
import 'package:fogdrop/ui/components/drop_event_card.dart';
import 'package:fogdrop/ui/components/timeline_card_time.dart';
import 'package:fogdrop/providers/drops_provider.dart';
import 'package:fogdrop/l10n/app_localizations.dart';

class MockDropsNotifier extends DropsNotifier {
  final List<DropData> initialDrops;
  MockDropsNotifier(this.initialDrops);

  @override
  FutureOr<List<DropData>> build() async {
    return initialDrops;
  }
}

class MyMockObserver extends NavigatorObserver {
  bool didPushEditor = false;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is MaterialPageRoute) {
      didPushEditor = true;
    }
    super.didPush(route, previousRoute);
  }
}

Widget _buildTestable(
  Widget child, {
  List<DropData> initialDrops = const [],
  List<NavigatorObserver> observers = const [],
}) {
  return ProviderScope(
    overrides: [
      dropsProvider.overrideWith(() => MockDropsNotifier(initialDrops)),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: child),
      navigatorObservers: observers,
    ),
  );
}

void main() {
  group('DropEventCard', () {
    testWidgets('displays creation event correctly', (tester) async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final item = TimelineItem(
        dropEventId: '1',
        itemType: 'drop_event',
        fogTags: const [],
        fogImageAttachmentIds: const [],
        eventType: 'created',
        dropId: 'drop_1',
        createdAt: now,
        dropTitle: 'My Created Drop',
        dropContentPreview: 'preview content',
      );

      await tester.pumpWidget(_buildTestable(DropEventCard(item: item)));
      await tester.pumpAndSettle();

      expect(find.text('My Created Drop'), findsOneWidget);
      expect(find.text('preview content'), findsOneWidget);
      expect(find.byIcon(Icons.add_circle_outline), findsOneWidget);
      // The header shows the time and 'Drop created' like other cards.
      expect(find.text('Drop created'), findsOneWidget);
      expect(find.byType(TimelineCardTime), findsOneWidget);
    });

    testWidgets('displays update event correctly', (tester) async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final item = TimelineItem(
        dropEventId: '2',
        itemType: 'drop_event',
        fogTags: const [],
        fogImageAttachmentIds: const [],
        eventType: 'updated',
        dropId: 'drop_2',
        createdAt: now,
        dropTitle: null,
        dropContentPreview: null,
      );

      await tester.pumpWidget(_buildTestable(DropEventCard(item: item)));
      await tester.pumpAndSettle();

      expect(find.text('Untitled Drop'), findsOneWidget);
      expect(find.byIcon(Icons.edit_document), findsOneWidget);
      expect(find.text('Drop updated'), findsOneWidget);
    });

    testWidgets('tapping routes to DropEditorPage when drop exists', (
      tester,
    ) async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final item = TimelineItem(
        dropEventId: '1',
        itemType: 'drop_event',
        fogTags: const [],
        fogImageAttachmentIds: const [],
        eventType: 'created',
        dropId: 'drop_1',
        createdAt: now,
      );

      final dummyDrop = DropData(
        id: 'drop_1',
        title: 'Title',
        content: 'Content',
        tags: const [],
        isBookmarked: false,
        createdAt: now,
        updatedAt: now,
      );

      final observer = MyMockObserver();

      await tester.pumpWidget(
        _buildTestable(
          DropEventCard(item: item),
          initialDrops: [dummyDrop],
          observers: [observer],
        ),
      );
      await tester.pumpAndSettle();

      // Tap the card
      await tester.tap(find.byType(InkWell));
      await tester.pump();

      // Verify routing happened
      expect(observer.didPushEditor, true);
    });
  });
}
