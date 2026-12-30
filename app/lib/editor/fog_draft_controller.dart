import 'package:flutter/widgets.dart';
import 'package:super_editor/super_editor.dart';

import 'fog_article.dart';
import 'fog_document.dart';
import 'fog_document_markdown.dart';
import 'managed_todo.dart';
import 'stored_body.dart';

/// The draft of a Fog or a Drop. While the visual editor has been used, [document] is
/// the truth and is what gets saved; [text] only mirrors it as Markdown for
/// tag lookup, link previews and the Markdown view.
///
/// Typing into [text] directly (the Markdown view) drops the document, and
/// the Fog is then saved as the Markdown that was typed.
class FogDraftController extends TextEditingController {
  FogDraftController({super.text});

  MutableDocument? _document;
  bool _syncing = false;

  /// The document to save, or null when the Markdown in [text] is the truth.
  MutableDocument? get document => _document;

  /// Opens a stored body and returns its article attachment. A Drop has no
  /// article, so with [articles] false a trailing link stays in the text.
  FogArticle? load(String stored, {bool articles = true}) {
    final value = StoredBody.document(stored);
    if (value != null) {
      _mirror(value.document);
      return value.article;
    }
    if (!articles) {
      _document = null;
      text = StoredBody.text(stored);
      return null;
    }
    final parts = FogArticleMarkdown.split(StoredBody.text(stored));
    text = parts.body;
    return parts.article;
  }

  /// Called by the visual editor after each edit.
  void updateFromEditor(MutableDocument document) => _mirror(document);

  /// Called by the visual editor when an edit is undone back to the state it
  /// opened with, so an untouched Markdown Fog isn't rewritten.
  void restore(String text, MutableDocument? document) {
    _syncing = true;
    try {
      if (this.text != text) this.text = text;
    } finally {
      _syncing = false;
    }
    _document = document;
  }

  void _mirror(MutableDocument document) {
    _document = document;
    final markdown = markdownFor(document);
    if (text == markdown) return;
    _syncing = true;
    try {
      text = markdown;
    } finally {
      _syncing = false;
    }
  }

  /// Markdown that stands in for the document in [text]. Blank lines the
  /// writer added still count as content for the placeholder.
  static String markdownFor(Document document) {
    final markdown = FogDocumentMarkdown.export(document);
    if (markdown.isEmpty && document.nodeCount > 1) {
      return '\n' * (document.nodeCount - 1);
    }
    return markdown;
  }

  /// The body to save, with [article] attached.
  String storedBody({FogArticle? article}) {
    if (_document case final document?) {
      if (StoredBody.encodeDocument(document, article: article)
          case final value?) {
        return value;
      }
      // A node the stored format can't hold yet (e.g. a pasted image):
      // keep the content as Markdown rather than drop it.
      return StoredBody.encode(
        FogArticleMarkdown.join(serializeManagedDocument(document), article),
      );
    }
    return StoredBody.encode(
      FogArticleMarkdown.join(StoredBody.emptyIfBlank(text), article),
    );
  }

  @override
  set value(TextEditingValue newValue) {
    if (!_syncing && newValue.text != value.text) _document = null;
    super.value = newValue;
  }
}

/// Copies a document so an editor can work on it without sharing nodes.
MutableDocument copyFogDocument(Document document) {
  final json = FogDocumentCodec.encode(document);
  return (json == null ? null : FogDocumentCodec.decode(json)?.document) ??
      MutableDocument(nodes: document.toList());
}
