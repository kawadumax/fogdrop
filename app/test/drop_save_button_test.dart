import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/editor/stored_body.dart';
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:fogdrop/main_web_demo.dart' show BrowserContext;
import 'package:fogdrop/providers/drop_context_provider.dart';
import 'package:fogdrop/providers/drops_provider.dart';
import 'package:fogdrop/models/drop_data.dart';
import 'package:fogdrop/ui/pages/drop_editor_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _drop = DropData(
  id: 'stored-drop',
  title: '読書メモ',
  content: StoredBody.encode('第1章まで'),
  tags: const [],
  isBookmarked: false,
  createdAt: 1,
  updatedAt: 1,
);

class _Drops extends DropsNotifier {
  @override
  List<DropData> build() => [_drop];
}

final _saved = find.byKey(const ValueKey('drop-save-saved'));
final _changed = find.byKey(const ValueKey('drop-save-changed'));
final _unchanged = find.byKey(const ValueKey('drop-save-unchanged'));

Future<void> _open(WidgetTester tester, DropEditorPage page) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 800);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        dropsProvider.overrideWith(_Drops.new),
        dropContextApiProvider.overrideWith((ref) => BrowserContext(const [])),
      ],
      child: MaterialApp(
        locale: const Locale('ja'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: page,
      ),
    ),
  );
  // An open stored Drop keeps an animation running, so wait a fixed time
  // instead of for every frame to stop.
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

String _label(WidgetTester tester, Finder button) => tester
    .widget<Text>(find.descendant(of: button, matching: find.byType(Text)))
    .data!;

void main() {
  testWidgets('a stored Drop reads Saved and cannot be pressed until it '
      'changes, then reads Save changes', (tester) async {
    await _open(tester, DropEditorPage(existingDrop: _drop));
    expect(_saved, findsOneWidget);
    expect(_label(tester, _saved), '保存済み');
    expect(tester.widget<ButtonStyleButton>(_saved).enabled, isFalse);

    await tester.enterText(find.byType(TextField).first, '読書メモ（2）');
    await tester.pump();
    expect(_saved, findsNothing);
    expect(_label(tester, _changed), '変更を保存');
    expect(tester.widget<ButtonStyleButton>(_changed).enabled, isTrue);

    await tester.enterText(find.byType(TextField).first, '読書メモ');
    await tester.pump();
    expect(_saved, findsOneWidget);
  });

  testWidgets('a new Drop reads Save', (tester) async {
    await _open(tester, const DropEditorPage());
    expect(_saved, findsNothing);
    expect(_label(tester, _unchanged), '保存');
    expect(tester.widget<ButtonStyleButton>(_unchanged).enabled, isTrue);

    await tester.enterText(find.byType(TextField).first, '新しいメモ');
    await tester.pump();
    expect(_label(tester, _changed), '保存');
  });
}
