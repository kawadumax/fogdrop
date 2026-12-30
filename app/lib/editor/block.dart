import 'dart:convert';
import 'package:flutter/foundation.dart';

enum BlockType { paragraph, heading, listItem, codeBlock, quote }

enum CheckState { unchecked, todo, done, waiting }

extension CheckStateX on CheckState {
  /// Markdown ソーステキスト上のキーワード（プレフィックス内に使われる語）
  String get sourceKeyword => switch (this) {
        CheckState.unchecked => '[ ]',
        CheckState.todo => 'TODO',
        CheckState.done => 'DONE',
        CheckState.waiting => 'WAITING',
      };

  /// タスク状態をサイクル（unchecked/null → todo → done → waiting → todo）
  CheckState get next => switch (this) {
        CheckState.unchecked => CheckState.todo,
        CheckState.todo => CheckState.done,
        CheckState.done => CheckState.waiting,
        CheckState.waiting => CheckState.todo,
      };
}

class Block {
  final String id;
  String content;
  BlockType type;
  CheckState? checkState;
  int headingLevel;
  bool collapsed;
  List<Block> children;

  Block({
    String? id,
    this.content = '',
    this.type = BlockType.paragraph,
    this.checkState,
    this.headingLevel = 0,
    this.collapsed = false,
    List<Block>? children,
  })  : id = id ?? _generateId(),
        children = children ?? [];

  static int _counter = 0;
  static String _generateId() {
    _counter++;
    return '${DateTime.now().microsecondsSinceEpoch}-$_counter';
  }

  Block copyDeep() {
    return Block(
      id: id,
      content: content,
      type: type,
      checkState: checkState,
      headingLevel: headingLevel,
      collapsed: collapsed,
      children: children.map((c) => c.copyDeep()).toList(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'content': content,
        'type': type.name,
        if (checkState != null) 'checkState': checkState!.name,
        if (type == BlockType.heading) 'headingLevel': headingLevel,
        if (collapsed) 'collapsed': true,
        if (children.isNotEmpty)
          'children': children.map((c) => c.toJson()).toList(),
      };

  factory Block.fromJson(Map<String, dynamic> json) {
    return Block(
      id: json['id'] as String?,
      content: json['content'] as String? ?? '',
      type: BlockType.values.byName(json['type'] as String? ?? 'paragraph'),
      checkState: json['checkState'] != null
          ? CheckState.values.byName(json['checkState'] as String)
          : null,
      headingLevel: json['headingLevel'] as int? ?? 0,
      collapsed: json['collapsed'] as bool? ?? false,
      children: (json['children'] as List<dynamic>?)
              ?.map((c) => Block.fromJson(c as Map<String, dynamic>))
              .toList() ??
          [],
    );
  }

  void cycleCheckState() {
    checkState = checkState?.next ?? CheckState.todo;
  }

  @override
  String toString() => 'Block($id, $type, "$content", ${children.length} children)';
}

class BlockDocument {
  final String id;
  String title;
  List<Block> rootBlocks;
  DateTime updatedAt;

  BlockDocument({
    required this.id,
    this.title = '',
    List<Block>? rootBlocks,
    DateTime? updatedAt,
  })  : rootBlocks = rootBlocks ?? [Block()],
        updatedAt = updatedAt ?? DateTime.now();

  String toJsonString() {
    return jsonEncode({
      'blocks': rootBlocks.map((b) => b.toJson()).toList(),
    });
  }

  static List<Block> blocksFromJsonString(String jsonStr) {
    try {
      final map = jsonDecode(jsonStr) as Map<String, dynamic>;
      return (map['blocks'] as List<dynamic>)
          .map((b) => Block.fromJson(b as Map<String, dynamic>))
          .toList();
    } catch (e) {
      debugPrint('Failed to parse block JSON: $e');
      return [Block(content: jsonStr)];
    }
  }
}
