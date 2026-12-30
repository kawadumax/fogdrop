import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/ui/components/fog_timeline.dart';

void main() {
  // ---------------------------------------------------------------------------
  // PullUpToRefresh ウィジェットテスト
  //
  // scroll.jumpTo(negativeValue) を使い ScrollUpdateNotification(pixels < 0) を
  // 確実に発生させる方針で検証する。
  // tester.drag では BouncingScrollPhysics の overscroll が test 環境で
  // 再現しない場合があるため、こちらの方法を採用する。
  // ---------------------------------------------------------------------------

  group('PullUpToRefresh', () {
    Widget buildSubject({
      required Future<void> Function() onRefresh,
      required ScrollController scrollController,
      int itemCount = 5,
      double itemHeight = 80,
    }) {
      return MaterialApp(
        home: Scaffold(
          body: PullUpToRefresh(
            onRefresh: onRefresh,
            child: ListView.builder(
              controller: scrollController,
              reverse: true,
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              itemCount: itemCount,
              itemBuilder: (_, i) => SizedBox(
                height: itemHeight,
                child: Text('item $i'),
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('初期状態ではインジケーターが表示されない', (tester) async {
      final ctrl = ScrollController();
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(
        buildSubject(onRefresh: () async {}, scrollController: ctrl),
      );

      expect(find.byIcon(Icons.arrow_downward), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('childウィジェットのコンテンツが表示される', (tester) async {
      final ctrl = ScrollController();
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(
        buildSubject(onRefresh: () async {}, scrollController: ctrl),
      );

      expect(find.text('item 0'), findsOneWidget);
    });

    testWidgets('閾値(80px)以上のオーバースクロールでリフレッシュコールバックが呼ばれる', (
      tester,
    ) async {
      bool refreshCalled = false;
      final ctrl = ScrollController();
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(
        buildSubject(
          onRefresh: () async {
            refreshCalled = true;
          },
          scrollController: ctrl,
        ),
      );
      await tester.pumpAndSettle();

      // jumpTo(-100) calls forcePixels(-100) then dispatches
      // ScrollUpdateNotification(pixels = -100).
      // abs(pixels) = 100 >= threshold(80) → refresh triggered.
      ctrl.jumpTo(-100);
      await tester.pump();

      expect(refreshCalled, isTrue);
    });

    testWidgets('閾値未満(40px)のオーバースクロールではリフレッシュが呼ばれない', (
      tester,
    ) async {
      bool refreshCalled = false;
      final ctrl = ScrollController();
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(
        buildSubject(
          onRefresh: () async {
            refreshCalled = true;
          },
          scrollController: ctrl,
        ),
      );
      await tester.pumpAndSettle();

      ctrl.jumpTo(-40); // abs = 40 < threshold(80) → no refresh
      await tester.pump();

      expect(refreshCalled, isFalse);
    });

    testWidgets('閾値未満のオーバースクロール中は矢印アイコンが表示される', (tester) async {
      final ctrl = ScrollController();
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(
        buildSubject(onRefresh: () async {}, scrollController: ctrl),
      );
      await tester.pumpAndSettle();

      ctrl.jumpTo(-40); // partial pull → shows arrow indicator
      await tester.pump();

      expect(find.byIcon(Icons.arrow_downward), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('リフレッシュ実行中はCircularProgressIndicatorが表示される', (
      tester,
    ) async {
      bool refreshCalled = false;
      final completer = Completer<void>();
      final ctrl = ScrollController();
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(
        buildSubject(
          onRefresh: () {
            refreshCalled = true;
            return completer.future; // stays "in progress" until completed
          },
          scrollController: ctrl,
        ),
      );
      await tester.pumpAndSettle();

      ctrl.jumpTo(-100);
      await tester.pump();

      expect(refreshCalled, isTrue);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byIcon(Icons.arrow_downward), findsNothing);

      completer.complete();
      await tester.pumpAndSettle();

      // インジケーターが消える
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('リフレッシュ完了後はインジケーターが消える', (tester) async {
      final ctrl = ScrollController();
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(
        buildSubject(onRefresh: () async {}, scrollController: ctrl),
      );
      await tester.pumpAndSettle();

      ctrl.jumpTo(-100);
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byIcon(Icons.arrow_downward), findsNothing);
    });
  });
}
