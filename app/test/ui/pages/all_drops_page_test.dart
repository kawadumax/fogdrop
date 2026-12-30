import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/editor/fog_document.dart';
import 'package:fogdrop/editor/stored_body.dart';
import 'package:fogdrop/providers/drops_provider.dart';
import 'package:fogdrop/models/drop_data.dart';
import 'package:fogdrop/ui/pages/all_drops_page.dart';
import 'package:fogdrop/l10n/app_localizations.dart';

// Mocking DropsNotifier
class MockDropsNotifier extends DropsNotifier {
  @override
  FutureOr<List<DropData>> build() {
    return [
      const DropData(
        id: '1',
        title: 'Test Drop 1',
        content: 'This is test content 1',
        tags: ['test', 'flutter'],
        isBookmarked: false,
        createdAt: 1672531200000,
        updatedAt: 1672531200000,
      ),
      const DropData(
        id: '2',
        title: null,
        content: 'No title test content',
        tags: ['test'],
        isBookmarked: true,
        createdAt: 1672617600000,
        updatedAt: 1672617600000,
      ),
    ];
  }
}

void main() {
  syntaxFreeExcerptTests();
  testWidgets('deleting one Drop asks without a count (#193)', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [dropsProvider.overrideWith(() => MockDropsNotifier())],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: AllDropsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('drop-select-mode')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('drop-card-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(
      find.text('Are you sure you want to delete this drop?'),
      findsOneWidget,
    );
    expect(find.textContaining('(1)'), findsNothing);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('drop-card-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(
      find.text('Are you sure you want to delete the 2 selected drops?'),
      findsOneWidget,
    );
  });
  testWidgets('AllDropsPage shows drops details and UI elements', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [dropsProvider.overrideWith(() => MockDropsNotifier())],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: AllDropsPage(),
        ),
      ),
    );

    // Initial load
    await tester.pumpAndSettle();

    // App bar elements
    expect(find.text('All Drops'), findsOneWidget);

    // Search input
    expect(find.byType(TextField), findsOneWidget);

    // Filter icons
    expect(find.byIcon(Icons.bookmark_border), findsOneWidget);
    expect(find.byIcon(Icons.sort), findsOneWidget);

    // Drop texts
    expect(find.text('Test Drop 1'), findsOneWidget);
    // Tags are shown with a leading # since the timeline alignment (#44).
    expect(find.text('#test'), findsNWidgets(2)); // from 2 items
    expect(find.text('#flutter'), findsOneWidget);
    expect(
      find.text('No title test content'),
      findsOneWidget,
    ); // fallback title or content excerpt

    // Action buttons
    expect(
      find.byIcon(Icons.more_vert),
      findsNWidgets(2),
    ); // Options menu per drop
  });
}

class _SyntaxDropsNotifier extends DropsNotifier {
  @override
  FutureOr<List<DropData>> build() => [
    DropData(
      id: 'doc',
      title: null,
      content: StoredBody.encodeDocument(
        FogDocuments.fromMarkdown(
          '- [ ] buy **milk**\n- [x] see [[Groceries]]\n\n> quoted',
        )!,
      )!,
      tags: const [],
      isBookmarked: false,
      createdAt: 1672531200000,
      updatedAt: 1672531200000,
    ),
  ];
}

void syntaxFreeExcerptTests() {
  testWidgets('Drop cards show the body without Markdown syntax (#126)', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [dropsProvider.overrideWith(() => _SyntaxDropsNotifier())],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: AllDropsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final card = find.byKey(const ValueKey('drop-card-doc'));
    final shown = tester
        .widgetList<RichText>(
          find.descendant(of: card, matching: find.byType(RichText)),
        )
        .map((t) => t.text.toPlainText(includePlaceholders: false))
        .join('\n');
    expect(shown, contains('buy milk'));
    expect(shown, contains('see Groceries quoted'));
    for (final syntax in ['- [', '[[', '**', '> ']) {
      expect(shown, isNot(contains(syntax)));
    }
    expect(find.byIcon(Icons.check_box_outline_blank), findsOneWidget);
    expect(find.byIcon(Icons.check_box), findsOneWidget);
  });
}
