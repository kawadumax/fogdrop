import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/editor/stored_body.dart';
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:fogdrop/providers/drops_provider.dart';
import 'package:fogdrop/models/drop_data.dart';
import 'package:fogdrop/ui/pages/all_drops_page.dart';
import 'package:fogdrop/ui/pages/drop_editor_page.dart';

DropData _note(
  String id, {
  required String title,
  required String body,
  required int created,
  required int updated,
  List<String> tags = const [],
  bool bookmarked = false,
}) => DropData(
  id: id,
  title: title,
  content: StoredBody.encode(body),
  tags: tags,
  createdAt: created,
  updatedAt: updated,
  isBookmarked: bookmarked,
);

class _LibraryFixture extends DropsNotifier {
  @override
  List<DropData> build() => [
    _note(
      'a',
      title: '買い物リスト',
      body: '牛乳と野菜を買う',
      tags: ['買い物', '生活', '今週'],
      created: 1745107200000,
      updated: 1765324800000,
      bookmarked: true,
    ),
    _note(
      'b',
      title: '設計メモ',
      body: 'TODOの入力補助',
      created: 1764460800000,
      updated: 1764460800000,
    ),
  ];
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  for (final width in [320.0, 1500.0]) {
    testWidgets('Drop library cards and browsing controls at $width', (
      t,
    ) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 740);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      await t.pumpWidget(
        ProviderScope(
          overrides: [dropsProvider.overrideWith(_LibraryFixture.new)],
          child: MaterialApp(
            locale: const Locale('ja'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const AllDropsPage(),
          ),
        ),
      );
      await t.pumpAndSettle();
      final library = find.byKey(const ValueKey('drop-library'));
      final a = find.byKey(const ValueKey('drop-card-a'));
      final b = find.byKey(const ValueKey('drop-card-b'));
      expect(t.getSize(library).width, width < 820 ? width : 820);
      expect(t.getTopLeft(b).dy, lessThan(t.getTopLeft(a).dy));
      expect(find.text('牛乳と野菜を買う'), findsOneWidget);
      expect(find.text('#買い物'), findsOneWidget);
      expect(find.text('+1'), findsOneWidget);
      expect(find.byType(Checkbox), findsNothing);

      await t.tap(find.byTooltip('並べ替え'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('drop-sort-updated')));
      await t.pumpAndSettle();
      expect(t.getTopLeft(a).dy, lessThan(t.getTopLeft(b).dy));
      expect(find.text('2025年12月10日'), findsOneWidget);

      final bookmark = find.byKey(const ValueKey('drop-filter-bookmark'));
      await t.tap(bookmark);
      await t.pumpAndSettle();
      expect(b, findsNothing);
      expect(find.text('1件'), findsOneWidget);
      await t.tap(bookmark);
      await t.pumpAndSettle();

      final search = find.byType(TextField);
      await t.enterText(search, '野菜');
      await t.pumpAndSettle();
      expect(a, findsOneWidget);
      expect(b, findsNothing);
      await t.enterText(search, '  買い物リスト  ');
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('drop-open-exact-match')), findsOneWidget);
      expect(find.byKey(const ValueKey('drop-create-from-search')), findsNothing);

      await t.enterText(search, 'ないもの');
      await t.pumpAndSettle();
      expect(find.text('条件に合うDropはありません。'), findsOneWidget);
      expect(find.text('「ないもの」を作成'), findsOneWidget);
      await t.enterText(search, '');
      await t.pumpAndSettle();

      await t.longPress(find.text('買い物リスト'));
      await t.pumpAndSettle();
      expect(find.text('1件を選択中'), findsOneWidget);
      expect(find.byType(Checkbox), findsNWidgets(2));
      await t.tap(find.text('削除'));
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await t.tap(find.text('キャンセル'));
      await t.pumpAndSettle();
      expect(a, findsOneWidget);
      await t.tap(find.byKey(const ValueKey('drop-select-mode')));
      await t.pumpAndSettle();
      await t.tap(find.text('買い物リスト'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 350));
      expect(find.byType(DropEditorPage), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
