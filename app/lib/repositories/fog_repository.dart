import 'dart:typed_data';

import 'package:fogdrop/models/timeline_item.dart';

/// Storage contract for the Fog timeline. Each store owns its page key;
/// Notifiers still own visible state, refresh policy, and pagination state.
abstract interface class FogRepository<PageKey> {
  Future<FogPage<PageKey>> readPage({PageKey? after, int? limit});

  /// A null result means the caller needs to refresh its timeline snapshot.
  Future<FogTimelineEntry?> create(FogWrite draft);
  Future<FogTimelineEntry?> update(
    String id,
    FogWrite draft, {
    int? expectedRevision,
  });

  Future<void> delete(String id, {int? expectedRevision});

  void dispose();
}

class FogPage<PageKey> {
  const FogPage(this.entries, this.next);
  final List<FogTimelineEntry> entries;
  final PageKey? next;
}

class FogTimelineEntry {
  const FogTimelineEntry(this.item, {this.revision});
  // A timeline row is a Fog or an event on a Drop.
  final TimelineItem item;
  final int? revision;
}

class FogWrite {
  const FogWrite(
    this.content, {
    this.locationJson,
    this.tags = const [],
    this.imageAttachmentIds = const [],
    this.newImages = const [],
    this.createdAt,
  });

  final String content;
  final String? locationJson;
  final List<String> tags;
  final List<String> imageAttachmentIds;
  final List<Uint8List> newImages;
  final int? createdAt;
}

/// The store [FogsNotifier]'s provider starts with. Every app entry overrides
/// `fogsProvider` with the hosted (Worker + D1) or the browser demo store, so
/// reaching this means none was set.
class NoFogRepository implements FogRepository<int> {
  const NoFogRepository();

  static Never _missing() =>
      throw UnsupportedError('No Fog store is set; override fogsProvider');

  @override
  Future<FogPage<int>> readPage({int? after, int? limit}) async => _missing();

  @override
  Future<FogTimelineEntry?> create(FogWrite draft) async => _missing();

  @override
  Future<FogTimelineEntry?> update(
    String id,
    FogWrite draft, {
    int? expectedRevision,
  }) async => _missing();

  @override
  Future<void> delete(String id, {int? expectedRevision}) async => _missing();

  @override
  void dispose() {}
}
