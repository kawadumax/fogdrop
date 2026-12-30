import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:super_editor/super_editor.dart';

import 'fog_document.dart';

/// What the editor's Markdown menu offers. The document itself is edited only
/// visually; Markdown comes in by pasting and goes out by viewing or copying.
enum FogMarkdownCommand { paste, view }

AppLocalizations _copy(BuildContext context) =>
    AppLocalizations.of(context) ?? lookupAppLocalizations(const Locale('en'));

/// The menu button that takes the place of the old Visual/Markdown toggle.
Widget fogMarkdownMenu(
  BuildContext context, {
  required bool enabled,
  required void Function(FogMarkdownCommand command) onSelected,
}) {
  final labels = _copy(context);
  return PopupMenuButton<FogMarkdownCommand>(
    key: const ValueKey('editor-markdown-menu'),
    tooltip: labels.editorMarkdownMenu,
    icon: const Icon(Icons.code, size: 20),
    enabled: enabled,
    requestFocus: false,
    onSelected: onSelected,
    itemBuilder: (_) => [
      PopupMenuItem(
        key: const ValueKey('editor-paste-markdown'),
        value: FogMarkdownCommand.paste,
        child: Text(labels.editorPasteMarkdown),
      ),
      PopupMenuItem(
        key: const ValueKey('editor-view-markdown'),
        value: FogMarkdownCommand.view,
        child: Text(labels.editorViewMarkdown),
      ),
    ],
  );
}

/// Asks for Markdown to paste. Returns null when nothing should be inserted.
Future<String?> askMarkdownToPaste(BuildContext context) async {
  final result = await showDialog<String>(
    context: context,
    builder: (_) => const _PasteDialog(),
  );
  return result == null || result.trim().isEmpty ? null : result;
}

/// Owns its text field, so the field outlives the dialog's closing animation.
class _PasteDialog extends StatefulWidget {
  const _PasteDialog();

  @override
  State<_PasteDialog> createState() => _PasteDialogState();
}

class _PasteDialogState extends State<_PasteDialog> {
  final _field = TextEditingController();

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final labels = _copy(context);
    return AlertDialog(
      title: Text(labels.editorPasteMarkdown),
      content: SizedBox(
        width: double.maxFinite,
        child: TextField(
          key: const ValueKey('markdown-paste-field'),
          controller: _field,
          autofocus: true,
          minLines: 4,
          maxLines: 12,
          keyboardType: TextInputType.multiline,
          decoration: InputDecoration(
            hintText: labels.editorPasteMarkdownHint,
            border: const OutlineInputBorder(),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(labels.editorClose),
        ),
        FilledButton(
          key: const ValueKey('markdown-paste-insert'),
          onPressed: () => Navigator.of(context).pop(_field.text),
          child: Text(labels.editorInsert),
        ),
      ],
    );
  }
}

/// Shows the draft as Markdown, ready to read or copy.
Future<void> showMarkdown(BuildContext context, String markdown) {
  final labels = _copy(context);
  return showDialog<void>(
    context: context,
    builder: (context) {
      var copied = false;
      return StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(labels.editorViewMarkdown),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: SelectableText(
                markdown,
                key: const ValueKey('markdown-view-text'),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(labels.editorClose),
            ),
            FilledButton.icon(
              key: const ValueKey('markdown-view-copy'),
              icon: Icon(copied ? Icons.check : Icons.copy, size: 18),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: markdown));
                if (context.mounted) setState(() => copied = true);
              },
              label: Text(copied ? labels.editorCopied : labels.editorCopy),
            ),
          ],
        ),
      );
    },
  );
}

/// The blocks pasted Markdown becomes. Markdown the editor would read
/// differently than written comes in as plain lines, so no text is lost.
List<DocumentNode> markdownToNodes(String markdown) {
  final source = markdown.replaceAll('\r\n', '\n');
  final document = FogDocuments.fromMarkdown(source);
  if (document != null) return [...document];
  return [
    for (final line in source.split('\n'))
      ParagraphNode(id: Editor.createNodeId(), text: AttributedText(line)),
  ];
}
