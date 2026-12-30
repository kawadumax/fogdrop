import 'dart:convert';
import 'package:super_editor/super_editor.dart';

import 'block.dart';
import 'fog_article.dart';
import 'fog_document.dart';
import 'fog_document_markdown.dart';
import 'fog_references.dart';
import 'markdown_exporter.dart';

/// A Fog or Drop body in the app. Three forms exist:
/// - `fogdrop:doc:1` + JSON: a Fog written in the visual editor. The editor
///   document is the truth; Markdown is only derived from it for reading.
/// - `fogdrop:markdown:1` + Markdown: Drops, external posts, older Fogs and
///   Fogs saved from the Markdown view. Converted to a document when a Fog
///   is next edited visually.
/// - Unmarked rows predate the Markdown writer. Never rewrite one on read.
abstract final class StoredBody {
  static const prefix = 'fogdrop:markdown:1\n';
  static const documentPrefix = 'fogdrop:doc:1\n';
  static String encode(String text) => prefix + text;

  static bool isDocument(String value) => value.startsWith(documentPrefix);

  /// Null if [value] isn't a readable document body.
  static FogDocumentValue? document(String value) => isDocument(value)
      ? FogDocumentCodec.decode(value.substring(documentPrefix.length))
      : null;

  /// A document with no text is stored as an empty Markdown body, so the
  /// server's emptiness rule keeps working without reading JSON.
  static String? encodeDocument(Document document, {FogArticle? article}) {
    if (FogDocuments.isBlank(document)) {
      return encode(FogArticleMarkdown.join('', article));
    }
    final json = FogDocumentCodec.encode(document, article: article);
    return json == null ? null : documentPrefix + json;
  }

  /// The body as the server stores it. Documents keep their marker; Markdown
  /// is sent bare, as before, so the Worker and external posts are unchanged.
  static String forServer(String value) {
    if (isDocument(value) && document(value) != null) return value;
    return emptyIfBlank(text(value));
  }

  /// A server body back into the app. Unmarked text is Markdown, which is
  /// what older rows and external posts are.
  static String fromServer(String body) =>
      isDocument(body) && document(body) != null ? body : encode(body);

  /// Applies a checkbox or TODO status change that a reading surface made to
  /// this body's Markdown ([updated] includes any article link). A document
  /// takes only the changed statuses, so nothing else about it moves.
  /// Returns null if the change can't be matched to the document.
  static String? withMarkdownStatuses(String value, String updated) {
    final stored = document(value);
    if (stored == null) return encode(updated);
    final parts = FogArticleMarkdown.split(updated);
    final edited = FogDocuments.fromMarkdown(parts.body);
    if (edited == null) return null;
    final merged = FogDocuments.withStatusesFrom(stored.document, edited);
    if (merged == null) return null;
    return encodeDocument(merged, article: stored.article);
  }

  /// A whitespace-only Markdown body is absent. Never trim a real body:
  /// Markdown uses spaces and line breaks for formatting.
  static String emptyIfBlank(String markdown) =>
      markdown.trim().isEmpty ? '' : markdown;

  static bool editable(String value) =>
      value.startsWith(prefix) || document(value) != null;
  static String text(String value) {
    if (value.startsWith(prefix)) return value.substring(prefix.length);
    if (isDocument(value)) {
      final stored = document(value);
      // A damaged document is shown as its raw text, never rewritten.
      if (stored == null) return value.substring(documentPrefix.length);
      return FogArticleMarkdown.join(
        FogDocumentMarkdown.export(stored.document),
        stored.article,
      );
    }
    final blocks = legacyBlocks(value);
    return blocks == null ? value : MarkdownExporter.export(blocks);
  }

  /// Normalizes legacy task markers for a read-only Markdown surface without
  /// changing the stored bytes or the Markdown produced by the export action.
  static String markdownForReading(String value) {
    if (editable(value)) return text(value);
    final blocks = legacyBlocks(value);
    return blocks == null
        ? value
        : MarkdownExporter.export(blocks, forReading: true);
  }

  static List<Block>? legacyBlocks(String value) {
    if (!value.trimLeft().startsWith('{')) return null;
    try {
      final data = jsonDecode(value);
      if (data is! Map || data['blocks'] is! List) return null;
      final nodes = data['blocks'] as List;
      if (nodes.isEmpty || !nodes.every(_isBlock)) return null;
      return nodes
          .map((n) => Block.fromJson(n as Map<String, dynamic>))
          .toList();
    } on Object {
      return null;
    }
  }

  static bool _isBlock(dynamic node) =>
      node is Map &&
      node['type'] is String &&
      node['content'] is String &&
      (node['children'] == null ||
          (node['children'] is List &&
              (node['children'] as List).every(_isBlock)));

  /// A Drop's tags are the ones written in its body, so a tag removed from
  /// the body is removed from the Drop too (#119). [markdown] is read by the
  /// same rule as a Fog's tags (#163).
  static List<String> tags(String markdown) =>
      FogReferences.values(markdown, FogReferenceKind.tag).toList();
}
