import 'package:super_editor/super_editor.dart';

import 'drop_names.dart';
import 'fog_references.dart';
import 'stored_body.dart';

/// Rewrites the `#old` and `[[old]]` in a body to a Drop's new name when
/// the Drop is renamed (#181). The same rule as [FogReferences] finds them,
/// so code and links stay as written.
abstract final class DropRename {
  /// How [name] is written where a reference of [kind] stood: a `#tag`
  /// stays a tag when the name can be one, and becomes `[[name]]` when it
  /// can't (a space, for one).
  static String reference(String name, FogReferenceKind kind) {
    final trimmed = name.trim();
    if (kind == FogReferenceKind.tag) {
      final tag = '#$trimmed';
      final found = FogReferences.inText(tag).toList();
      if (found.length == 1 &&
          found.single.kind == FogReferenceKind.tag &&
          found.single.start == 0 &&
          found.single.end == tag.length &&
          found.single.value == trimmed) {
        return tag;
      }
    }
    return '[[$trimmed]]';
  }

  /// Whether [stored] (a body in the app's form) refers to [name].
  static bool refersTo(String stored, String name) {
    final key = dropNameKey(name);
    return key.isNotEmpty &&
        FogReferences.names(
          StoredBody.text(stored),
        ).any((value) => dropNameKey(value) == key);
  }

  /// [stored] with its references to [oldName] written as [newName], in
  /// the app's form. Null when it has none, or when it can't be rewritten
  /// (a body older than the Markdown writer, or a damaged document).
  static String? rewrite(String stored, String oldName, String newName) {
    final key = dropNameKey(oldName);
    if (key.isEmpty || newName.trim().isEmpty) return null;
    if (StoredBody.isDocument(stored)) {
      final value = StoredBody.document(stored);
      if (value == null) return null;
      final document = _rewriteDocument(value.document, key, newName);
      if (document == null) return null;
      return StoredBody.encodeDocument(document, article: value.article);
    }
    if (!stored.startsWith(StoredBody.prefix)) return null;
    final markdown = _rewriteMarkdown(
      stored.substring(StoredBody.prefix.length),
      key,
      newName,
    );
    return markdown == null ? null : StoredBody.encode(markdown);
  }

  static MutableDocument? _rewriteDocument(
    Document document,
    String key,
    String newName,
  ) {
    var changed = false;
    final nodes = <DocumentNode>[];
    for (final node in document) {
      final matches = [
        for (final reference in FogReferences.inNode(node))
          if (dropNameKey(reference.value) == key) reference,
      ];
      if (matches.isEmpty || node is! TextNode) {
        nodes.add(node);
        continue;
      }
      var text = node.text;
      // From the end, so earlier offsets stay where they were.
      for (final reference in matches.reversed) {
        final attributions = text.getAllAttributionsAt(reference.start);
        text = text
            .removeRegion(
              startOffset: reference.start,
              endOffset: reference.end,
            )
            .insertString(
              textToInsert: DropRename.reference(newName, reference.kind),
              startOffset: reference.start,
              applyAttributions: attributions,
            );
      }
      nodes.add(_withText(node, text));
      changed = true;
    }
    return changed ? MutableDocument(nodes: nodes) : null;
  }

  static DocumentNode _withText(TextNode node, AttributedText text) =>
      node is TaskNode
      ? TaskNode(
          id: node.id,
          text: text,
          metadata: node.metadata,
          isComplete: node.isComplete,
          indent: node.indent,
        )
      : node.copyTextNodeWith(text: text);

  static final _fence = RegExp(r'^\s*(```|~~~)');
  static final _inlineCode = RegExp(r'`+[^`]*`+');

  /// Markdown, line by line: fenced code and inline code stay as written.
  static String? _rewriteMarkdown(String markdown, String key, String newName) {
    var changed = false;
    var inFence = false;
    final lines = markdown.split('\n');
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (_fence.hasMatch(line)) {
        inFence = !inFence;
        continue;
      }
      if (inFence) continue;
      final code = [
        for (final match in _inlineCode.allMatches(line))
          (start: match.start, end: match.end),
      ];
      final matches = [
        for (final reference in FogReferences.inText(line))
          if (dropNameKey(reference.value) == key &&
              !code.any(
                (span) =>
                    reference.start < span.end && span.start < reference.end,
              ))
            reference,
      ];
      if (matches.isEmpty) continue;
      var next = line;
      for (final reference in matches.reversed) {
        next = next.replaceRange(
          reference.start,
          reference.end,
          DropRename.reference(newName, reference.kind),
        );
      }
      lines[i] = next;
      changed = true;
    }
    return changed ? lines.join('\n') : null;
  }
}
