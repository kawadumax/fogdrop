import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/editor/fog_draft_controller.dart';
import 'package:fogdrop/editor/fog_markdown_reader.dart';
import 'package:fogdrop/editor/fog_markdown_style.dart';
import 'package:fogdrop/editor/fog_task_component.dart';
import 'package:fogdrop/editor/fogdrop_editor.dart';
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:fogdrop/theme/app_palette.dart';
import 'package:fogdrop/theme/design_tokens.dart';
import 'package:super_editor/super_editor.dart';

const _tasks = '- [ ] 余白の段階を決める\n- [x] Memos と見比べる';

Widget _app(Widget child) => MaterialApp(
  theme: buildAppTheme(AppPalette.standard, Brightness.light),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  locale: const Locale('ja'),
  home: Scaffold(body: SizedBox(width: 480, height: 600, child: child)),
);

/// The middle of the first line of the paragraph that shows [text].
double _firstLineMiddle(WidgetTester tester, String text) {
  final paragraph = tester.allRenderObjects
      .whereType<RenderParagraph>()
      .firstWhere((p) => p.text.toPlainText().contains(text));
  final line = paragraph
      .getBoxesForSelection(const TextSelection(baseOffset: 0, extentOffset: 1))
      .first;
  return paragraph.localToGlobal(Offset(0, (line.top + line.bottom) / 2)).dy;
}

/// Each checkbox sits on the first line of its task, in a row no taller than
/// that line (or [fogTaskRowMinHeight]), not in Material's 48px box.
void _expectCheckboxesOnTheirLines(WidgetTester tester, List<String> texts) {
  final boxes = find.byType(Checkbox);
  expect(boxes, findsNWidgets(texts.length));
  for (var i = 0; i < texts.length; i++) {
    final box = tester.getRect(boxes.at(i));
    expect(box.height, lessThan(32), reason: texts[i]);
    expect(
      (box.center.dy - _firstLineMiddle(tester, texts[i])).abs(),
      lessThanOrEqualTo(2.5),
      reason: texts[i],
    );
  }
}

void main() {
  for (final toggle in [false, true]) {
    testWidgets('Fog cards draw - [ ] tasks with the shared row '
        '(${toggle ? 'tickable' : 'read only'})', (tester) async {
      String? changed;
      await tester.pumpWidget(
        _app(
          FogMarkdownReader(
            markdown: _tasks,
            onTaskToggle: toggle ? (value) => changed = value : null,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(FogTaskComponent), findsNWidgets(2));
      _expectCheckboxesOnTheirLines(tester, ['余白', 'Memos']);
      final first = tester.widget<Checkbox>(find.byType(Checkbox).first);
      expect(first.onChanged == null, !toggle);
      if (!toggle) return;
      await tester.tap(find.byType(Checkbox).first);
      await tester.pump();
      expect(changed, startsWith('- [x] 余白の段階を決める'));
    });
  }

  for (final dropBody in [false, true]) {
    testWidgets('the ${dropBody ? 'Drop editor' : 'Fog composer'} lines '
        'checkboxes up with their text', (tester) async {
      await tester.pumpWidget(
        _app(
          FogdropEditor(
            controller: TextEditingController(text: '$_tasks\n- TODO 洗濯物をたたむ'),
            compact: !dropBody,
            dropBody: dropBody,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(FogTaskComponent), findsNWidgets(2));
      _expectCheckboxesOnTheirLines(tester, ['余白', 'Memos', '洗濯物']);
    });
  }

  for (final dropBody in [false, true]) {
    testWidgets('the ${dropBody ? 'Drop editor' : 'Fog composer'} lays '
        'lists out like a Timeline card (#182)', (tester) async {
      await tester.pumpWidget(
        _app(
          FogdropEditor(
            controller: FogDraftController(
              text: '段落\n\n- 箇条書き\n  - 入れ子\n\n1. 一つ目\n\n- [ ] タスク',
            ),
            compact: !dropBody,
            dropBody: dropBody,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));

      double start(String text) => tester.allRenderObjects
          .whereType<RenderParagraph>()
          .firstWhere((p) => p.text.toPlainText().startsWith(text))
          .localToGlobal(Offset.zero)
          .dx;
      final paragraph = start('段落');
      expect(start('箇条書き') - paragraph, AppList.column);
      expect(start('入れ子') - paragraph, AppList.column * 2);
      expect(start('一つ目') - paragraph, AppList.column);
      expect(start('タスク') - paragraph, AppList.column);
      final dots = find.byKey(const ValueKey('fog-list-bullet'));
      expect(dots, findsNWidgets(2));
      expect(tester.getSize(dots.first), const Size.square(AppList.bullet));
      expect(find.text('1.'), findsOneWidget);
    });
  }

  test('Drop lists sit closer together than separate paragraphs', () {
    final document = MutableDocument(
      nodes: [
        ParagraphNode(id: 'intro', text: AttributedText('はじめに')),
        ListItemNode.unordered(id: 'a', text: AttributedText('一つめ')),
        ListItemNode.unordered(id: 'b', text: AttributedText('二つめ')),
        TaskNode(id: 'c', text: AttributedText('三つめ'), isComplete: false),
        ParagraphNode(id: 'after', text: AttributedText('おわりに')),
      ],
    );
    final styles = dropMarkdownStyles(
      buildAppTheme(AppPalette.standard, Brightness.light),
      const Locale('ja'),
    );
    double? top(String id) {
      final node = document.getNodeById(id)!;
      double? result;
      for (final rule in styles.rules) {
        if (!rule.selector.matches(document, node)) continue;
        final padding = rule.styler(document, node)[Styles.padding];
        if (padding is CascadingPadding && padding.top != null) {
          result = padding.top;
        }
      }
      return result;
    }

    expect(top('a'), 4, reason: 'a list starts a paragraph apart');
    expect(top('b'), lessThan(top('a')!));
    expect(top('c'), top('b'), reason: 'tasks join the list above them');
    expect(top('after'), 4);
  });
}
