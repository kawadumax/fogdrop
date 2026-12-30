import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/ui/pages/settings_page.dart';
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('SettingsPage UI elements test', (WidgetTester tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: SettingsPage(),
        ),
      ),
    );

    expect(find.text('Settings'), findsWidgets);
    expect(find.text('Display Language'), findsOneWidget);

    // Scroll to the controls instead of depending on the number of settings.
    await tester.scrollUntilVisible(find.text('Privacy Policy'), 300);
    await tester.pumpAndSettle();

    expect(find.text('Privacy Policy'), findsOneWidget);

    // Test Language Dialog (Scroll back up or tap directly if possible)
    await tester.scrollUntilVisible(find.text('Display Language'), -300);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Display Language'));
    await tester.pumpAndSettle();

    expect(find.text('Display Language'), findsWidgets);
    expect(
      find.widgetWithText(SimpleDialogOption, 'System Default'),
      findsOneWidget,
    );
    expect(find.widgetWithText(SimpleDialogOption, 'Japanese'), findsOneWidget);
    expect(find.widgetWithText(SimpleDialogOption, 'English'), findsOneWidget);

    // Tap English
    await tester.tap(find.widgetWithText(SimpleDialogOption, 'English'));
    await tester.pumpAndSettle();

    expect(
      find.text('Display Language'),
      findsOneWidget,
    ); // Back to 1 after dialog closes
  });
}
