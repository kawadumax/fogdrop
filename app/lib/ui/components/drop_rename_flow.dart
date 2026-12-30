import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../editor/drop_names.dart';
import '../../editor/drop_rename.dart';
import '../../editor/fog_references.dart';
import '../../editor/stored_body.dart';
import '../../l10n/app_localizations.dart';
import '../../providers/drops_provider.dart';
import '../../providers/fogs_provider.dart';
import '../../repositories/fog_repository.dart';
import 'package:fogdrop/models/drop_data.dart';
import 'mastodon_stream.dart';

/// What renaming a Drop from [oldName] to [newName] would rewrite (#181):
/// the Fogs and other Drops that refer to the old name, each with its
/// rewritten body.
class DropRenamePlan {
  const DropRenamePlan({
    required this.oldName,
    required this.newName,
    this.fogs = const [],
    this.drops = const [],
    this.complete = true,
  });

  final String oldName;
  final String newName;
  final List<({FogTimelineEntry fog, String content})> fogs;
  final List<({DropData drop, String content})> drops;

  /// False when some references to the old name can't be rewritten or
  /// may have been missed: a Mastodon post, a Fog the index has not read
  /// yet, a body too old to rewrite, or a failed lookup. The old name then
  /// stays as an alias, so those still lead to the Drop.
  final bool complete;

  int get count => fogs.length + drops.length;
}

/// How the person chose to rename.
enum DropRenameChoice { rewrite, keep }

/// Whether saving [basis] with [newTitle] renames it, so references to its
/// old name need asking about (#181). Daily Notes keep their date names.
bool isDropRename(WidgetRef ref, DropData basis, String newTitle) {
  final notifier = ref.read(dropsProvider.notifier);
  final oldTitle = basis.title?.trim() ?? '';
  return notifier.supportsAliases &&
      oldTitle.isNotEmpty &&
      newTitle.trim().isNotEmpty &&
      !sameDropName(oldTitle, newTitle) &&
      notifier.dailyDateOf(basis) == null;
}

/// Finds what [basis]'s rename to [newTitle] would rewrite.
Future<DropRenamePlan> planDropRename(
  WidgetRef ref,
  DropData basis,
  String newTitle,
) async {
  final oldName = basis.title!.trim();
  final newName = newTitle.trim();
  var complete = true;

  final fogs = <({FogTimelineEntry fog, String content})>[];
  try {
    final found = await ref.read(fogsProvider.notifier).fogsToRename(oldName);
    complete = found.complete;
    for (final fog in found.fogs) {
      final content = DropRename.rewrite(
        fog.item.fogContent ?? '',
        oldName,
        newName,
      );
      if (content == null) {
        complete = false;
      } else {
        fogs.add((fog: fog, content: content));
      }
    }
  } on Object {
    complete = false;
  }

  final drops = <({DropData drop, String content})>[];
  for (final drop in ref.read(dropsProvider).asData?.value ?? <DropData>[]) {
    if (drop.id == basis.id || !DropRename.refersTo(drop.content, oldName)) {
      continue;
    }
    final content = DropRename.rewrite(drop.content, oldName, newName);
    if (content == null) {
      complete = false;
    } else {
      drops.add((drop: drop, content: content));
    }
  }

  // Mastodon posts are someone else's text: never rewritten.
  final posts = ref.read(mastodonStreamCacheProvider)?.posts ?? const [];
  if (posts.any(
    (post) => FogReferences.names(
      post.text,
    ).any((name) => sameDropName(name, oldName)),
  )) {
    complete = false;
  }

  return DropRenamePlan(
    oldName: oldName,
    newName: newName,
    fogs: fogs,
    drops: drops,
    complete: complete,
  );
}

/// Asks whether to rewrite the references [plan] found. Null on Cancel.
Future<DropRenameChoice?> askDropRename(
  BuildContext context,
  DropRenamePlan plan,
) {
  final l10n = AppLocalizations.of(context)!;
  return showDialog<DropRenameChoice>(
    context: context,
    builder: (context) => AlertDialog(
      key: const ValueKey('drop-rename-dialog'),
      title: Text(l10n.dropRenameTitle(plan.oldName, plan.newName)),
      content: Text(
        [
          l10n.dropRenameBody(
            plan.oldName,
            plan.fogs.length,
            plan.drops.length,
          ),
          if (!plan.complete) l10n.dropRenameIncomplete,
        ].join('\n\n'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        TextButton(
          key: const ValueKey('drop-rename-keep'),
          onPressed: () => Navigator.pop(context, DropRenameChoice.keep),
          child: Text(l10n.dropRenameKeep),
        ),
        FilledButton(
          key: const ValueKey('drop-rename-rewrite'),
          onPressed: () => Navigator.pop(context, DropRenameChoice.rewrite),
          child: Text(l10n.dropRenameRewrite),
        ),
      ],
    ),
  );
}

/// The aliases [basis] keeps when renamed to [newName]: the new name is no
/// longer an alias, and the old one becomes one when [keepOld].
List<String> renamedAliases(
  DropData basis,
  String newName, {
  required bool keepOld,
}) {
  final old = basis.title?.trim() ?? '';
  final aliases = [
    for (final alias in basis.aliases ?? const <String>[])
      if (!sameDropName(alias, newName)) alias,
  ];
  if (keepOld &&
      old.isNotEmpty &&
      !aliases.any((alias) => sameDropName(alias, old))) {
    aliases.add(old);
  }
  return aliases;
}

/// Rewrites the references [plan] found. Returns how many could not be
/// written, because someone changed them meanwhile or the write failed.
Future<int> rewriteDropReferences(WidgetRef ref, DropRenamePlan plan) async {
  var failed = 0;
  final fogs = ref.read(fogsProvider.notifier);
  for (final entry in plan.fogs) {
    try {
      await fogs.rewriteFog(entry.fog, entry.content);
    } on Object {
      failed++;
    }
  }
  final drops = ref.read(dropsProvider.notifier);
  for (final entry in plan.drops) {
    try {
      await drops.editDropFromSnapshot(
        entry.drop,
        entry.content,
        title: entry.drop.title,
        tags: StoredBody.tags(StoredBody.text(entry.content)),
      );
    } on Object {
      failed++;
    }
  }
  return failed;
}

/// The Drop [id] as stored now, after a save.
DropData? storedDrop(WidgetRef ref, String id) {
  for (final drop in ref.read(dropsProvider).asData?.value ?? <DropData>[]) {
    if (drop.id == id) return drop;
  }
  return null;
}
