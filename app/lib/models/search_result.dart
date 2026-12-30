/// A Fog or Drop that a search found.
class SearchResult {
  final String id;
  final String resultType;
  final String? title;
  final String content;
  final List<String> tags;
  final int createdAt;

  const SearchResult({
    required this.id,
    required this.resultType,
    this.title,
    required this.content,
    required this.tags,
    required this.createdAt,
  });

  @override
  int get hashCode =>
      id.hashCode ^
      resultType.hashCode ^
      title.hashCode ^
      content.hashCode ^
      tags.hashCode ^
      createdAt.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SearchResult &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          resultType == other.resultType &&
          title == other.title &&
          content == other.content &&
          tags == other.tags &&
          createdAt == other.createdAt;
}
