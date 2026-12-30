import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mocktail/mocktail.dart';

import 'package:fogdrop/providers/drop_context_provider.dart';
import 'package:fogdrop/ui/components/drop_context_pane.dart';
import 'package:fogdrop/l10n/app_localizations.dart';

// --- Mocks ---

class MockDropContextApi extends Mock implements DropContextApi {}

void main() {
  group('DropContextPane UI Tests', () {
    late MockDropContextApi mockApi;
    const testInstanceId = 'test_drop_instance';

    setUp(() {
      mockApi = MockDropContextApi();
    });

    testWidgets('初期状態でクエリ入力フィールドが表示される', (WidgetTester tester) async {
      when(
        () => mockApi.search(
          query: any(named: 'query'),
          year: any(named: 'year'),
          month: any(named: 'month'),
          dayOfWeek: any(named: 'dayOfWeek'),
          locationLike: any(named: 'locationLike'),
        ),
      ).thenAnswer((_) async => []);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [dropContextApiProvider.overrideWithValue(mockApi)],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
               body: DropContextPane(
                 instanceId: testInstanceId,
               ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.byType(TextField), findsOneWidget);
      expect(find.byIcon(Icons.search), findsOneWidget);
    });

    testWidgets('クエリを入力すると Provider の state が更新される', (
      WidgetTester tester,
    ) async {
      when(
        () => mockApi.search(
          query: any(named: 'query'),
          year: any(named: 'year'),
          month: any(named: 'month'),
          dayOfWeek: any(named: 'dayOfWeek'),
          locationLike: any(named: 'locationLike'),
        ),
      ).thenAnswer((_) async => []);

      String? capturedQuery;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [dropContextApiProvider.overrideWithValue(mockApi)],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) {
                  capturedQuery = ref.watch(
                    dropContextQueryProvider(testInstanceId),
                  );
                   return DropContextPane(
                     instanceId: testInstanceId,
                   );
                },
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(capturedQuery, isEmpty);

      await tester.enterText(find.byType(TextField), 'coffee');
      await tester.pump(const Duration(milliseconds: 350)); // debounce 待ち

      expect(capturedQuery, 'coffee');
    });
  });
}
