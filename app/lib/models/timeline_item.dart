/// One row of the timeline: a Fog, or an event on a Drop.
class TimelineItem {
  final String itemType;
  final String? fogId;
  final String? fogContent;
  final String? fogLocationJson;
  final List<String> fogTags;
  final List<String> fogImageAttachmentIds;
  final String? dropEventId;
  final String? dropId;
  final String? dropTitle;
  final String? dropContentPreview;
  final String? eventType;
  final int createdAt;

  const TimelineItem({
    required this.itemType,
    this.fogId,
    this.fogContent,
    this.fogLocationJson,
    required this.fogTags,
    required this.fogImageAttachmentIds,
    this.dropEventId,
    this.dropId,
    this.dropTitle,
    this.dropContentPreview,
    this.eventType,
    required this.createdAt,
  });

  @override
  int get hashCode =>
      itemType.hashCode ^
      fogId.hashCode ^
      fogContent.hashCode ^
      fogLocationJson.hashCode ^
      fogTags.hashCode ^
      fogImageAttachmentIds.hashCode ^
      dropEventId.hashCode ^
      dropId.hashCode ^
      dropTitle.hashCode ^
      dropContentPreview.hashCode ^
      eventType.hashCode ^
      createdAt.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TimelineItem &&
          runtimeType == other.runtimeType &&
          itemType == other.itemType &&
          fogId == other.fogId &&
          fogContent == other.fogContent &&
          fogLocationJson == other.fogLocationJson &&
          fogTags == other.fogTags &&
          fogImageAttachmentIds == other.fogImageAttachmentIds &&
          dropEventId == other.dropEventId &&
          dropId == other.dropId &&
          dropTitle == other.dropTitle &&
          dropContentPreview == other.dropContentPreview &&
          eventType == other.eventType &&
          createdAt == other.createdAt;
}
