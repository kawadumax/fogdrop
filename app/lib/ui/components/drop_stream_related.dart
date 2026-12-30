import '../../editor/drop_names.dart';
import '../../editor/fog_references.dart';
import '../../editor/stored_body.dart';
import 'package:fogdrop/models/drop_data.dart';

/// One piece of a Drop's text around a `[[link]]` to the open Drop.
///
/// [before] and [after] are plain text (Markdown marks removed); [link] is
/// the linked title, shown highlighted between them.
typedef DropLinkExcerpt = ({String before, String link, String after});

/// A Drop that links to the open Drop, with the text around each link.
typedef DropBacklink = ({DropData drop, List<DropLinkExcerpt> excerpts});

/// How many characters of text to keep on each side of a link.
const dropLinkExcerptRadius = 40;

/// How many link excerpts to show for one Drop.
const dropLinkExcerptLimit = 2;

final _blockMarker = RegExp(
  r'^\s*(?:#{1,6}\s+|>\s*|[-*+]\s+(?:\[[ xX]\]\s+)?|\d+[.)]\s+)*'
  r'(?:(?:TODO|DOING|DONE|CANCELLED)\s+)?',
);
final _wikiLink = RegExp(r'\[\[([^\[\]\n\r]+)\]\]');
final _mdLink = RegExp(r'!?\[([^\]\n]*)\]\([^)\n]*\)');
final _inlineMark = RegExp(r'(\*\*|__|~~|`)');

/// Removes Markdown marks from one line of text, keeping its words.
String plainStreamText(String text) => text
    .replaceAllMapped(_wikiLink, (m) => m.group(1)!.trim())
    .replaceAllMapped(_mdLink, (m) => m.group(1)!)
    .replaceAll(_inlineMark, '');

String _plainLine(String line) => line.replaceFirst(_blockMarker, '');

/// The first words of a Drop body as one plain line, for a short preview.
String dropStreamPreview(String storedBody, {String? title}) {
  final lines = [
    for (final line in StoredBody.text(storedBody).split('\n'))
      if (plainStreamText(_plainLine(line)).trim() case final text
          when text.isNotEmpty)
        text,
  ];
  if (lines.isNotEmpty && lines.first == title?.trim()) lines.removeAt(0);
  return lines.join(' ');
}

/// The text around each `[[title]]` in [markdown], newest-first order kept
/// as written, at most [limit] pieces.
List<DropLinkExcerpt> dropLinkExcerpts(
  String markdown,
  String title, {
  int radius = dropLinkExcerptRadius,
  int limit = dropLinkExcerptLimit,
  Iterable<String> aliases = const [],
}) {
  // A link names the Drop by the shared rule (#181), so `[[beans]]` is a
  // link to `Beans` too, and so is a link with one of its aliases.
  final wanted = {dropNameKey(title), ...aliases.map(dropNameKey)};
  final excerpts = <DropLinkExcerpt>[];
  for (final rawLine in markdown.split('\n')) {
    final line = _plainLine(rawLine);
    for (final match in _wikiLink.allMatches(line)) {
      if (excerpts.length >= limit) break;
      if (!wanted.contains(dropNameKey(match.group(1)!))) continue;
      final at = match.start;
      final end = match.end;
      var before = plainStreamText(line.substring(0, at)).trimLeft();
      var after = plainStreamText(line.substring(end)).trimRight();
      if (before.length > radius) {
        before = '…${before.substring(before.length - radius).trimLeft()}';
      }
      if (after.length > radius) {
        after = '${after.substring(0, radius).trimRight()}…';
      }
      excerpts.add((before: before, link: title, after: after));
    }
    if (excerpts.length >= limit) break;
  }
  return excerpts;
}

/// Drops whose body links to [title] with `[[title]]`, newest edit first.
List<DropBacklink> dropBacklinks(
  Iterable<DropData> drops, {
  required String title,
  String? selfId,
  List<String> aliases = const [],
}) {
  final target = title.trim();
  if (target.isEmpty) return const [];
  final found = <DropBacklink>[];
  for (final drop in drops) {
    if (drop.id == selfId || dropTitleKey(drop) == dropNameKey(target)) {
      continue;
    }
    // Cheap check on the stored bytes first (JSON may escape the title).
    if (!drop.content.contains('[[')) continue;
    final markdown = StoredBody.text(drop.content);
    final wanted = {dropNameKey(target), ...aliases.map(dropNameKey)};
    if (!FogReferences.values(
      markdown,
      FogReferenceKind.dropLink,
    ).any((link) => wanted.contains(dropNameKey(link)))) {
      continue;
    }
    found.add((
      drop: drop,
      excerpts: dropLinkExcerpts(markdown, target, aliases: aliases),
    ));
  }
  found.sort((a, b) => b.drop.updatedAt.compareTo(a.drop.updatedAt));
  return found;
}

/// The tags of [tags] that [drop] also has.
List<String> sharedDropTags(DropData drop, Iterable<String> tags) {
  // Tags name Drops, so they match by the same rule (#181).
  final own = {for (final tag in drop.tags) dropNameKey(tag)};
  return [
    for (final tag in tags)
      if (own.contains(dropNameKey(tag))) tag,
  ];
}
