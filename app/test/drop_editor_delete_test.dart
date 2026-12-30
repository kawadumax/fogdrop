import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/editor/stored_body.dart';
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:fogdrop/main_web_demo.dart' show BrowserContext;
import 'package:fogdrop/providers/drop_context_provider.dart';
import 'package:fogdrop/providers/drops_provider.dart';
import 'package:fogdrop/repositories/drop_draft_store.dart';
import 'package:fogdrop/repositories/fog_api_exception.dart';
import 'package:fogdrop/models/drop_data.dart';
import 'package:fogdrop/ui/pages/drop_editor_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _drop = DropData(
  id: 'drop-to-delete',
  title: 'いらないメモ',
  content: StoredBody.encode('もう使わない'),
  tags: const [],
  isBookmarked: false,
  createdAt: 1,
  updatedAt: 1,
);

class _Drops extends DropsNotifier {
  _Drops({this.failWith});

  final Object? failWith;
  final removed = <DropData>[];

  @override
  List<DropData> build() => [_drop];

  @override
  Future<void> removeDropFromSnapshot(DropData snapshot) async {
    if (failWith case final error?) throw error;
    removed.add(snapshot);
    state = AsyncData([
      for (final drop in state.value ?? <DropData>[])
        if (drop.id != snapshot.id) drop,
    ]);
  }
}

final _menu = find.byKey(const ValueKey('drop-editor-menu'));
final _deleteItem = find.byKey(const ValueKey('drop-editor-delete'));
final _confirm = find.byKey(const ValueKey('drop-delete-confirm'));
const _message = 'このDropを削除してもよろしいですか？';

/// Opens [page] on top of a home screen and records what it pops with.
Future<List<Object?>> _push(
  WidgetTester tester,
  _Drops drops,
  Widget page, {
  Map<String, Object> preferences = const {},
}) async {
  SharedPreferences.setMockInitialValues(preferences);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 800);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final popped = <Object?>[];
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        dropsProvider.overrideWith(() => drops),
        dropContextApiProvider.overrideWith((ref) => BrowserContext(const [])),
      ],
      child: MaterialApp(
        locale: const Locale('ja'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async => popped.add(
                  await Navigator.of(
                    context,
                  ).push(MaterialPageRoute(builder: (_) => page)),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await _settle(tester);
  return popped;
}

/// The open editor keeps an animation running, so wait a fixed time instead of
/// for every frame to stop.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _chooseDelete(WidgetTester tester) async {
  await tester.tap(_menu);
  await _settle(tester);
  await tester.tap(_deleteItem);
  await _settle(tester);
}

void main() {
  testWidgets('a saved Drop can be deleted from its own screen', (
    tester,
  ) async {
    final drops = _Drops();
    final draftKey = DropDraftStore.key(remote: false, dropId: _drop.id);
    final popped = await _push(
      tester,
      drops,
      DropEditorPage(existingDrop: _drop),
    );

    // An edit leaves a recovery copy on the device.
    await tester.enterText(find.byType(TextField).first, 'いらないメモ（書きかけ）');
    await _settle(tester);
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getString(draftKey), isNotNull);

    // Cancelling the confirmation keeps the Drop and the screen.
    await _chooseDelete(tester);
    expect(find.text(_message), findsOneWidget);
    await tester.tap(find.text('キャンセル'));
    await _settle(tester);
    expect(drops.removed, isEmpty);
    expect(find.byType(DropEditorPage), findsOneWidget);

    await _chooseDelete(tester);
    await tester.tap(_confirm);
    await _settle(tester);
    expect(drops.removed.map((drop) => drop.id), [_drop.id]);
    expect(find.byType(DropEditorPage), findsNothing);
    expect(popped, [true]);
    expect(preferences.getString(draftKey), isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a failed delete keeps the Drop open and says why', (
    tester,
  ) async {
    final drops = _Drops(failWith: FogApiException(412, 'conflict'));
    final popped = await _push(
      tester,
      drops,
      DropEditorPage(existingDrop: _drop),
    );

    await _chooseDelete(tester);
    await tester.tap(_confirm);
    await _settle(tester);
    expect(find.byType(DropEditorPage), findsOneWidget);
    expect(find.byType(SnackBar), findsOneWidget);
    expect(popped, isEmpty);
    expect(tester.widget<PopupMenuButton<String>>(_menu).enabled, isTrue);
  });

  testWidgets('an unsaved Drop has nothing to delete', (tester) async {
    await _push(
      tester,
      _Drops(),
      const DropEditorPage(initialTag: 'まだない', initialTitle: 'まだない'),
    );
    expect(find.byType(DropEditorPage), findsOneWidget);
    expect(_menu, findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
