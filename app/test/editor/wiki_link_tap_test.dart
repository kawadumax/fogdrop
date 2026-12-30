import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/editor/fogdrop_editor.dart';
import 'package:super_editor/super_editor.dart';
import 'package:super_editor/super_editor_test.dart';

/// Drop and Fog have one mode for reading and writing: a tap on `[[Drop]]`
/// opens it, any other tap still places the caret.
void main() {
  /// The Drop page lays its body out as a sliver; the Fog composer doesn't.
  Future<List<String>> pumpDrop(
    WidgetTester t,
    String text, {
    bool canOpen = true,
    bool composer = false,
  }) async {
    final opened = <String>[];
    final controller = TextEditingController(text: text);
    addTearDown(controller.dispose);
    final onOpenLink = canOpen ? opened.add : null;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: composer
              ? FogdropEditor(
                  controller: controller,
                  compact: true,
                  growWithContent: true,
                  onOpenLink: onOpenLink,
                  captureChrome: const FogCaptureChrome(
                    hint: 'Jot',
                    submit: SizedBox.shrink(),
                  ),
                )
              : CustomScrollView(
                  slivers: [
                    FogdropEditor(
                      controller: controller,
                      dropBody: true,
                      asSliver: true,
                      onOpenLink: onOpenLink,
                    ),
                  ],
                ),
        ),
      ),
    );
    await t.pump(const Duration(milliseconds: 400));
    return opened;
  }

  TextNode firstNode() =>
      SuperEditorInspector.findDocument()!.first as TextNode;

  /// Global point inside the character at [index] of the first paragraph,
  /// [fraction] of the way across it.
  Offset charPoint(int index, {double fraction = 0.5}) {
    final layout = SuperEditorInspector.findDocumentLayout();
    final node = firstNode();
    final box = layout.getRectForSelection(
      DocumentPosition(
        nodeId: node.id,
        nodePosition: TextNodePosition(offset: index),
      ),
      DocumentPosition(
        nodeId: node.id,
        nodePosition: TextNodePosition(offset: index + 1),
      ),
    )!;
    return layout.getGlobalOffsetFromDocumentOffset(
      Offset(box.left + box.width * fraction, box.center.dy),
    );
  }

  testWidgets(
    'a tap on a WikiLink opens it without moving the caret',
    (t) async {
      final opened = await pumpDrop(t, 'see [[Alpha]] here');
      final before = SuperEditorInspector.findDocumentSelection();
      await t.tapAt(charPoint(7));
      await t.pump(const Duration(milliseconds: 400));
      expect(opened, ['Alpha']);
      expect(SuperEditorInspector.findDocumentSelection(), before);
      await t.pumpWidget(const SizedBox());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'the outer brackets open the link too',
    (t) async {
      final opened = await pumpDrop(t, 'see [[Alpha]] here');
      // Right half of the last `]`: the nearest caret is past the link.
      await t.tapAt(charPoint(12, fraction: 0.85));
      await t.pump(const Duration(milliseconds: 400));
      // Left half of the first `[`: the nearest caret is before the link.
      await t.tapAt(charPoint(4, fraction: 0.15));
      await t.pump(const Duration(milliseconds: 400));
      expect(opened, ['Alpha', 'Alpha']);
      await t.pumpWidget(const SizedBox());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'a tap beside a link edits as before',
    (t) async {
      final opened = await pumpDrop(t, 'see [[Alpha]]');
      await t.tapAt(charPoint(1));
      await t.pump(const Duration(milliseconds: 400));
      // Past the end of the line, right after the link.
      final end = charPoint(12, fraction: 1);
      await t.tapAt(end + const Offset(60, 0));
      await t.pump(const Duration(milliseconds: 400));
      expect(opened, isEmpty);
      final caret =
          SuperEditorInspector.findDocumentSelection()!.extent.nodePosition
              as TextNodePosition;
      expect(caret.offset, 13);
      await t.pumpWidget(const SizedBox());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'a tap in the Fog composer opens the link without raising the keyboard',
    (t) async {
      final opened = await pumpDrop(t, 'see [[Alpha]] here', composer: true);
      await t.tapAt(charPoint(7));
      await t.pump(const Duration(milliseconds: 400));
      expect(opened, ['Alpha']);
      expect(SuperEditorInspector.findDocumentSelection(), isNull);
      expect(t.testTextInput.isVisible, isFalse);
      await t.tapAt(charPoint(1));
      await t.pump(const Duration(milliseconds: 400));
      expect(opened, ['Alpha']);
      expect(SuperEditorInspector.findDocumentSelection(), isNotNull);
      await t.pumpWidget(const SizedBox());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'a click opens the link on desktop',
    (t) async {
      final opened = await pumpDrop(t, 'see [[Alpha]] here');
      await t.tapAt(charPoint(8));
      await t.pump(const Duration(milliseconds: 400));
      expect(opened, ['Alpha']);
      await t.pumpWidget(const SizedBox());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets(
    'a long press selects inside the link instead of opening it',
    (t) async {
      final opened = await pumpDrop(t, 'see [[Alpha]] here');
      await t.longPressAt(charPoint(7));
      await t.pump(const Duration(milliseconds: 400));
      expect(opened, isEmpty);
      final selection = SuperEditorInspector.findDocumentSelection()!;
      final start = (selection.start.nodePosition as TextNodePosition).offset;
      final end = (selection.end.nodePosition as TextNodePosition).offset;
      expect(start, lessThanOrEqualTo(7));
      expect(end, greaterThanOrEqualTo(8));
      await t.pumpWidget(const SizedBox());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'without a handler a tap on a link only places the caret',
    (t) async {
      await pumpDrop(t, 'see [[Alpha]] here', canOpen: false);
      await t.tapAt(charPoint(7));
      await t.pump(const Duration(milliseconds: 400));
      final caret =
          SuperEditorInspector.findDocumentSelection()!.extent.nodePosition
              as TextNodePosition;
      expect(caret.offset, anyOf(7, 8));
      await t.pumpWidget(const SizedBox());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
