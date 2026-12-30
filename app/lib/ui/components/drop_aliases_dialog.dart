import 'package:flutter/material.dart';

import '../../editor/drop_names.dart';
import '../../l10n/app_localizations.dart';
import '../../theme/design_tokens.dart';

/// Edits a Drop's aliases, its other names (#181). Returns the new list on
/// Save and null on Cancel. A name the Drop already has (its title or
/// another alias, by the shared name rule) is not added twice; the Worker
/// refuses one that another Drop has.
class DropAliasesDialog extends StatefulWidget {
  const DropAliasesDialog({
    super.key,
    required this.title,
    required this.aliases,
  });

  /// The Drop's title, which an alias may not repeat.
  final String title;
  final List<String> aliases;

  @override
  State<DropAliasesDialog> createState() => _DropAliasesDialogState();
}

class _DropAliasesDialogState extends State<DropAliasesDialog> {
  late final List<String> _aliases = [...widget.aliases];
  final _input = TextEditingController();
  bool _repeated = false;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _add() {
    final name = _input.text.trim();
    if (name.isEmpty) return;
    final key = dropNameKey(name);
    final taken =
        key.isEmpty ||
        key == dropNameKey(widget.title) ||
        _aliases.any((alias) => dropNameKey(alias) == key);
    setState(() {
      _repeated = taken;
      if (!taken) {
        _aliases.add(name);
        _input.clear();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final appColors = context.appColors;
    return AlertDialog(
      title: Text(l10n.dropAliases),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.dropAliasesHelp,
              style: AppText.caption.copyWith(color: appColors.textSecondary),
            ),
            if (_aliases.isNotEmpty) ...[
              const SizedBox(height: AppSpace.md),
              Wrap(
                spacing: AppSpace.xs,
                runSpacing: AppSpace.xs,
                children: [
                  for (final alias in _aliases)
                    InputChip(
                      key: ValueKey(('drop-alias', alias)),
                      label: Text(alias),
                      deleteButtonTooltipMessage: l10n.dropAliasRemove(alias),
                      onDeleted: () => setState(() => _aliases.remove(alias)),
                    ),
                ],
              ),
            ],
            const SizedBox(height: AppSpace.md),
            TextField(
              key: const ValueKey('drop-alias-input'),
              controller: _input,
              autofocus: true,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _add(),
              onChanged: (_) {
                if (_repeated) setState(() => _repeated = false);
              },
              decoration: InputDecoration(
                hintText: l10n.dropAliasAddHint,
                errorText: _repeated ? l10n.dropAliasAlreadyName : null,
                suffixIcon: IconButton(
                  key: const ValueKey('drop-alias-add'),
                  tooltip: l10n.dropAliasAdd,
                  icon: const Icon(Icons.add),
                  onPressed: _add,
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('drop-aliases-save'),
          onPressed: () {
            // A name typed but not added yet is kept too.
            final pending = _input.text.trim();
            final key = dropNameKey(pending);
            final aliases = [
              ..._aliases,
              if (key.isNotEmpty &&
                  key != dropNameKey(widget.title) &&
                  !_aliases.any((alias) => dropNameKey(alias) == key))
                pending,
            ];
            Navigator.pop(context, aliases);
          },
          child: Text(l10n.saveDrop),
        ),
      ],
    );
  }
}
