import 'package:super_editor/super_editor.dart';

import 'fog_markdown_style.dart';

/// Connects rendered tasks to single-character edits in the original Markdown.
/// If parser output and source markers cannot be paired, tasks stay read-only.
class FogTaskMarkers {
  const FogTaskMarkers._(this._source, this._offsetByNodeId);

  final String _source;
  final Map<String, int> _offsetByNodeId;

  static final _line = RegExp(r'^[^\r\n]*', multiLine: true);
  static final _fence = RegExp(r'^ {0,3}(`{3,}|~{3,})(.*)$');
  static final _marker = RegExp(r'^( {0,3}[-*+][ \t]+\[)([ xX])\](?=[ \t])');

  factory FogTaskMarkers.match(String source, Document document) {
    final tasks = document.whereType<TaskNode>().toList();
    if (tasks.isEmpty || source.length > 40000) {
      return FogTaskMarkers._(source, const {});
    }
    final offsets = <int>[];
    String? openFence;
    for (final row in _line.allMatches(source)) {
      final text = row.group(0)!;
      final fence = _fence.firstMatch(text);
      if (openFence != null) {
        if (fence != null &&
            fence.group(1)!.startsWith(openFence) &&
            fence.group(2)!.trim().isEmpty) {
          openFence = null;
        }
        continue;
      }
      if (fence != null) {
        final delimiter = fence.group(1)!;
        if (delimiter.startsWith('~') || !fence.group(2)!.contains('`')) {
          openFence = delimiter;
          continue;
        }
      }
      final marker = _marker.firstMatch(text);
      if (marker != null) offsets.add(row.start + marker.group(1)!.length);
    }
    if (offsets.length != tasks.length) {
      return FogTaskMarkers._(source, const {});
    }
    final matches = <String, int>{};
    for (var i = 0; i < tasks.length; i++) {
      if ((source[offsets[i]] != ' ') != tasks[i].isComplete) {
        return FogTaskMarkers._(source, const {});
      }
      matches[tasks[i].id] = offsets[i];
    }
    return FogTaskMarkers._(source, matches);
  }

  bool canToggle(String nodeId) => _offsetByNodeId.containsKey(nodeId);

  /// Reparse the one-character edit and prove that it changes only the intended
  /// rendered task. This also catches markers inside complex literal contexts.
  String? toggle(String nodeId, bool complete) {
    final offset = _offsetByNodeId[nodeId];
    if (offset == null || (_source[offset] != ' ') == complete) return null;
    final index = _offsetByNodeId.keys.toList().indexOf(nodeId);
    final updated = _source.replaceRange(
      offset,
      offset + 1,
      complete ? 'x' : ' ',
    );
    try {
      final before = parseFogMarkdown(_source).toList();
      final after = parseFogMarkdown(updated).toList();
      if (before.length != after.length) return null;

      var taskIndex = 0;
      var changed = false;
      for (var i = 0; i < before.length; i++) {
        final old = before[i], next = after[i];
        if (old is TaskNode) {
          if (next is! TaskNode ||
              old.text != next.text ||
              old.indent != next.indent) {
            return null;
          }
          if (taskIndex++ == index) {
            if (old.isComplete == complete || next.isComplete != complete) {
              return null;
            }
            changed = true;
          } else if (old.isComplete != next.isComplete) {
            return null;
          }
        } else if (old.runtimeType != next.runtimeType ||
            !old.hasEquivalentContent(next)) {
          return null;
        }
      }
      return changed ? updated : null;
    } on Object {
      return null;
    }
  }
}
