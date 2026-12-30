import 'block.dart';

class MarkdownExporter {
  static String export(
    List<Block> roots, {
    String? title,
    bool forReading = false,
  }) {
    final buf = StringBuffer();
    if (title != null && title.isNotEmpty) {
      buf.writeln('# $title');
      buf.writeln();
    }
    for (final block in roots) {
      _writeBlock(buf, block, depth: 0, forReading: forReading);
    }
    return buf.toString().trimRight();
  }

  static void _writeBlock(
    StringBuffer buf,
    Block block, {
    required int depth,
    required bool forReading,
  }) {
    final indent = '    ' * depth;
    switch (block.type) {
      case BlockType.heading:
        buf.writeln('${'#' * block.headingLevel} ${block.content}');
      case BlockType.listItem:
        final marker = _checkMarker(block.checkState, forReading: forReading);
        buf.writeln('$indent- $marker${block.content}');
      case BlockType.codeBlock:
        buf.writeln('$indent```');
        buf.writeln('$indent${block.content}');
        buf.writeln('$indent```');
      case BlockType.quote:
        buf.writeln('$indent> ${block.content}');
      case BlockType.paragraph:
        if (block.content.isEmpty) {
          buf.writeln();
        } else {
          buf.writeln('$indent${block.content}');
        }
    }
    for (final child in block.children) {
      _writeBlock(buf, child, depth: depth + 1, forReading: forReading);
    }
  }

  static String _checkMarker(CheckState? state, {required bool forReading}) {
    if (forReading) {
      return switch (state) {
        null => '',
        CheckState.unchecked => '[ ] ',
        CheckState.todo => '[ ] TODO ',
        CheckState.done => '[x] ',
        CheckState.waiting => '[ ] WAIT ',
      };
    }
    return switch (state) {
      null => '',
      CheckState.unchecked => '[ ] ',
      CheckState.todo => 'TODO ',
      CheckState.done => 'DONE ',
      CheckState.waiting => 'WAITING ',
    };
  }
}
