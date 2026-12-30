import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:fogdrop/providers/official_plugin_settings.dart';

class OfficialPluginsSection extends ConsumerWidget {
  const OfficialPluginsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final registry = ref.watch(officialPluginRegistryProvider);
    final settings = ref.watch(officialPluginSettingsProvider);
    final l10n = AppLocalizations.of(context)!;
    return settings.when(
      loading: () => const LinearProgressIndicator(),
      error: (_, _) => ListTile(
        title: Text(l10n.pluginPreferencesUnavailable),
        trailing: IconButton(
          tooltip: l10n.pluginPreferencesRetry,
          icon: const Icon(Icons.refresh),
          onPressed: () => ref.invalidate(officialPluginSettingsProvider),
        ),
      ),
      data: (values) => Column(
        children: [
          for (final plugin in registry)
            SwitchListTile.adaptive(
              key: ValueKey('official-plugin-${plugin.id}'),
              secondary: Icon(plugin.icon),
              title: Text(plugin.title(l10n)),
              subtitle: Text(plugin.description(l10n)),
              value: values[plugin.id] ?? false,
              onChanged: (enabled) async {
                try {
                  await ref
                      .read(officialPluginSettingsProvider.notifier)
                      .setEnabled(plugin.id, enabled);
                } catch (_) {
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(l10n.pluginPreferencesUnavailable)),
                  );
                }
              },
            ),
        ],
      ),
    );
  }
}
