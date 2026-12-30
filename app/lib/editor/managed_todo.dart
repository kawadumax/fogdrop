import 'package:super_editor/super_editor.dart';

import 'fog_markdown_style.dart';

enum ManagedTodoStatus {
  todo('TODO'),
  doing('DOING'),
  done('DONE'),
  cancelled('CANCELLED');

  const ManagedTodoStatus(this.marker);
  final String marker;
  bool get isOpen => this == todo || this == doing;
}

/// A locator in a specific Markdown snapshot, not a second persisted task.
/// It is never reused against a newer snapshot.
class ManagedTodo {
  const ManagedTodo(this.status, this.label, this.offset);
  final ManagedTodoStatus status;
  final String label;
  final int offset;

  String changeIn(String markdown, ManagedTodoStatus next) =>
      markdown.replaceRange(offset, offset + status.marker.length, next.marker);
}

abstract final class ManagedTodos {
  static final _candidate = RegExp(
    r'^ {0,3}[-*+][ \t]+(TODO|DOING|DONE|CANCELLED)(?:[ \t]+([^\r\n]*))?(?=[\r\n]|$)',
    multiLine: true,
  );
  static final _nodeText = RegExp(r'^(TODO|DOING|DONE|CANCELLED)(?:[ \t]|$)');

  static ManagedTodoStatus? statusOf(String text) {
    final marker = _nodeText.firstMatch(text)?.group(1);
    return marker == null
        ? null
        : ManagedTodoStatus.values.firstWhere((s) => s.marker == marker);
  }

  static Map<String, ManagedTodo> inDocument(
    String markdown,
    Iterable<DocumentNode> nodes,
  ) {
    final source = <(ManagedTodoStatus, int, String)>[];
    // Remove fenced examples before pairing source offsets with visual nodes.
    // Other ambiguous constructs fail closed at pairing rather than guessing.
    final rows = RegExp(r'[^\r\n]*(?:\r\n|\r|\n|$)').allMatches(markdown);
    String? fence;
    for (final row in rows) {
      final line = row.group(0)!.trimRight();
      final divider = RegExp(r'^ {0,3}(`{3,}|~{3,})(.*)$').firstMatch(line);
      if (fence != null) {
        if (divider != null &&
            divider.group(1)!.startsWith(fence) &&
            divider.group(2)!.trim().isEmpty) {
          fence = null;
        }
        continue;
      }
      if (divider != null &&
          (divider.group(1)!.startsWith('~') ||
              !divider.group(2)!.contains('`'))) {
        fence = divider.group(1);
        continue;
      }
      final match = _candidate.firstMatch(line);
      if (match == null) continue;
      final marker = match.group(1)!;
      final status = ManagedTodoStatus.values.firstWhere(
        (s) => s.marker == marker,
      );
      final offset = row.start + line.indexOf(marker);
      source.add((status, offset, (match.group(2) ?? '').trim()));
    }
    final rendered = [
      for (final n in nodes)
        if (n is ListItemNode &&
            n.type == ListItemType.unordered &&
            n.indent == 0)
          if (statusOf(n.text.toPlainText()) case final status?) (n, status),
    ];
    if (source.length != rendered.length) return const {};
    final result = <String, ManagedTodo>{};
    for (var i = 0; i < rendered.length; i++) {
      final (node, status) = rendered[i];
      final (expected, offset, sourceLabel) = source[i];
      if (status != expected) return const {};
      final label = node.text
          .toPlainText()
          .substring(status.marker.length)
          .trim();
      // Confirm inline styling didn't hide or move the marker. This rejects
      // marker-like list items in quotes, literal contexts, and nested lists
      // when they cannot be paired with a standalone source line.
      final isolated = parseFogMarkdown(
        '- ${status.marker} $sourceLabel',
      ).whereType<ListItemNode>().firstOrNull;
      if (isolated?.text.toPlainText().substring(status.marker.length).trim() !=
          label.split('\n').first) {
        return const {};
      }
      result[node.id] = ManagedTodo(status, label, offset);
    }
    return result;
  }

  static List<ManagedTodo> read(String markdown) {
    if (!_candidate.hasMatch(markdown)) return const [];
    try {
      return inDocument(
        markdown,
        parseFogMarkdown(managedMarkdownForParsing(markdown)),
      ).values.where((todo) => todo.label.isNotEmpty).toList();
    } on Object {
      return const [];
    }
  }
}

/// A task's marker is document metadata, not a character in the editor.
const _managedStatusKey = 'fogdrop-task-status';

ManagedTodoStatus? managedNodeStatus(DocumentNode? node) =>
    node is ParagraphNode &&
        node.getMetadataValue('blockType') == paragraphAttribution
    ? node.getMetadataValue(_managedStatusKey) as ManagedTodoStatus?
    : null;

ParagraphNode managedTaskNode(
  String id,
  AttributedText text,
  ManagedTodoStatus status,
) => ParagraphNode(
  id: id,
  text: text,
  metadata: {'blockType': paragraphAttribution, _managedStatusKey: status},
);

MutableDocument visualManagedTasks(
  MutableDocument document,
  Map<String, ManagedTodo> tasks,
) => MutableDocument(
  nodes: [
    for (final node in document)
      if (node is ListItemNode && tasks[node.id] != null)
        managedTaskNode(
          node.id,
          node.text.removeRegion(
            startOffset: 0,
            endOffset: RegExp(
              r'^(TODO|DOING|DONE|CANCELLED)[ 	]*',
            ).firstMatch(node.text.toPlainText())!.end,
          ),
          tasks[node.id]!.status,
        )
      else
        node,
  ],
);

String serializeManagedDocument(Document doc) => serializeDocumentToMarkdown(
  doc,
  syntax: MarkdownSyntax.normal,
  customNodeSerializers:
      doc.toList().any((node) => managedNodeStatus(node) != null)
      ? const [
          _ManagedTaskSerializer(),
          _ChecklistSeparatorSerializer(),
          _PlainBulletSerializer(),
        ]
      : const [],
);

class _ManagedTaskSerializer implements DocumentNodeMarkdownSerializer {
  const _ManagedTaskSerializer();

  @override
  String? serialize(
    Document document,
    DocumentNode node, {
    NodeSelection? selection,
  }) {
    final status = managedNodeStatus(node);
    if (status == null || node is! ParagraphNode) return null;
    if (selection != null && selection is! TextNodeSelection) return '';
    final range = selection as TextNodeSelection?;
    if (range?.isCollapsed == true) return '';
    final body =
        (range == null ? node.text : node.text.copyText(range.start, range.end))
            .toMarkdown()
            .replaceAll('\n', '\n  ');
    final index = document.getNodeIndexById(node.id);
    final next = index + 1 < document.nodeCount
        ? document.getNodeAt(index + 1)
        : null;
    return '- ${status.marker}${body.isEmpty ? '' : ' $body'}'
        '${next != null && next is! TaskNode && !(next is ListItemNode && next.type == ListItemType.unordered) && managedNodeStatus(next) == null ? '\n' : ''}';
  }
}

/// Super Editor's GFM checkbox serializer omits a separator after the last
/// checkbox. With ordinary prose next, CommonMark folds it into that item.
class _ChecklistSeparatorSerializer implements DocumentNodeMarkdownSerializer {
  const _ChecklistSeparatorSerializer();

  @override
  String? serialize(
    Document document,
    DocumentNode node, {
    NodeSelection? selection,
  }) {
    if (node is! TaskNode) return null;
    final value = const TaskNodeSerializer().serialize(
      document,
      node,
      selection: selection,
    );
    if (value == null || value.isEmpty) return value;
    final index = document.getNodeIndexById(node.id);
    final next = index + 1 < document.nodeCount
        ? document.getNodeAt(index + 1)
        : null;
    return next != null &&
            next is! TaskNode &&
            !(next is ListItemNode && next.type == ListItemType.unordered) &&
            managedNodeStatus(next) == null
        ? '$value\n'
        : value;
  }
}

// The first task preview wrote a root "  * " list directly after "- [x]".
// CommonMark interprets those lines as nested inside the checkbox. Recover the
// known preview layout for display only, never by rewriting the stored note.
// Keep offsets for status writes in the unmodified input.
String managedMarkdownForParsing(String source) {
  if (!RegExp(
    r'^  \* (TODO|DOING|DONE|CANCELLED)(?:[ 	]|$)',
    multiLine: true,
  ).hasMatch(source))
    return source;
  final parts = source.split('\n');
  final fenceStart = RegExp(r'^ {0,3}(`{3,}|~{3,})(.*)$');
  final check = RegExp(r'^- \[([ xX])\] [^\r\n]+');
  final bullets = RegExp(r'^  \* [^\r\n]+');
  final tracked = RegExp(r'^  \* (TODO|DOING|DONE|CANCELLED)(?:[ 	]|$)');
  String? fence;
  for (var i = 0; i < parts.length; i++) {
    final line = parts[i].trimRight();
    final delimiter = fenceStart.firstMatch(line);
    if (fence != null) {
      if (delimiter != null &&
          delimiter.group(1)!.startsWith(fence) &&
          delimiter.group(2)!.trim().isEmpty)
        fence = null;
      continue;
    }
    if (delimiter != null) {
      fence = delimiter.group(1);
      continue;
    }
    if (!check.hasMatch(line)) continue;
    var end = i + 1;
    var hasTracked = false;
    while (end < parts.length && bullets.hasMatch(parts[end])) {
      hasTracked |= tracked.hasMatch(parts[end].trimRight());
      end++;
    }
    if (hasTracked) {
      for (var n = i + 1; n < end; n++) {
        parts[n] = '- ${parts[n].substring(4)}';
      }
    }
  }
  return parts.join('\n');
}

class _PlainBulletSerializer implements DocumentNodeMarkdownSerializer {
  const _PlainBulletSerializer();

  @override
  String? serialize(
    Document document,
    DocumentNode node, {
    NodeSelection? selection,
  }) {
    if (node is! ListItemNode || node.type != ListItemType.unordered)
      return null;
    if (selection != null && selection is! TextNodeSelection) return '';
    final range = selection as TextNodeSelection?;
    if (range?.isCollapsed == true) return '';
    final indent = '  ' * node.indent;
    final text = range == null
        ? node.text
        : node.text.copyText(range.start, range.end);
    final index = document.getNodeIndexById(node.id);
    final next = index + 1 < document.nodeCount
        ? document.getNodeAt(index + 1)
        : null;
    final nextBullet =
        next is ListItemNode && next.type == ListItemType.unordered;
    return '$indent- ${text.toMarkdown().replaceAll('\n', '\n$indent  ')}'
        '${next != null && !nextBullet && next is! TaskNode && managedNodeStatus(next) == null ? '\n' : ''}';
  }
}
