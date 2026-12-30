import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/editor/fogdrop_editor.dart';
import 'package:super_editor/super_editor.dart';

void main() {
  const commandMenu = ValueKey('daily-note-editor-commands');
  const source = ValueKey('markdown-source-field');

  Future<void> choose(WidgetTester tester, String command) async {
    await tester.tap(find.byKey(commandMenu));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.text(command));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
  }

  Future<TextEditingController> open(
    WidgetTester tester,
    String text, {
    DailyNoteEditorActions? actions,
  }) async {
    final controller = TextEditingController(text: text);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FogdropEditor(
            controller: controller,
            dropBody: true,
            autofocus: true,
            dailyNoteActions: actions,
          ),
        ),
      ),
    );
    await tester.pump();
    return controller;
  }

  testWidgets('visual today toolbar replaces a typed token', (tester) async {
    final controller = await open(
      tester,
      '/today',
      actions: DailyNoteEditorActions(
        now: () => DateTime(2026, 12, 6, 23, 59),
        pickDate: () async => throw StateError('today must not open picker'),
      ),
    );
    expect(controller.text, '/today');
    await choose(tester, '/today');
    expect(controller.text.trim(), '[[date:2026-12-06]]');
  });

  testWidgets('visual date picker uses the chosen civil day', (tester) async {
    final answer = Completer<DateTime?>();
    final controller = await open(
      tester,
      '/date',
      actions: DailyNoteEditorActions(pickDate: () => answer.future),
    );
    await choose(tester, '/date');
    expect(controller.text, '/date');
    answer.complete(DateTime.utc(2028, 2, 29));
    await tester.pump();
    expect(controller.text.trim(), '[[date:2028-02-29]]');
  });

  testWidgets(
    'visual physical Enter executes only the exact command',
    (tester) async {
      final controller = await open(
        tester,
        'Prefix /today',
        actions: DailyNoteEditorActions(
          now: () => DateTime(2026, 12, 6),
          pickDate: () async => null,
        ),
      );
      final editor = tester.widget<SuperEditor>(find.byType(SuperEditor));
      final node = editor.editor.document.getNodeAt(0)!;
      editor.editor.execute([
        ChangeSelectionRequest(
          DocumentSelection.collapsed(
            position: DocumentPosition(
              nodeId: node.id,
              nodePosition: node.endPosition,
            ),
          ),
          SelectionChangeType.placeCaret,
          SelectionReason.userInteraction,
        ),
      ]);
      editor.focusNode!.requestFocus();
      await tester.pump();
      expect(controller.text, 'Prefix /today');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(controller.text.trim(), 'Prefix [[date:2026-12-06]]');
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets('a real date dialog returns to the original visual selection', (
    tester,
  ) async {
    final controller = await open(
      tester,
      '/date',
      actions: DailyNoteEditorActions(
        pickDate: () => showDatePicker(
          context: tester.element(find.byType(FogdropEditor)),
          initialDate: DateTime(2026, 12, 6),
          firstDate: DateTime(2025),
          lastDate: DateTime(2027),
        ),
      ),
    );
    await choose(tester, '/date');
    await tester.tap(find.text('OK'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(controller.text.trim(), '[[date:2026-12-06]]');
  });

  testWidgets('source Enter is explicit and IME composition is left alone', (
    tester,
  ) async {
    final controller = await open(
      tester,
      '![remote](https://example.invalid/example.png)\n/today',
      actions: DailyNoteEditorActions(
        now: () => DateTime(2026, 12, 6),
        pickDate: () async => null,
      ),
    );
    final original = controller.text;
    final end = original.length;
    await tester.tap(find.byKey(source));
    controller.value = TextEditingValue(
      text: original,
      selection: TextSelection.collapsed(offset: end),
      composing: TextRange(start: end - 6, end: end),
    );
    await tester.pump();
    await choose(tester, '/today');
    expect(controller.text, original);
    await tester.tap(find.byKey(source));
    controller.value = controller.value.copyWith(
      selection: TextSelection.collapsed(offset: end),
      composing: TextRange.empty,
    );
    await tester.pump();
    expect(controller.text, original);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(
      controller.text,
      original.replaceFirst('/today', '[[date:2026-12-06]]'),
    );
  });

  testWidgets('cancelled picker leaves command and cursor untouched', (
    tester,
  ) async {
    final controller = await open(
      tester,
      '![remote](https://example.invalid/example.png)\n/date',
      actions: DailyNoteEditorActions(pickDate: () async => null),
    );
    final original = controller.text;
    await choose(tester, '/date');
    expect(controller.text, original);
  });

  testWidgets(
    'opt-out hides command assists and preserves literal slash text',
    (tester) async {
      final controller = await open(tester, '/today');
      expect(find.byKey(commandMenu), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(controller.text.trim(), '/today');
    },
  );

  for (final (command, now, day) in [
    ('/yesterday', DateTime(2027, 1, 1, 0, 15), '2026-12-31'),
    ('/tomorrow', DateTime(2026, 12, 31, 23, 45), '2027-01-01'),
    ('/tomorrow', DateTime(2028, 2, 28, 23, 45), '2028-02-29'),
  ]) {
    testWidgets('$command uses local civil date $day', (tester) async {
      final controller = await open(
        tester,
        command,
        actions: DailyNoteEditorActions(
          now: () => now,
          pickDate: () async =>
              throw StateError('relative date needs no picker'),
        ),
      );
      await choose(tester, command);
      expect(controller.text.trim(), '[[date:$day]]');
    });
  }

  testWidgets('misspelled /tommorow remains plain text', (tester) async {
    final controller = await open(
      tester,
      '![remote](https://example.invalid/example.png)\n/tommorow',
      actions: DailyNoteEditorActions(pickDate: () async => null),
    );
    final original = controller.text;
    await tester.tap(find.byKey(source));
    controller.selection = TextSelection.collapsed(offset: original.length);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(controller.text.trim(), original);
  });
}
