/// A Fog as the editor edits it.
class Fog {
  final String id;
  final String content;
  final String? locationJson;
  final List<String> tags;
  final List<String> imageAttachmentIds;
  final int createdAt;

  const Fog({
    required this.id,
    required this.content,
    this.locationJson,
    required this.tags,
    required this.imageAttachmentIds,
    required this.createdAt,
  });

  @override
  int get hashCode =>
      id.hashCode ^
      content.hashCode ^
      locationJson.hashCode ^
      tags.hashCode ^
      imageAttachmentIds.hashCode ^
      createdAt.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Fog &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          content == other.content &&
          locationJson == other.locationJson &&
          tags == other.tags &&
          imageAttachmentIds == other.imageAttachmentIds &&
          createdAt == other.createdAt;
}
