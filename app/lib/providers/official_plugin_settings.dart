import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fogdrop/plugins/official_plugins.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Native/local Drops do not promise a shared note across devices.
final dailyNoteAvailableProvider = Provider<bool>((_) => false);

final dailyNotesEnabledProvider = Provider<bool>(
  (ref) =>
      ref.watch(dailyNoteAvailableProvider) &&
      ref
              .watch(officialPluginSettingsProvider)
              .asData
              ?.value[dailyNotesPluginId] ==
          true,
);

final officialPluginRegistryProvider = Provider<List<OfficialPlugin>>(
  (ref) => [
    ...officialPlugins,
    if (ref.watch(dailyNoteAvailableProvider)) dailyNotesPlugin,
  ],
);

final officialPluginSettingsProvider =
    AsyncNotifierProvider<OfficialPluginSettings, Map<String, bool>>(
      OfficialPluginSettings.new,
    );

final timelineDayPluginsProvider = Provider<List<OfficialPlugin>>((ref) {
  final registry = ref.watch(officialPluginRegistryProvider);
  final settings = ref.watch(officialPluginSettingsProvider).asData?.value;
  // Don't run a hook before its saved opt-out is known, even at startup.
  return settings == null
      ? const []
      : registry
            .where(
              (plugin) =>
                  settings[plugin.id] == true &&
                  plugin.timelineDayLabel != null,
            )
            .toList(growable: false);
});

class OfficialPluginSettings extends AsyncNotifier<Map<String, bool>> {
  static String _key(String id) => 'official_plugins.v1.$id.enabled';

  @override
  Future<Map<String, bool>> build() async {
    final registry = ref.watch(officialPluginRegistryProvider);
    final preferences = await SharedPreferences.getInstance();
    return Map.unmodifiable({
      for (final plugin in registry)
        plugin.id:
            preferences.getBool(_key(plugin.id)) ?? plugin.enabledByDefault,
    });
  }

  final _pending = <String>{};

  Future<void> setEnabled(String id, bool enabled) async {
    final values = state.asData?.value;
    if (values == null ||
        !values.containsKey(id) ||
        values[id] == enabled ||
        !_pending.add(id)) {
      return;
    }
    try {
      final preferences = await SharedPreferences.getInstance();
      if (!await preferences.setBool(_key(id), enabled)) {
        throw StateError('Plugin preference could not be stored');
      }
      if (!ref.mounted) return;
      final current = state.asData?.value;
      if (current != null && current.containsKey(id)) {
        state = AsyncData(Map.unmodifiable({...current, id: enabled}));
      }
    } finally {
      _pending.remove(id);
    }
  }
}
