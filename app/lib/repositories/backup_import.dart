import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:super_editor/super_editor.dart';

import '../editor/drop_names.dart';
import '../editor/fog_document.dart';
import '../editor/stored_body.dart';

/// Importing a backup ZIP into a running server (#19): reading the ZIP and
/// deciding what to write. Sending the writes is in
/// `backup_import_repository.dart`.

/// What a conflict keeps: the newer version, the server's, or the ZIP's.
/// Whichever loses is kept too, as a Fog tagged [conflictTag].
enum ConflictRule { newer, server, zip }

const conflictTag = 'fogdrop-conflict';
const restoredTag = 'fogdrop-restored';

class BackupImportException implements Exception {
  const BackupImportException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// A backup ZIP from "Download a backup", read and checked.
class BackupArchive {
  BackupArchive._(this.manifest, this._files);

  final Map<String, dynamic> manifest;
  final Map<String, Uint8List> _files;

  static const _maxBytes = 64 * 1024 * 1024;
  static final _markdown = RegExp(
    r'^markdown/fogs/(\d{4}-\d{2}-\d{2}|undated)-[a-f0-9-]{36}\.md$',
  );
  static final _fogImage = RegExp(
    r'^images/fog/[a-f0-9-]{36}/[a-f0-9]{64}\.(jpg|png)$',
  );
  static final _mastodonImage = RegExp(
    r'^images/mastodon/[0-9]+/[0-9]{1,32}\.(jpg|png)$',
  );

  /// Throws [BackupImportException] if [bytes] is not a Fogdrop backup.
  static BackupArchive read(Uint8List bytes) {
    if (bytes.length > _maxBytes + 2 * 1024 * 1024) {
      throw const BackupImportException('too_large');
    }
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } on Object {
      throw const BackupImportException('not_a_zip');
    }
    final files = <String, Uint8List>{};
    var total = 0;
    for (final file in archive.files) {
      if (!file.isFile) continue;
      final name = file.name;
      if (name != 'backup.json' &&
          !_markdown.hasMatch(name) &&
          !_fogImage.hasMatch(name) &&
          !_mastodonImage.hasMatch(name)) {
        throw const BackupImportException('unexpected_file');
      }
      if (files.containsKey(name)) {
        throw const BackupImportException('unexpected_file');
      }
      total += file.size;
      if (total > _maxBytes) throw const BackupImportException('too_large');
      // The Markdown copies are for reading; backup.json holds the data.
      if (_markdown.hasMatch(name)) continue;
      files[name] = Uint8List.fromList(file.content);
    }
    final json = files['backup.json'];
    if (json == null) throw const BackupImportException('not_a_backup');
    final Object? manifest;
    try {
      manifest = jsonDecode(utf8.decode(json));
    } on Object {
      throw const BackupImportException('not_a_backup');
    }
    if (manifest is! Map<String, dynamic> ||
        manifest['format'] != 'fogdrop-backup' ||
        manifest['version'] != 1) {
      throw const BackupImportException('not_a_backup');
    }
    return BackupArchive._(manifest, files);
  }

  List<Map<String, dynamic>> section(String name) {
    final value = manifest[name];
    if (value == null) return const [];
    if (value is! List) throw const BackupImportException('not_a_backup');
    return value.cast<Map<String, dynamic>>();
  }

  /// The bytes of a Fog image in the ZIP, checked against its SHA-256.
  Uint8List fogImage(String fogId, Map<String, dynamic> image) {
    final id = image['id'] as String;
    final mime = image['mime'] as String;
    final extension = switch (mime) {
      'image/png' => 'png',
      'image/jpeg' => 'jpg',
      _ => throw const BackupImportException('bad_image'),
    };
    final bytes = _files['images/fog/$fogId/$id.$extension'];
    if (bytes == null || sha256.convert(bytes).toString() != id) {
      throw const BackupImportException('bad_image');
    }
    return bytes;
  }

  /// The bytes of the saved thumbnail [image] of the [index]th archived
  /// Mastodon post, checked against its SHA-256.
  Uint8List mastodonImage(int index, Map<String, dynamic> image) {
    final extension = switch (image['mime']) {
      'image/png' => 'png',
      'image/jpeg' => 'jpg',
      _ => throw const BackupImportException('bad_image'),
    };
    final bytes = _files['images/mastodon/$index/${image['id']}.$extension'];
    if (bytes == null || sha256.convert(bytes).toString() != image['sha256']) {
      throw const BackupImportException('bad_image');
    }
    return bytes;
  }
}

/// How the server holds an item, from `POST /api/v1/import/check`.
class ServerItem {
  ServerItem(this.data);
  final Map<String, dynamic> data;
  int get revision => data['revision'] as int;
  bool get deleted => data['deleted_at_ms'] != null;
  int get updatedAt => data['updated_at_ms'] as int;
}

/// What the server has for the ZIP's Fogs and Drops, and which live Drop
/// owns each of the ZIP's Drop names.
class ServerState {
  ServerState({
    Map<String, ServerItem>? fogs,
    Map<String, ServerItem>? drops,
    Map<String, String?>? names,
    Set<String>? mastodon,
  }) : fogs = fogs ?? {},
       drops = drops ?? {},
       names = names ?? {},
       mastodon = mastodon ?? {};

  final Map<String, ServerItem> fogs;
  final Map<String, ServerItem> drops;

  /// Drop name key → the live Drop that owns it, or null.
  final Map<String, String?> names;

  /// The archived Mastodon posts the server already has, by [mastodonKey].
  final Set<String> mastodon;
}

String mastodonKey(Object? origin, Object? account, Object? post) =>
    '$origin\u0000$account\u0000$post';

/// A saved thumbnail of an archived Mastodon post, to upload before the post.
class MastodonUpload {
  const MastodonUpload({
    required this.index,
    required this.origin,
    required this.account,
    required this.post,
    required this.image,
    required this.nonce,
  });

  /// The post's place in the ZIP's list, which names its image folder.
  final int index;
  final String origin;
  final String account;
  final String post;
  final Map<String, dynamic> image;
  final String nonce;
}

/// Counts that do not depend on the options, for the preview.
class ImportSummary {
  int fresh = 0;
  int identical = 0;
  int conflicts = 0;
  int deleted = 0;
  int skipped = 0;
}

/// A Fog image to upload before the Fog that links it: from the ZIP, or an
/// image of a server Fog that a conflict copy keeps.
class ImageUpload {
  const ImageUpload({
    required this.fogId,
    required this.image,
    this.zipFogId,
    this.serverFogId,
  });
  final String fogId;
  final Map<String, dynamic> image;
  final String? zipFogId;
  final String? serverFogId;
}

/// The writes an import sends, in order, with the images they need.
class ImportPlan {
  ImportPlan(this.summary);
  final ImportSummary summary;
  final List<ImageUpload> images = [];
  final List<MastodonUpload> mastodonImages = [];

  /// Writes for `POST /api/v1/import/apply`, in the order they must run:
  /// Drops before what refers to them.
  final List<Map<String, Object?>> ops = [];

  /// Conflict copies are written as new Fogs; `stale` for them means the
  /// copy is already there from an earlier run.
  final Set<int> copies = {};
}

/// The ID of the copy that keeps [content] of item [id]: the same on every
/// run, so an import that runs again finds the copy it made.
String copyId(String id, String content) {
  final digest = sha256.convert(utf8.encode('$id\u0000$content')).bytes;
  final bytes = List<int>.from(digest.take(16));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

/// [body] (as the server stores it) with [line] added as a last paragraph.
String withLine(String body, String line) {
  final document = StoredBody.document(body);
  if (document != null) {
    document.document.add(
      ParagraphNode(id: 'import-line', text: AttributedText(line)),
    );
    final encoded = StoredBody.encodeDocument(
      document.document,
      article: document.article,
    );
    if (encoded != null) return StoredBody.forServer(encoded);
  }
  final text = body.trimRight();
  return text.isEmpty ? line : '$text\n\n$line';
}

/// [body] with [other] added at its end under a rule, then [line]. A
/// document body gets a rule node and [other]'s paragraphs; Markdown gets
/// `---` and [other]'s text.
String withSection(String body, String other, String line) {
  final otherText = StoredBody.text(StoredBody.fromServer(other)).trim();
  final document = StoredBody.document(body);
  if (document != null) {
    final added =
        StoredBody.document(other)?.document ??
        FogDocuments.fromMarkdown(otherText);
    if (added != null) {
      final target = document.document;
      target.add(HorizontalRuleNode(id: 'import-rule'));
      for (final node in added.toList()) {
        target.add(node);
      }
      target.add(ParagraphNode(id: 'import-line', text: AttributedText(line)));
      final encoded = StoredBody.encodeDocument(
        target,
        article: document.article,
      );
      if (encoded != null) return StoredBody.forServer(encoded);
    }
  }
  final text = StoredBody.text(StoredBody.fromServer(body)).trimRight();
  return '$text\n\n---\n\n$otherText\n\n$line';
}

bool _blank(String body) =>
    StoredBody.text(StoredBody.fromServer(body)).trim().isEmpty;

/// Whether an earlier import already merged [zip] into the server's Drop
/// [server]: it carries the conflict tag and the ZIP's text.
bool _alreadyMerged(_DropContent server, _DropContent zip) {
  if (!server.tags.any((tag) => dropNameKey(tag) == conflictTag)) return false;
  final zipText = StoredBody.text(StoredBody.fromServer(zip.body)).trim();
  return zipText.isNotEmpty &&
      StoredBody.text(StoredBody.fromServer(server.body)).contains(zipText);
}

/// Decides the writes for importing [archive] into a server in [state].
ImportPlan planImport(
  BackupArchive archive,
  ServerState state, {
  required ConflictRule rule,
  required bool restoreDeleted,
  required bool tagRestored,
  required int now,
}) {
  final summary = ImportSummary();
  final plan = ImportPlan(summary);
  final drops = <Map<String, Object?>>[];
  final fogs = <Map<String, Object?>>[];
  final copies = <Map<String, Object?>>[];
  final dropIds = <String, String>{};

  bool zipWins(int zipUpdated, int serverUpdated) => switch (rule) {
    ConflictRule.zip => true,
    ConflictRule.server => false,
    ConflictRule.newer => zipUpdated > serverUpdated,
  };

  void copyFog({
    required String sourceId,
    required String body,
    required int createdAt,
    required String line,
    List<Map<String, dynamic>> images = const [],
    String? zipFogId,
    String? serverFogId,
  }) {
    final imageIds = images.map((image) => image['id']).join(',');
    final id = copyId(sourceId, '$body\u0000$imageIds');
    for (final image in images) {
      plan.images.add(
        ImageUpload(
          fogId: id,
          image: image,
          zipFogId: zipFogId,
          serverFogId: serverFogId,
        ),
      );
    }
    copies.add(_putFog(id, withLine(body, line), createdAt, images, null));
  }

  for (final row in archive.section('fogs')) {
    final id = row['id'] as String;
    final body = row['body'] as String;
    final created = row['created_at_ms'] as int;
    final updated = row['updated_at_ms'] as int;
    final images = (row['images'] as List? ?? const [])
        .cast<Map<String, dynamic>>()
        .map((image) => {'id': image['id'], 'mime': image['mime']})
        .toList();
    final server = state.fogs[id];
    void uploadZipImages(String target) {
      for (final image in images) {
        plan.images.add(ImageUpload(fogId: target, image: image, zipFogId: id));
      }
    }

    // The outside tool that posted the Fog, if any, comes back with it.
    final source = {
      if (row['source_id'] != null) 'source_id': row['source_id'],
      if (row['source_ref'] != null) 'source_ref': row['source_ref'],
    };
    if (server == null) {
      summary.fresh++;
      uploadZipImages(id);
      fogs.add(_putFog(id, body, created, images, null, source: source));
      continue;
    }
    if (server.deleted) {
      summary.deleted++;
      if (!restoreDeleted) continue;
      uploadZipImages(id);
      fogs.add(
        _putFog(
          id,
          tagRestored ? withLine(body, '#$restoredTag') : body,
          created,
          images,
          server,
          source: source,
        ),
      );
      continue;
    }
    final serverBody = server.data['body'] as String;
    final serverImages = (server.data['images'] as List? ?? const [])
        .cast<Map<String, dynamic>>();
    final sameImages = _imageIds(serverImages) == _imageIds(images);
    if (sameImages &&
        (serverBody == body || serverBody == withLine(body, '#$restoredTag'))) {
      summary.identical++;
      continue;
    }
    summary.conflicts++;
    if (zipWins(updated, server.updatedAt)) {
      uploadZipImages(id);
      fogs.add(_putFog(id, body, created, images, server));
      copyFog(
        sourceId: id,
        body: serverBody,
        createdAt: server.data['created_at_ms'] as int,
        line: '#$conflictTag',
        images: serverImages
            .map((image) => {'id': image['id'], 'mime': image['mime']})
            .toList(),
        serverFogId: id,
      );
    } else {
      copyFog(
        sourceId: id,
        body: body,
        createdAt: created,
        line: '#$conflictTag',
        images: images,
        zipFogId: id,
      );
    }
  }

  for (final row in archive.section('drops')) {
    final id = row['id'] as String;
    final title = row['title'];
    if (title is! String || title.trim().isEmpty) {
      summary.skipped++;
      continue;
    }
    final content = _DropContent.fromRow(row);
    final created = row['created_at_ms'] as int;
    final updated = row['updated_at_ms'] as int;
    var server = state.drops[id];
    // A Drop with the same name is the same Drop, whatever its ID.
    final owner = state.names[dropNameKey(title)];
    if ((server == null || server.deleted) && owner != null && owner != id) {
      server = state.drops[owner];
    }
    // Aliases another Drop already has stay with that Drop.
    final target = server != null && !server.deleted
        ? server.data['id'] as String
        : id;
    content.aliases.removeWhere((alias) {
      final other = state.names[dropNameKey(alias)];
      return other != null && other != target;
    });
    dropIds[id] = target;
    if (server == null) {
      summary.fresh++;
      drops.add(_putDrop(id, content, created, null));
      continue;
    }
    if (server.deleted) {
      summary.deleted++;
      if (!restoreDeleted) {
        dropIds.remove(id);
        continue;
      }
      if (tagRestored) {
        content.body = withLine(content.body, '#$restoredTag');
        content.addTag(restoredTag);
      }
      drops.add(_putDrop(id, content, created, server));
      continue;
    }
    final current = _DropContent.fromRow(server.data);
    if (current.same(content) ||
        current.same(
          content
              .withBody(withLine(content.body, '#$restoredTag'))
              .withTag(restoredTag),
        ) ||
        _alreadyMerged(current, content)) {
      summary.identical++;
      continue;
    }
    summary.conflicts++;
    final serverTitle = current.title;
    final serverBlank = _blank(current.body);
    final zipBlank = _blank(content.body);
    // An empty side is no conflict: the one with text stays, as it is.
    final zip = serverBlank != zipBlank
        ? serverBlank
        : zipWins(updated, server.updatedAt);
    // The server's title stays: other Fogs may link to it.
    final winner = zip ? content.withTitle(serverTitle) : current;
    final loser = zip ? current : content;
    if (!_blank(loser.body) && loser.body != winner.body) {
      // The Drop stays one Drop: the losing text goes under a rule at its
      // end, with the tag, so the tag's Stream lists the Drop too.
      winner.body = withSection(winner.body, loser.body, '#$conflictTag');
      winner.addTag(conflictTag);
    }
    drops.add(
      _putDrop(target, winner, server.data['created_at_ms'] as int, server),
    );
  }

  plan.ops.addAll(drops);
  plan.ops.addAll(fogs);
  for (final copy in copies) {
    plan.copies.add(plan.ops.length);
    plan.ops.add(copy);
  }

  for (final row in archive.section('daily_notes')) {
    final drop = dropIds[row['drop_id']];
    if (drop == null) continue;
    plan.ops.add({
      'op': 'daily_note',
      'local_date': row['local_date'],
      'drop_id': drop,
    });
  }
  for (final row in archive.section('drop_activity')) {
    final drop = dropIds[row['drop_id']];
    if (drop == null) continue;
    plan.ops.add({
      'op': 'drop_activity',
      'event_id': row['event_id'],
      'drop_id': drop,
      'kind': row['kind'],
      'occurred_at_ms': row['occurred_at_ms'],
    });
  }
  // Archived Mastodon posts the server doesn't have; it keeps its own.
  final posts = archive.section('mastodon_archive');
  for (var index = 0; index < posts.length; index++) {
    final row = posts[index];
    final origin = row['origin'] as String;
    final account = row['account_id'] as String;
    final postId = row['post_id'] as String;
    if (state.mastodon.contains(mastodonKey(origin, account, postId))) {
      summary.identical++;
      continue;
    }
    summary.fresh++;
    final post = row['post'] as Map<String, dynamic>?;
    Map<String, Object?>? sent;
    if (post != null) {
      final refs = <Map<String, Object?>>[];
      for (final image
          in (post['image_refs'] as List? ?? const [])
              .cast<Map<String, dynamic>>()) {
        final nonce = _nonce(origin, account, postId, image);
        plan.mastodonImages.add(
          MastodonUpload(
            index: index,
            origin: origin,
            account: account,
            post: postId,
            image: image,
            nonce: nonce,
          ),
        );
        refs.add({
          'id': image['id'],
          'alt': image['alt'],
          'mime': image['mime'],
          'nonce': nonce,
        });
      }
      sent = {
        for (final key in const [
          'id',
          'created_at',
          'content',
          'visibility',
          'sensitive',
          'spoiler_text',
          'url',
          'has_attachment',
        ])
          key: post[key],
        'image_refs': refs,
      };
    }
    plan.ops.add({
      'op': 'mastodon_post',
      'origin': origin,
      'account_id': account,
      'post_id': postId,
      'post': sent,
    });
  }
  for (final row in archive.section('mastodon_archive_settings')) {
    plan.ops.add({
      'op': 'mastodon_settings',
      'origin': row['origin'],
      'account_id': row['account_id'],
      'username': row['username'],
      'activated_ms': row['activated_ms'],
    });
  }
  for (final row in archive.section('source_entries')) {
    plan.ops.add({
      'op': 'source_entry',
      'source_id': row['source_id'],
      'external_id': row['external_id'],
      'day': row['day'],
      'payload_version': row['payload_version'],
      'payload': row['payload'],
      'updated_at_ms': row['updated_at_ms'],
    });
  }
  return plan;
}

/// The R2 nonce of a saved thumbnail: from the post and the image's bytes,
/// so the same ZIP uploads it to the same place every time. 22 characters
/// of base64url, as the archive keeps them.
String _nonce(
  String origin,
  String account,
  String post,
  Map<String, dynamic> image,
) {
  final digest = sha256.convert(
    utf8.encode(
      '$origin\u0000$account\u0000$post\u0000${image['id']}\u0000${image['sha256']}',
    ),
  );
  return base64Url.encode(digest.bytes.take(16).toList()).replaceAll('=', '');
}

String _imageIds(List<Map<String, dynamic>> images) =>
    images.map((image) => image['id']).join(',');

Map<String, Object?> _putFog(
  String id,
  String body,
  int created,
  List<Map<String, dynamic>> images,
  ServerItem? server, {
  Map<String, Object?> source = const {},
}) => {
  'op': 'put_fog',
  'id': id,
  'body': body,
  'created_at_ms': created,
  'images': images,
  'expect': server == null
      ? {'state': 'absent'}
      : {
          'state': server.deleted ? 'deleted' : 'live',
          'revision': server.revision,
        },
  ...source,
};

Map<String, Object?> _putDrop(
  String id,
  _DropContent content,
  int created,
  ServerItem? server,
) => {
  'op': 'put_drop',
  'id': id,
  'title': content.title,
  'body': content.body,
  'tags': content.tags,
  'aliases': content.aliases,
  'is_bookmarked': content.bookmarked,
  'created_at_ms': created,
  'expect': server == null
      ? {'state': 'absent'}
      : {
          'state': server.deleted ? 'deleted' : 'live',
          'revision': server.revision,
        },
};

class _DropContent {
  _DropContent(this.title, this.body, this.tags, this.aliases, this.bookmarked);

  factory _DropContent.fromRow(Map<String, dynamic> row) => _DropContent(
    (row['title'] as String?) ?? '',
    row['body'] as String,
    (row['tags'] as List? ?? const []).cast<String>().toList(),
    (row['aliases'] as List? ?? const []).cast<String>().toList(),
    row['is_bookmarked'] == 1 || row['is_bookmarked'] == true,
  );

  String title;
  String body;
  final List<String> tags;

  void addTag(String tag) {
    if (!tags.any((value) => dropNameKey(value) == dropNameKey(tag))) {
      tags.add(tag);
    }
  }

  _DropContent withTag(String tag) =>
      _DropContent(title, body, [...tags], aliases, bookmarked)..addTag(tag);
  final List<String> aliases;
  final bool bookmarked;

  _DropContent withBody(String value) =>
      _DropContent(title, value, tags, aliases, bookmarked);
  _DropContent withTitle(String value) =>
      _DropContent(value, body, tags, aliases, bookmarked);

  bool same(_DropContent other) =>
      dropNameKey(title) == dropNameKey(other.title) &&
      body == other.body &&
      bookmarked == other.bookmarked &&
      _list(tags) == _list(other.tags) &&
      _list(aliases) == _list(other.aliases);

  static String _list(List<String> values) => jsonEncode(values);
}
