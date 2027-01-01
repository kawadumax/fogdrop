import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../repositories/fog_api_exception.dart';

void showDropSyncError(BuildContext context, Object error) {
  final l10n = AppLocalizations.of(context)!;
  final message = switch (error) {
    FogApiException(code: 'duplicate_drop_title') => l10n.duplicateDropTitle,
    FogApiException(code: 'reserved_drop_name') => l10n.reservedDropName,
    FogApiException(status: 412) => l10n.dropSyncConflict,
    FogApiException(status: 404 || 410) => l10n.dropSyncMissing,
    FogApiException() => l10n.dropSyncFailed,
    _ => '${l10n.failedToSaveDrop}$error',
  };
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}
