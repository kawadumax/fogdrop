import 'package:super_editor/super_editor.dart';

import 'managed_todo.dart';

/// Writes a Fog document as Markdown for reading surfaces and for export.
///
/// This is one way: the stored document stays the truth. Text the writer
/// typed is escaped so it reads back as text, not as Markdown it never meant
/// (a typed backtick stays a backtick). Runs of empty paragraphs have no
/// Markdown form and are written as a single paragraph break.
abstract final class FogDocumentMarkdown {
  static String export(Document document) {
    final out = StringBuffer();
    _ListState? list;
    DocumentNode? previous;
    for (final node in document) {
      if (_isBlankParagraph(node)) continue;
      final item = _listItem(node);
      if (item == null) list = null;
      if (previous != null) {
        out.write(item != null && _listItem(previous) != null ? '\n' : '\n\n');
      }
      if (item != null) {
        list ??= _ListState();
        out.write(list.write(item));
      } else {
        out.write(_block(node));
      }
      previous = node;
    }
    return out.toString();
  }

  static bool _isBlankParagraph(DocumentNode node) =>
      node is ParagraphNode &&
      managedNodeStatus(node) == null &&
      node.getMetadataValue('blockType') != codeAttribution &&
      node.text.toPlainText().trim().isEmpty;

  static _Item? _listItem(DocumentNode node) {
    if (managedNodeStatus(node) case final status?) {
      final text = (node as ParagraphNode).text;
      return _Item(
        0,
        false,
        '${status.marker}${text.length == 0 ? '' : ' '}',
        text,
      );
    }
    if (node is TaskNode) {
      return _Item(
        node.indent,
        false,
        node.isComplete ? '[x] ' : '[ ] ',
        node.text,
      );
    }
    if (node is ListItemNode) {
      return _Item(
        node.indent,
        node.type == ListItemType.ordered,
        '',
        node.text,
        guardTodo: node.type == ListItemType.unordered,
      );
    }
    return null;
  }

  static String _block(DocumentNode node) {
    if (node is HorizontalRuleNode) return '---';
    if (node is ImageNode) {
      return '![${_escape(node.altText)}](<${_destination(node.imageUrl)}>)';
    }
    if (node is! TextNode) return '';
    final block = node.getMetadataValue('blockType');
    if (block == codeAttribution) {
      final text = node.text.toPlainText();
      final fence = '`' * _longestRun(text, '`').clamp(2, 1 << 16) + '`';
      return '$fence\n$text${text.isEmpty || text.endsWith('\n') ? '' : '\n'}$fence';
    }
    final level = switch (block) {
      header1Attribution => 1,
      header2Attribution => 2,
      header3Attribution => 3,
      header4Attribution => 4,
      header5Attribution => 5,
      header6Attribution => 6,
      _ => 0,
    };
    if (level > 0) {
      return '${'#' * level} ${_inline(node.text, singleLine: true)}';
    }
    final body = _inline(node.text);
    if (block == blockquoteAttribution) {
      return body.split('\n').map((line) => '> $line').join('\n');
    }
    return body;
  }

  static int _longestRun(String text, String char) {
    var longest = 0, current = 0;
    for (final unit in text.split('')) {
      current = unit == char ? current + 1 : 0;
      if (current > longest) longest = current;
    }
    return longest;
  }

  static String _destination(String url) =>
      url.replaceAll('<', '%3C').replaceAll('>', '%3E').replaceAll('\n', '');

  static final _markOrder = [
    boldAttribution,
    italicsAttribution,
    strikethroughAttribution,
  ];
  static final _delimiters = <Attribution, String>{
    boldAttribution: '**',
    italicsAttribution: '*',
    strikethroughAttribution: '~~',
  };

  /// Writes inline marks with properly nested delimiters. A line break inside
  /// a block becomes a hard break (two trailing spaces).
  static String _inline(AttributedText text, {bool singleLine = false}) {
    final plain = text.toPlainText();
    if (plain.isEmpty) return '';
    // Per-character marks. Emphasis never starts or ends on whitespace,
    // because Markdown would then read the delimiters as literal text.
    final marks = List.generate(plain.length, (i) {
      final set = <Object>{};
      for (final a in text.getAllAttributionsAt(i)) {
        if (a is LinkAttribution) {
          set.add(a);
        } else if (a == codeAttribution || _delimiters.containsKey(a)) {
          set.add(a);
        }
      }
      return set;
    });
    for (final mark in _markOrder) {
      var i = 0;
      while (i < plain.length) {
        if (!marks[i].contains(mark)) {
          i++;
          continue;
        }
        var end = i;
        while (end < plain.length && marks[end].contains(mark)) {
          end++;
        }
        for (var j = i; j < end && _isSpace(plain[j]); j++) {
          marks[j].remove(mark);
        }
        for (var j = end - 1; j >= i && _isSpace(plain[j]); j--) {
          marks[j].remove(mark);
        }
        i = end;
      }
    }
    // Code is written per run and never holds other marks.
    final out = StringBuffer();
    final stack = <Object>[];
    void close(Object mark) {
      if (mark is LinkAttribution) {
        out.write('](<${_destination(mark.plainTextUri)}>)');
      } else {
        out.write(_delimiters[mark]);
      }
    }

    var lineStart = true;
    var i = 0;
    while (i < plain.length) {
      if (plain[i] == '\n') {
        while (stack.isNotEmpty) {
          close(stack.removeLast());
        }
        out.write(singleLine ? ' ' : '  \n');
        lineStart = true;
        i++;
        continue;
      }
      var end = i + 1;
      while (end < plain.length &&
          plain[end] != '\n' &&
          _sameMarks(marks[end], marks[i])) {
        end++;
      }
      final want = marks[i];
      // Close anything above the first mark that should no longer be open.
      final keep = stack.indexWhere((m) => !want.contains(m));
      if (keep >= 0) {
        while (stack.length > keep) {
          close(stack.removeLast());
        }
      }
      final link = want.whereType<LinkAttribution>().firstOrNull;
      if (link != null && !stack.contains(link)) {
        // Links can't nest in emphasis that continues past them.
        while (stack.isNotEmpty) {
          close(stack.removeLast());
        }
        out.write('[');
        stack.add(link);
      }
      for (final mark in _markOrder) {
        if (want.contains(mark) && !stack.contains(mark)) {
          out.write(_delimiters[mark]);
          stack.add(mark);
        }
      }
      final segment = plain.substring(i, end);
      if (want.contains(codeAttribution)) {
        final ticks = '`' * (_longestRun(segment, '`') + 1);
        final pad =
            segment.startsWith('`') ||
                segment.endsWith('`') ||
                (segment.startsWith(' ') && segment.endsWith(' '))
            ? ' '
            : '';
        out.write('$ticks$pad$segment$pad$ticks');
      } else {
        out.write(_escape(segment, lineStart: lineStart && stack.isEmpty));
      }
      lineStart = false;
      i = end;
    }
    while (stack.isNotEmpty) {
      close(stack.removeLast());
    }
    return out.toString();
  }

  static bool _isSpace(String c) => c == ' ' || c == '\t' || c == '　';

  static bool _sameMarks(Set<Object> a, Set<Object> b) =>
      a.length == b.length && a.containsAll(b);

  static final _special = RegExp(r'[\\`*_\[\]<>~&|]');

  static final _wikiLink = RegExp(r'\[\[([^\[\]\n\r]+)\]\]');

  static String _escapeSpecial(String text) =>
      text.replaceAllMapped(_special, (m) => '\\${m[0]}');

  /// Escapes text so Markdown reads it back as the same characters.
  static String _escape(String text, {bool lineStart = false}) {
    // WikiLinks keep their brackets so `[[name]]` stays findable as written.
    final escaped0 = StringBuffer();
    var from = 0;
    for (final link in _wikiLink.allMatches(text)) {
      escaped0
        ..write(_escapeSpecial(text.substring(from, link.start)))
        ..write('[[${_escapeSpecial(link[1]!)}]]');
      from = link.end;
    }
    escaped0.write(_escapeSpecial(text.substring(from)));
    var escaped = escaped0.toString();
    if (!lineStart) return escaped;
    // Leading spaces would be dropped or start a code block.
    final indent = RegExp(r'^[ \t]+').firstMatch(escaped);
    if (indent != null) {
      escaped =
          indent[0]!.replaceAll(' ', '&#32;').replaceAll('\t', '&#9;') +
          escaped.substring(indent.end);
    }
    return escaped
        .replaceFirstMapped(RegExp(r'^(#{1,6})(?=[ \t]|$)'), (m) => '\\${m[1]}')
        .replaceFirstMapped(RegExp(r'^([-+=])'), (m) => '\\${m[1]}')
        .replaceFirstMapped(
          RegExp(r'^(\d{1,9})([.)])(?=[ \t]|$)'),
          (m) => '${m[1]}\\${m[2]}',
        );
  }
}

class _Item {
  const _Item(
    this.indent,
    this.ordered,
    this.prefix,
    this.text, {
    this.guardTodo = false,
  });
  final int indent;
  final bool ordered;
  final String prefix;
  final AttributedText text;

  /// A plain bullet that starts with TODO is not a managed task.
  final bool guardTodo;
}

class _ListState {
  final _numbers = <int>[];
  final _types = <bool>[];
  final _columns = <int>[0];

  String write(_Item item) {
    final depth = item.indent.clamp(0, _columns.length - 1);
    if (_numbers.length > depth + 1) {
      _numbers.length = depth + 1;
      _types.length = depth + 1;
    }
    while (_numbers.length <= depth) {
      _numbers.add(0);
      _types.add(item.ordered);
    }
    if (_types[depth] != item.ordered) {
      _numbers[depth] = 0;
      _types[depth] = item.ordered;
    }
    _numbers[depth]++;
    final marker = item.ordered ? '${_numbers[depth]}. ' : '- ';
    final column = _columns[depth];
    _columns.length = depth + 1;
    _columns.add(column + marker.length);
    final pad = ' ' * column;
    var body = FogDocumentMarkdown._inline(item.text);
    if (item.prefix.isEmpty) {
      body = _guardMarker(body, item.guardTodo);
    } else {
      body = item.prefix + body;
    }
    final continuation = ' ' * (column + marker.length);
    return '$pad$marker${body.replaceAll('  \n', '  \n$continuation')}';
  }

  // Item text that looks like a checkbox or TODO marker stays text.
  static String _guardMarker(String body, bool todo) {
    if (todo &&
        RegExp(r'^(TODO|DOING|DONE|CANCELLED)(?=[ \t]|$)').hasMatch(body)) {
      return '&#${body.codeUnitAt(0)};${body.substring(1)}';
    }
    return body;
  }
}
