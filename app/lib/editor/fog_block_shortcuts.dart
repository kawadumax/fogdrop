import 'package:super_editor/super_editor.dart';

import 'managed_todo.dart';

/// Markdown typed at the start of a line becomes the block it stands for.
///
/// Fogs are stored as documents, so Markdown typed into the visual editor is
/// no longer re-read on save. These shortcuts keep the input habits that the
/// old save path happened to support:
/// - `[ ] ` / `[x] ` at the start of a line or bullet makes a checklist item.
/// - `TODO ` / `DOING ` / `DONE ` / `CANCELLED ` at the start of a top-level
///   bullet makes a managed TODO.
///
/// Inline Markdown (`**`, backticks) stays plain text on purpose (#109).
class FogBlockShortcutReaction extends EditReaction {
  const FogBlockShortcutReaction();

  static final _checkbox = RegExp(r'^[\[［]([ 　xXｘＸ])[\]］][ 　]');
  static final _status = RegExp(r'^(TODO|DOING|DONE|CANCELLED)[ 　]');

  @override
  void react(
    EditContext editContext,
    RequestDispatcher requestDispatcher,
    List<EditEvent> changeList,
  ) {
    TextInsertionEvent? typed;
    for (final event in changeList.reversed) {
      if (event is DocumentEdit) {
        final change = event.change;
        if (change is TextInsertionEvent) typed = change;
        break;
      }
    }
    if (typed == null) return;
    final inserted = typed.text.toPlainText();
    if (!inserted.endsWith(' ') && !inserted.endsWith('　')) return;
    final node = editContext.document.getNodeById(typed.nodeId);
    if (node is! TextNode) return;
    final typedEnd = typed.offset + inserted.length;

    final plainParagraph =
        node is ParagraphNode &&
        managedNodeStatus(node) == null &&
        (node.getMetadataValue('blockType') == null ||
            node.getMetadataValue('blockType') == paragraphAttribution);
    final bullet = node is ListItemNode && node.type == ListItemType.unordered;
    if (!plainParagraph && !bullet) return;

    final text = node.text.toPlainText();
    final DocumentNode replacement;
    final int prefix;
    if (_checkbox.firstMatch(text) case final match?
        when match.end == typedEnd) {
      prefix = match.end;
      replacement = TaskNode(
        id: node.id,
        text: node.text.removeRegion(startOffset: 0, endOffset: prefix),
        isComplete: match[1] != ' ' && match[1] != '　',
        indent: node is ListItemNode ? node.indent : 0,
      );
    } else if (_status.firstMatch(text) case final match?
        when match.end == typedEnd &&
            node is ListItemNode &&
            node.indent == 0) {
      prefix = match.end;
      // Same id, so undo puts the caret back on this line.
      replacement = managedTaskNode(
        node.id,
        node.text.removeRegion(startOffset: 0, endOffset: prefix),
        ManagedTodoStatus.values.firstWhere((s) => s.marker == match[1]),
      );
    } else {
      return;
    }
    requestDispatcher.execute([
      ReplaceNodeRequest(existingNodeId: node.id, newNode: replacement),
      ChangeSelectionRequest(
        DocumentSelection.collapsed(
          position: DocumentPosition(
            nodeId: replacement.id,
            nodePosition: const TextNodePosition(offset: 0),
          ),
        ),
        SelectionChangeType.placeCaret,
        SelectionReason.contentChange,
      ),
    ]);
  }
}
