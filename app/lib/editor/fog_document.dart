import 'dart:convert';

import 'package:super_editor/super_editor.dart';

import 'fog_article.dart';
import 'fog_markdown_style.dart';
import 'managed_todo.dart';

/// A Fog body as the editor holds it: the document is the truth, and the
/// article is a separate attachment, not a Markdown link in the text.
final class FogDocumentValue {
  const FogDocumentValue(this.document, [this.article]);
  final MutableDocument document;
  final FogArticle? article;
}

/// The stored form of a Fog document. Markdown is never parsed or written on
/// the way in or out, so re-opening a Fog cannot change what was written.
abstract final class FogDocumentCodec {
  static const version = 1;

  /// Returns null if the document holds a node this format cannot keep.
  static String? encode(Document document, {FogArticle? article}) {
    final nodes = <Map<String, Object?>>[];
    for (final node in document) {
      final value = _encodeNode(node);
      if (value == null) return null;
      nodes.add(value);
    }
    return jsonEncode({
      'v': version,
      'nodes': nodes,
      if (article != null) 'article': _encodeArticle(article),
    });
  }

  static FogDocumentValue? decode(String json) {
    try {
      final data = jsonDecode(json);
      if (data is! Map || data['v'] != version || data['nodes'] is! List) {
        return null;
      }
      final nodes = <DocumentNode>[];
      for (final item in data['nodes'] as List) {
        final node = _decodeNode(item);
        if (node == null) return null;
        nodes.add(node);
      }
      if (nodes.isEmpty) {
        nodes.add(
          ParagraphNode(id: Editor.createNodeId(), text: AttributedText()),
        );
      }
      final article = data['article'];
      return FogDocumentValue(
        MutableDocument(nodes: nodes),
        article is Map ? _decodeArticle(article) : null,
      );
    } on Object {
      return null;
    }
  }

  static bool supports(DocumentNode node) => _encodeNode(node) != null;

  static const _blockNames = {
    'paragraph': paragraphAttribution,
    'quote': blockquoteAttribution,
    'code': codeAttribution,
    'h1': header1Attribution,
    'h2': header2Attribution,
    'h3': header3Attribution,
    'h4': header4Attribution,
    'h5': header5Attribution,
    'h6': header6Attribution,
  };

  static Map<String, Object?>? _encodeNode(DocumentNode node) {
    if (node is HorizontalRuleNode) return {'type': 'rule'};
    if (node is ImageNode) {
      return {
        'type': 'image',
        'url': node.imageUrl,
        if (node.altText.isNotEmpty) 'alt': node.altText,
      };
    }
    if (node is! TextNode) return null;
    final text = {
      'text': node.text.toPlainText(),
      if (_encodeMarks(node.text) case final marks? when marks.isNotEmpty)
        'marks': marks,
    };
    if (managedNodeStatus(node) case final status?) {
      return {'type': 'todo', 'status': status.marker, ...text};
    }
    if (node is TaskNode) {
      return {
        'type': 'check',
        'checked': node.isComplete,
        if (node.indent > 0) 'indent': node.indent,
        ...text,
      };
    }
    if (node is ListItemNode) {
      return {
        'type': node.type == ListItemType.ordered ? 'ordered' : 'bullet',
        if (node.indent > 0) 'indent': node.indent,
        ...text,
      };
    }
    if (node is ParagraphNode) {
      final block = node.getMetadataValue('blockType');
      final name = _blockNames.entries
          .where((e) => e.value == block)
          .firstOrNull
          ?.key;
      return {
        'type': name ?? 'paragraph',
        if (node.indent > 0) 'indent': node.indent,
        ...text,
      };
    }
    return null;
  }

  static DocumentNode? _decodeNode(Object? item) {
    if (item is! Map) return null;
    final type = item['type'];
    final id = Editor.createNodeId();
    if (type == 'rule') return HorizontalRuleNode(id: id);
    if (type == 'image') {
      final url = item['url'];
      if (url is! String) return null;
      final alt = item['alt'];
      return ImageNode(
        id: id,
        imageUrl: url,
        altText: alt is String ? alt : '',
      );
    }
    final plain = item['text'];
    if (plain is! String) return null;
    final text = _decodeMarks(plain, item['marks']);
    if (text == null) return null;
    final rawIndent = item['indent'] ?? 0;
    if (rawIndent is! int || rawIndent < 0 || rawIndent > 16) return null;
    switch (type) {
      case 'todo':
        final marker = item['status'];
        final status = ManagedTodoStatus.values
            .where((s) => s.marker == marker)
            .firstOrNull;
        return status == null ? null : managedTaskNode(id, text, status);
      case 'check':
        final checked = item['checked'];
        if (checked is! bool) return null;
        return TaskNode(
          id: id,
          text: text,
          isComplete: checked,
          indent: rawIndent,
        );
      case 'bullet' || 'ordered':
        return ListItemNode(
          id: id,
          itemType: type == 'ordered'
              ? ListItemType.ordered
              : ListItemType.unordered,
          text: text,
          indent: rawIndent,
        );
      case final String name when _blockNames.containsKey(name):
        return ParagraphNode(
          id: id,
          text: text,
          indent: rawIndent,
          metadata: {'blockType': _blockNames[name]},
        );
    }
    return null;
  }

  static const _markNames = {
    'bold': boldAttribution,
    'italic': italicsAttribution,
    'underline': underlineAttribution,
    'strike': strikethroughAttribution,
    'code': codeAttribution,
    'sup': superscriptAttribution,
    'sub': subscriptAttribution,
  };

  static String? _markName(Attribution attribution) {
    if (attribution is LinkAttribution) return 'link';
    for (final entry in _markNames.entries) {
      if (entry.value == attribution) return entry.key;
    }
    return null;
  }

  /// Marks are `[name, start, end]` with an exclusive end; links add the URL.
  /// Composing and spelling marks are editor state, not part of the note.
  static List<List<Object>>? _encodeMarks(AttributedText text) {
    final open = <Attribution, int>{};
    final marks = <List<Object>>[];
    for (final marker in text.spans.markers) {
      final name = _markName(marker.attribution);
      if (name == null) continue;
      if (marker.isStart) {
        open[marker.attribution] = marker.offset;
        continue;
      }
      final start = open.remove(marker.attribution);
      if (start == null) continue;
      marks.add([
        name,
        start,
        marker.offset + 1,
        if (marker.attribution case final LinkAttribution link)
          link.plainTextUri,
      ]);
    }
    return marks;
  }

  static AttributedText? _decodeMarks(String plain, Object? raw) {
    final text = AttributedText(plain);
    if (raw == null) return text;
    if (raw is! List) return null;
    for (final mark in raw) {
      if (mark is! List || mark.length < 3) return null;
      final [name, start, end, ...rest] = mark;
      if (start is! int ||
          end is! int ||
          start < 0 ||
          end <= start ||
          end > plain.length) {
        return null;
      }
      final Attribution attribution;
      if (name == 'link') {
        if (rest.isEmpty || rest.first is! String) return null;
        final url = rest.first as String;
        final uri = Uri.tryParse(url);
        attribution = uri != null && uri.hasScheme
            ? LinkAttribution(url, uri)
            : LinkAttribution(url);
      } else if (_markNames[name] case final known?) {
        attribution = known;
      } else {
        // A newer app may add a mark; keep the text rather than refuse it.
        continue;
      }
      text.addAttribution(
        attribution,
        SpanRange(start, end - 1),
        autoMerge: true,
      );
    }
    return text;
  }

  static Map<String, Object?> _encodeArticle(FogArticle article) => {
    'url': article.url.toString(),
    if (article.title != null) 'title': article.title,
    if (article.description != null) 'description': article.description,
    if (article.thumbnail != null) 'thumbnail': article.thumbnail.toString(),
    if (article.siteName != null) 'site_name': article.siteName,
    if (article.publishedText != null) 'published': article.publishedText,
  };

  static FogArticle? _decodeArticle(Map<dynamic, dynamic> data) {
    final url = data['url'];
    if (url is! String) return null;
    String? text(String key) =>
        data[key] is String ? data[key] as String : null;
    return FogArticle.fromUrl(
      url,
      title: text('title'),
      description: text('description'),
      thumbnail: text('thumbnail'),
      siteName: text('site_name'),
      published: text('published'),
    );
  }
}

abstract final class FogDocuments {
  static bool isBlank(Document document) => document.every(
    (node) => node is TextNode && node.text.toPlainText().trim().isEmpty,
  );

  /// Ids differ between loads, so compare the stored form.
  static bool same(Document a, Document b) =>
      FogDocumentCodec.encode(a) == FogDocumentCodec.encode(b);

  /// Reads Markdown that was written outside the visual editor (older Fogs,
  /// external posts, the source view). Returns null where the editor would
  /// drop or reinterpret part of the text, so the Markdown stays as written.
  static MutableDocument? fromMarkdown(String source) {
    if (source.length > 40000 ||
        source.contains('![') ||
        RegExp(r'^\s*\[[^\]\n]+\]:', multiLine: true).hasMatch(source) ||
        RegExp(r'^\s*\|.*\|\s*$', multiLine: true).hasMatch(source)) {
      return null;
    }
    try {
      final parsed = parseFogMarkdown(managedMarkdownForParsing(source));
      final document = decodedMarkdown(
        visualManagedTasks(parsed, ManagedTodos.inDocument(source, parsed)),
        trimCode: true,
      );
      if (!document.every(
        (node) => node is! ImageNode && FogDocumentCodec.supports(node),
      )) {
        return null;
      }
      if (!_keepsEveryCharacter(source, document)) return null;
      return document;
    } on Object {
      return null;
    }
  }

  /// The shared parser HTML-encodes text (`<` arrives as `&lt;`). This gives
  /// back the characters the writer meant, keeping node ids. [trimCode] also
  /// drops the newline the parser keeps before a closing fence.
  static MutableDocument decodedMarkdown(
    Document document, {
    bool trimCode = false,
  }) => MutableDocument(
    nodes: [
      for (final node in document)
        switch (node) {
          TaskNode() => TaskNode(
            id: node.id,
            text: _decodeText(node.text),
            metadata: node.metadata,
            isComplete: node.isComplete,
            indent: node.indent,
          ),
          ListItemNode() => ListItemNode(
            id: node.id,
            itemType: node.type,
            text: _decodeText(node.text),
            metadata: node.metadata,
            indent: node.indent,
          ),
          ParagraphNode() => ParagraphNode(
            id: node.id,
            text: _decodeText(
              node.text,
              trimTrailingLf:
                  trimCode &&
                  node.getMetadataValue('blockType') == codeAttribution,
            ),
            metadata: node.metadata,
            indent: node.indent,
          ),
          _ => node,
        },
    ],
  );

  static final _entity = RegExp(r'&(lt|gt|amp|quot|#39|#x27);');
  static const _entities = {
    'lt': '<',
    'gt': '>',
    'amp': '&',
    'quot': '"',
    '#39': "'",
    '#x27': "'",
  };

  static String decodeEntities(String value) =>
      value.replaceAllMapped(_entity, (m) => _entities[m[1]]!);

  static AttributedText _decodeText(
    AttributedText text, {
    bool trimTrailingLf = false,
  }) {
    final plain = text.toPlainText();
    final out = StringBuffer();
    final map = List<int>.filled(plain.length + 1, 0);
    var i = 0;
    while (i < plain.length) {
      final match = _entity.matchAsPrefix(plain, i);
      final next = match == null ? i + 1 : match.end;
      for (var j = i; j < next; j++) {
        map[j] = out.length;
      }
      out.write(match == null ? plain[i] : _entities[match[1]]!);
      i = next;
    }
    map[plain.length] = out.length;
    var decoded = out.toString();
    if (trimTrailingLf && decoded.endsWith('\n')) {
      decoded = decoded.substring(0, decoded.length - 1);
    }
    final result = AttributedText(decoded);
    final open = <Attribution, int>{};
    for (final marker in text.spans.markers) {
      if (marker.isStart) {
        open[marker.attribution] = marker.offset;
        continue;
      }
      final start = open.remove(marker.attribution);
      if (start == null) continue;
      final from = map[start];
      final to = (map[marker.offset + 1] - 1).clamp(from, decoded.length - 1);
      if (from >= decoded.length) continue;
      final attribution = marker.attribution is LinkAttribution
          ? _decodedLink(marker.attribution as LinkAttribution)
          : marker.attribution;
      result.addAttribution(attribution, SpanRange(from, to));
    }
    return result;
  }

  static LinkAttribution _decodedLink(LinkAttribution link) {
    final url = decodeEntities(link.plainTextUri);
    final uri = Uri.tryParse(url);
    return uri != null && uri.hasScheme
        ? LinkAttribution(url, uri)
        : LinkAttribution(url);
  }

  // Syntax that carries letters or digits but is not text: list numbers,
  // checkbox marks, character references and fence info strings.
  static final _syntax = RegExp(
    r'^[ \t>]*(?:(?:[-*+]|\d{1,9}[.)])[ \t]+(?:\[[ xX]\][ \t]+)?)'
    r'|^[ \t]*(?:`{3,}|~{3,})[^\n]*'
    r'|&#[0-9]+;|&#[xX][0-9a-fA-F]+;|&[a-zA-Z][a-zA-Z0-9]*;',
    multiLine: true,
  );

  static String _markdownWords(String source) =>
      source.replaceAllMapped(_syntax, (m) {
        final text = m[0]!;
        if (!text.startsWith('&')) return '';
        return decodeEntities(text) == text
            ? _numericEntity(text) ?? ''
            : decodeEntities(text);
      });

  static String? _numericEntity(String text) {
    final hex = text.startsWith('&#x') || text.startsWith('&#X');
    final digits = text.substring(hex ? 3 : 2, text.length - 1);
    final code = int.tryParse(digits, radix: hex ? 16 : 10);
    return code == null || code > 0x10FFFF ? null : String.fromCharCode(code);
  }

  // Never let a conversion silently drop letters or digits from the note.
  static bool _keepsEveryCharacter(String source, Document document) {
    final kept = StringBuffer();
    for (final node in document) {
      if (node is! TextNode) continue;
      kept.write(node.text.toPlainText());
      if (managedNodeStatus(node) case final status?) kept.write(status.marker);
      for (final span in node.text.spans.getAttributionSpansInRange(
        attributionFilter: (a) => a is LinkAttribution,
        start: 0,
        end: node.text.length,
      )) {
        kept.write((span.attribution as LinkAttribution).plainTextUri);
      }
    }
    final counts = <int, int>{};
    final word = RegExp(r'[\p{L}\p{N}]', unicode: true);
    for (final rune in kept.toString().runes) {
      if (word.hasMatch(String.fromCharCode(rune))) {
        counts[rune] = (counts[rune] ?? 0) + 1;
      }
    }
    for (final rune in _markdownWords(source).runes) {
      if (!word.hasMatch(String.fromCharCode(rune))) continue;
      final left = (counts[rune] ?? 0) - 1;
      if (left < 0) return false;
      counts[rune] = left;
    }
    return true;
  }

  /// Takes only checkbox and TODO states from [edited] (a re-read export of
  /// [original] with a status changed by a reading surface). Everything else
  /// stays exactly as stored. Returns null when the two can't be paired.
  static MutableDocument? withStatusesFrom(Document original, Document edited) {
    List<DocumentNode> visible(Document d) => [
      for (final node in d)
        if (!(node is ParagraphNode &&
            managedNodeStatus(node) == null &&
            node.getMetadataValue('blockType') != codeAttribution &&
            node.text.toPlainText().trim().isEmpty))
          node,
    ];
    final a = visible(original), b = visible(edited);
    if (a.length != b.length) return null;
    final replaced = <String, DocumentNode>{};
    for (var i = 0; i < a.length; i++) {
      final old = a[i], next = b[i];
      final oldStatus = managedNodeStatus(old);
      final nextStatus = managedNodeStatus(next);
      if ((oldStatus == null) != (nextStatus == null)) return null;
      if (oldStatus != null) {
        if (oldStatus != nextStatus) {
          replaced[old.id] = managedTaskNode(
            old.id,
            (old as ParagraphNode).text,
            nextStatus!,
          );
        }
        continue;
      }
      if ((old is TaskNode) != (next is TaskNode)) return null;
      if (old is TaskNode && next is TaskNode) {
        if (old.isComplete != next.isComplete) {
          replaced[old.id] = TaskNode(
            id: old.id,
            text: old.text,
            metadata: old.metadata,
            isComplete: next.isComplete,
            indent: old.indent,
          );
        }
        continue;
      }
      if (old.runtimeType != next.runtimeType) return null;
    }
    return MutableDocument(
      nodes: [for (final node in original) replaced[node.id] ?? node],
    );
  }
}
