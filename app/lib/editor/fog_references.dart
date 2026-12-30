import 'package:super_editor/super_editor.dart';

import 'fog_document.dart';
import 'fog_markdown_style.dart';

enum FogReferenceKind { tag, dropLink }

typedef FogReference = ({
  int start,
  int end,
  String value,
  FogReferenceKind kind,
});

/// References are derived from visible Markdown text, not persisted separately.
///
/// This is the one rule for what counts as a `#tag` or a `[[Drop]]`: Fogs,
/// Drops, the editor's live marks and card excerpts all read tags through it,
/// so the same text gives the same tags everywhere (#163).
abstract final class FogReferences {
  static final _pattern = RegExp(
    r'#([\p{L}\p{M}\p{N}_]+(?:-[\p{L}\p{M}\p{N}_]+)*)|\[\[([^\[\]\n\r]+)\]\]',
    unicode: true,
  );
  // Keep URL fragments and English identifiers (e.g. issue#123) literal.
  static final _tagPrefix = RegExp(r'[A-Za-z0-9_/#%\-]');

  /// References in one line of plain text, by the characters alone. Use
  /// [inNode] where the text sits in a document, so code and links are left
  /// out.
  static Iterable<FogReference> inText(String text) sync* {
    for (final match in _pattern.allMatches(text)) {
      final tag = match.group(1);
      if (tag != null &&
          match.start > 0 &&
          _tagPrefix.hasMatch(text[match.start - 1])) {
        continue;
      }
      final value = (tag ?? match.group(2)!).trim();
      if (value.isEmpty) continue;
      yield (
        start: match.start,
        end: match.end,
        value: value,
        kind: tag == null ? FogReferenceKind.dropLink : FogReferenceKind.tag,
      );
    }
  }

  static Iterable<FogReference> inNode(DocumentNode node) sync* {
    if (node is! TextNode ||
        node.getMetadataValue('blockType') == codeAttribution) {
      return;
    }
    final attributed = node.text;
    for (final reference in inText(attributed.toPlainText())) {
      var literal = false;
      for (var offset = reference.start; offset < reference.end; offset++) {
        if (attributed
            .getAllAttributionsAt(offset)
            .any(
              (attr) => attr == codeAttribution || attr is LinkAttribution,
            )) {
          literal = true;
          break;
        }
      }
      if (!literal) yield reference;
    }
  }

  /// The Drop names [markdown] refers to with `#tag` or `[[link]]`, in the
  /// order they first appear (#181). A Drop's title is its tag, so both
  /// name a Drop.
  static List<String> names(String markdown) => {
    ...values(markdown, FogReferenceKind.tag),
    ...values(markdown, FogReferenceKind.dropLink),
  }.toList();

  /// The values of [kind] in [markdown], in the order they first appear.
  static Set<String> values(String markdown, FogReferenceKind kind) {
    if (!markdown.contains(kind == FogReferenceKind.tag ? '#' : '[[')) {
      return const {};
    }
    if (markdown.length <= 40000) {
      try {
        return {
          for (final node in FogDocuments.decodedMarkdown(
            parseFogMarkdown(markdown),
          ))
            for (final reference in inNode(node))
              if (reference.kind == kind) reference.value,
        };
      } on Object {
        // Read it line by line below.
      }
    }
    // Too long to parse quickly (a long Drop): the same rule, line by line,
    // so a long body still keeps its tags.
    return {
      for (final line in markdown.split('\n'))
        for (final reference in inText(line))
          if (reference.kind == kind) reference.value,
    };
  }
}
