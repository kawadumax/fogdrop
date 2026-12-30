import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:fogdrop/l10n/app_localizations_en.dart';
import 'package:fogdrop/repositories/fog_api_exception.dart';

final latestFogRevealProvider = NotifierProvider<_LatestFogReveal, int>(
  _LatestFogReveal.new,
);

class _LatestFogReveal extends Notifier<int> {
  @override
  int build() => 0;

  void request() => state++;
}

void revealLatestFog(WidgetRef ref) =>
    ref.read(latestFogRevealProvider.notifier).request();

AppLocalizations captureStrings(BuildContext context) =>
    AppLocalizations.of(context) ?? AppLocalizationsEn();

class FogSaveFeedback extends StatelessWidget {
  const FogSaveFeedback({
    super.key,
    required this.error,
    this.taskToggle = false,
  });

  final Object error;
  final bool taskToggle;

  @override
  Widget build(BuildContext context) {
    final l10n = captureStrings(context);
    final message = switch (error) {
      FogApiException(code: 'image_limit') =>
        Localizations.localeOf(context).languageCode == 'ja'
            ? '画像は4枚まで、1枚4 MiB・合計8 MiBまでです。'
            : 'Attach up to 4 images, 4 MiB each and 8 MiB total.',
      FogApiException(code: 'invalid_image') =>
        Localizations.localeOf(context).languageCode == 'ja'
            ? '4096 × 4096以内のJPEGまたはPNG画像を選んでください。'
            : 'Choose JPEG or PNG images up to 4096 × 4096.',
      FogApiException(code: 'images_disabled') =>
        Localizations.localeOf(context).languageCode == 'ja'
            ? 'この環境では画像の保存先が設定されていません。'
            : 'Image storage is not configured for this environment.',
      FogApiException(status: 401 || 403) => l10n.fogSaveSignIn,
      FogApiException(status: 404 || 410) => l10n.fogSaveMissing,
      FogApiException(status: 413) => l10n.fogSaveTooLong,
      FogApiException(status: 412) =>
        taskToggle ? l10n.fogTaskSaveConflict : l10n.fogSaveConflict,
      _ => taskToggle ? l10n.fogTaskSaveFailed : l10n.fogSaveFailed,
    };
    final theme = Theme.of(context);
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(
          message,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.error,
          ),
        ),
      ),
    );
  }
}
