import 'package:flutter/material.dart';
import 'package:super_editor/super_editor.dart';

import '../theme/design_tokens.dart';
import 'fog_article.dart';
import 'fog_document.dart';
import 'fog_references.dart';
import 'managed_todo.dart';
import 'stored_body.dart';

/// What a line of an excerpt shows in front of its text.
enum FogExcerptKind { paragraph, heading, bullet, numbered, task, code, image }

/// One block of a body, cut to a single line for a list card (#126).
class FogExcerptLine {
  const FogExcerptLine(
    this.kind,
    this.text, {
    this.number,
    this.complete = false,
    this.status,
  });

  final FogExcerptKind kind;

  /// The block's text on one line, with its marks. Empty for an image.
  final AttributedText text;

  /// The number of a numbered list item.
  final int? number;

  /// A checkbox task that is ticked.
  final bool complete;

  /// A TODO / DOING / DONE / CANCELLED task.
  final ManagedTodoStatus? status;

  /// A finished task is shown faded.
  bool get finished => complete || (status != null && !status!.isOpen);

  String get plainText => text.toPlainText();
}

/// Builds the excerpt that a Drop list card shows from the stored document,
/// with no Markdown syntax in it. Never starts an editor: a card only reads.
abstract final class FogExcerpt {
  static const maxLines = 4;
  static const maxChars = 200;

  static final _wikiLink = RegExp(r'\[\[([^\[\]\n\r]+)\]\]');

  /// The first non-empty blocks of [stored], or null where the body is not a
  /// readable document (damaged or the oldest format). The caller then shows
  /// the body as plain text, as before.
  static List<FogExcerptLine>? lines(String stored) {
    final Document? document;
    if (StoredBody.isDocument(stored)) {
      document = StoredBody.document(stored)?.document;
    } else if (stored.startsWith(StoredBody.prefix)) {
      final body = FogArticleMarkdown.split(StoredBody.text(stored)).body;
      document = FogDocuments.fromMarkdown(body);
    } else {
      document = null;
    }
    if (document == null) return null;

    final out = <FogExcerptLine>[];
    var chars = 0;
    var number = 0;
    for (final node in document) {
      if (out.length >= maxLines || chars >= maxChars) break;
      if (node is! ListItemNode || node.type != ListItemType.ordered) {
        number = 0;
      }
      final line = _line(node, number + 1, maxChars - chars);
      if (line == null) continue;
      if (line.kind == FogExcerptKind.numbered) number++;
      chars += line.text.length;
      out.add(line);
    }
    return out;
  }

  static FogExcerptLine? _line(DocumentNode node, int number, int room) {
    if (node is ImageNode) {
      return FogExcerptLine(FogExcerptKind.image, AttributedText());
    }
    if (node is! TextNode) return null; // Horizontal rules and the like.
    final block = node.getMetadataValue('blockType');
    final status = managedNodeStatus(node);
    final kind = switch (node) {
      TaskNode() => FogExcerptKind.task,
      ListItemNode(type: ListItemType.ordered) => FogExcerptKind.numbered,
      ListItemNode() => FogExcerptKind.bullet,
      _ when status != null => FogExcerptKind.task,
      _ when block == codeAttribution => FogExcerptKind.code,
      _
          when block == header1Attribution ||
              block == header2Attribution ||
              block == header3Attribution ||
              block == header4Attribution ||
              block == header5Attribution ||
              block == header6Attribution =>
        FogExcerptKind.heading,
      _ => FogExcerptKind.paragraph,
    };
    var text = node.text;
    if (kind == FogExcerptKind.code) {
      // Only the first line of a code block, and no marks inside code.
      final plain = text.toPlainText().trim();
      final end = plain.indexOf('\n');
      text = AttributedText(end < 0 ? plain : plain.substring(0, end));
    } else {
      text = _oneLine(text);
    }
    if (text.toPlainText().trim().isEmpty && kind != FogExcerptKind.task) {
      return null;
    }
    // A line of only tags repeats the tag chips under the card.
    if (kind == FogExcerptKind.paragraph && _onlyTags(text.toPlainText())) {
      return null;
    }
    if (text.length > room) text = text.copyText(0, room);
    return FogExcerptLine(
      kind,
      text,
      number: kind == FogExcerptKind.numbered ? number : null,
      complete: node is TaskNode && node.isComplete,
      status: status,
    );
  }

  /// Line breaks become spaces and outer spaces go, keeping the marks.
  static AttributedText _oneLine(AttributedText text) {
    final plain = text.toPlainText();
    var start = 0, end = plain.length;
    while (start < end && plain[start].trim().isEmpty) {
      start++;
    }
    while (end > start && plain[end - 1].trim().isEmpty) {
      end--;
    }
    if (start == end) return AttributedText();
    final trimmed = text.copyText(start, end);
    final flat = trimmed.toPlainText().replaceAll(RegExp(r'[\r\n]'), ' ');
    if (flat == trimmed.toPlainText()) return trimmed;
    return AttributedText(flat, trimmed.spans.copy());
  }

  /// The line as text spans. [style] is the surrounding text style; nothing
  /// in the line can be tapped, so a tap goes to the card.
  static InlineSpan span(
    FogExcerptLine line, {
    required TextStyle style,
    required AppColors colors,
  }) {
    final base = line.finished
        ? style.copyWith(color: colors.textDisabled)
        : line.kind == FogExcerptKind.heading
        ? style.copyWith(fontWeight: AppWeight.medium)
        : style;
    final size = style.fontSize ?? AppText.body.fontSize!;
    // The icon's bottom sits on the text baseline, then moves down so its
    // middle meets the middle of the letters (#126).
    WidgetSpan icon(IconData data) => WidgetSpan(
      alignment: PlaceholderAlignment.baseline,
      baseline: TextBaseline.alphabetic,
      child: Padding(
        padding: const EdgeInsetsDirectional.only(end: AppSpace.xxs),
        child: Transform.translate(
          offset: Offset(0, size * AppText.inlineIconDrop),
          child: Icon(
            data,
            size: size * AppText.inlineIconScale,
            color: base.color,
          ),
        ),
      ),
    );
    final lead = switch (line.kind) {
      FogExcerptKind.task => icon(_taskIcon(line)),
      FogExcerptKind.image => icon(Icons.image_outlined),
      FogExcerptKind.bullet => TextSpan(text: '• ', style: base),
      FogExcerptKind.numbered => TextSpan(
        text: '${line.number}. ',
        style: base,
      ),
      _ => null,
    };
    final body = line.kind == FogExcerptKind.code
        ? <InlineSpan>[
            TextSpan(
              text: line.plainText,
              style: base.copyWith(
                fontFamily: AppText.monoFamily,
                fontSize:
                    (style.fontSize ?? AppText.body.fontSize!) *
                    AppText.inlineCodeScale,
              ),
            ),
          ]
        : _marked(line.text, base, colors);
    return TextSpan(children: [?lead, ...body]);
  }

  static IconData _taskIcon(FogExcerptLine line) => switch (line.status) {
    ManagedTodoStatus.doing => Icons.indeterminate_check_box_outlined,
    ManagedTodoStatus.done => Icons.check_box,
    ManagedTodoStatus.cancelled => Icons.disabled_by_default_outlined,
    ManagedTodoStatus.todo => Icons.check_box_outline_blank,
    null => line.complete ? Icons.check_box : Icons.check_box_outline_blank,
  };

  /// Bold, italics, strikethrough and code keep their look; a WikiLink loses
  /// its brackets and takes the link color; a link shows only its words.
  static List<InlineSpan> _marked(
    AttributedText text,
    TextStyle base,
    AppColors colors,
  ) {
    final plain = text.toPlainText();
    final wiki = List<bool>.filled(plain.length, false);
    final hidden = List<bool>.filled(plain.length, false);
    for (final m in _wikiLink.allMatches(plain)) {
      for (var i = m.start; i < m.end; i++) {
        wiki[i] = true;
      }
      hidden
        ..fillRange(m.start, m.start + 2, true)
        ..fillRange(m.end - 2, m.end, true);
    }
    final spans = <InlineSpan>[];
    final run = StringBuffer();
    String? runKey;
    TextStyle? runStyle;
    void flush() {
      if (run.isEmpty) return;
      spans.add(TextSpan(text: run.toString(), style: runStyle));
      run.clear();
    }

    for (var i = 0; i < plain.length; i++) {
      if (hidden[i]) continue;
      final marks = text.getAllAttributionsAt(i);
      final bold = marks.contains(boldAttribution);
      final italic = marks.contains(italicsAttribution);
      final strike = marks.contains(strikethroughAttribution);
      final code = marks.contains(codeAttribution);
      final key = '$bold$italic$strike$code${wiki[i]}';
      if (key != runKey) {
        flush();
        runKey = key;
        runStyle = base.copyWith(
          fontWeight: bold ? AppWeight.medium : null,
          fontStyle: italic ? FontStyle.italic : null,
          decoration: strike ? TextDecoration.lineThrough : null,
          fontFamily: code ? AppText.monoFamily : null,
          fontSize: code
              ? (base.fontSize ?? AppText.body.fontSize!) *
                    AppText.inlineCodeScale
              : null,
          color: wiki[i] ? colors.link : null,
        );
      }
      run.write(plain[i]);
    }
    flush();
    return spans;
  }
}

/// Whether [text] holds nothing but tags, read by the same rule as a Fog's
/// tags so the line hides exactly when the chips show it (#163).
bool _onlyTags(String text) {
  var rest = text;
  for (final reference in FogReferences.inText(text).toList().reversed) {
    if (reference.kind == FogReferenceKind.tag) {
      rest = rest.replaceRange(reference.start, reference.end, '');
    }
  }
  return rest.trim().isEmpty;
}
