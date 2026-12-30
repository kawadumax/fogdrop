import 'package:flutter/services.dart';
import 'package:super_editor/super_editor.dart';

import 'fog_live_references.dart';
import 'inline_parser.dart';

/// Opens a `[[Drop]]` when it is tapped, while every other tap still edits.
///
/// Drop and Fog keep one mode for reading and writing, so the link opens on a
/// tap and is edited by long-press selection or the arrow keys, which never
/// reach this delegate.
class WikiLinkTapDelegate extends ContentTapDelegate {
  WikiLinkTapDelegate(this.document, this.onOpen);

  final Document document;

  /// Receives the link's title without its brackets.
  final ValueChanged<String> onOpen;

  @override
  MouseCursor? mouseCursorForContentHover(DocumentPosition hoverPosition) {
    final node = document.getNodeById(hoverPosition.nodeId);
    final position = hoverPosition.nodePosition;
    if (node is! TextNode || position is! TextNodePosition) return null;
    final offset = position.offset;
    for (final link in _links(node)) {
      if (link.start < offset && offset < link.end) {
        return SystemMouseCursors.click;
      }
    }
    return null;
  }

  @override
  TapHandlingInstruction onTap(DocumentTapDetails details) {
    final title = wikiLinkAt(
      document,
      details.documentLayout,
      details.layoutOffset,
    );
    if (title == null) return TapHandlingInstruction.continueHandling;
    onOpen(title);
    return TapHandlingInstruction.halt;
  }
}

/// The title of the `[[Drop]]` drawn under [layoutOffset], if any.
///
/// The nearest caret position only says which characters the tap fell
/// between, so the characters on both sides are checked against their own
/// boxes: a tap beside a link, or past the end of its line, is not on it.
String? wikiLinkAt(
  Document document,
  DocumentLayout layout,
  Offset layoutOffset,
) {
  final position = layout.getDocumentPositionNearestToOffset(layoutOffset);
  if (position == null) return null;
  final node = document.getNodeById(position.nodeId);
  final nodePosition = position.nodePosition;
  if (node is! TextNode || nodePosition is! TextNodePosition) return null;
  final caret = nodePosition.offset;
  for (final link in _links(node)) {
    if (caret < link.start || caret > link.end) continue;
    for (final index in [caret - 1, caret]) {
      if (index < link.start || index >= link.end) continue;
      if (!node.text.hasAttributionAt(
        index,
        attribution: fogLiveReferenceAttribution,
      )) {
        continue;
      }
      final box = layout.getRectForSelection(
        DocumentPosition(
          nodeId: node.id,
          nodePosition: TextNodePosition(offset: index),
        ),
        DocumentPosition(
          nodeId: node.id,
          nodePosition: TextNodePosition(offset: index + 1),
        ),
      );
      if (box != null && box.contains(layoutOffset)) return link.title;
    }
  }
  return null;
}

Iterable<({int start, int end, String title})> _links(TextNode node) sync* {
  final text = node.text.toPlainText();
  for (final match in InlineParser.wikiLinkPattern.allMatches(text)) {
    final raw = match[0]!;
    yield (
      start: match.start,
      end: match.end,
      title: raw.substring(2, raw.length - 2),
    );
  }
}
