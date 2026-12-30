import 'package:flutter/material.dart' show IconData, Icons;
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:intl/intl.dart';

typedef PluginText = String Function(AppLocalizations l10n);

/// A tiny read-only extension point. The host owns layout and formatting.
/// A hook should return a short label or null; never make a network call here.
typedef TimelineDayLabel = String? Function(DateTime day, String locale);

/// Compiled-in official plugins. This is not a loader for third-party code.
/// External sources will require a separate setup/ingestion contract. An
/// enabled plugin is not permission to fetch, upload, or link an account.
class OfficialPlugin {
  const OfficialPlugin({
    required this.id,
    required this.title,
    required this.description,
    this.icon = Icons.extension_outlined,
    this.enabledByDefault = false,
    this.timelineDayLabel,
  });

  // An immutable identifier, never localized or reused for another plugin.
  final String id;
  final PluginText title;
  final PluginText description;

  /// The mark in front of the plugin on the settings page.
  final IconData icon;
  final bool enabledByDefault;
  final TimelineDayLabel? timelineDayLabel;
}

const dailyNotesPluginId = 'daily-notes';

final dailyNotesPlugin = OfficialPlugin(
  id: dailyNotesPluginId,
  title: (l10n) => l10n.dailyNotesPluginName,
  description: (l10n) => l10n.dailyNotesPluginDescription,
  icon: Icons.today_outlined,
);

final officialPlugins = List<OfficialPlugin>.unmodifiable([
  OfficialPlugin(
    id: 'timeline-weekday',
    title: (l10n) => l10n.weekdayPluginName,
    description: (l10n) => l10n.weekdayPluginDescription,
    icon: Icons.calendar_view_week_outlined,
    enabledByDefault: true,
    timelineDayLabel: (day, locale) => DateFormat.E(locale).format(day),
  ),
]);
