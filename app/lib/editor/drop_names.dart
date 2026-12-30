import 'package:fogdrop/models/drop_data.dart';

/// The rule for when two Drop names are the same name (#181).
///
/// A Drop's title is also its tag, so `#Name`, `[[name]]` and a title of
/// `NAME` all name one Drop. Case, whitespace at either end and one leading
/// `#` are ignored. Width is not folded: `ＡＢＣ` and `ABC`, or `ﾃｽﾄ` and
/// `テスト`, stay different names.
///
/// The Worker refuses a second Drop with the same name by the same rule
/// (`server/worker/src/drop_names.rs`); both are tested against
/// `server/worker/src/drop_name_cases.json`.
String dropNameKey(String name) {
  final trimmed = _trimEdges(name);
  return (trimmed.startsWith('#') ? trimmed.substring(1) : trimmed)
      .toLowerCase();
}

/// The name key of [drop]'s title: the one the Worker sent (`name_key`),
/// or, where the Drop came from elsewhere, the same rule applied here.
String dropTitleKey(DropData drop) =>
    drop.nameKey ?? dropNameKey(drop.title ?? '');

/// Every name of [drop] as name keys: its title and its aliases (#181).
List<String> dropNameKeys(DropData drop) => [
  if ((drop.title ?? '').trim().isNotEmpty) dropTitleKey(drop),
  ...(drop.aliasKeys ??
      [
        for (final alias in drop.aliases ?? const <String>[])
          dropNameKey(alias),
      ]),
];

/// Whether [name] is one of [drop]'s names, its title or an alias.
bool dropHasName(DropData drop, String name) =>
    dropNameKeys(drop).contains(dropNameKey(name));

/// Whether [a] and [b] name the same Drop.
bool sameDropName(String a, String b) => dropNameKey(a) == dropNameKey(b);

/// The Drop that [name] stands for, written as `#name`, `[[name]]` or a
/// title. A title written exactly so wins; otherwise the shared rule picks,
/// over titles and aliases alike.
DropData? dropNamed(Iterable<DropData> drops, String name) {
  final exact = name.trim();
  final wanted = dropNameKey(name);
  if (wanted.isEmpty) return null;
  DropData? match;
  for (final drop in drops) {
    final title = drop.title?.trim() ?? '';
    if (title.isNotEmpty && title == exact) return drop;
    if (match == null && dropNameKeys(drop).contains(wanted)) match = drop;
  }
  return match;
}

// The same set as the Worker trims, `TITLE_WS` in its Drop queries.
const _edgeWhitespace = {
  0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0x20, 0x85, 0xa0, 0x1680, //
  0x2000, 0x2001, 0x2002, 0x2003, 0x2004, 0x2005, 0x2006, 0x2007, //
  0x2008, 0x2009, 0x200a, 0x2028, 0x2029, 0x202f, 0x205f, 0x3000, 0xfeff,
};

String _trimEdges(String value) {
  var start = 0;
  var end = value.length;
  while (start < end && _edgeWhitespace.contains(value.codeUnitAt(start))) {
    start++;
  }
  while (end > start && _edgeWhitespace.contains(value.codeUnitAt(end - 1))) {
    end--;
  }
  return value.substring(start, end);
}
