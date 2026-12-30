import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _settle(WidgetTester t) async {
  await t.pump();
  await t.pump(const Duration(milliseconds: 500));
}

/// Opens the editor's Markdown menu (the [index]th one on screen) and picks
/// the item with [itemKey].
Future<void> pickMarkdownMenu(
  WidgetTester t,
  String itemKey, {
  int index = 0,
}) async {
  await t.tap(find.byKey(const ValueKey('editor-markdown-menu')).at(index));
  await _settle(t);
  await t.tap(find.byKey(ValueKey(itemKey)));
  await _settle(t);
}

/// Pastes [markdown] into the visual editor through its Markdown menu.
Future<void> pasteFogMarkdown(
  WidgetTester t,
  String markdown, {
  int index = 0,
}) async {
  await pickMarkdownMenu(t, 'editor-paste-markdown', index: index);
  await t.enterText(
    find.byKey(const ValueKey('markdown-paste-field')),
    markdown,
  );
  await t.tap(find.byKey(const ValueKey('markdown-paste-insert')));
  await _settle(t);
}
