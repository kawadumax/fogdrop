import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';

/// Asks before Drops are deleted, from the Drop list or from a Drop's own
/// screen. Resolves to true only when the user picks Delete.
Future<bool> confirmDropDelete(
  BuildContext context, {
  required String message,
}) async {
  final l10n = AppLocalizations.of(context)!;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(l10n.deleteDrops),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(l10n.cancel),
        ),
        TextButton(
          key: const ValueKey('drop-delete-confirm'),
          onPressed: () => Navigator.pop(context, true),
          child: Text(
            l10n.delete,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      ],
    ),
  );
  return confirmed == true;
}
