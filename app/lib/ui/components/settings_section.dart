import 'package:flutter/material.dart';

import '../../theme/design_tokens.dart';

/// Where the text of a settings row starts: after the row's side padding,
/// its 24px icon and the gap after the icon. Rows without an icon, such as a
/// setting that belongs to the row above, start their text here too.
const double settingsTextInset = AppSpace.lg + _iconSize + AppSpace.lg;
const double _iconSize = 24;

/// One group of the settings page: a small heading, its rows, then a thin
/// line before the next group. The page is one plain list; groups are not
/// boxed.
///
/// Rows are ordinary [ListTile]s. A row that belongs to the row above it,
/// such as the city of the weather plugin, is a [SettingsSubTile].
class SettingsSection extends StatelessWidget {
  const SettingsSection({
    super.key,
    required this.title,
    required this.children,
  });

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(
            AppSpace.lg,
            AppSpace.xl,
            AppSpace.lg,
            AppSpace.sm,
          ),
          child: Semantics(
            header: true,
            child: Text(
              title,
              style: AppText.caption.copyWith(
                color: colors.textSecondary,
                fontWeight: AppWeight.medium,
              ),
            ),
          ),
        ),
        ...children,
        Divider(height: 1, color: colors.divider),
      ],
    );
  }
}

/// A settings row that belongs to the row above it. It has no icon, and its
/// text lines up with the text of the row above.
class SettingsSubTile extends StatelessWidget {
  const SettingsSubTile({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.enabled = true,
    this.destructive = false,
  });

  final Widget title;
  final Widget? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool enabled;

  /// Shows the title in the error color, for a row that removes or
  /// disconnects something.
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final error = Theme.of(context).colorScheme.error;
    return ListTile(
      contentPadding: const EdgeInsetsDirectional.only(
        start: settingsTextInset,
        end: AppSpace.xl,
      ),
      title: destructive
          ? DefaultTextStyle.merge(
              style: TextStyle(color: error),
              child: title,
            )
          : title,
      subtitle: subtitle,
      trailing: trailing,
      enabled: enabled,
      onTap: onTap,
    );
  }
}

/// A switch that belongs to the row above it, lined up like
/// [SettingsSubTile].
class SettingsSubSwitch extends StatelessWidget {
  const SettingsSubSwitch({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final Widget title;
  final Widget? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => SwitchListTile.adaptive(
    contentPadding: const EdgeInsetsDirectional.only(
      start: settingsTextInset,
      end: AppSpace.xl,
    ),
    title: title,
    subtitle: subtitle,
    value: value,
    onChanged: onChanged,
  );
}
