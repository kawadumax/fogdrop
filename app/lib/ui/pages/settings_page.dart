import '../components/android_pairing_preview_tile.dart';
import '../components/mastodon_source.dart';
import '../components/backup_export_tile.dart';
import '../components/backup_import_tile.dart';
import '../components/app_update_tile.dart';
import 'package:fogdrop/providers/app_update_provider.dart';
import 'package:fogdrop/providers/native_device_ui_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fogdrop/providers/theme_provider.dart';
import 'package:fogdrop/theme/app_palette.dart';
import 'package:fogdrop/providers/locale_provider.dart';
import 'package:fogdrop/ui/components/official_plugins_section.dart';
import "package:fogdrop/ui/components/weather_source.dart";
import 'package:fogdrop/ui/components/drop_activity_source.dart';
import 'package:fogdrop/ui/components/ingest_settings.dart';
import 'package:fogdrop/providers/ingest_provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:fogdrop/theme/design_tokens.dart';
import 'package:fogdrop/ui/components/settings_section.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  /// The privacy policy on the Fogdrop website, in the app's language when
  /// the site has it (English, Japanese, Chinese), and in English otherwise.
  static Uri privacyPolicyUrl(String languageCode) {
    final lang = const {'ja', 'zh'}.contains(languageCode)
        ? languageCode
        : 'en';
    return Uri.parse('https://fogdrop.pages.dev/$lang/privacy');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nativeDevice = ref.watch(nativeDeviceUiProvider);
    final ja = Localizations.localeOf(context).languageCode == 'ja';
    String t(String jaText, String en) => ja ? jaText : en;
    final currentMode = ref.watch(themeModeProvider);
    final currentLocale = ref.watch(localeProvider);
    final l10n = AppLocalizations.of(context)!;
    final backup = ref.watch(backupAvailableProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsTab)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: AppSpace.xxl),
        children: [
          if (androidPairingPreviewVisible) const AndroidPairingPreviewTile(),
          SettingsSection(
            title: l10n.appearance,
            children: [
              _ThemeSelector(currentMode: currentMode, ref: ref),
              const _PaletteSelector(),
            ],
          ),
          SettingsSection(
            title: t('言語・地域', 'Language and region'),
            children: [
              ListTile(
                leading: const Icon(Icons.language),
                title: Text(l10n.displayLanguage),
                subtitle: Text(
                  currentLocale?.languageCode == 'en'
                      ? l10n.english
                      : (currentLocale?.languageCode == 'ja'
                            ? l10n.japanese
                            : l10n.systemDefault),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _chooseLanguage(context, ref, currentLocale),
              ),
              ListTile(
                leading: const Icon(Icons.schedule),
                title: Text(t('タイムゾーン', 'Time zone')),
                subtitle: Text(
                  t(
                    '${DateTime.now().timeZoneName}（端末の設定）',
                    '${DateTime.now().timeZoneName} (from this device)',
                  ),
                ),
              ),
            ],
          ),
          SettingsSection(
            title: l10n.officialPluginsSection,
            children: const [
              OfficialPluginsSection(),
              WeatherPluginSettings(),
              DropActivitySettings(),
              MastodonPluginSettings(),
            ],
          ),
          if (ref.watch(ingestRepositoryProvider) != null)
            SettingsSection(
              title: t('外部からの投稿', 'Posts from outside tools'),
              children: const [IngestSettings()],
            ),
          if (nativeDevice != null)
            SettingsSection(
              title: t('端末の接続', 'Device connection'),
              children: [
                ListTile(
                  leading: const Icon(Icons.link),
                  title: Text(nativeDevice.origin.host),
                  subtitle: Text(t('この端末の接続先', 'This device is connected to')),
                ),
                if (nativeDevice.changeServer != null)
                  SettingsSubTile(
                    title: Text(t('接続先を変える', 'Change server')),
                    onTap: () => _changeServer(context, nativeDevice, l10n, t),
                  ),
                SettingsSubTile(
                  destructive: true,
                  title: Text(t('接続を解除', 'Disconnect')),
                  onTap: () => _disconnect(context, nativeDevice, l10n, t),
                ),
              ],
            ),
          if (backup)
            SettingsSection(
              title: t('データ', 'Data'),
              children: const [BackupExportTile(), BackupImportTile()],
            ),
          SettingsSection(
            title: t('情報', 'About'),
            children: [
              ListTile(
                leading: const Icon(Icons.info_outline),
                title: Text(t('バージョン', 'Version')),
                subtitle: const Text('0.1.0'),
              ),
              if (ref.watch(appUpdaterProvider) != null) const AppUpdateTile(),
              ListTile(
                leading: const Icon(Icons.description_outlined),
                title: Text(t('ライセンス', 'Licenses')),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => showLicensePage(
                  context: context,
                  applicationName: 'Fogdrop',
                  applicationVersion: '1.0.0',
                ),
              ),
              ListTile(
                leading: const Icon(Icons.privacy_tip_outlined),
                title: Text(l10n.privacyPolicy),
                trailing: const Icon(Icons.open_in_new),
                onTap: () async {
                  if (!await launchUrl(
                        privacyPolicyUrl(
                          Localizations.localeOf(context).languageCode,
                        ),
                        mode: LaunchMode.externalApplication,
                      ) &&
                      context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          t('リンクを開けませんでした', 'Could not open the link'),
                        ),
                      ),
                    );
                  }
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _chooseLanguage(
    BuildContext context,
    WidgetRef ref,
    Locale? currentLocale,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    // The dialog returns a record so that "system default" (a null locale)
    // can be told apart from closing the dialog.
    final choice = await showDialog<({Locale? locale})>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(l10n.displayLanguage),
        children: [
          for (final (locale, label) in [
            (null, l10n.systemDefault),
            (const Locale('ja'), l10n.japanese),
            (const Locale('en'), l10n.english),
            (const Locale('zh'), l10n.chinese),
          ])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, (locale: locale)),
              child: Text(label),
            ),
        ],
      ),
    );
    if (choice != null && choice.locale != currentLocale) {
      ref.read(localeProvider.notifier).setLocale(choice.locale);
    }
  }

  Future<void> _disconnect(
    BuildContext context,
    NativeDeviceUi device,
    AppLocalizations l10n,
    String Function(String, String) t,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(t('この端末の接続を解除しますか？', 'Disconnect this device?')),
        content: Text(
          t('サーバーのデータは削除されません。', 'Server data will not be deleted.'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(t('解除', 'Disconnect')),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) await device.disconnect();
  }

  Future<void> _changeServer(
    BuildContext context,
    NativeDeviceUi device,
    AppLocalizations l10n,
    String Function(String, String) t,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(t('接続先を変えますか？', 'Change server?')),
        content: Text(
          t(
            'この端末の接続を解除し、新しいサーバーで接続コードを入れ直します。サーバーのデータは削除されません。',
            'This device will be disconnected, and you will enter a connection code for the new server. Server data will not be deleted.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(t('変える', 'Change')),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) await device.changeServer?.call();
  }
}

class _ThemeSelector extends StatelessWidget {
  final ThemeMode currentMode;
  final WidgetRef ref;

  const _ThemeSelector({required this.currentMode, required this.ref});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final segments = SegmentedButton<ThemeMode>(
      segments: [
        ButtonSegment(
          value: ThemeMode.light,
          icon: const Icon(Icons.light_mode),
          label: Text(l10n.appearanceModeLight),
        ),
        ButtonSegment(
          value: ThemeMode.system,
          icon: const Icon(Icons.settings_suggest),
          label: Text(l10n.appearanceModeSystem),
        ),
        ButtonSegment(
          value: ThemeMode.dark,
          icon: const Icon(Icons.dark_mode),
          label: Text(l10n.appearanceModeDark),
        ),
      ],
      style: SegmentedButton.styleFrom(
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.controlAll),
      ),
      selected: {currentMode},
      onSelectionChanged: (modes) {
        ref.read(themeModeProvider.notifier).setThemeMode(modes.first);
      },
    );
    final label = ListTile(
      leading: const Icon(Icons.brightness_6_outlined),
      title: Text(l10n.appearanceMode),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 430) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              label,
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  start: settingsTextInset,
                  end: AppSpace.lg,
                  bottom: AppSpace.sm,
                ),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: segments,
                ),
              ),
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: label),
            Padding(
              padding: const EdgeInsetsDirectional.only(end: AppSpace.lg),
              child: segments,
            ),
          ],
        );
      },
    );
  }
}

class _PaletteSelector extends ConsumerWidget {
  const _PaletteSelector();

  String _label(AppLocalizations l10n, AppPalette palette) => switch (palette) {
    AppPalette.standard => l10n.appearancePaletteStandard,
    AppPalette.coffee => l10n.appearancePaletteCoffee,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final palette = ref.watch(appPaletteProvider);
    final brightness = Theme.of(context).brightness;
    return ListTile(
      key: const ValueKey('fog-palette-selector'),
      leading: const Icon(Icons.color_lens_outlined),
      title: Text(l10n.appearancePalette),
      subtitle: Text(_label(l10n, palette)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _PaletteSwatches(palette.colors(brightness)),
          const SizedBox(width: AppSpace.sm),
          const Icon(Icons.chevron_right),
        ],
      ),
      onTap: () async {
        final choice = await showDialog<AppPalette>(
          context: context,
          builder: (dialogContext) => SimpleDialog(
            title: Text(l10n.appearancePalette),
            children: [
              for (final option in AppPalette.values)
                SimpleDialogOption(
                  key: ValueKey('fog-palette-${option.id}'),
                  onPressed: () => Navigator.pop(dialogContext, option),
                  child: Semantics(
                    selected: option == palette,
                    child: Row(
                      children: [
                        _PaletteSwatches(option.colors(brightness)),
                        const SizedBox(width: AppSpace.md),
                        Expanded(child: Text(_label(l10n, option))),
                        if (option == palette) const Icon(Icons.check),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
        if (context.mounted && choice != null && choice != palette) {
          await ref.read(appPaletteProvider.notifier).setPalette(choice);
        }
      },
    );
  }
}

class _PaletteSwatches extends StatelessWidget {
  const _PaletteSwatches(this.colors);

  final ColorScheme colors;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final shade in [
          colors.surface,
          colors.primaryContainer,
          colors.primary,
        ])
          Container(
            width: 16,
            height: 16,
            margin: const EdgeInsetsDirectional.only(end: AppSpace.xs),
            decoration: BoxDecoration(
              color: shade,
              border: Border.all(color: colors.outline.withValues(alpha: 0.7)),
              shape: BoxShape.circle,
            ),
          ),
      ],
    ),
  );
}
