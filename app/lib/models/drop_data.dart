/// A Drop as the app shows it.
class DropData {
  final String id;
  final String? title;
  final String content;
  final List<String> tags;
  final bool isBookmarked;
  final int createdAt;
  final int updatedAt;

  /// The title in the form names are compared in (#181), as the Worker
  /// sends it. When it is missing, the app derives it.
  final String? nameKey;

  /// Other names of the Drop (#181), as the Worker sends them. Stores
  /// without aliases leave it null.
  final List<String>? aliases;

  /// The aliases in the form names are compared in, from the Worker.
  final List<String>? aliasKeys;

  const DropData({
    required this.id,
    this.title,
    required this.content,
    required this.tags,
    required this.isBookmarked,
    required this.createdAt,
    required this.updatedAt,
    this.nameKey,
    this.aliases,
    this.aliasKeys,
  });

  @override
  int get hashCode =>
      id.hashCode ^
      title.hashCode ^
      content.hashCode ^
      tags.hashCode ^
      isBookmarked.hashCode ^
      createdAt.hashCode ^
      updatedAt.hashCode ^
      nameKey.hashCode ^
      aliases.hashCode ^
      aliasKeys.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DropData &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          title == other.title &&
          content == other.content &&
          tags == other.tags &&
          isBookmarked == other.isBookmarked &&
          createdAt == other.createdAt &&
          updatedAt == other.updatedAt &&
          nameKey == other.nameKey &&
          aliases == other.aliases &&
          aliasKeys == other.aliasKeys;
}
