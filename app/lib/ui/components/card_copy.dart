import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:fogdrop/editor/stored_body.dart';
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:fogdrop/repositories/mastodon_public_repository.dart';
import 'package:fogdrop/models/drop_data.dart';

import 'timeline_card.dart';

/// The whole text of a Fog card, as the Markdown export writes it.
String fogCardText(String storedBody) => StoredBody.text(storedBody);

/// The whole text of a Drop card, as the Drop editor's Markdown export
/// writes it: the title as a heading, then the body.
String dropCardText(DropData drop) {
  final title = drop.title?.trim() ?? '';
  final body = StoredBody.text(drop.content);
  return title.isEmpty ? body : '# $title\n\n$body';
}

/// The text of a Mastodon card: the content warning, if any, then the body.
/// The body is included even while the card keeps it folded, since copying
/// is the reader's own choice. Images and the post's link are left out.
/// Null when there is no text at all, as in a post of images only.
String? mastodonCardText(MastodonPost post) {
  final parts = [
    post.warning?.trim() ?? '',
    post.text.trim(),
  ].where((part) => part.isNotEmpty);
  return parts.isEmpty ? null : parts.join('\n\n');
}

/// Puts a card's whole text on the clipboard and says so.
Future<void> copyCardText(BuildContext context, String text) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (!context.mounted) return;
  final l10n = AppLocalizations.of(context)!;
  ScaffoldMessenger.maybeOf(
    context,
  )?.showSnackBar(SnackBar(content: Text(l10n.editorCopied)));
}

/// The "more" menu of a Stream card, which only copies the card's text.
class CardCopyMenu extends StatelessWidget {
  const CardCopyMenu({super.key, required this.text});

  /// Read when the item is chosen, so a long body is not built up front.
  final String Function() text;

  @override
  Widget build(BuildContext context) => TimelineCardMenuButton<bool>(
    tooltip: MaterialLocalizations.of(context).showMenuTooltip,
    onSelected: (_) => copyCardText(context, text()),
    itemBuilder: (_) => [
      PopupMenuItem<bool>(
        value: true,
        child: Text(AppLocalizations.of(context)!.cardCopyText),
      ),
    ],
  );
}
