import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:fogdrop/main_web_demo.dart' show BrowserContext;
import 'package:fogdrop/providers/drop_context_provider.dart';
import 'package:fogdrop/providers/drops_provider.dart';
import 'package:fogdrop/models/drop_data.dart';
import 'package:fogdrop/ui/components/daily_note_actions.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoDrops extends DropsNotifier {
  @override
  List<DropData> build() => [];
}

/// The tab a phone shows for a Drop not written yet, opened from a
/// `[[link]]` or a `#tag` (#194).
Future<int> _openedTab(
  WidgetTester tester,
  Future<void> Function(BuildContext, WidgetRef) open,
) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 800);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        dropsProvider.overrideWith(_NoDrops.new),
        dropContextApiProvider.overrideWith((ref) => BrowserContext(const [])),
      ],
      child: MaterialApp(
        locale: const Locale('ja'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Consumer(
          builder: (context, ref, _) => TextButton(
            onPressed: () => open(context, ref),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  final index = tester.widget<TabBar>(find.byType(TabBar)).controller!.index;
  await tester.pumpWidget(const SizedBox());
  return index;
}

void main() {
  testWidgets('a [[link]] to a Drop not written yet opens on its body', (
    tester,
  ) async {
    expect(
      await _openedTab(
        tester,
        (context, ref) => openDropReference(context, ref, 'まだない'),
      ),
      0,
    );
  });

  testWidgets('a #tag to a Drop not written yet opens on its Stream', (
    tester,
  ) async {
    expect(
      await _openedTab(
        tester,
        (context, ref) => openTagReference(context, ref, 'まだない'),
      ),
      1,
    );
  });
}
