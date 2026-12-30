import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fogdrop/models/drop_data.dart';
import 'package:fogdrop/ui/components/sidebar_drop_list.dart';
import 'package:fogdrop/l10n/app_localizations.dart';

DropData _dummyDrop({
  required String id,
  String? title,
  String content = 'テストコンテンツ',
  bool isBookmarked = false,
}) {
  final now = DateTime.now().millisecondsSinceEpoch;
  return DropData(
    id: id,
    title: title,
    content: content,
    tags: const [],
    isBookmarked: isBookmarked,
    createdAt: now,
    updatedAt: now,
  );
}

Widget _buildTestable(Widget child) {
  return ProviderScope(
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  group('SidebarDropList', () {
    testWidgets('drops が空の場合は何も表示しない', (tester) async {
      await tester.pumpWidget(
        _buildTestable(
          const SidebarDropList(
            title: 'Latest Drops',
            icon: Icons.history,
            drops: [],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Latest Drops'), findsNothing);
    });

    testWidgets('drops がある場合はタイトルと各アイテムが表示される', (tester) async {
      final drops = [
        _dummyDrop(id: '1', title: 'メモ1'),
        _dummyDrop(id: '2', title: 'メモ2'),
      ];

      await tester.pumpWidget(
        _buildTestable(
          SidebarDropList(
            title: 'Latest Drops',
            icon: Icons.history,
            drops: drops,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Latest Drops'), findsOneWidget);
      expect(find.text('メモ1'), findsOneWidget);
      expect(find.text('メモ2'), findsOneWidget);
    });

    testWidgets('title が未設定の Drop は content 先頭20文字が表示される', (tester) async {
      final drops = [
        _dummyDrop(id: '1', title: null, content: '12345678901234567890追加テキスト'),
      ];

      await tester.pumpWidget(
        _buildTestable(
          SidebarDropList(
            title: 'Latest Drops',
            icon: Icons.history,
            drops: drops,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('12345678901234567890...'), findsOneWidget);
    });

    testWidgets('アイコンが正しく表示される', (tester) async {
      final drops = [_dummyDrop(id: '1', title: 'Drop')];

      await tester.pumpWidget(
        _buildTestable(
          SidebarDropList(
            title: 'Bookmarked Drops',
            icon: Icons.bookmark,
            drops: drops,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.bookmark), findsOneWidget);
    });
  });
}
